#!/usr/bin/env bash
# AMH — fixture regression suite for the ladder's guards.
#
# Guards are code. A guard that false-passes is worse than no guard, because the
# repo now believes it is protected. Every guard therefore gets a synthesized tiny
# repo and an assertion on its pass / warn / fail behaviour.
#
# Each test builds a throwaway repo containing the shipped scripts, breaks exactly
# one thing, and asserts the ladder's verdict.
#
# Shipped by the Agentic Maintenance Harness. Repo-agnostic: do not edit locally.

set -uo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# Checked: an empty WORK puts every fixture at the filesystem root, and the suite would go on
# to report on trees it never built.
if ! WORK=$(mktemp -d) || [ -z "$WORK" ] || [ ! -d "$WORK" ]; then
	printf '%s: no scratch directory could be created — no fixture ran\n' "${0##*/}" >&2
	exit 1
fi
trap 'rm -rf "$WORK"' EXIT

export GIT_AUTHOR_NAME=amh-test GIT_AUTHOR_EMAIL=amh@test.invalid
export GIT_COMMITTER_NAME=amh-test GIT_COMMITTER_EMAIL=amh@test.invalid

PASSED=0
FAILED=0
SKIPPED=0
SUITE_STARTED=$SECONDS
REPORT_STARTED=$SECONDS
SLOW_FIXTURE_SECONDS=${SLOW_FIXTURE_SECONDS:-10}

# POSIX does not standardise `sed -i`, and BSD and GNU sed give it incompatible argument
# syntax. Fixtures edit disposable files through an ordinary temporary output-and-writeback operation so
# this shipped suite runs unchanged with either implementation.
sed_in_place() { # <sed-expression> <file>
	local expression=$1 file=$2 tmp
	tmp="${file}.amh-sed.$$"
	sed "$expression" "$file" >"$tmp" || {
		rm -f "$tmp"
		return 1
	}
	cat "$tmp" >"$file" && rm -f "$tmp"
}
# Rewrite a fixture file with CRLF endings, the way a Windows checkout receives every tracked
# text file. Written in bash rather than with `sed`, `unix2dos` or `awk`: a `\r` in a sed
# replacement is GNU-only, and the tool it would stand in for is the very one whose newline
# handling is under test here.
crlf_endings() { # <file>
	local file=$1 line tmp="$1.amh-crlf.$$"
	while IFS= read -r line || [ -n "$line" ]; do
		printf '%s\r\n' "$line"
	done <"$file" >"$tmp"
	cat "$tmp" >"$file" && rm -f "$tmp"
}

slow_threshold_valid() { # <candidate> — bounded to integers every supported bash can compare
	case $1 in
		''|*[!0-9]*|??????????*) return 1 ;;
	esac
	[ "$1" -le 999999999 ]
}
if ! slow_threshold_valid "$SLOW_FIXTURE_SECONDS"; then
		printf 'FIXTURE ERROR: SLOW_FIXTURE_SECONDS must be an integer from 0 to 999999999, got %q\n' \
			"$SLOW_FIXTURE_SECONDS" >&2
		exit 2
fi

# Keep the three slowest fixtures in shell variables: timing diagnostics must not add a
# dependency merely to sort a few integer values. Bash's integer SECONDS counter is coarse
# by design, monotonic enough for diagnostics within one process, and avoids non-portable
# sub-second `date` formats. Ties retain fixture execution order.
SLOWEST_SECONDS=(-1 -1 -1)
SLOWEST_NAMES=('' '' '')

record_timing() { # <fixture name> <elapsed whole seconds>
	local name=$1 elapsed=$2 rank prior
	if [ "$elapsed" -ge "$SLOW_FIXTURE_SECONDS" ]; then
		printf '  SLOW %ss - %s\n' "$elapsed" "$name"
	fi
	for rank in 0 1 2; do
		if [ "$elapsed" -gt "${SLOWEST_SECONDS[$rank]}" ]; then
			prior=$elapsed elapsed=${SLOWEST_SECONDS[$rank]}
			SLOWEST_SECONDS[rank]=$prior
			prior=$name name=${SLOWEST_NAMES[$rank]}
			SLOWEST_NAMES[rank]=$prior
		fi
	done
}

print_timing_summary() {
	local rank
	printf 'timing: %ss total; slowest fixtures:\n' "$((SECONDS - SUITE_STARTED))"
	for rank in 0 1 2; do
		[ "${SLOWEST_SECONDS[$rank]}" -ge 0 ] &&
			printf '  %ss - %s\n' "${SLOWEST_SECONDS[$rank]}" "${SLOWEST_NAMES[$rank]}"
	done
}

# --- fixture construction ---------------------------------------------------
DEFAULT_BRANCH_FIXTURE=main # must match amh.conf's DEFAULT_BRANCH below

# The integrity rung's manifest, built for whatever scripts a fixture actually has. Written
# rather than copied from the harness checkout, because a fixture repo holds four of the
# shipped scripts and the real manifest names five — and a manifest naming a file the tree
# does not have is one of the cases under test, not the baseline.
#
# The hashing tool is resolved ONCE, at the top level. Resolved inside the function, `exit`
# would only kill the command substitution it runs in: the diagnostic prints, the suite carries
# on, and every fixture gets a manifest of empty hashes — which does not produce the silent
# green anyone feared, it produces sixty unrelated red assertions blaming the wrong thing.
HASHER=''
if command -v sha256sum >/dev/null 2>&1; then
	HASHER=sha256sum
elif command -v shasum >/dev/null 2>&1; then
	HASHER=shasum
fi

fixture_sha256() { # <file>
	case $HASHER in
	sha256sum) sha256sum <"$1" ;;
	shasum) shasum -a 256 <"$1" ;;
	esac | sed 's/[^0-9a-f].*//'
}

# With no hasher the fixture repos get NO manifest, which is a state the rung handles (it
# warns), so the rest of the suite runs normally and the integrity cases below are skipped as
# a named, counted block. Same treatment as any other case that needs a tool outside the
# harness's stated baseline: gated loudly, never quietly dropped.
write_manifest() { # <fixture-dir>
	local d=$1 f
	[ -n "$HASHER" ] || return 0
	{
		printf '# AMH fixture — shipped-script integrity manifest.\n'
		for f in "$d"/scripts/*.sh; do
			printf '%s  scripts/%s\n' "$(fixture_sha256 "$f")" "$(basename -- "$f")"
		done
	} >"$d/scripts/MANIFEST.sha256"
}

mk() { # mk <name> -> prints the fixture path
	local d="$WORK/$1"
	mkdir -p "$d/scripts/guards" "$d/docs"
	# session-start.sh is copied too. It was left out for as long as this file existed,
	# which is why its two silent skips (an invalid REMOTE_FLAG, a bootstrap gated on its
	# exec bit) survived a shipped script with a fixture suite around it.
	cp "$ROOT/scripts/ladder.sh" "$ROOT/scripts/redact.sh" \
		"$ROOT/scripts/command-guard.sh" "$ROOT/scripts/session-start.sh" "$d/scripts/"
	chmod +x "$d/scripts"/*.sh
	# Ordinary fixtures exercise other guards. Patch only their disposable ladder copy so the
	# expensive, independently fixtured rungs return loudly; the shipped ladder has no bypass.
	sed_in_place '/^guard_rail_selftests() {/a\
\tskip "scripts/command-guard.sh and scripts/redact.sh self-tests already covered by fixture suite"\
\treturn' "$d/scripts/ladder.sh"
	sed_in_place '/^guard_shipped_integrity() {/a\
\tskip "shipped-script manifest check already covered by fixture suite"\
\treturn' "$d/scripts/ladder.sh"
	cat >"$d/amh.conf" <<-'CONF'
		DEFAULT_BRANCH=main
		BRANCH_PREFIX=session
		MERGE_MODE=branch-per-change
		REMOTE_FLAG=AMH_REMOTE
		STATE_FILE=docs/STATE.md
		STATE_COMPRESS_TO_KB=9
		STATE_COMPRESS_TO_SENTENCES=50
		STATE_WARN_KB=14
		STATE_HARD_KB=16
		STATE_EDIT_DELTA_BYTES=1024
		STATE_REQUIRED_SECTIONS='## Project|## Current state|## Changelog'
		STATE_OWNER_QUEUE_SECTION='## Owner queue'
		LEDGER_DIR=docs
		LEDGER_BASENAME=LEDGER
		LEDGER_LINE_CAP=800
		LEDGER_ROW_SENTENCE_CAP=6
		LEDGER_ROW_CHAR_CAP=2000
		CITATION_SCAN_PATHS='scripts'
		CITATION_EXCLUDE=''
		POISON_TOKENS='[skip ci]'
		PLAN_DIR=docs/plans
		RULE_FILES=''
	CONF
	cat >"$d/docs/STATE.md" <<-'ST'
		# STATE

		## Project
		A fixture.

		## Current state
		No active work.

		## Owner queue
		**Pending owner actions:** (none)

		## Changelog
		- 2026-01-01 — nothing yet.
	ST
	# D-001 and D-002 are the citation fixtures' own material and must stay UNMARKED.
	# Any row a shipped script cites in its comments has to exist here too, marked —
	# otherwise the citation guard fails every fixture for a reason none of them is
	# testing. Derived from the scripts just copied, never hardcoded: a hardcoded list
	# rots the first time a shipped comment cites a new row (it did).
	{
		printf '# LEDGER\n\n- D-001: a durable fact.\n- D-002: another durable fact.\n'
		grep -ohwE 'D[A-Z]*-[0-9]+' "$d/scripts"/*.sh | sort -u | grep -vxE 'D-00[12]' |
			while IFS= read -r id; do
				printf -- '- %s [cited]: a durable fact a shipped script cites.\n' "$id"
			done
	} >"$d/docs/LEDGER.md"
	(
		cd "$d" || exit 1
		git init -q .
		git add -A
		git commit -qm "fixture"
		# An `origin/<default>` ref, because three guards resolve one and go VACUOUS
		# without it: the poison-token scan has nothing to diff against and prints
		# `skip` on every run — which is how it shipped untested and inert in the
		# reference repo itself. A local ref under refs/remotes is enough; no network.
		git update-ref "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE" HEAD
	)
	printf '%s' "$d"
}

# Ordinary guard fixtures do not exercise either expensive rung. Dedicated cases below run
# each real rung against freshly copied scripts, and the ladder prints a named skip so this
# fixture-only optimization can never resemble coverage it did not execute.
run() { (cd "$1" && CI=1 scripts/ladder.sh --guards-only 2>&1); }

mk_unmodified() { # mk_unmodified <name> -> prints a fixture with the real copied ladder
	local d
	d=$(mk "$1")
	cp "$ROOT/scripts/ladder.sh" "$d/scripts/ladder.sh"
	git -C "$d" add scripts/ladder.sh
	git -C "$d" commit -qm "restore unmodified ladder" --amend
	git -C "$d" update-ref "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE" HEAD
	printf '%s' "$d"
}

run_rails() { (cd "$1" && CI=1 scripts/ladder.sh --guards-only 2>&1); }

mk_integrity() { # mk_integrity <name> -> prints a fixture path with a current manifest
	local d
	d=$(mk "$1")
	# Restore the real integrity rung, but retain the fixture-only rail skip. Integrity cases
	# are not rail cases; using mk_unmodified here reran command-guard's self-test ten times.
	cp "$ROOT/scripts/ladder.sh" "$d/scripts/ladder.sh"
	sed_in_place '/^guard_rail_selftests() {/a\
\tskip "scripts/command-guard.sh and scripts/redact.sh self-tests already covered by fixture suite"\
\treturn' "$d/scripts/ladder.sh"
	write_manifest "$d"
	git -C "$d" add scripts/ladder.sh scripts/MANIFEST.sha256
	git -C "$d" commit -qm "add fixture manifest" --amend
	git -C "$d" update-ref "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE" HEAD
	printf '%s' "$d"
}

# The FULL ladder, verification rung included. `run()` always passes --guards-only, so the
# two `✗ ladder red` verdicts below rung 3 are unreachable through it — untestable by
# construction, which is the defect D-020 names, not merely untested.
run_full() { (cd "$1" && CI=1 scripts/ladder.sh 2>&1); }

# The advisory rung starts with `in_ci && return`, so nothing that runs under `run()`
# can ever reach it. Local advisories are warn-only and cannot fail the ladder, so the
# assertion is on the warning TEXT.
run_local() { (cd "$1" && env -u CI scripts/ladder.sh --guards-only 2>&1); }

# --- assertions -------------------------------------------------------------
# `skip` is for a fixture this host cannot run. It is counted apart, so the pass total counts
# only assertions that ran: a skip reported as `ok` reads, in the summary, exactly like a pass.
report() { # <ok|no|skip> <name> <detail...>
	local elapsed=${FIXTURE_ELAPSED_SECONDS:-$((SECONDS - REPORT_STARTED))}
	record_timing "$2" "$elapsed"
	if [ "$1" = ok ]; then
		PASSED=$((PASSED + 1))
		printf 'ok %03d - %ss - %s\n' "$((PASSED + FAILED))" "$elapsed" "$2" >&2
	elif [ "$1" = skip ]; then
		SKIPPED=$((SKIPPED + 1))
		printf 'skip - %s\n' "$2" >&2
	else
		FAILED=$((FAILED + 1))
		shift
		printf '  FAIL %s\n' "$1" >&2
		shift
		[ $# -gt 0 ] && printf '%s\n' "$*" | sed 's/^/       /' >&2
	fi
	unset FIXTURE_ELAPSED_SECONDS
	REPORT_STARTED=$SECONDS
}

# Exercise the timing bookkeeping without recursively running this expensive suite. Fixed
# whole-second samples prove threshold filtering and top-three ordering; the range check
# proves an oversized digit string is rejected before `test -ge` can diagnose and continue.
timing_diagnostics_self_test() {
	local out
	out=$(
		SLOW_FIXTURE_SECONDS=10
		SUITE_STARTED=$SECONDS
		SLOWEST_SECONDS=(-1 -1 -1)
		SLOWEST_NAMES=('' '' '')
		record_timing below-threshold 9
		record_timing second 12
		record_timing first 14
		record_timing third 11
		print_timing_summary
	)
	if grep -q 'below-threshold' <<<"$out"; then
		report no "timing diagnostics filter and summarize fixtures" \
			"a below-threshold fixture was printed" "$out"
	elif ! grep -qF 'SLOW 12s - second' <<<"$out" ||
		! grep -qE '^timing: [0-9]+s total; slowest fixtures:$' <<<"$out" ||
		[ "$(printf '%s\n' "$out" | tail -3)" != $'  14s - first\n  12s - second\n  11s - third' ]; then
		report no "timing diagnostics filter and summarize fixtures" \
			"threshold or slowest-three output is wrong" "$out"
	elif slow_threshold_valid 9999999999; then
		report no "timing diagnostics filter and summarize fixtures" \
			"an out-of-range threshold was accepted"
	else
		report ok "timing diagnostics filter and summarize fixtures"
	fi
}

# The skip verdict, exercised in a subshell so its counts stay out of the real ones: a skip
# must raise the skip count, leave the pass and fail counts alone, and say `skip`.
skip_verdict_probe() {
	local PASSED=0 FAILED=0 SKIPPED=0
	report skip "a fixture this host cannot run" 2>&1
	printf '%s %s %s\n' "$PASSED" "$FAILED" "$SKIPPED"
}
skip_verdict_self_test() {
	local out
	out=$(skip_verdict_probe)
	if [ "$(printf '%s\n' "$out" | tail -1)" = '0 0 1' ] &&
		grep -qxF 'skip - a fixture this host cannot run' <<<"$out"; then
		report ok "a skipped fixture is counted as skipped, not passed"
	else
		report no "a skipped fixture is counted as skipped, not passed" "$out"
	fi
}

expect_pass() { # <name> <dir>
	local out rc started=$SECONDS
	out=$(run "$2")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	if [ "$rc" -eq 0 ]; then report ok "$1"; else report no "$1" "expected exit 0, got $rc" "$out"; fi
}

# A pass is not always the whole assertion. Where the verdict under test is "the ladder
# stays green AND says what it skipped", `expect_pass` alone would be satisfied by a rung
# that printed nothing — which is the exact defect the skip lines exist to close.
#
# The pattern callers pass must INCLUDE THE VERDICT WORD (`   skip  `, `   ok    `) when
# the verdict is what is on trial. This helper deliberately does not check the class
# itself: unlike `expect_warn`, its callers legitimately want different verdicts — two of
# them assert a `skip`, one asserts an `ok`. That makes the discipline the caller's, and
# it is not optional. Written without it, the first draft asserted only a bare substring,
# so demoting both new `skip` lines to `ok` left the suite green — and the rung then
# rendered an empty extension point identically to one that had done work, which is the
# entire property this unit exists to establish. D-027(a), repeated inside the fix for the
# defect D-027(a) records.
expect_pass_saying() { # <name> <dir> <grep-pattern, verdict word included>
	local out rc started=$SECONDS
	out=$(run "$2")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	if [ "$rc" -ne 0 ]; then
		report no "$1" "expected exit 0, got $rc" "$out"
	elif ! grep -qF "$3" <<<"$out"; then
		report no "$1" "passed but the output never mentioned '$3'" "$out"
	else
		report ok "$1"
	fi
}

# The ladder's final verdict line, and nothing else. `✓`/`✗` in the first column is what
# marks one; `tail -1` because a fixture may legitimately print more than one over a run.
#
# This exists because "the output mentions X" and "the VERDICT mentions X" are different
# assertions, and only the second is worth making about a verdict line. Asserted with the
# bare-substring helpers, a change that moved the subject out of the verdict and into an
# `ok` line inside the guard section left the whole suite green — the reader's takeaway
# line lost the fact while every fixture agreed it was present. That is the same shape as
# the docstring on expect_pass_saying above, one level further in.
verdict_line() { # <ladder output>
	printf '%s\n' "$1" | grep -E '^(✓|✗) ' | tail -1
}

# Asserts on the verdict line specifically, with an explicit checked-NOTHING branch: a run
# that printed no verdict at all must be a failure and not a vacuous pass, which is the
# hollow-guard case the runbook requires an arm for.
expect_pass_not_saying() { # <name> <dir> <ERE the green output must NOT match> <fixed substring it MUST contain>
	# The inverse of expect_pass_saying, and the only shape that can pin an ANTI-anchor: a
	# rule saying "do not re-state the threshold on a pass" is satisfiable by prose and
	# unfalsifiable without a fixture that fails when the number comes back. Compare 6.0.0's
	# fixtures over what the destructive advisory must not claim.
	#
	# Two deliberate choices, both learned the hard way in review. The absent needle is an
	# ERE, not a fixed string, so it can be written WITHOUT the fixture's configured value:
	# `compression trigger 14` passes the moment someone changes the fixture conf to 13 while the
	# anchor is still printed — the DB-022 trap rebuilt inside the guard against it. And the
	# fourth argument is the checked-NOTHING arm the runbook requires: an assertion about
	# absence is satisfied by a rung that never ran, printed nothing, or was renamed out of
	# existence, so the caller must also name a string the line positively has.
	local out rc started=$SECONDS
	out=$(run "$2")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	if [ "$rc" -ne 0 ]; then
		report no "$1" "expected exit 0, got $rc" "$out"
	elif ! grep -qF "$4" <<<"$out"; then
		report no "$1" "checked NOTHING: the output never contained '$4', so the absence of '$3' proves nothing" "$out"
	elif grep -qE "$3" <<<"$out"; then
		report no "$1" "passed but the output re-stated '$3', which a green verdict must not do" "$out"
	else
		report ok "$1"
	fi
}

expect_verdict() { # <name> <runner: run|run_full> <dir> <expected rc> <fixed substring>
	local out rc line started=$SECONDS
	out=$("$2" "$3")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	line=$(verdict_line "$out")
	if [ "$rc" -ne "$4" ]; then
		report no "$1" "expected exit $4, got $rc" "$out"
	elif [ -z "$line" ]; then
		report no "$1" "the ladder printed NO verdict line at all" "$out"
	elif ! grep -qF "$5" <<<"$line"; then
		report no "$1" "the verdict line does not carry '$5'" "$line"
	else
		report ok "$1"
	fi
}

expect_runner_saying() { # <name> <runner> <dir> <expected rc> <fixed substring>
	local name=$1 runner=$2 d=$3 want_rc=$4 needle=$5 out rc started=$SECONDS
	out=$($runner "$d")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	if [ "$rc" -eq "$want_rc" ] && grep -qF "$needle" <<<"$out"; then
		report ok "$name"
	else
		report no "$name" "expected exit $want_rc and '$needle'; got exit $rc" "$out"
	fi
}

expect_fail() { # <name> <dir> <grep-pattern>
	local out rc started=$SECONDS
	out=$(run "$2")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	if [ "$rc" -eq 0 ]; then
		report no "$1" "expected a failure, ladder passed" "$out"
	elif ! grep -qF "$3" <<<"$out"; then
		report no "$1" "failed as expected but the message never mentioned '$3'" "$out"
	else
		report ok "$1"
	fi
}

# Asserts THREE things, and the third was missing for as long as this helper existed: exit
# 0, the expected text, and that a WARN line was actually printed. Without the last one the
# name was a lie — the text it greps for can be an `ok` line, so turning the soft-cap `warn`
# into an `ok` left every expect_warn fixture green. That matters most for the landing
# check's edit branch, which permits a shrink ONLY because the size warning stays armed: the
# single property making that branch safe was verified by nothing.
expect_warn() { # <name> <dir> <grep-pattern>
	local out rc started=$SECONDS
	out=$(run "$2")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	if [ "$rc" -ne 0 ]; then
		report no "$1" "expected exit 0 with a warning, got $rc" "$out"
	elif ! grep -q '^   WARN ' <<<"$out"; then
		report no "$1" "expected a WARN line and there was none" "$out"
	elif ! grep -qF "$3" <<<"$out"; then
		report no "$1" "no output mentioning '$3'" "$out"
	else
		report ok "$1"
	fi
}

filler() { head -c "$1" /dev/zero | tr '\0' 'x'; }

# A runtime-generated AKIA-shaped token (D-004: never store a literal one). Bounded
# read then slice — `tr </dev/urandom | head -c N` leaves tr writing into a pipe head
# has closed, which printed `tr: write error: Broken pipe` three times per suite run.
akia_token() {
	local pool=''
	while [ "${#pool}" -lt 16 ]; do
		pool=$pool$(head -c 512 /dev/urandom | LC_ALL=C tr -dc 'A-Z0-9')
	done
	printf 'AKIA%s' "${pool:0:16}"
}

# =============================================================================
printf 'ladder guard fixtures\n'
timing_diagnostics_self_test
skip_verdict_self_test

# --- command-guard.sh: Codex PreToolUse payload -----------------------------
d=$(mk codex_hook_payload)
out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"cat .env"}}' |
	scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'prefer presence-only checks' <<<"$out"; then
	report ok "a forbidden Codex Bash payload is blocked with the instructive reason"
else
	report no "a forbidden Codex Bash payload is blocked with the instructive reason" "rc=$rc" "$out"
fi

out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"printf hello"}}' |
	scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then report ok "an allowed Codex Bash payload passes"; else report no "an allowed Codex Bash payload passes" "rc=$rc" "$out"; fi

out=$(cd "$d" && printf '%s' '{not-json' | scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then report ok "a malformed Codex payload fails open"; else report no "a malformed Codex payload fails open" "rc=$rc" "$out"; fi

out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"command":"cat .env"}}' |
	scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then report ok "a non-Bash Codex payload fails open"; else report no "a non-Bash Codex payload fails open" "rc=$rc" "$out"; fi

# The PowerShell tool's payload carries the same `tool_input.command` and goes to the PowerShell
# reader, never the bash one. The drive root in its PowerShell spelling is denied, and a statement
# a bash reader would misjudge — PowerShell's doubled single quote — passes as the plain command
# it is. Shipping a matcher that names PowerShell is pointless unless the payload is read.
out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"PowerShell","tool_input":{"command":"Remove-Item -Recurse -Force C:\\"}}' |
	scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'the root of a Windows drive' <<<"$out"; then
	report ok "a PowerShell payload deleting a drive root is blocked by the PowerShell reader"
else
	report no "a PowerShell payload deleting a drive root is blocked by the PowerShell reader" "rc=$rc" "$out"
fi

out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"PowerShell","tool_input":{"command":"Write-Output '"'"'it'"''"'s fine'"'"'; Get-ChildItem"}}' |
	scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then report ok "an allowed PowerShell payload passes"; else report no "an allowed PowerShell payload passes" "rc=$rc" "$out"; fi

# shim_bin <dir> <tool>...: one wrapper per tool found, each exec'ing the real tool by its
# absolute path, for a PATH that holds those tools and nothing else. Not a symlink: Git Bash
# without native symlinks makes `ln -s` a COPY, and a copy away from /usr/bin cannot load the
# MSYS runtime, so every case built on one exited 127 before its subject ran (AMH ledger row
# DD133). A tool not found is left out, as the shim that lists it decides.
#
# A tool found first as a script may be a wrapper that runs "the next <tool> on PATH", as a
# hosted session's `rm` is. With its own directory absent from a PATH of shims, the next one it
# finds is the shim, which runs the wrapper again: an endless `exec` under one process id (AMH
# ledger row DD166). So the shim for a script puts in front of PATH a directory holding one
# file, a shim of the same name for the next <tool> the building PATH held, chained until one is
# not a script; at the end of a chain of nothing but scripts that shim exits 127 and says so.
# The wrapper still runs, and so does whatever it checks. The chain adds to PATH only those
# directories, each holding one file named after a tool the caller asked for, so nothing the
# shim adds to PATH holds a tool the caller left out — a hasher, Python. A wrapper that adds
# directories of its own to PATH is beyond what a shim controls, as it was before the chain.
# Only a script is recognised: a compiled wrapper that hands on the same way still loops
# (AMH ledger row DD167).
shim_bin() {
	local dir=$1 tool tool_path bash_path shim hop next
	shift
	bash_path=$(type -P bash)
	mkdir -p "$dir"
	for tool in "$@"; do
		shim=$dir/$tool hop=0
		while IFS= read -r tool_path; do
			[ -n "$tool_path" ] || continue
			if [ "$(head -c 2 -- "$tool_path" 2>/dev/null)" != '#!' ]; then
				printf '#!%s\nexec %q "$@"\n' "$bash_path" "$tool_path" >"$shim"
				chmod +x "$shim"
				shim=''
				break
			fi
			hop=$((hop + 1))
			next=$dir/.next/$tool/$hop
			mkdir -p "$next"
			# shellcheck disable=SC2016 # expanded by the shim when it runs, not here
			printf '#!%s\nexport PATH=%q${PATH:+:$PATH}\nexec %q "$@"\n' \
				"$bash_path" "$next" "$tool_path" >"$shim"
			chmod +x "$shim"
			shim=$next/$tool
		done < <(hash -r; type -aP "$tool") # a hashed tool makes `type -aP` print that copy alone
		if [ -n "$shim" ] && [ "$hop" -gt 0 ]; then
			printf '#!%s\nprintf %s %q >&2\nexit 127\n' "$bash_path" "'%s\n'" \
				"shim_bin: every $tool found is a script and the last ran the next one on PATH: no $tool is left to hand on to" >"$shim"
			chmod +x "$shim"
		fi
	done
}
no_python_bin() { shim_bin "$1" bash cat dirname git grep head sed; }
# delegating_wrapper <dir> <name>: a wrapper of the kind a host or package manager puts first on
# PATH, which checks nothing and runs "the next <name> on PATH": the first one after its own
# PATH entry, or the first one of all when its own directory is not on PATH. It leaves `ran` in
# its own directory each time it runs, and after 20 hand-ons within one call it leaves `looped`
# and exits 125, so a case that loops fails by name instead of stalling the suite.
delegating_wrapper() {
	mkdir -p "$1"
	cat >"$1/$2" <<'WRAPPER'
#!/bin/sh
: >>"${0%/*}/ran"
hops=${AMH_FIXTURE_HAND_ONS:-0}
if [ "$hops" -ge 20 ]; then
	: >>"${0%/*}/looped"
	printf '%s: handed on to itself 20 times\n' "${0##*/}" >&2
	exit 125
fi
AMH_FIXTURE_HAND_ONS=$((hops + 1))
export AMH_FIXTURE_HAND_ONS
name=${0##*/} seen='' first='' after='' rest=$PATH:
while [ -n "$rest" ]; do
	entry=${rest%%:*} rest=${rest#*:}
	candidate=${entry:-.}/$name
	if [ "$candidate" = "$0" ]; then seen=1; continue; fi
	if [ -x "$candidate" ] && [ ! -d "$candidate" ]; then
		[ -n "$first" ] || first=$candidate
		[ -z "$seen" ] || [ -n "$after" ] || after=$candidate
	fi
done
next=$first
[ -z "$seen" ] || next=$after
[ -n "$next" ] || { printf '%s: command not found\n' "$name" >&2; exit 127; }
exec "$next" "$@"
WRAPPER
	chmod +x "$1/$2"
}
# real_symlink <target> <link>: a real symlink, or a failure. Git Bash without native symlinks
# fails `ln -s` on a missing target and COPIES an existing one, a directory whole: asked for
# /tmp, it copied gigabytes of the temporary directory (AMH ledger row DD134). Native links
# asked for strictly fail instead of copying where the host cannot make them; elsewhere `MSYS`
# means nothing.
real_symlink() { MSYS=winsymlinks:nativestrict ln -s -- "$1" "$2" 2>/dev/null && [ -L "$2" ]; }
# Whether this host makes symlinks at all is probed once, so that a case whose own link fails
# on a host that makes them FAILS, and only a host that makes none skips by name.
CAN_SYMLINK=0
real_symlink "$WORK/symlink-probe-target" "$WORK/symlink-probe" && CAN_SYMLINK=1
rm -f -- "$WORK/symlink-probe"
need_symlink() { # need_symlink <case> <target> <link>: 0 with the link made; otherwise reported
	if [ "$CAN_SYMLINK" -eq 0 ]; then
		report skip "$1 (this host cannot make a symlink)"
	elif real_symlink "$2" "$3"; then
		return 0
	else
		report no "$1" "could not make the symlink $3 -> $2, on a host that makes them"
	fi
	return 1
}

# The distributed baseline does not require Python. Hide it from command lookup and prove
# the conservative coreutils fallback still enforces a straightforward Codex Bash payload.
fallback_path="$d/no-python-bin"
no_python_bin "$fallback_path"
# Every case "without Python" stands on the shim, so the shim is asserted first: each tool it
# carries runs under it and no Python is found. A shim whose tools cannot run fails here by
# name, not as a bare 127 from each case below. It carries only these seven, so the guard's
# fallback meets no `sort`, `tr` or `uname` here, on any host.
shim_out=$(env PATH="$fallback_path" bash -c 'command -v python3 python; printf "a\n" | grep a | sed -n p | head -n 1 | cat; dirname /x/y; git --version >/dev/null && echo git' 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ "$shim_out" = $'a\n/x\ngit' ]; then
	report ok "the no-Python shim runs each tool it carries and hides Python"
else
	report no "the no-Python shim runs each tool it carries and hides Python" "rc=$rc" "$shim_out"
fi

# A shim over a wrapper that runs "the next <tool> on PATH". Under a PATH of shims alone the
# wrapper's own directory is absent, so the next one it finds is the shim, which runs the
# wrapper again: an endless `exec` under one process id, seen as an 18-minute stall of the
# no-hasher case where a hosted session's `rm` was such a wrapper (AMH ledger row DD166). The
# shim must reach the real tool THROUGH the wrapper — going round it would drop whatever the
# host put it there to check — and, where nothing but wrappers is left, stop with a reason.
deleg_dir="$WORK/delegating-rm"
delegating_wrapper "$deleg_dir" rm
PATH="$deleg_dir:$PATH" shim_bin "$WORK/delegating-rm-shim" rm
mkdir -p "$WORK/delegating-victim/sub" && : >"$WORK/delegating-victim/sub/file"
out=$(env -i PATH="$WORK/delegating-rm-shim" rm -rf -- "$WORK/delegating-victim" 2>&1)
rc=$?
if [ -e "$deleg_dir/looped" ]; then
	report no "a shim over a wrapper that hands on to the next rm reaches the real rm" \
		"the wrapper handed on to itself through the shim: a loop" "$out"
elif [ ! -e "$deleg_dir/ran" ]; then
	report no "a shim over a wrapper that hands on to the next rm reaches the real rm" \
		"the shim went round the wrapper instead of through it" "$out"
elif [ "$rc" -ne 0 ] || [ -e "$WORK/delegating-victim" ]; then
	report no "a shim over a wrapper that hands on to the next rm reaches the real rm" \
		"rc=$rc, and the directory it was asked to remove is $([ -e "$WORK/delegating-victim" ] && echo still there || echo gone)" "$out"
else
	report ok "a shim over a wrapper that hands on to the next rm reaches the real rm"
fi
deleg_dir="$WORK/delegating-only"
delegating_wrapper "$deleg_dir" amh-only-a-wrapper
PATH="$deleg_dir:$PATH" shim_bin "$WORK/delegating-only-shim" amh-only-a-wrapper
out=$(env -i PATH="$WORK/delegating-only-shim" amh-only-a-wrapper 2>&1)
rc=$?
if [ -e "$deleg_dir/looped" ]; then
	report no "a shim whose tool is only a wrapper stops with a reason" \
		"the wrapper handed on to itself through the shim: a loop" "$out"
elif [ "$rc" -eq 127 ] && grep -qF 'no amh-only-a-wrapper is left to hand on to' <<<"$out"; then
	report ok "a shim whose tool is only a wrapper stops with a reason"
else
	report no "a shim whose tool is only a wrapper stops with a reason" \
		"expected exit 127 naming the reason, got rc=$rc" "$out"
fi
# The first case again, with the wrapper first on the building shell's own PATH and already in
# that shell's hash table, as a tool the suite has run is: bash's `type -aP` then answers with
# the hashed copy alone, and a chain built from that answer ends in its 127 shim at once.
deleg_dir="$WORK/delegating-hashed"
delegating_wrapper "$deleg_dir" rm
shim_bin_hashed() { # <first PATH entry> <shim dir> <tool>
	local PATH="$1:$PATH"
	hash "$3"
	shim_bin "$2" "$3"
}
(shim_bin_hashed "$deleg_dir" "$WORK/delegating-hashed-shim" rm)
mkdir -p "$WORK/delegating-hashed-victim/sub" && : >"$WORK/delegating-hashed-victim/sub/file"
out=$(env -i PATH="$WORK/delegating-hashed-shim" rm -rf -- "$WORK/delegating-hashed-victim" 2>&1)
rc=$?
if [ -e "$deleg_dir/looped" ]; then
	report no "a shim built while the wrapper is hashed still reaches the real rm" \
		"the wrapper handed on to itself through the shim: a loop" "$out"
elif [ "$rc" -ne 0 ] || [ -e "$WORK/delegating-hashed-victim" ] || [ ! -e "$deleg_dir/ran" ]; then
	report no "a shim built while the wrapper is hashed still reaches the real rm" \
		"rc=$rc; the wrapper $([ -e "$deleg_dir/ran" ] && echo ran || echo never ran); the directory is $([ -e "$WORK/delegating-hashed-victim" ] && echo still there || echo gone)" "$out"
else
	report ok "a shim built while the wrapper is hashed still reaches the real rm"
fi
out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"cat .env"}}' |
	env PATH="$fallback_path" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ]; then report ok "a Codex Bash payload is guarded without Python"; else report no "a Codex Bash payload is guarded without Python" "rc=$rc" "$out"; fi
out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"PowerShell","tool_input":{"command":"Remove-Item -Recurse -Force C:\\"}}' |
	env PATH="$fallback_path" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'the root of a Windows drive' <<<"$out"; then
	report ok "a PowerShell payload is guarded without Python"
else
	report no "a PowerShell payload is guarded without Python" "rc=$rc" "$out"
fi

# The incident's own command, JSON-encoded as a host sends it and followed by another key. The
# fallback must DECODE the string: read with its escapes doubled it passed, and a stock Windows
# desktop is the host whose python3 does not run. Both readers must reach the same verdict.
incident_payload='{"hook_event_name":"PreToolUse","tool_name":"PowerShell","tool_input":{"command":"cmd /c \"rmdir /s /q \\\"\\\\?\\C:\\x\\\"\"","description":"clean up worktrees"}}'
out=$(cd "$d" && printf '%s' "$incident_payload" | env PATH="$fallback_path" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'nested quotes' <<<"$out"; then
	report ok "the incident command is denied without Python, decoded from its JSON escapes"
else
	report no "the incident command is denied without Python, decoded from its JSON escapes" "rc=$rc" "$out"
fi
out=$(cd "$d" && printf '%s' "$incident_payload" | scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'nested quotes' <<<"$out"; then
	report ok "the incident command is denied through the Python reader"
else
	report no "the incident command is denied through the Python reader" "rc=$rc" "$out"
fi

# --- command-guard.sh: the Gemini CLI's and Antigravity's payloads ------------
# Each host is recognised from its own documented payload and answered in its own documented
# shape. The Gemini CLI's `BeforeTool` takes Claude's answer — exit 2, the reason on stderr —
# while Antigravity documents a required JSON `decision` on stdout and no exit code, so a denial
# there is `deny` with a zero exit and an allowed call still says `allow`. A payload no shape
# matches is answered with nothing at all, never in another host's shape.
d=$(mk third_host_payloads)
gemini_deny='{"session_id":"s","transcript_path":"/t","cwd":"/w","hook_event_name":"BeforeTool","timestamp":"2026-11-23T00:00:00Z","tool_name":"run_shell_command","tool_input":{"command":"cat .env"}}'
antigravity_deny='{"conversationId":"c","workspacePaths":["/w"],"hookEventName":"PreToolUse","toolCall":{"id":"t1","name":"run_command","args":{"CommandLine":"cat .env","Cwd":"/w"}},"stepIdx":3}'
# The `.env` rule answers a directory's first attempt with its one-time advisory and later ones
# with a permanent denial, so the fixtures below match the heading both carry, not either text.
ag_answer() { # ag_answer <stdout> [<substring>] -> "deny True" for one JSON deny line whose reason
	# carries <substring>, `.env` by default. Parsed as JSON where a python3 runs, so an escaping
	# defect cannot pass as a match; the glob below is the floor where none does.
	local want=${2-.env}
	if [ "$1" = "${1%%$'\n'*}" ] && python3 -I -c '' >/dev/null 2>&1; then
		printf '%s' "$1" | python3 -I -c 'import json,sys
d = json.load(sys.stdin)
r = d.get("reason", "")
print(d.get("decision"), sorted(d) == ["decision", "reason"] and r.startswith("BLOCKED by the AMH command guard.") and sys.argv[1] in r)' "$want" 2>/dev/null
		return
	fi
	case $1 in
	*$'\n'*) printf 'more than one line' ;;
	'{"decision":"deny","reason":"BLOCKED by the AMH command guard.'*"$want"*'"}') printf 'deny True' ;;
	*) printf 'not a deny' ;;
	esac
}
out=$(cd "$d" && printf '%s' "$gemini_deny" | scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'prefer presence-only checks' <<<"$out"; then
	report ok "a forbidden Gemini CLI BeforeTool payload is blocked by exit 2 with the reason"
else
	report no "a forbidden Gemini CLI BeforeTool payload is blocked by exit 2 with the reason" "rc=$rc" "$out"
fi
out=$(cd "$d" && printf '%s' '{"hook_event_name":"BeforeTool","tool_name":"run_shell_command","tool_input":{"command":"printf hello"}}' |
	scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then
	report ok "an allowed Gemini CLI payload passes silently"
else
	report no "an allowed Gemini CLI payload passes silently" "rc=$rc" "$out"
fi
out=$(cd "$d" && printf '%s' "$antigravity_deny" | scripts/command-guard.sh 2>/dev/null)
rc=$?
if [ "$rc" -eq 0 ] && [ "$(ag_answer "$out")" = "deny True" ]; then
	report ok "a forbidden Antigravity PreToolUse payload is denied in JSON on stdout"
else
	report no "a forbidden Antigravity PreToolUse payload is denied in JSON on stdout" "rc=$rc" "$out"
fi
out=$(cd "$d" && printf '%s' '{"conversationId":"c","toolCall":{"name":"run_command","args":{"CommandLine":"printf hello","Cwd":"/w"}},"stepIdx":1}' |
	scripts/command-guard.sh 2>/dev/null)
rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = '{"decision":"allow"}' ]; then
	report ok "an allowed Antigravity payload is answered allow, with or without hookEventName"
else
	report no "an allowed Antigravity payload is answered allow, with or without hookEventName" "rc=$rc" "$out"
fi
# Antigravity requires a `decision` in every answer, so a recognised payload with no command to
# judge is still answered `allow`, never with nothing.
out=$(cd "$d" && printf '%s' '{"hookEventName":"PreToolUse","toolCall":{"name":"run_command","args":{"CommandLine":"","Cwd":"/w"}}}' |
	scripts/command-guard.sh 2>/dev/null)
rc=$?
out_fb=$(cd "$d" && printf '%s' '{"hookEventName":"PreToolUse","toolCall":{"name":"run_command","args":{"CommandLine":"","Cwd":"/w"}}}' |
	env PATH="$fallback_path" scripts/command-guard.sh 2>/dev/null)
rc_fb=$?
out_null=$(cd "$d" && printf '%s' '{"hookEventName":"PreToolUse","toolCall":{"name":"run_command","args":null}}' |
	scripts/command-guard.sh 2>/dev/null)
if [ "$rc" -eq 0 ] && [ "$rc_fb" -eq 0 ] && [ "$out" = '{"decision":"allow"}' ] &&
	[ "$out_fb" = '{"decision":"allow"}' ] && [ "$out_null" = '{"decision":"allow"}' ]; then
	report ok "an Antigravity payload with an empty command is still answered allow, by both readers"
else
	report no "an Antigravity payload with an empty command is still answered allow, by both readers" "rc=$rc" "$out" "fallback rc=$rc_fb: $out_fb" "null args: $out_null"
fi
# A Claude or Codex denial is still stderr and exit 2 with NOTHING on stdout: a JSON answer
# there would be a change to two hosts this unit must leave alone.
out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"cat .env"}}' |
	scripts/command-guard.sh 2>/dev/null)
rc=$?
if [ "$rc" -eq 2 ] && [ -z "$out" ]; then
	report ok "a Claude or Codex denial prints nothing on stdout"
else
	report no "a Claude or Codex denial prints nothing on stdout" "rc=$rc" "$out"
fi
# Unrecognised: another event of each new host, and a tool of theirs that is not the shell.
for unrecognised in \
	'{"hook_event_name":"AfterTool","tool_name":"run_shell_command","tool_input":{"command":"cat .env"}}' \
	'{"hookEventName":"PostToolUse","toolCall":{"name":"run_command","args":{"CommandLine":"cat .env"}}}' \
	'{"hook_event_name":"BeforeTool","tool_name":"read_file","tool_input":{"command":"cat .env"}}' \
	'{"hookEventName":"PreToolUse","toolCall":{"name":"view_file","args":{"CommandLine":"cat .env"}}}'; do
	out=$(cd "$d" && printf '%s' "$unrecognised" | scripts/command-guard.sh 2>&1)
	rc=$?
	if [ "$rc" -eq 0 ] && [ -z "$out" ]; then
		report ok "an unrecognised payload is answered with nothing: ${unrecognised:0:60}"
	else
		report no "an unrecognised payload is answered with nothing: ${unrecognised:0:60}" "rc=$rc" "$out"
	fi
done
# Both new shapes through the no-Python reader, decoded at their own keys.
out=$(cd "$d" && printf '%s' "$gemini_deny" | env PATH="$fallback_path" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'BLOCKED by the AMH command guard.' <<<"$out"; then
	report ok "a Gemini CLI payload is guarded without Python"
else
	report no "a Gemini CLI payload is guarded without Python" "rc=$rc" "$out"
fi
out=$(cd "$d" && printf '%s' "$antigravity_deny" | env PATH="$fallback_path" scripts/command-guard.sh 2>/dev/null)
rc=$?
if [ "$rc" -eq 0 ] && [ "$(ag_answer "$out")" = "deny True" ]; then
	report ok "an Antigravity payload is guarded without Python"
else
	report no "an Antigravity payload is guarded without Python" "rc=$rc" "$out"
fi
out=$(cd "$d" && printf '%s' '{"hookEventName":"PostToolUse","toolCall":{"name":"run_command","args":{"CommandLine":"cat .env"}}}' |
	env PATH="$fallback_path" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then
	report ok "another Antigravity event is answered with nothing without Python"
else
	report no "another Antigravity event is answered with nothing without Python" "rc=$rc" "$out"
fi
# On Windows the Gemini CLI documents `run_shell_command` as PowerShell, so the PowerShell reader
# judges it there and the bash reader everywhere else. `uname` is stubbed to say which.
win_path="$d/windows-bin"
mkdir -p "$win_path"
printf '#!/bin/sh\necho MINGW64_NT-10.0\n' >"$win_path/uname"
chmod +x "$win_path/uname"
gemini_ps='{"hook_event_name":"BeforeTool","tool_name":"run_shell_command","tool_input":{"command":"Remove-Item -Recurse -Force C:\\"}}'
out=$(cd "$d" && printf '%s' "$gemini_ps" | env PATH="$win_path:$PATH" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'the root of a Windows drive' <<<"$out"; then
	report ok "a Gemini CLI payload on Windows is read by the PowerShell reader"
else
	report no "a Gemini CLI payload on Windows is read by the PowerShell reader" "rc=$rc" "$out"
fi
# And everywhere else the bash reader, whose rails the PowerShell one does not run on a bare `rm`:
# the filesystem root is denied under a Linux `uname`, which a PowerShell reading would pass.
linux_path="$d/linux-bin"
mkdir -p "$linux_path"
printf '#!/bin/sh\necho Linux\n' >"$linux_path/uname"
chmod +x "$linux_path/uname"
out=$(cd "$d" && printf '%s' '{"hook_event_name":"BeforeTool","tool_name":"run_shell_command","tool_input":{"command":"rm -rf /"}}' |
	env PATH="$linux_path:$PATH" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'the filesystem root' <<<"$out"; then
	report ok "a Gemini CLI payload off Windows is read by the bash reader"
else
	report no "a Gemini CLI payload off Windows is read by the bash reader" "rc=$rc" "$out"
fi
out=$(cd "$d" && printf '%s' '{"hook_event_name":"BeforeTool","tool_name":"run_shell_command","tool_input":{"command":"Write-Output '"'"'it'"''"'s fine'"'"'; Get-ChildItem"}}' |
	env PATH="$win_path:$PATH" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then
	report ok "an ordinary PowerShell command from the Gemini CLI on Windows passes"
else
	report no "an ordinary PowerShell command from the Gemini CLI on Windows passes" "rc=$rc" "$out"
fi
# Antigravity's `run_command` takes the same platform route: on the App on Windows it ran
# PowerShell (AMH ledger row DD122), so the PowerShell reader judges it there, by both readers,
# and the answer is still Antigravity's JSON. Under the bash reader this `Remove-Item` passes.
ag_ps='{"hookEventName":"PreToolUse","toolCall":{"name":"run_command","args":{"CommandLine":"Remove-Item -Recurse -Force C:\\","Cwd":"/w"}}}'
out=$(cd "$d" && printf '%s' "$ag_ps" | env PATH="$win_path:$PATH" scripts/command-guard.sh 2>/dev/null)
rc=$?
out_fb=$(cd "$d" && printf '%s' "$ag_ps" | env PATH="$win_path:$fallback_path" scripts/command-guard.sh 2>/dev/null)
rc_fb=$?
if [ "$rc" -eq 0 ] && [ "$(ag_answer "$out" 'the root of a Windows drive')" = "deny True" ] &&
	[ "$rc_fb" -eq 0 ] && [ "$(ag_answer "$out_fb" 'the root of a Windows drive')" = "deny True" ]; then
	report ok "an Antigravity payload on Windows is read by the PowerShell reader, by both readers"
else
	report no "an Antigravity payload on Windows is read by the PowerShell reader, by both readers" "rc=$rc" "$out" "fallback rc=$rc_fb: $out_fb"
fi
out=$(cd "$d" && printf '%s' '{"hookEventName":"PreToolUse","toolCall":{"name":"run_command","args":{"CommandLine":"rm -rf /","Cwd":"/w"}}}' |
	env PATH="$linux_path:$PATH" scripts/command-guard.sh 2>/dev/null)
rc=$?
if [ "$rc" -eq 0 ] && [ "$(ag_answer "$out" 'the filesystem root')" = "deny True" ]; then
	report ok "an Antigravity payload off Windows is read by the bash reader"
else
	report no "an Antigravity payload off Windows is read by the bash reader" "rc=$rc" "$out"
fi
# CPython on Windows writes its text stdout with `\r\n` line ends, so the parser's host and tool
# lines reached `run_hook` as `antigravity\r` and `PowerShell\r`: no host matched, an
# Antigravity denial came out in Claude's shape, and a Claude PowerShell payload went to the bash
# reader, which let `Remove-Item -Recurse -Force C:\` through (AMH ledger row DD124). This
# python3 is the real one with its stdout rewrapped that way, as Windows does it.
real_py=$(command -v python3 2>/dev/null)
if [ -z "$real_py" ] || ! python3 -I -c '' >/dev/null 2>&1; then
	report skip "the payload parser under a CRLF stdout (needs a python3 that runs)"
else
	crlf_path="$d/crlf-python-bin"
	crlf_log="$d/crlf-python.log"
	mkdir -p "$crlf_path"
	# Not `exec`: a parser that crashed would fall back to the bash reader and pass this
	# vacuously, so the stub logs the real python's exit status, one line per run.
	{
		printf '#!/bin/sh\n'
		# shellcheck disable=SC2016
		printf '[ "$1" = -I ] && [ "$2" = -c ] || exit 97\n'
		# shellcheck disable=SC2016
		printf '%s -I -c '"'"'import io,sys\nsys.stdout = io.TextIOWrapper(sys.stdout.buffer, newline="\\r\\n")\nexec(compile(sys.argv.pop(1), "<parser>", "exec"))'"'"' "$3"\n' "'$real_py'"
		# shellcheck disable=SC2016
		printf 'rc=$?\necho "$rc" >>%s\nexit "$rc"\n' "'$crlf_log'"
	} >"$crlf_path/python3"
	chmod +x "$crlf_path/python3"
	probe=$(printf 'a\n' | "$crlf_path/python3" -I -c 'import sys; print(sys.stdin.read().strip())' | od -c | tr -s ' ')
	: >"$crlf_log"
	out_ag=$(cd "$d" && printf '%s' "$ag_ps" | env PATH="$crlf_path:$win_path:$PATH" scripts/command-guard.sh 2>/dev/null)
	rc_ag=$?
	out_ok=$(cd "$d" && printf '%s' '{"hookEventName":"PreToolUse","toolCall":{"name":"run_command","args":{"CommandLine":"printf hello","Cwd":"/w"}}}' |
		env PATH="$crlf_path:$PATH" scripts/command-guard.sh 2>/dev/null)
	out_cl=$(cd "$d" && printf '%s' '{"tool_name":"PowerShell","tool_input":{"command":"Remove-Item -Recurse -Force C:\\"}}' |
		env PATH="$crlf_path:$PATH" scripts/command-guard.sh 2>&1)
	rc_cl=$?
	crlf_runs=$(cat "$crlf_log" 2>/dev/null)
	if ! grep -qF 'a \r \n' <<<"$probe"; then
		report no "the payload parser under a CRLF stdout" "the stub did not write CRLF: $probe"
	elif [ "$crlf_runs" != $'0\n0\n0' ]; then
		report no "the payload parser under a CRLF stdout" "the python3 reader did not run and exit 0 three times; its exit log:" "$crlf_runs"
	elif [ "$rc_ag" -eq 0 ] && [ "$(ag_answer "$out_ag" 'the root of a Windows drive')" = "deny True" ] && [ "$out_ok" = '{"decision":"allow"}' ] &&
		[ "$rc_cl" -eq 2 ] && grep -qF 'the root of a Windows drive' <<<"$out_cl"; then
		report ok "the payload parser under a CRLF stdout still names the host and the tool"
	else
		report no "the payload parser under a CRLF stdout still names the host and the tool" "antigravity rc=$rc_ag: $out_ag" "allow: $out_ok" "claude PowerShell rc=$rc_cl: $out_cl"
	fi
fi

# --- session-start.sh: the JSON envelopes for a host whose session hook answers JSON
# Each is the bare banner, whole, as one JSON string in its documented field: decoded, it must
# equal a bare run's stdout byte for byte, and a bare run must stay plain text.
d=$(mk ss_json_envelopes)
(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1) # first run installs the pre-push rail
plain=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>/dev/null)
if ! python3 -I -c '' >/dev/null 2>&1; then
	report skip "session-start --json shapes (decoding them needs a python3 that runs; the script itself does not)"
else for shape in additional-context inject-steps; do
	# stdin closed here, because the JSON shapes drain it to EOF: a suite run from a tool that
	# keeps an open pipe on stdin, as Antigravity's run_command does, hung here until it timed
	# out. The piped-payload case below poses the drain on purpose.
	out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh --json="$shape" </dev/null 2>/dev/null)
	# Bytes in and bytes out, UTF-8 both ways: Windows text-mode streams turn "\n" into "\r\n"
	# and use the locale's code page, so a text-mode decode never equals the bash banner there
	# (AMH ledger rows DD133, DD134). The comparison below stays byte for byte.
	decoded=$(printf '%s' "$out" | python3 -I -c 'import json,sys
d = json.loads(sys.stdin.buffer.read().decode("utf-8"))
if sys.argv[1] == "additional-context":
    t = d["hookSpecificOutput"]["additionalContext"]
else:
    t = d["injectSteps"][0]["systemMessage"]["systemMessage"]
sys.stdout.buffer.write(t.encode("utf-8"))' "$shape" 2>&1)
	if [ -n "$plain" ] && [ "$decoded" = "$plain" ] && [ "$(printf '%s\n' "$out" | wc -l)" -eq 1 ]; then
		report ok "session-start --json=$shape carries the whole banner as one JSON string"
	else
		report no "session-start --json=$shape carries the whole banner as one JSON string" "$out" "decoded: $decoded"
	fi
done; fi
case $plain in
'{'*) report no "a bare session-start run stays plain text" "$plain" ;;
*) report ok "a bare session-start run stays plain text" ;;
esac
# A host may pipe its session payload in. Past the pipe buffer, a writer whose reader never
# reads is killed by SIGPIPE when the reader exits; the JSON shapes drain stdin so it is not.
big_stdin=$(mk ss_json_stdin)
(cd "$big_stdin" && env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
(cd "$big_stdin" && head -c 300000 /dev/zero | tr '\0' x | env -u AMH_REMOTE bash scripts/session-start.sh --json=inject-steps >/dev/null 2>&1
	printf '%s' "${PIPESTATUS[*]}" >"$WORK/ss_json_stdin.status")
if [ "$(cat "$WORK/ss_json_stdin.status")" = "0 0 0" ]; then
	report ok "session-start --json drains a piped payload"
else
	report no "session-start --json drains a piped payload" "pipeline status: $(cat "$WORK/ss_json_stdin.status")"
fi
# An argument the script does not know is announced and the bare run still happens: a session
# must not lose its bootstrap to a typo in an adapter.
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh --json=additional-contxt 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && grep -qF 'unknown argument --json=additional-contxt' <<<"$out" &&
	grep -qF '· protocol:' <<<"$out"; then
	report ok "an unknown session-start argument is announced and the banner still runs"
else
	report no "an unknown session-start argument is announced and the banner still runs" "rc=$rc" "$out"
fi
# A branch with no commits yet, as in a repository freshly installed into: `git rev-parse
# --abbrev-ref HEAD` prints `HEAD` and THEN fails there, so a `|| echo unknown` fallback put
# both on the banner's branch line and the branch went unnamed (AMH ledger row DD129).
d=$(mk ss_unborn_branch)
git -C "$d" symbolic-ref HEAD refs/heads/session/unborn
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh </dev/null 2>/dev/null)
if grep -qxF '· branch: session/unborn' <<<"$out" && ! grep -qxF 'unknown' <<<"$out"; then
	report ok "session-start names a branch with no commits yet"
else
	report no "session-start names a branch with no commits yet" "$out"
fi
# The same on the default branch, which is where a fresh install sits: the warning must fire.
d=$(mk ss_unborn_default)
sed_in_place 's/^DEFAULT_BRANCH=.*/DEFAULT_BRANCH=trunk/' "$d/amh.conf"
git -C "$d" symbolic-ref HEAD refs/heads/trunk
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh </dev/null 2>/dev/null)
if grep -qF "You are on 'trunk'" <<<"$out" && ! grep -qxF 'unknown' <<<"$out"; then
	report ok "session-start warns on a default branch with no commits yet"
else
	report no "session-start warns on a default branch with no commits yet" "$out"
fi
d=$(mk ss_detached_head)
git -C "$d" checkout -q --detach
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh </dev/null 2>/dev/null)
if grep -qF 'DETACHED HEAD' <<<"$out"; then
	report ok "session-start still warns on a detached HEAD"
else
	report no "session-start still warns on a detached HEAD" "$out"
fi

# The banner sizes the state file as the ladder's size rung does, without carriage returns
# (AMH ledger row DD154). As LF this file is exactly at the compression trigger, which the rung
# calls within the band; as CRLF, sized raw, it sat a byte a line above it and the banner warned.
# The control is the same file one byte longer, which must warn, so the silence is evidence.
ss_state_at_trigger() { # <dir> <bytes over the trigger> — STATE.md of many short lines, then CRLF
	local f=$1/docs/STATE.md want have
	want=$(($(sed -n 's/^STATE_WARN_KB=//p' "$1/amh.conf") * 1024 + $2))
	have=$(wc -c <"$f")
	while [ $((have + 34)) -lt "$want" ]; do
		printf 'a short line of working memory.\n' >>"$f"
		have=$((have + 32))
	done
	have=$(wc -c <"$f")
	printf '%s\n' "$(filler $((want - have - 1)))" >>"$f"
	have=$(wc -c <"$f")
	[ "$have" -eq "$want" ] || { printf 'FIXTURE ERROR: STATE.md is %s bytes, not %s\n' "$have" "$want" >&2; exit 1; }
	crlf_endings "$f"
}
for ss_over in 0 1; do
	d=$(mk "ss_state_crlf_$ss_over")
	ss_state_at_trigger "$d" "$ss_over"
	out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh </dev/null 2>/dev/null)
	ss_ok=no
	if [ "$ss_over" = 0 ]; then
		ss_name="session-start sizes a CRLF state file at the trigger as its LF twin, without a warning"
		ss_kb=$(sed -n 's/^STATE_WARN_KB=//p' "$d/amh.conf")
		grep -qF "$ss_kb KB measured; compression trigger is $ss_kb KB" <<<"$out" &&
			! grep -qF 'compression trigger crossed' <<<"$out" && ss_ok=ok
	else
		ss_name="session-start warns on a CRLF state file a byte over the trigger"
		grep -qF 'compression trigger crossed' <<<"$out" && ss_ok=ok
	fi
	if [ "$ss_ok" = ok ]; then report ok "$ss_name"; else report no "$ss_name" "$out"; fi
done
# A state file the banner cannot read is said to be unmeasured. Sized raw it printed `0 KB
# measured`; through the pipeline that drops carriage returns it would have done the same.
d=$(mk ss_state_unreadable)
chmod 000 "$d/docs/STATE.md"
if [ -r "$d/docs/STATE.md" ]; then
	report skip "session-start says an unreadable state file was not measured (mode 000 is readable on this host)"
else
	out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh </dev/null 2>/dev/null)
	if grep -qF 'docs/STATE.md could not be read — its size against the compression trigger was NOT measured.' <<<"$out" &&
		! grep -qF 'KB measured; compression trigger' <<<"$out"; then
		report ok "session-start says an unreadable state file was not measured"
	else
		report no "session-start says an unreadable state file was not measured" "$out"
	fi
fi
chmod 600 "$d/docs/STATE.md"

# --- command-guard.sh: machine mode (`--machine`) -----------------------------
# The user-level install: the guard copied OUTSIDE any repository, to the path the Claude machine
# template names, beside an `amh.conf` machine mode must never read — sourcing it prints a marker.
# Every call runs from a directory that is no git repository, as a session in an arbitrary folder
# does. Each assertion fails against a guard with no machine mode, which answers `--machine` with
# its usage line and exit 2 whatever the payload.
mh="$WORK/machine-home"
mkdir -p "$mh/.claude/hooks" "$mh/elsewhere"
cp "$ROOT/scripts/command-guard.sh" "$mh/.claude/hooks/amh-command-guard.sh"
mguard="$mh/.claude/hooks/amh-command-guard.sh"
printf '%s\n' "printf 'AMH-CONF-WAS-SOURCED\\n' >&2" 'DEFAULT_BRANCH=feature' >"$mh/.claude/amh.conf"
# The control: the SAME copy in project mode reads that file, so the marker is live and its
# absence below is evidence, not a trap that could never fire.
out=$(cd "$mh/elsewhere" && bash "$mguard" --command 'printf ok' 2>&1)
if grep -qF 'AMH-CONF-WAS-SOURCED' <<<"$out"; then
	report ok "machine-mode fixture: the amh.conf beside the copy is read in project mode (the marker is live)"
else
	report no "machine-mode fixture: the amh.conf beside the copy is read in project mode (the marker is live)" "$out"
fi
out=$(cd "$mh/elsewhere" && printf '%s' "$incident_payload" | bash "$mguard" --machine 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'nested quotes' <<<"$out" &&
	grep -qF 'in machine mode' <<<"$out" && ! grep -qF 'AMH-CONF-WAS-SOURCED' <<<"$out"; then
	report ok "machine mode denies the incident payload, names itself, and reads no amh.conf"
else
	report no "machine mode denies the incident payload, names itself, and reads no amh.conf" "rc=$rc" "$out"
fi
out=$(cd "$mh/elsewhere" && printf '%s' "$incident_payload" | env PATH="$fallback_path" bash "$mguard" --machine 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'nested quotes' <<<"$out"; then
	report ok "machine mode denies the incident payload without Python"
else
	report no "machine mode denies the incident payload without Python" "rc=$rc" "$out"
fi
out=$(cd "$mh/elsewhere" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"printenv"}}' |
	bash "$mguard" --machine 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'prints credential values' <<<"$out"; then
	report ok "machine mode keeps the credential rails"
else
	report no "machine mode keeps the credential rails" "rc=$rc" "$out"
fi
out=$(cd "$mh/elsewhere" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push --force origin main && rm -rf build"}}' |
	bash "$mguard" --machine 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then
	report ok "machine mode passes AMH's push rails and the one-time deletion advisory without a word"
else
	report no "machine mode passes AMH's push rails and the one-time deletion advisory without a word" "rc=$rc" "$out"
fi
# A `json.py` in the session's directory — where the host runs the hook — must not stand in for
# the standard module. Empty, it made the payload parser raise, print nothing and exit 0, so the
# call was allowed unjudged; both modes are checked, since the reader is shared.
mkdir -p "$mh/shadowed"
: >"$mh/shadowed/json.py"
home_payload='{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"rm -rf ~"}}'
out=$(cd "$mh/shadowed" && printf '%s' "$home_payload" | bash "$mguard" --machine 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'your home directory' <<<"$out"; then
	report ok "a json.py in the session's directory does not switch machine mode off"
else
	report no "a json.py in the session's directory does not switch machine mode off" "rc=$rc" "$out"
fi
out=$(cd "$mh/shadowed" && printf '%s' "$home_payload" | bash "$ROOT/scripts/command-guard.sh" 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF 'your home directory' <<<"$out"; then
	report ok "a json.py in the session's directory does not switch the project guard off"
else
	report no "a json.py in the session's directory does not switch the project guard off" "rc=$rc" "$out"
fi
out=$(cd "$mh/elsewhere" && printf '' | bash "$mguard" --machine --pre-push 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF -- '--machine [--command CMD|--powershell CMD]' <<<"$out"; then
	report ok "machine mode refuses a repository entry point with its usage line"
else
	report no "machine mode refuses a repository entry point with its usage line" "rc=$rc" "$out"
fi

# A command of nothing but a line end holds no command, and is not judged as one.
out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"\n"}}' |
	scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then report ok "a payload whose command is only a line end passes"; else report no "a payload whose command is only a line end passes" "rc=$rc" "$out"; fi

# A `python3` that EXISTS and does not run — the Windows Store alias on a stock desktop answers
# with an install prompt and a non-zero exit. Its silence used to read as "no command in this
# payload", so the rail allowed every Bash call while the fallback above would have judged it.
stub_python_path="$d/stub-python-bin"
mkdir -p "$stub_python_path"
printf '#!/bin/sh\necho "Python was not found; install it from the Store" >&2\nexit 49\n' >"$stub_python_path/python3"
chmod +x "$stub_python_path/python3"
out=$(cd "$d" && printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"cat .env"}}' |
	env PATH="$stub_python_path:$PATH" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ]; then
	report ok "a Bash payload is guarded when the python3 on PATH does not run"
else
	report no "a Bash payload is guarded when the python3 on PATH does not run" "rc=$rc (0 means the rail stood down)" "$out"
fi

# The same fallback, at a payload size that makes the writer block. This is the fail-OPEN
# direction of the `grep -q` class: grep exits at its first match, the writer takes EPIPE,
# `pipefail` promotes that to the pipeline's status, and `|| return 0` stands the rail down
# on a Bash command nobody inspected. A rail that stood down is indistinguishable from a
# rail that looked and found nothing, which is the silent-skip class.
#
# TWO properties are needed and the obvious fixture has only one. Size alone does NOT
# reproduce it: grep cannot match until it holds a whole LINE, so a single-line payload is
# consumed in full however long it is, and the case passes against both versions. The
# payload must ALSO be multi-line, so that the match lands on an early line with the rest
# still pending. Pretty-printed JSON is that shape, and `extract_command`'s own `case`
# accepts it, so this is a payload the rail claims to handle rather than one invented to
# break it. The token sits on line 2 and the command on the last line, which is where the
# most bytes are left over.
d=$(mk codex_hook_payload_large)
fallback_path="$d/no-python-bin"
no_python_bin "$fallback_path"
big_pad=$(awk 'BEGIN { for (i = 0; i < 4000; i++) printf "  \"pad%d\": \"%s\",\n", i, "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" }')
big_payload='{
  "tool_name": "Bash",
'"$big_pad"'  "tool_input": { "command": "cat .env" }
}'
# The payload's SIZE is the fixture, so it is asserted rather than assumed. `awk` failing or
# missing leaves `big_pad` empty under `set -uo pipefail` with no `-e`, collapsing this to a
# 68-byte payload that is a duplicate of the case above and green against both versions. Swept
# against the pre-fix script: 68 and 49957 bytes both return 2 (hollow), 100957 and 202957
# return 0 (real). The 128 KB floor is therefore CONSERVATIVE — it rejects sizes that do
# reproduce — which is the right direction for a hollowness guard: a fixture that refuses to
# run is loud, one that runs on too little is green and worthless.
if [ "${#big_payload}" -le 131072 ]; then
	report no "a large multi-line Codex Bash payload is guarded without Python" \
		"payload is only ${#big_payload} bytes — too small to reach the defect, so this case would pass against the unfixed script too"
else
out=$(cd "$d" && printf '%s' "$big_payload" | env PATH="$fallback_path" scripts/command-guard.sh 2>&1)
rc=$?
if [ "$rc" -eq 2 ]; then
	report ok "a large multi-line Codex Bash payload is guarded without Python"
else
	report no "a large multi-line Codex Bash payload is guarded without Python" "rc=$rc (0 means the rail stood down)" "$out"
fi
fi

# --- command-guard.sh: the git-native pre-push rail (P13) --------------------
# The `--self-test` matrix stubs the ancestry seam; this exercises the REAL `git merge-base`
# glue over real commits, which is the part a string-only self-test cannot see (P12). Every
# assertion fails against a command-guard with no `--pre-push` mode: the old script prints
# `usage:` and exits 2, so the ALLOW cases fail on the exit code and the BLOCK cases fail on
# the banner text they check for — the old exit-2 is not the rail's block.
d=$(mk prepush_rail)
c1=$(git -C "$d" rev-parse HEAD)
git -C "$d" commit -q --allow-empty -m prepush-c2
c2=$(git -C "$d" rev-parse HEAD)
git -C "$d" checkout -q -b prepush-div "$c1"
git -C "$d" commit -q --allow-empty -m prepush-divergent
cdiv=$(git -C "$d" rev-parse HEAD)
PP_ZERO=0000000000000000000000000000000000000000
pp_block() { # <name> <stdin line> — must exit 2 AND name the pre-push rail
	local out rc
	out=$(cd "$d" && printf '%s\n' "$2" | scripts/command-guard.sh --pre-push 2>&1)
	rc=$?
	if [ "$rc" -eq 2 ] && grep -qF 'AMH pre-push rail' <<<"$out"; then
		report ok "$1"
	else
		report no "$1" "rc=$rc" "$out"
	fi
}
pp_allow() { # <name> <stdin line> — must exit 0
	local out rc
	out=$(cd "$d" && printf '%s\n' "$2" | scripts/command-guard.sh --pre-push 2>&1)
	rc=$?
	if [ "$rc" -eq 0 ]; then report ok "$1"; else report no "$1" "rc=$rc" "$out"; fi
}
pp_block "pre-push blocks a push to the default branch" "refs/heads/session/x $c2 refs/heads/$DEFAULT_BRANCH_FIXTURE $c1"
pp_block "pre-push blocks a non-fast-forward (force by effect)" "refs/heads/session/x $c1 refs/heads/session/x $c2"
pp_block "pre-push blocks a divergent-history force" "refs/heads/session/x $cdiv refs/heads/session/x $c2"
pp_block "pre-push blocks a branch deletion" "(delete) $PP_ZERO refs/heads/session/x $c2"
pp_allow "pre-push allows a fast-forward of a session ref" "refs/heads/session/x $c2 refs/heads/session/x $c1"
pp_allow "pre-push allows a fast-forward of an assigned claude/ ref (no prefix check)" "refs/heads/claude/assigned $c2 refs/heads/claude/assigned $c1"
pp_allow "pre-push allows creating a new branch (remote sha zero)" "refs/heads/session/x $c2 refs/heads/session/x $PP_ZERO"
# Fail-open on a malformed (incomplete) line, and the input is chosen so the fixture is not
# hollow: this line's fields would make prepush_verdict BLOCK (a zero local sha reads as a
# delete) if run_prepush did not skip it first — so deleting the `|| continue` fail-open flips
# this case from allow to block, which is what makes it a real test of that branch.
pp_allow "pre-push fails open on an incomplete line" "refs/heads/session/x $PP_ZERO"
out=$(cd "$d" && printf '' | scripts/command-guard.sh --pre-push 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then report ok "pre-push fails open on empty stdin"; else report no "pre-push fails open on empty stdin" "rc=$rc" "$out"; fi

# --- baseline
d=$(mk baseline)
started=$SECONDS
out=$(run "$d")
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
if [ "$rc" -eq 0 ] &&
	grep -qF "   skip  scripts/command-guard.sh and scripts/redact.sh self-tests already covered by fixture suite" <<<"$out" &&
	grep -qF "   skip  shipped-script manifest check already covered by fixture suite" <<<"$out"; then
	report ok "clean optimized fixture passes with both loud skip verdicts"
else
	report no "clean optimized fixture passes with both loud skip verdicts" \
		"expected exit 0 and both fixture-suite skip lines; got $rc" "$out"
fi

# --- STATE size band
d=$(mk state_hard)
{
	echo
	filler $((17 * 1024))
} >>"$d/docs/STATE.md"
expect_fail "STATE over the rejection boundary fails" "$d" "rejection boundary"

d=$(mk state_warn)
{
	echo
	filler $((15 * 1024))
} >>"$d/docs/STATE.md"
expect_warn "STATE over the compression trigger warns only" "$d" "compression trigger"

# Landing check, one fixture per branch. Sizes are set with `state_bytes` — grow past
# the target with filler, then truncate to an EXACT byte count — so every shrink these
# assert on is what it is by construction, not by however long the fixture's STATE.md
# prose happens to be. A margin that depends on the base file is a flake waiting for
# someone to reword the fixture (D-024).
#
# The filler is sized FROM the request, and the result is checked. A fixed 18 KB of filler
# was the first form and it is the same defect one level up: `head -c` on a file shorter
# than the request silently yields a shorter file and exits 0, so the first fixture that
# asked for a size crossing the filler — a hard-cap landing case is the obvious one — would
# have asserted against a size it never got, and passed.
state_bytes() { # <dir> <bytes> — leaves docs/STATE.md exactly <bytes> long
	local f=$1/docs/STATE.md have got
	have=$(wc -c <"$f")
	if [ "$2" -le "$have" ]; then
		printf 'FIXTURE ERROR: STATE.md is already %s bytes; cannot grow it to %s\n' "$have" "$2" >&2
		exit 1
	fi
	{
		echo
		filler $(($2 - have))
	} >>"$f"
	head -c "$2" "$f" >"$1/docs/STATE.tmp" && mv "$1/docs/STATE.tmp" "$f"
	got=$(wc -c <"$f")
	if [ "$got" != "$2" ]; then
		printf 'FIXTURE ERROR: STATE.md is %s bytes, wanted %s\n' "$got" "$2" >&2
		exit 1
	fi
}

# Countable sentences for the branches whose verdict turns on the post-action ceilings. One per line,
# each terminator followed by the next line's capital once the counter joins them.
state_sentences() { # <n> — n sentences of fixture prose on stdout
	local i=0
	while [ "$i" -lt "$1" ]; do
		printf 'Fixture sentence %s states a durable lesson and stops. \n' "$i"
		i=$((i + 1))
	done
}

# Branch 1 — a shrink that crosses from above the compression trigger to below it must reach the
# post-action ceilings, not stop in the debounce band. This is the Goodhart hole the size thresholds
# alone leave, and the branch split must not reopen it.
#
# The post-action ceilings is two conditions, so this branch takes three fixtures: one for each cheap move
# that satisfies one condition while removing nothing, and one for a real pass. They share
# a construction — a committed file of N sentences padded crossing the compression trigger — so the
# "compressed" file below is genuinely the committed one with words taken out of it, which
# is what makes the word MICRO-TRIM in the first fixture's name true of what it does.
state_grown() { # <dir> <sentences> — commit a file of <sentences> sentences crossing the cap
	cp "$1/docs/STATE.md" "$1/base.md"
	{ state_sentences "$2"; } >>"$1/docs/STATE.md"
	cp "$1/docs/STATE.md" "$1/sentences.md"
	state_bytes "$1" $((15 * 1024))
	(cd "$1" && git commit -qam "grow crossing the compression trigger")
}

# THE MICRO-TRIM CASE. The committed file carries 60 sentences and 15 KB; the landing keeps
# every one of those sentences and throws away 14 KB of the padding around them. That is
# the reflex in its purest form — a 93% cut by bytes, removing no content — and the byte
# post-action ceiling alone passed it, which is why the sentence post-action ceiling stands beside it.
d=$(mk state_landing_micro_trim)
state_grown "$d" 60
cp "$d/sentences.md" "$d/docs/STATE.md"
# Greps branch 1's OWN wording, not the "stops short" both failing branches share: with the
# shared phrase, rewriting branch 1's message in branch 3's words left the suite green, so
# the fixture could not tell which branch had fired.
expect_fail "micro-trim that crosses below the cap but misses the post-action ceilings fails" "$d" "compression result is"

# THE REPUNCTUATION CASE, which is the same defect through the other post-action ceiling. The body is
# joined onto one line and every `. F` boundary rewritten to `; f`, so the sentence count
# collapses to nearly nothing while not one byte is freed. Sized to sit BETWEEN the byte
# post-action ceilings and the compression trigger, so the sentence half of the condition is satisfied and only the
# byte half can reject it: delete that half and this fixture goes green.
d=$(mk state_landing_repunctuated)
state_grown "$d" 60
{ cat "$d/base.md"; state_sentences 200 | tr '\n' ' ' | sed 's/\.  *F/; f/g'; } >"$d/docs/STATE.md"
expect_fail "collapsing the sentence count without freeing bytes fails" "$d" "compression result is"

# The real pass, and the pair that proves the post-action ceilings come from the config rather than from
# constants: the same landing that fails above passes once both post-action ceilings admit it.
d=$(mk state_landing_floor_from_config)
state_grown "$d" 60
cp "$d/sentences.md" "$d/docs/STATE.md"
sed_in_place 's/^STATE_COMPRESS_TO_SENTENCES=.*/STATE_COMPRESS_TO_SENTENCES=70/' "$d/amh.conf"
sed_in_place 's/^STATE_COMPRESS_TO_KB=.*/STATE_COMPRESS_TO_KB=14/' "$d/amh.conf"
expect_pass_saying "the configured post-action ceilings decide the landing" "$d" "below the post-action ceilings"

# A malformed post-action ceiling must be loud and must not silently decide the branch — the same
# contract the edit delta below has, and for the same reason.
d=$(mk state_floor_malformed)
sed_in_place 's/^STATE_COMPRESS_TO_SENTENCES=.*/STATE_COMPRESS_TO_SENTENCES=9KB/' "$d/amh.conf"
expect_warn "a malformed post-action ceiling warns and falls back rather than deciding quietly" "$d" \
	"is not a positive sentence count"

# Branch 3 — the same hole one band higher: a compression pass that never crosses below
# the cap. If the check only fired on a crossing, grow-to-15.5 / trim-to-14.2 would
# repeat forever under a mere warning. 1.5 KB lost, against a 1 KB delta.
d=$(mk state_landing_above_warn)
state_bytes "$d" $((16 * 1024))
(cd "$d" && git commit -qam "grow well crossing the compression trigger")
head -c $((14848)) "$d/docs/STATE.md" >"$d/docs/STATE.tmp" && mv "$d/docs/STATE.tmp" "$d/docs/STATE.md"
expect_fail "a trim that stops short while still over the cap fails" "$d" "unfinished compression pass"
expect_fail "an unfinished pass reports what the protected sections hold" "$d" \
	"stopped at 14848 bytes — still above the compression trigger (14336 bytes); post-action ceilings require ≤ 9216 bytes AND ≤ 50 sentences; the protected section(s) (## Owner queue) hold"

# Branch 2 — the defect this split exists to fix. A 100-byte deletion above the cap is a
# typo fix or a closed queue item, not a compression pass that stopped short; failing it
# leaves padding the file back as the only compliant move. Allowed, and the size warning
# above it stays armed, which is what `expect_warn` is checking alongside the branch line.
d=$(mk state_landing_edit)
state_bytes "$d" $((15 * 1024))
(cd "$d" && git commit -qam "grow crossing the compression trigger")
head -c $((15 * 1024 - 100)) "$d/docs/STATE.md" >"$d/docs/STATE.tmp" && mv "$d/docs/STATE.tmp" "$d/docs/STATE.md"
expect_warn "a small edit above the cap is allowed and says so" "$d" "edit above the compression trigger (shrank 100 bytes"

# The delta's plumbing, both directions. Neither the script's default nor the config read
# was exercised by anything above: every fixture conf sets the key, so deleting the default
# from the script left the suite green — while an adopter upgrading on an existing amh.conf,
# which cannot have the key, would hit an unbound variable under `set -u` and abort the
# ladder mid-run. And with the delta hardcoded back to a literal, the suite stayed green too.
d=$(mk state_delta_default)
grep -v '^STATE_EDIT_DELTA_BYTES=' "$d/amh.conf" >"$d/t" && mv "$d/t" "$d/amh.conf"
state_bytes "$d" $((15 * 1024))
(cd "$d" && git commit -qam "grow crossing the compression trigger")
head -c $((15 * 1024 - 100)) "$d/docs/STATE.md" >"$d/docs/STATE.tmp" && mv "$d/docs/STATE.tmp" "$d/docs/STATE.md"
expect_warn "a conf without the delta key falls back to the shipped default" "$d" "edit above the compression trigger (shrank 100 bytes"

# Same 100-byte shrink, a delta of 64: it must now read as a compression pass. This is what
# proves the value comes from the config rather than from a constant in the script.
d=$(mk state_delta_configured)
sed_in_place 's/^STATE_EDIT_DELTA_BYTES=.*/STATE_EDIT_DELTA_BYTES=64/' "$d/amh.conf"
state_bytes "$d" $((15 * 1024))
(cd "$d" && git commit -qam "grow crossing the compression trigger")
head -c $((15 * 1024 - 100)) "$d/docs/STATE.md" >"$d/docs/STATE.tmp" && mv "$d/docs/STATE.tmp" "$d/docs/STATE.md"
expect_fail "the configured delta decides the branch" "$d" "unfinished compression pass"

# A malformed delta must be loud and must not silently decide the branch.
d=$(mk state_delta_malformed)
sed_in_place 's/^STATE_EDIT_DELTA_BYTES=.*/STATE_EDIT_DELTA_BYTES=1KB/' "$d/amh.conf"
state_bytes "$d" $((15 * 1024))
(cd "$d" && git commit -qam "grow crossing the compression trigger")
head -c $((15 * 1024 - 100)) "$d/docs/STATE.md" >"$d/docs/STATE.tmp" && mv "$d/docs/STATE.tmp" "$d/docs/STATE.md"
expect_warn "a malformed delta warns and falls back rather than deciding quietly" "$d" "is not a positive byte count"

# A real compression pass: the sentences go WITH the bytes, which is the only move that
# satisfies both post-action ceilings at once.
d=$(mk state_landing_good)
state_grown "$d" 60
{ cat "$d/base.md"; state_sentences 2; } >"$d/docs/STATE.md"
expect_pass "compression landing on the post-action ceilings passes" "$d"
# Landing well under the post-action ceilings reports the HEADROOM in both units, and the gradient it
# teaches is the whole point: a line that answered "at or under the post-action ceilings" would read
# identically for a landing one sentence clear.
expect_pass_saying "the landing line reports how far below the post-action ceilings it landed" "$d" \
	"below the post-action ceilings"
expect_pass_not_saying "a green state landing reports measurements without a quality claim" "$d" \
	"concise|well-compressed|well compressed" "below the post-action ceilings"

# --- Anti-anchor: a green verdict names no threshold ------------------------
# Two reported Goodhart failures, one shape: the number a clean run prints becomes the
# number the next session optimizes toward. An instance shaved STATE across a dozen edits
# to land 7 bytes under the post-action ceilings, and drafted ledger rows at 828 and 805 to trim them to
# just fit — after copying "the cap is a maximum, not a target" into its own preamble by
# hand. Prose lost to salience, so the anchor is removed from the lines that reject
# nothing. These fixtures fail the moment a threshold returns to a pass.
d=$(mk state_size_green_anchor)
state_bytes "$d" $((5 * 1024))
expect_pass_not_saying "a green STATE size verdict names no threshold" "$d" \
	"compression trigger|rejection boundary|hard [0-9]" "KB, within the band"

# --- STATE structure
d=$(mk state_section)
grep -v '^## Changelog' "$d/docs/STATE.md" >"$d/t" && mv "$d/t" "$d/docs/STATE.md"
expect_fail "a deleted required section fails" "$d" "is missing"

# Cheapest possible "compliance": keep the headers, delete everything under them.
d=$(mk state_empty_section)
awk '/^## Current state/{print; skip=1; next} skip && /^## /{skip=0} !skip' \
	"$d/docs/STATE.md" >"$d/t" && mv "$d/t" "$d/docs/STATE.md"
expect_fail "a required section emptied of content fails" "$d" "is empty"

# The same emptied section on a CRLF checkout, its blank lines left behind (AMH ledger row
# DD154). awk does not split fields on a carriage return, so a line holding one, or blanks
# and one, read as body, and the empty section passed here what it fails as LF.
d=$(mk state_empty_section_crlf)
awk '/^## Current state/{print; print ""; print " \t "; skip=1; next} skip && /^## /{skip=0} !skip' \
	"$d/docs/STATE.md" >"$d/t" && mv "$d/t" "$d/docs/STATE.md"
crlf_endings "$d/docs/STATE.md"
expect_fail "a required section emptied to CRLF blank lines fails as its LF twin does" "$d" \
	"section '## Current state' is empty"

# A section present TWICE. The file is a session's working memory, so two copies are two
# answers to one question — and this is not hypothetical: a scripted edit anchored on a
# string the preamble also contains spliced the whole document in after itself, shipped,
# and went green. Existence was satisfied twice over, the body check read the first copy,
# and every size check passed a file that had simply grown.
d=$(mk state_duplicated_section)
# Via a temp file, never `sed file >>file`: appending to the file being read moves EOF
# ahead of the reader and the pipeline copies until the disk fills.
sed -n '/^## Current state/,$p' "$d/docs/STATE.md" >"$d/dup.tmp"
{
	echo
	cat "$d/dup.tmp"
} >>"$d/docs/STATE.md"
rm -f "$d/dup.tmp"
expect_fail "a required section appearing twice fails" "$d" "'## Current state' appears more than once"

# ...and the check must not be scoped to the CONFIGURED sections, which is where the first
# draft left it. The heading the real incident keyed on was the owner queue — checked
# separately, and only for existence — so a guard over the required list would have closed
# the instance and left the class open. A splice duplicates whatever it duplicates.
d=$(mk state_duplicated_ownerq)
{
	echo
	echo '## Owner queue'
	echo '**Pending owner actions:** (none)'
} >>"$d/docs/STATE.md"
expect_fail "a duplicated Owner queue fails even though it is not a required section" "$d" \
	"'## Owner queue' appears more than once"

d=$(mk state_ownerq)
grep -v '^## Owner queue' "$d/docs/STATE.md" >"$d/t" && mv "$d/t" "$d/docs/STATE.md"
expect_warn "a deleted Owner queue warns" "$d" "Owner queue"

# --- Owner-queue items: a bound on the form of a new or changed item
# stdin goes in as its own paragraph at the end of the Owner-queue section.
queue_insert() { # <dir>
	cat >"$1/insert.tmp"
	awk -v ins="$1/insert.tmp" '
		/^## / && inq { while ((getline l <ins) > 0) print l; print ""; inq = 0 }
		{ print }
		/^## Owner queue/ { inq = 1 }
	' "$1/docs/STATE.md" >"$1/state.tmp" && mv "$1/state.tmp" "$1/docs/STATE.md"
	rm -f "$1/insert.tmp"
}
# An item of a header sentence and <n> fixture sentences, one paragraph.
queue_item() { # <n>
	printf '**OPEN — a fixture item.**\n'
	state_sentences "$1"
}

d=$(mk queue_item_sentences)
queue_item 5 | queue_insert "$d"
expect_fail "a new queue item past the sentence cap fails" "$d" "STATE_QUEUE_ITEM_SENTENCE_CAP=5"

d=$(mk queue_item_bytes)
{
	printf '**OPEN — a fixture item.** '
	filler 900
	echo
} | queue_insert "$d"
expect_fail "a new queue item past the byte cap fails" "$d" "STATE_QUEUE_ITEM_BYTE_CAP=800"

# The green line names the count it measured, never either cap — the number the next item
# would be drafted toward (the ledger-row line's rule).
d=$(mk queue_item_short)
queue_item 4 | queue_insert "$d"
queue_cap_needle='CAP|(^|[^0-9a-f])800([^0-9a-f]|$)|bytes'
expect_pass_not_saying "a new queue item under both caps passes and names no cap" "$d" \
	"$queue_cap_needle" "checked 1 new or changed Owner-queue item(s) against HEAD — 5 sentence(s)"
# The needle reads the whole run, and every run's verdict names HEAD by its short hash. A fixture
# repository's hash is random, so a needle that matched the cap's digits anywhere reddened about
# one run in eight hundred, whenever the hash held them (AMH ledger row DD172). Git prints a hash
# in lowercase hex only, so the digits count where no hex digit touches them: `800B` still
# matches. The same green output with its hash, of any length git abbreviates to, swapped for one
# holding the digits must still pass the needle, and the cap written on its own must still match
# it, so the anchoring cannot pass by matching nothing.
queue_cap_hash() {
	local out swapped
	out=$(run "$d")
	swapped=$(sed -E 's/HEAD [0-9a-f]{4,}/HEAD a800f3c/' <<<"$out")
	if ! grep -qF 'HEAD a800f3c' <<<"$swapped"; then
		report no "the no-cap needle ignores a commit hash holding the cap's digits" \
			"checked NOTHING: the output named no HEAD hash to swap" "$out"
	elif grep -qE "$queue_cap_needle" <<<"$swapped"; then
		report no "the no-cap needle ignores a commit hash holding the cap's digits" \
			"'$queue_cap_needle' matched the verdict's hash" "$swapped"
	elif ! grep -qE "$queue_cap_needle" <<<'an item over the 800-byte limit'; then
		report no "the no-cap needle ignores a commit hash holding the cap's digits" \
			"'$queue_cap_needle' no longer matches the cap itself"
	else
		report ok "the no-cap needle ignores a commit hash holding the cap's digits"
	fi
}
queue_cap_hash

# Committed items are history until they change: an old long item does not fail the day the
# rung ships, nor the next session that edits another part of the file.
d=$(mk queue_item_committed_exempt)
queue_item 7 | queue_insert "$d"
(cd "$d" && git commit -qam "an over-cap item, committed")
printf -- '- 2026-01-02 — another line.\n' >>"$d/docs/STATE.md"
expect_pass "a committed over-cap queue item is exempt while it is unchanged" "$d"

# ...but the run after the commit that ADDED it still sees it: with the file committed as it
# stands, the baseline is HEAD~1. Otherwise every CI run and post-commit run judged nothing.
d=$(mk queue_item_committed_measured)
queue_item 7 | queue_insert "$d"
(cd "$d" && git commit -qam "an over-cap item, committed")
expect_fail "the commit that adds an over-cap queue item is measured after it lands" "$d" \
	"STATE_QUEUE_ITEM_SENTENCE_CAP=5 (against HEAD~1)"

# No parent to compare with — a first commit or a shallow clone — skips and says so, rather
# than measuring every item and failing an adopter's old ones on a CI checkout.
d=$(mk queue_item_no_parent)
expect_pass_saying "a committed state file with no parent commit skips the queue rung" "$d" \
	"   skip  docs/STATE.md is committed as it stands and HEAD has no parent here"

# Renumbering a list changes the marker of every later item, not the item. With the marker
# cut from the identity, dropping item 1 leaves items 2 and 3 — both over the cap and both
# committed — unchanged.
d=$(mk queue_item_renumbered)
{
	printf '1. A short item.\n\n2. '
	state_sentences 7
	printf '\n3. '
	state_sentences 7
} | queue_insert "$d"
(cd "$d" && git commit -qam "a numbered queue")
awk '/^1\. A short item\./ { skip = 2; next } skip && /^$/ { skip = 0; next }
	/^2\. / { sub(/^2/, "1") } /^3\. / { sub(/^3/, "2") } { print }' \
	"$d/docs/STATE.md" >"$d/t" && mv "$d/t" "$d/docs/STATE.md"
printf -- '- 2026-01-02 — item 1 closed.\n' >>"$d/docs/STATE.md"
expect_pass "renumbering a numbered queue does not make its later items new" "$d"

# Every body line belongs to some item, or an unmarked paragraph is the one text no bound
# reaches: one added under an existing item joins that item and is measured with it...
d=$(mk queue_unmarked_paragraph)
state_sentences 7 | queue_insert "$d"
expect_fail "an unmarked paragraph joins the item above it and is bounded with it" "$d" \
	"Owner-queue item '**Pending owner actions:** (none)' runs to"

# ...and one before the first item is the section's own text, bounded the same way.
d=$(mk queue_section_text)
{
	sed '/^## Owner queue/q' "$d/docs/STATE.md"
	state_sentences 7
	echo
	sed '1,/^## Owner queue/d' "$d/docs/STATE.md"
} >"$d/t" && mv "$d/t" "$d/docs/STATE.md"
expect_fail "text before the first queue item is bounded too" "$d" "Owner-queue item 'Fixture sentence 0"

# A marker opens an item only at the start of a paragraph. A wrapped line that begins with a
# bold citation is still the same paragraph, and splitting there would cut one 8-sentence
# item into two that each pass.
d=$(mk queue_wrapped_bold)
{
	queue_item 3
	printf '**D-001** says more. '
	state_sentences 3
} | queue_insert "$d"
expect_fail "a bold token at the start of a wrapped line does not split an item" "$d" \
	"STATE_QUEUE_ITEM_SENTENCE_CAP=5"

# ...while a list marker opens an item on any line, as Markdown renders a tight list: the seed
# queue's own form. Requiring a blank line there read three short items as one long one.
d=$(mk queue_tight_list)
{
	printf '1. '
	state_sentences 3
	printf '2. '
	state_sentences 3
	printf -- '- '
	state_sentences 3
} | queue_insert "$d"
expect_pass_saying "a tight list is measured one item per marker" "$d" \
	"checked 3 new or changed Owner-queue item(s) against HEAD — 3 3 3 sentence(s)"

# A `### ` line inside the queue does not end it: ending the section at any heading left every
# item after a subheading outside the bound.
d=$(mk queue_subheading)
{
	printf '### Open questions\n\n'
	queue_item 6
} | queue_insert "$d"
expect_fail "an item after a subheading in the queue is still bounded" "$d" "STATE_QUEUE_ITEM_SENTENCE_CAP=5"

# A subheading is a chunk of its own, so an item added between an old item and the heading
# below it leaves the old item as it was: appending the heading to the item above made the
# committed over-cap item read as changed the moment anything moved around it.
d=$(mk queue_subheading_edit)
{
	queue_item 7
	printf '\n### Open questions\n\n'
	queue_item 1
} | queue_insert "$d"
(cd "$d" && git commit -qam "an over-cap item above a subheading")
awk '/^### Open questions/ { print "**OPEN — a new short item.**"; print "" } { print }' \
	"$d/docs/STATE.md" >"$d/t" && mv "$d/t" "$d/docs/STATE.md"
expect_pass_saying "an item added above a subheading leaves the item before it unchanged" "$d" \
	"checked 1 new or changed Owner-queue item(s) against HEAD — 1 sentence(s)"

# A `## ` line inside a fenced example does not end the queue, or every item after the fence
# would be outside the bound.
d=$(mk queue_fenced_heading)
{
	fence='```'
	printf '%s\n## not a heading\n%s\n\n' "$fence" "$fence"
	queue_item 6
} | queue_insert "$d"
expect_fail "a fenced level-2 line does not end the queue" "$d" "STATE_QUEUE_ITEM_SENTENCE_CAP=5"

# A CRLF checkout still has a queue, its blank lines still separate items, and an item
# committed with LF endings is the same item with CRLF ones.
d=$(mk queue_crlf_new)
queue_item 2 | queue_insert "$d"
queue_item 6 | queue_insert "$d"
crlf_endings "$d/docs/STATE.md"
expect_fail "a new over-cap item in a CRLF state file is measured" "$d" \
	"Owner-queue item '**OPEN — a fixture item.**' runs to 7 sentences"

d=$(mk queue_crlf_committed)
queue_item 7 | queue_insert "$d"
(cd "$d" && git commit -qam "an over-cap item, committed")
printf -- '- 2026-01-02 — another line.\n' >>"$d/docs/STATE.md"
crlf_endings "$d/docs/STATE.md"
expect_pass_saying "a committed item is unchanged in a CRLF checkout" "$d" \
	"ok    no new or changed Owner-queue item against HEAD"

# A clean CRLF checkout of the commit that added an over-cap item is that commit, so the
# baseline is still HEAD~1 and the item is still measured after it lands.
d=$(mk queue_crlf_just_committed)
queue_item 7 | queue_insert "$d"
(cd "$d" && git commit -qam "an over-cap item, committed")
crlf_endings "$d/docs/STATE.md"
expect_fail "a CRLF checkout of the commit that adds an over-cap item still measures it" "$d" \
	"STATE_QUEUE_ITEM_SENTENCE_CAP=5 (against HEAD~1)"

d=$(mk queue_cap_empty)
printf 'STATE_QUEUE_ITEM_SENTENCE_CAP=\n' >>"$d/amh.conf"
expect_fail "an empty queue-item cap fails rather than switching the cap off" "$d" \
	"STATE_QUEUE_ITEM_SENTENCE_CAP must be a non-negative integer, got ''"

d=$(mk queue_caps_off)
printf 'STATE_QUEUE_ITEM_SENTENCE_CAP=0\nSTATE_QUEUE_ITEM_BYTE_CAP=0\n' >>"$d/amh.conf"
queue_item 9 | queue_insert "$d"
expect_pass_saying "both queue-item caps at 0 switch the rung off and say so" "$d" "   skip  both Owner-queue item caps are 0"

d=$(mk queue_cap_malformed)
printf 'STATE_QUEUE_ITEM_SENTENCE_CAP=5s\n' >>"$d/amh.conf"
expect_fail "a malformed queue-item cap fails loudly" "$d" "STATE_QUEUE_ITEM_SENTENCE_CAP must be a non-negative integer"

d=$(mk queue_pattern_empty)
printf "STATE_QUEUE_ITEM_PATTERN=''\n" >>"$d/amh.conf"
expect_fail "an item pattern that matches an empty line fails" "$d" "matches an empty line"

d=$(mk queue_pattern_invalid)
printf "STATE_QUEUE_ITEM_PATTERN='^(['\n" >>"$d/amh.conf"
expect_fail "an item pattern awk cannot read fails" "$d" "is not an extended regular expression"

# The form comes from configuration, not from either queue layout the harness ships.
d=$(mk queue_pattern_configured)
printf "STATE_QUEUE_ITEM_PATTERN='^Q: '\n" >>"$d/amh.conf"
{
	printf 'Q: first.\n\nQ: second, and '
	state_sentences 6
} | queue_insert "$d"
expect_fail "the configured item pattern decides where an item starts" "$d" "Owner-queue item 'Q: second, and"

# --- what the protected sections leave of the ceilings
# Every FAIL that names the post-action ceilings says how much of them the protected sections
# hold. A queue that alone exceeds them gets the owner's stop, inside the FAIL — never a WARN,
# which would exempt the queue from the ceilings by another route.
d=$(mk state_protected_overflow)
{
	printf '**OPEN — a long item.** '
	filler $((17 * 1024))
	echo
} | queue_insert "$d"
expect_fail "a queue past the ceilings by itself is named as the owner's relief" "$d" \
	"so no fold can reach them: relief is the owner's"

d=$(mk state_protected_room)
state_grown "$d" 60
cp "$d/sentences.md" "$d/docs/STATE.md"
expect_fail "a failed landing reports what the protected sections leave of the ceilings" "$d" \
	"the protected section(s) (## Owner queue) hold 50 bytes and 0 sentences of it, leaving 9166 bytes and 50 sentences"

d=$(mk state_protected_configured)
printf "STATE_PROTECTED_SECTIONS='## Owner queue|## Project'\n" >>"$d/amh.conf"
state_grown "$d" 60
cp "$d/sentences.md" "$d/docs/STATE.md"
expect_fail "the protected sections come from configuration" "$d" \
	"the protected section(s) (## Owner queue|## Project) hold 73 bytes and 0 sentences of it, leaving 9143 bytes and 50 sentences"

# A CRLF checkout holds what its LF twin holds (AMH ledger row DD152). Measured raw, this one
# held 141 bytes and 1 sentence: each carriage return was charged as a byte, and one standing
# between a terminator and the next line hid the sentence. 135 and 3 are the LF figures.
d=$(mk state_protected_room_crlf)
printf '**OPEN — an item whose sentences end its lines.** It holds one.\nIt holds another.\n' | queue_insert "$d"
(cd "$d" && git commit -qam "a queue item")
state_grown "$d" 60
cp "$d/sentences.md" "$d/docs/STATE.md"
crlf_endings "$d/docs/STATE.md"
expect_fail "a CRLF checkout's protected sections are counted as their LF twin" "$d" \
	"the protected section(s) (## Owner queue) hold 135 bytes and 3 sentences of it"

# --- ledger rollover
d=$(mk ledger_cap)
sed_in_place 's/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=4/' "$d/amh.conf"
printf -- '- D-003: crossing the cap.\n' >>"$d/docs/LEDGER.md"
expect_fail "a row starting crossing the line cap fails" "$d" "crossing the"

# The cap gates LINES; the rung also REPORTS size, because read cost is what the cap
# stands in for and prose rows make the two drift. ALL THREE branches must carry the
# figure — one that appears only on the quiet path is missing exactly when the volume is
# growing, and the fail branch is the volume at its largest.
d=$(mk ledger_bytes)
expect_pass_saying "the passing rung reports the live volume's size, not just its lines" "$d" \
	"KB (grep it; a volume is retrieval storage, not a read)"
# …and reports the count without the cap beside it. `790/800 lines` reads as context rather
# than as an anchor, which is exactly why it survived the first pass of this change: it is
# the same number in the same place doing the same thing. The warn branch at nine tenths
# still names the cap, and that is the verdict the number belongs to.
expect_pass_not_saying "a green ledger cap verdict does not re-state the line cap" "$d" \
	"[0-9]+/[0-9]+ lines|LEDGER_LINE_CAP" "lines,"

# A REAL size, not just the literal around it. The fixture ledger is a few hundred bytes,
# so every assertion above is equally satisfied by a script that hardcodes zero or measures
# the wrong file. Pad well past a kilobyte and demand the figure this volume's own byte
# count implies. The expectation is DERIVED, not hardcoded: the fixture ledger's length
# depends on how many rows the shipped scripts cite, so a literal here would rot silently.
# What this pins is that the number tracks the real file and is nonzero; the unit and the
# wording are pinned by the assertions above and below it.
d=$(mk ledger_bytes_nonzero)
i=0
while [ "$i" -lt 40 ]; do
	printf -- '  padding line long enough to push this volume past one kilobyte of prose.\n' >>"$d/docs/LEDGER.md"
	i=$((i + 1))
done
ledger_tenths=$(($(wc -c <"$d/docs/LEDGER.md") * 10 / 1024))
expect_pass_saying "the reported size is measured, not a hardcoded zero" "$d" \
	"lines, $((ledger_tenths / 10)).$((ledger_tenths % 10)) KB"

# A CRLF checkout of the same kind of volume reports its LF twin's size (AMH ledger row DD154).
# The padding sits in the preamble, in no row, and is 300 lines, so the raw count's carriage
# returns are worth more than a tenth of a kilobyte whatever the fixture ledger's own length.
d=$(mk ledger_bytes_crlf)
{
	head -n 1 "$d/docs/LEDGER.md"
	i=0
	while [ "$i" -lt 300 ]; do
		printf 'preamble padding.\n'
		i=$((i + 1))
	done
	tail -n +2 "$d/docs/LEDGER.md"
} >"$d/ledger.tmp" && mv "$d/ledger.tmp" "$d/docs/LEDGER.md"
ledger_tenths=$(($(wc -c <"$d/docs/LEDGER.md") * 10 / 1024))
crlf_endings "$d/docs/LEDGER.md"
expect_pass_saying "a CRLF ledger volume's size is reported as its LF twin's" "$d" \
	"lines, $((ledger_tenths / 10)).$((ledger_tenths % 10)) KB"

# A live volume nobody can read: its size printed `0.0 KB` beside a verdict on its lines.
d=$(mk ledger_unreadable_size)
chmod 000 "$d/docs/LEDGER.md"
if [ -r "$d/docs/LEDGER.md" ]; then
	report skip "an unreadable live volume fails the ledger cap rung (mode 000 is readable on this host)"
else
	expect_fail "an unreadable live volume fails the ledger cap rung" "$d" \
		"could not read docs/LEDGER.md — its line cap and size were judged NOTHING"
fi
chmod 600 "$d/docs/LEDGER.md"

d=$(mk ledger_bytes_near_rollover)
# Nearness has no separate warning band: until a later row crosses the rollover boundary,
# line count and byte size are measurement only.
ledger_lines=$(wc -l <"$d/docs/LEDGER.md")
sed_in_place "s/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=$ledger_lines/" "$d/amh.conf"
expect_pass_saying "nearing rollover remains measurement only" "$d" "lines, "

d=$(mk ledger_bytes_fail)
sed_in_place 's/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=4/' "$d/amh.conf"
printf -- '- D-003: a row crossing the cap.\n' >>"$d/docs/LEDGER.md"
expect_fail "the rollover FAILURE reports the size too — that is the branch that needs it" "$d" \
	"KB measured), crossing the 4-line rollover boundary"


# The row caps. Every `sed` below matches `^KEY=` rather than the shipped value, so a
# default that moves cannot turn a substitution into a silent no-op.
d=$(mk ledger_row_under_cap)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=3/' "$d/amh.conf"
printf -- '- D-003: **Short enough.** Two sentences, and it stops.\n' >>"$d/docs/LEDGER.md"
expect_pass_saying "a new ledger row under both caps reports only its measured sentence count" "$d" \
	"checked 1 new ledger row(s) — D-003=2 sentence(s)"
expect_pass_not_saying "a green ledger-row verdict claims neither authoring quality nor either row cap" "$d" \
	"concise|well-compressed|LEDGER_ROW_SENTENCE_CAP|LEDGER_ROW_CHAR_CAP|[0-9]+ byte" "checked 1 new ledger row(s) — D-003="

# What the counter treats as a sentence boundary, pinned where an author can see it. Each
# of these fixtures dies if ONE branch of the regex is removed, which the first draft of
# this block did not manage: its `e.g.` was followed by a lowercase word, so the
# abbreviation fold it claimed to pin was never reached and deleting the fold left the
# suite green.
#
# Closers: markup and punctuation stand between the terminator and the space. Two fixtures,
# because a single one using `**` leaves every other member of the class deletable — the
# closer class shrank to `[*]*` and the suite stayed green until the quote case joined it.
d=$(mk ledger_row_counting_closer)
printf -- '- D-003: **Bold ends a sentence.** And a second one follows it.\n' >>"$d/docs/LEDGER.md"
expect_pass_saying "a bold closer ends a sentence" "$d" "D-003=2 sentence(s)"

d=$(mk ledger_row_counting_closer_quote)
printf -- '- D-003: The rail said "it stops here." Then the row states its lesson.\n' >>"$d/docs/LEDGER.md"
expect_pass_saying "a closing quote ends a sentence" "$d" "D-003=2 sentence(s)"

# Openers other than a capital. Shrink the opener class to [A-Z] and this reads 1.
d=$(mk ledger_row_counting_opener)
# shellcheck disable=SC2016 # the backticks are markdown in the row's text, not a substitution
printf -- '- D-003: A first sentence ends here. `split_words` opens the second one.\n' >>"$d/docs/LEDGER.md"
expect_pass_saying "a backticked identifier opens a sentence" "$d" "D-003=2 sentence(s)"

# The abbreviation fold, with a CAPITAL after `e.g.` so the terminator regex would split
# there if the fold were gone. Delete either gsub and this reads 3.
d=$(mk ledger_row_counting_abbrev)
printf -- '- D-003: One sentence, e.g. This clause and i.e. That one stay inside it. A second sentence closes.\n' >>"$d/docs/LEDGER.md"
expect_pass_saying "e.g. and i.e. do not end a sentence even before a capital" "$d" \
	"D-003=2 sentence(s)"

d=$(mk ledger_row_counting_titles)
printf -- '- D-003: Dr. Smith records one sentence. U.S. Policy opens the second. E.G. This clause stays within it. A third sentence closes.\n' >>"$d/docs/LEDGER.md"
expect_pass_saying "titles and initialisms do not create phantom sentences" "$d" \
	"D-003=2 sentence(s)"

# The no-config path must enforce the same shipped fallback as the configuration template.
# A 1700-byte row is above the former 1600-byte fallback but below the adopted 2000-byte
# backstop, and carries fewer than six sentences so no other row limit decides the verdict.
d=$(mk ledger_row_default_cap_lockstep)
rm "$d/amh.conf"
printf -- '- D-003: One sentence. %*s\n' 1660 '' >>"$d/docs/LEDGER.md"
expect_pass "the no-config ledger backstop matches the shipped 2000-byte default" "$d"

# A count that cannot be produced at all is a FAILURE, never a quiet pass. The row is fine;
# awk is what is missing, and the rung must say it judged nothing rather than print a
# green line with a blank number in it.
# The stub fails ONLY the sentence counter's program — matched on a string unique to it —
# and passes every other awk call through. Hiding awk entirely was the blunt version and it
# tests something else: half the ladder dies, the row rung never runs, and the arm under
# test is never reached. A fixture has to fail for its own reason.
d=$(mk ledger_row_counting_hollow)
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
mkdir -p "$d/stub-bin"
real_awk=$(command -v awk)
cat >"$d/stub-bin/awk" <<STUB
#!/bin/sh
case "\$*" in *'buf = buf "X"'*) exit 3 ;; esac
exec $real_awk "\$@"
STUB
chmod +x "$d/stub-bin/awk"
out=$(cd "$d" && env PATH="$d/stub-bin:$PATH" scripts/ladder.sh --guards-only 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && grep -qF "judged NOTHING" <<<"$out"; then
	report ok "a sentence count that cannot be produced fails loudly"
else
	report no "a sentence count that cannot be produced fails loudly" "rc=$rc" "$out"
fi

# The other half of hollow, and the one an exit status cannot catch: awk SUCCEEDS and
# prints nothing. Without the non-numeric check the empty string reaches `[ "" -gt 6 ]`,
# which writes an error to stderr and takes the else branch — a green rung reporting a
# count nobody produced.
d=$(mk ledger_row_counting_empty)
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
mkdir -p "$d/stub-bin"
real_awk=$(command -v awk)
cat >"$d/stub-bin/awk" <<STUB
#!/bin/sh
case "\$*" in *'buf = buf "X"'*) exit 0 ;; esac
exec $real_awk "\$@"
STUB
chmod +x "$d/stub-bin/awk"
out=$(cd "$d" && env PATH="$d/stub-bin:$PATH" scripts/ladder.sh --guards-only 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && grep -qF "judged NOTHING" <<<"$out"; then
	report ok "a sentence counter that succeeds and prints nothing fails loudly"
else
	report no "a sentence counter that succeeds and prints nothing fails loudly" "rc=$rc" "$out"
fi

# The micro-trim case, as a fixture rather than as advice. The same three sentences twice,
# once stated at length and once shaved to a third of the bytes: under a byte cap the
# second draft bought compliance, and under the sentence cap neither does. A row loses a
# whole sentence or it does not pass.
d=$(mk ledger_row_sentences_over_cap)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
printf -- '- D-003: **A finding that took three sentences to state.** The second sentence carries narrative nobody will need again. The third repeats it at greater length still.\n' >>"$d/docs/LEDGER.md"
expect_fail "a new ledger row over the sentence cap fails" "$d" \
	"crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"

d=$(mk ledger_row_sentences_shaved)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
printf -- '- D-003: **A finding.** The narrative. It repeats.\n' >>"$d/docs/LEDGER.md"
expect_fail "shaving that row to a third of its bytes buys nothing" "$d" \
	"crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"

# The sentence cap is read from the config like every other threshold, and a malformed one
# fails loudly rather than switching the rung off — a cap that silently stops checking is
# the shape AMH ledger row D019 is about.
d=$(mk ledger_row_sentence_cap_malformed)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=six/' "$d/amh.conf"
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
expect_fail "a malformed sentence cap fails rather than switching the rung off" "$d" \
	"LEDGER_ROW_SENTENCE_CAP must be a non-negative integer"

# The byte backstop, which is a different rule and says so in its own words. The filler row
# carries no sentence at all, so nothing but the backstop can be firing here.
d=$(mk ledger_row_char_over_cap)
sed_in_place 's/^LEDGER_ROW_CHAR_CAP=.*/LEDGER_ROW_CHAR_CAP=80/' "$d/amh.conf"
printf -- '- D-003: long row. %s\n' "$(filler 120)" >>"$d/docs/LEDGER.md"
expect_fail "a new ledger row over the byte-counted character cap fails" "$d" \
	"crossing rejection boundary LEDGER_ROW_CHAR_CAP=80; historical committed rows"

d=$(mk ledger_row_char_committed_over_cap)
sed_in_place 's/^LEDGER_ROW_CHAR_CAP=.*/LEDGER_ROW_CHAR_CAP=80/' "$d/amh.conf"
printf -- '- D-003: committed long row. %s\n' "$(filler 120)" >>"$d/docs/LEDGER.md"
(cd "$d" && git add amh.conf docs/LEDGER.md && git commit -qm long-ledger-history)
expect_pass "an already committed over-cap ledger row is historical and exempt" "$d"

d=$(mk ledger_row_char_superseded_pointer_existing)
sed_in_place 's/^LEDGER_ROW_CHAR_CAP=.*/LEDGER_ROW_CHAR_CAP=10/' "$d/amh.conf"
printf -- '  Superseded by D-999.\n' >>"$d/docs/LEDGER.md"
expect_pass "a sanctioned metadata-only supersession on an existing row is exempt" "$d"

# A NEW volume is untracked until someone stages it, and `git diff HEAD` lists tracked paths
# only — so the rung once never ran for the file every rollover creates, and after the commit
# its rows were HEAD's and exempt for good. Untracked, not staged, is the case on trial: the
# staged spelling already failed. The passing twin is what keeps the fix from being "every
# untracked volume fails".
d=$(mk ledger_row_untracked_volume_over_cap)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
printf -- '# LEDGER — volume A\n\n- DA-001: **A finding that took three sentences to state.** The second sentence carries narrative nobody will need again. The third repeats it at greater length still.\n' >"$d/docs/LEDGER_A.md"
expect_fail "a long row in a new, untracked ledger volume fails" "$d" \
	"DA-001: new ledger row runs to 3 sentences, crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"

# The same hole one volume earlier: a BASE ledger HEAD has never carried. The committed chain
# is empty, so every row is new — and the rung used to return without reading any of them.
d=$(mk ledger_row_untracked_base_volume)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
(cd "$d" && git rm -q --cached docs/LEDGER.md && git commit -qm "a ledger not yet committed")
printf -- '- D-003: **A finding that took three sentences to state.** The second sentence carries narrative nobody will need again. The third repeats it at greater length still.\n' >>"$d/docs/LEDGER.md"
expect_fail "a long row in a never-committed base ledger fails" "$d" \
	"D-003: new ledger row runs to 3 sentences, crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"

d=$(mk ledger_row_untracked_volume_under_cap)
printf -- '# LEDGER — volume A\n\n- DA-001: **A short finding.** It stops.\n' >"$d/docs/LEDGER_A.md"
expect_pass_saying "a short row in a new, untracked ledger volume is measured and passes" "$d" \
	"   ok    checked 1 new ledger row(s) — DA-001=2 sentence(s)"

# A new row in a CRLF checkout is measured as its LF twin (AMH ledger row DD152). A sentence
# ending its line was followed by a carriage return, never a blank, so this row counted 1
# sentence and passed the cap its LF twin fails.
d=$(mk ledger_row_sentences_crlf)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
printf -- '- D-003: **A finding that took three sentences to state.** The second ends its line.\n  The third repeats it at greater length still.\n' >>"$d/docs/LEDGER.md"
crlf_endings "$d/docs/LEDGER.md"
expect_fail "a new CRLF ledger row over the sentence cap fails as its LF twin does" "$d" \
	"D-003: new ledger row runs to 3 sentences, crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"

# The bytes the other way: as LF this row is exactly LEDGER_ROW_CHAR_CAP, its trailing blank
# line trimmed. As CRLF it was charged 83, a carriage return a line and the blank line of one
# kept; counting without carriage returns and trimming that line are each worth a byte here.
d=$(mk ledger_row_bytes_crlf_at_cap)
sed_in_place 's/^LEDGER_ROW_CHAR_CAP=.*/LEDGER_ROW_CHAR_CAP=80/' "$d/amh.conf"
printf -- '- D-003: long row. %s\n\n' "$(filler 60)" >>"$d/docs/LEDGER.md"
crlf_endings "$d/docs/LEDGER.md"
expect_pass_saying "a new CRLF ledger row at the byte cap passes as its LF twin does" "$d" \
	"   ok    checked 1 new ledger row(s) — D-003=0 sentence(s)"

# A carriage return inside a line hid a sentence end as one ending it did, and the byte count
# charges neither, so the counter drops every one, as the callers' `tr -d` does.
d=$(mk ledger_row_sentences_inner_cr)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
printf -- '- D-003: **A finding that took three sentences to state.**\r The second one.\r The third.\n' >>"$d/docs/LEDGER.md"
expect_fail "a carriage return after each terminator does not hide a row's sentences" "$d" \
	"D-003: new ledger row runs to 3 sentences, crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"

# --- every end of the new-row rung prints a verdict (AMH ledger row DD148)
#
# The rung shares its section with the ledger cap, whose own `ok` line printed on every run, so
# each end below that returned without a word read as a pass: a clean tree, a ledger never
# committed, a git that would not answer, and every failed read. Each fixture asserts the
# verdict WORD with its line, since the defect was the absence of a line, not its wording.
d=$(mk ledger_row_caps_off)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=0/' "$d/amh.conf"
sed_in_place 's/^LEDGER_ROW_CHAR_CAP=.*/LEDGER_ROW_CHAR_CAP=0/' "$d/amh.conf"
printf -- '- D-003: **A finding that took three sentences to state.** The second sentence carries narrative nobody will need again. The third repeats it at greater length still.\n' >>"$d/docs/LEDGER.md"
expect_pass_saying "both ledger-row caps at 0 switch the new-row rung off and say so" "$d" \
	"   skip  both ledger-row caps are 0 in amh.conf"

# The clean tree is every CI run and every run after a commit. Named against HEAD, because
# "no new row" means nothing without what it is new against.
d=$(mk ledger_row_clean_tree)
expect_pass_saying "a ledger no different from HEAD says so, naming HEAD" "$d" \
	"   ok    no ledger volume differs from HEAD — no new ledger row to measure"

d=$(mk ledger_row_changed_no_new_row)
printf -- '  Superseded by D-999.\n' >>"$d/docs/LEDGER.md"
expect_pass_saying "a changed ledger with no new row says so, naming HEAD" "$d" \
	"   ok    no new ledger row against HEAD"

# No commit yet: nothing is history, so every row is new and measured. Returning here let a
# repository's first ledger through unread, and the commit that added it made it exempt.
d=$(mk ledger_row_unborn_head_over_cap)
rm -rf "$d/.git"
git -C "$d" init -q
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
printf -- '- D-003: **A finding that took three sentences to state.** The second sentence carries narrative nobody will need again. The third repeats it at greater length still.\n' >>"$d/docs/LEDGER.md"
expect_fail "with no commit yet, a long row is measured and fails" "$d" \
	"D-003: new ledger row runs to 3 sentences, crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"

# One line, matched whole: the verdict word, the rows a committed ledger would have exempted,
# and why they were measured.
expect_pass_matching() { # <name> <dir> <ERE one output line must match>
	local out rc started=$SECONDS
	out=$(run "$2")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	if [ "$rc" -ne 0 ]; then
		report no "$1" "expected exit 0, got $rc" "$out"
	elif ! grep -qE "$3" <<<"$out"; then
		report no "$1" "passed but no line matched '$3'" "$out"
	else
		report ok "$1"
	fi
}
d=$(mk ledger_row_unborn_head_under_cap)
rm -rf "$d/.git"
git -C "$d" init -q
expect_pass_matching "with no commit yet, every row is measured and the green line says why" "$d" \
	'^   ok    checked [0-9]+ new ledger row\(s\) — D-001=1 D-002=1 .*sentence\(s\); no commit yet, so every row is new$'

# The same with no row at all, which is every fresh repository given the seed ledger. The
# citation scan is pointed at a file citing nothing, since the shipped scripts' rows are gone.
d=$(mk ledger_row_unborn_head_no_rows)
rm -rf "$d/.git"
git -C "$d" init -q
printf '# LEDGER\n' >"$d/docs/LEDGER.md"
sed_in_place "s|^CITATION_SCAN_PATHS=.*|CITATION_SCAN_PATHS='docs/STATE.md'|" "$d/amh.conf"
expect_pass_saying "with no commit and no row, the rung says there is nothing to measure" "$d" \
	"   ok    no ledger row yet, and no commit — no new ledger row to measure"

# HEAD names no commit in a repository that has history: here a broken branch ref. Reading it
# as a first commit measured every committed row, and failed this one, which HEAD exempts.
d=$(mk ledger_row_broken_head_ref)
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
printf -- '- D-003: **A finding that took three sentences to state.** The second sentence carries narrative nobody will need again. The third repeats it at greater length still.\n' >>"$d/docs/LEDGER.md"
(cd "$d" && git add -A && git commit -qm "a long committed row")
printf 'not-a-sha\n' >"$d/.git/$(git -C "$d" symbolic-ref HEAD)"
name="a HEAD that names no commit in a repository with history warns and measures nothing"
started=$SECONDS
out=$(run "$d")
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
if grep -qF "   WARN  HEAD names no commit git can read, and this repository is not new — no ledger row was measured" <<<"$out" &&
	! grep -qF "crossing rejection boundary" <<<"$out"; then
	report ok "$name"
else
	report no "$name" "expected the WARN line and no row verdict" "$out"
fi

# No repository: no committed ledger to tell a new row from. Measuring every row would fail an
# export on its history, so the rung says it measured nothing; it never fails (`subject_no_git`).
d=$(mk ledger_row_no_git)
rm -rf "$d/.git"
expect_pass_saying "with no repository the new-row rung says it measured nothing" "$d" \
	"   skip  git names no repository here, so no committed ledger to tell a new row from"

# Git present and refusing to answer. A corrupt index makes `git diff HEAD` fail, and piped
# into the filter its failure read as "no ledger change". A WARN, never a FAIL, as
# `subject_git_unreadable` requires.
d=$(mk ledger_row_listing_fails)
printf 'JUNKJUNKJUNK' >"$d/.git/index"
expect_warn "a failed listing of ledger changes warns that no row was measured" "$d" \
	"   WARN  git could not list the changes against HEAD under docs — no ledger row was measured"

# The failed reads. Each stub fails ONE call, matched on its exact arguments, and passes
# every other through, so the arm under test is the one reached.
stub_tool() { # <fixture dir> <tool> <case pattern, matched against "$*"> <exit status>
	local real
	real=$(command -v "$2")
	mkdir -p "$1/stub-bin"
	printf '#!/bin/sh\ncase "$*" in %s) exit %s ;; esac\nexec "%s" "$@"\n' "$3" "$4" "$real" >"$1/stub-bin/$2"
	chmod +x "$1/stub-bin/$2"
}
expect_stubbed() { # <name> <dir> <FAIL|WARN> <fixed substring>
	local out rc want=0 started=$SECONDS
	out=$(cd "$2" && CI=1 env PATH="$2/stub-bin:$PATH" scripts/ladder.sh --guards-only 2>&1)
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	[ "$3" = FAIL ] && want=1
	if [ "$rc" -ne "$want" ] || ! grep -qF "$4" < <(grep "^   $3 " <<<"$out"); then
		report no "$1" "expected exit $want and a $3 line carrying '$4'; got exit $rc" "$out"
	else
		report ok "$1"
	fi
}

d=$(mk ledger_row_untracked_listing_fails)
stub_tool "$d" git "*'ls-files --others --exclude-standard -- docs'" 128
expect_stubbed "a failed listing of untracked ledger volumes warns that no row was measured" "$d" WARN \
	"git could not list the untracked files under docs — no ledger row was measured"

d=$(mk ledger_row_head_read_fails)
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
stub_tool "$d" git "'show HEAD:docs/LEDGER.md'" 128
expect_stubbed "a committed volume git cannot show fails" "$d" FAIL \
	"could not read HEAD:docs/LEDGER.md — no ledger row was measured"

d=$(mk ledger_row_volume_read_fails)
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
stub_tool "$d" cp "'docs/LEDGER.md '*" 1
expect_stubbed "a working volume that cannot be read fails" "$d" FAIL \
	"could not read docs/LEDGER.md — no ledger row was measured"

# The FIRST of two volumes fails, so a loop that kept only its last awk status reads it as split.
d=$(mk ledger_row_split_fails)
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
printf -- '# LEDGER — volume A\n\n- DA-001: **A short finding.** It stops.\n' >"$d/docs/LEDGER_A.md"
stub_tool "$d" awk "*'function flush('*'work-ledger/docs/LEDGER.md'" 2
expect_stubbed "a volume that cannot be split into rows fails" "$d" FAIL \
	"could not split the ledger volumes into rows — no ledger row was measured"

# `wc` succeeding with no number: the empty string reached `[ "" -gt 2000 ]`, which errs to
# stderr and takes the else branch. Only the new row's count is emptied, matched on the row's
# whole first line, so the ledger-size line, which reads the volume itself, is untouched.
d=$(mk ledger_row_bytes_empty)
printf -- '- D-003: **Count me.** It stops.\n' >>"$d/docs/LEDGER.md"
mkdir -p "$d/stub-bin"
real_wc=$(command -v wc)
cat >"$d/stub-bin/wc" <<STUB
#!/bin/sh
[ "\$*" = -c ] || exec "$real_wc" "\$@"
t="$d/stub-bin/wc-in.\$\$"
cat >"\$t" || exit 1
if [ "\$(head -n 1 "\$t")" = '- D-003: **Count me.** It stops.' ]; then rm -f "\$t"; exit 0; fi
"$real_wc" -c <"\$t"
rc=\$?
rm -f "\$t"
exit \$rc
STUB
chmod +x "$d/stub-bin/wc"
expect_stubbed "a new row whose bytes cannot be counted fails" "$d" FAIL \
	"D-003: could not count the bytes in this new row — the rung judged NOTHING"

d=$(mk ledger_row_head_split_fails)
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
stub_tool "$d" awk "*'function flush('*'head-ledger/docs/LEDGER.md'" 2
expect_stubbed "a committed volume that cannot be split into rows fails" "$d" FAIL \
	"could not split the ledger volumes into rows — no ledger row was measured"

d=$(mk ledger_row_listing_filter_fails)
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
stub_tool "$d" awk "*'index(\$0, p \"_\") == 1'*" 2
expect_stubbed "a listing the filter cannot read fails rather than reading as no change" "$d" FAIL \
	"could not read the list of changed paths under docs — no ledger row was measured"

d=$(mk ledger_row_scratch_fails)
printf -- '- D-003: **Short.** It stops.\n' >>"$d/docs/LEDGER.md"
stub_tool "$d" mkdir "*'/head-ledger/'*" 1
expect_stubbed "scratch directories that cannot be made fail" "$d" FAIL \
	"could not make the scratch directories for the ledger rows — no ledger row was measured"

# The volume filter compares the configured prefix literally. As a regex, `led+ger` matched
# no path named `led+ger/…`, and an over-cap row in a new continuation volume read as no change.
d=$(mk ledger_row_dir_regex_chars)
mkdir -p "$d/led+ger"
git -C "$d" mv docs/LEDGER.md led+ger/LEDGER.md
sed_in_place "s|^LEDGER_DIR=.*|LEDGER_DIR='led+ger'|" "$d/amh.conf"
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
(cd "$d" && git add -A && git commit -qm "ledger in led+ger")
printf -- '# LEDGER — volume A\n\n- DA-001: **A finding that took three sentences to state.** The second sentence carries narrative nobody will need again. The third repeats it at greater length still.\n' >"$d/led+ger/LEDGER_A.md"
expect_fail "a ledger directory with a regex character still finds a new volume" "$d" \
	"DA-001: new ledger row runs to 3 sentences, crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"

# A non-ASCII byte in the path: with `core.quotePath` on, git lists it C-quoted, and the
# quoted path matched nothing.
d=$(mk ledger_row_dir_non_ascii)
mkdir -p "$d/régistre"
git -C "$d" mv docs/LEDGER.md régistre/LEDGER.md
sed_in_place "s|^LEDGER_DIR=.*|LEDGER_DIR='régistre'|" "$d/amh.conf"
sed_in_place 's/^LEDGER_ROW_SENTENCE_CAP=.*/LEDGER_ROW_SENTENCE_CAP=2/' "$d/amh.conf"
(cd "$d" && git add -A && git commit -qm "ledger in régistre")
printf -- '- D-003: **A finding that took three sentences to state.** The second sentence carries narrative nobody will need again. The third repeats it at greater length still.\n' >>"$d/régistre/LEDGER.md"
expect_fail "a ledger directory with a non-ASCII name still sees its changed volume" "$d" \
	"D-003: new ledger row runs to 3 sentences, crossing rejection boundary LEDGER_ROW_SENTENCE_CAP=2"


# --- every end of the landing check prints a line (AMH ledger row DD148)
#
# The landing check shares its section with the band line, which prints on every run, so an end
# that returned without a word read as a pass. Its window is HEAD, or HEAD~1 when the file is
# committed as it stands; each line names which, or says there was no baseline. None may name a
# threshold, since they print on green runs (`state_size_green_anchor`).
#
# A compression committed at HEAD on a CRLF checkout, as Git for Windows makes one. Compared
# byte for byte, the working file differed from HEAD by a carriage return a line, so the check
# judged it against HEAD, saw it LARGER, and said nothing about the compression it carried.
d=$(mk state_landing_crlf_at_head)
state_grown "$d" 60
cp "$d/sentences.md" "$d/docs/STATE.md"
(cd "$d" && git commit -qam "a compression that misses the post-action ceilings" && git config core.autocrlf true)
crlf_endings "$d/docs/STATE.md"
expect_fail "a compression at HEAD on a CRLF checkout is judged against HEAD~1" "$d" "compression result is"

# The window, named. The compression sits one commit back, past the window by design: HEAD~1
# already holds the compressed file, and the line says what it compared with instead of nothing.
d=$(mk state_landing_window_named)
state_grown "$d" 60
cp "$d/sentences.md" "$d/docs/STATE.md"
(cd "$d" && git commit -qam "a compression that misses the post-action ceilings" &&
	printf 'x\n' >other.txt && git add other.txt && git commit -qm "an unrelated commit")
expect_pass_saying "a state file committed as it stands names HEAD~1 as the landing window" "$d" \
	"   ok    landing check: nothing to land — docs/STATE.md was within the band at HEAD~1"

d=$(mk state_landing_within_band)
printf -- '- 2026-01-02 — an uncommitted line.\n' >>"$d/docs/STATE.md"
expect_pass_saying "an edit to a state file within the band names HEAD as the landing window" "$d" \
	"   ok    landing check: nothing to land — docs/STATE.md was within the band at HEAD"

d=$(mk state_landing_grew)
state_bytes "$d" $((15 * 1024))
(cd "$d" && git commit -qam "grow crossing the compression trigger")
printf 'More words.\n' >>"$d/docs/STATE.md"
expect_warn "a state file that grew names HEAD as the landing window" "$d" \
	"   ok    landing check: nothing to land — docs/STATE.md has not shrunk since HEAD"

d=$(mk state_landing_no_parent)
expect_pass_saying "a first commit gives the landing check no baseline, and it says so" "$d" \
	"   skip  landing check: docs/STATE.md is committed as it stands and HEAD has no parent here"

d=$(mk state_landing_new_at_head)
(cd "$d" && git rm -q --cached docs/STATE.md && git commit -qm "untrack the state file" &&
	git add docs/STATE.md && git commit -qm "track it again")
expect_pass_saying "a state file new at HEAD gives the landing check no baseline, and it says so" "$d" \
	"   skip  landing check: docs/STATE.md is committed as it stands and HEAD~1 has none"

d=$(mk state_landing_untracked)
(cd "$d" && git rm -q --cached docs/STATE.md && git commit -qm "untrack the state file")
expect_pass_saying "a state file HEAD lacks gives the landing check no baseline, and it says so" "$d" \
	"   skip  landing check: HEAD has no docs/STATE.md, so no baseline"

d=$(mk state_landing_unborn)
rm -rf "$d/.git"
git -C "$d" init -q
expect_pass_saying "with no commit yet the landing check says it had no baseline" "$d" \
	"   skip  landing check: HEAD names no commit here"

d=$(mk state_landing_no_git)
rm -rf "$d/.git"
expect_pass_saying "with no repository the landing check says it had no baseline" "$d" \
	"   skip  landing check: git names no repository here"

# The failed reads. A failed `git show` read as an empty committed file, which is "no
# baseline", and the check returned in silence over a file it never saw. Each stub fails this
# check's own call only, so the FAIL asserted is its line.
d=$(mk state_landing_show_head_fails)
printf -- '- 2026-01-02 — an uncommitted line.\n' >>"$d/docs/STATE.md"
stub_tool "$d" git "'show HEAD:./docs/STATE.md'" 128
expect_stubbed "a committed state file git cannot show fails the landing check" "$d" FAIL \
	"landing check: could not read docs/STATE.md at HEAD — it judged NOTHING"

d=$(mk state_landing_show_parent_fails)
(cd "$d" && printf 'x\n' >other.txt && git add other.txt && git commit -qm "an unrelated commit")
stub_tool "$d" git "'show HEAD~1:./docs/STATE.md'" 128
expect_stubbed "a parent state file git cannot show fails the landing check" "$d" FAIL \
	"landing check: could not read docs/STATE.md at HEAD~1 — it judged NOTHING"

# Only the tree may answer "absent": a tree git cannot list is a failed read, not a missing file.
d=$(mk state_landing_tree_fails)
printf -- '- 2026-01-02 — an uncommitted line.\n' >>"$d/docs/STATE.md"
stub_tool "$d" git "'ls-tree --name-only HEAD -- docs/STATE.md'" 128
expect_stubbed "a tree git cannot list fails the landing check" "$d" FAIL \
	"landing check: could not read docs/STATE.md at HEAD — it judged NOTHING"

# The band line reads the same copy without carriage returns. Measured raw, a CRLF checkout of
# a file under the band sat a byte a line above it and warned, beside a landing line that called
# the same file within the band. Built to sit under the band as LF and over it as CRLF; the
# construction is checked, so the case cannot pass over a file that was never between the two.
d=$(mk state_band_crlf)
i=0
while [ "$i" -lt 282 ]; do
	printf 'Line %03d of plain fixture text, forty-some bytes.\n' "$i"
	i=$((i + 1))
done >>"$d/docs/STATE.md"
(cd "$d" && git commit -qam "a state file just under the band, as LF" && git config core.autocrlf true)
crlf_endings "$d/docs/STATE.md"
lf=$(LC_ALL=C tr -d '\r' <"$d/docs/STATE.md" | wc -c | tr -d ' ')
raw=$(wc -c <"$d/docs/STATE.md" | tr -d ' ')
if [ "$lf" -gt 14336 ] || [ "$raw" -le 14336 ]; then
	report no "a CRLF checkout under the band as LF is within the band" \
		"setup: wanted LF <= 14336 < CRLF bytes, got $lf and $raw"
else
	expect_pass_not_saying "a CRLF checkout under the band as LF is within the band" "$d" \
		'^   WARN ' "   ok    13 KB, within the band"
fi

# `cmp` answers 2 when it could not read; read as "differs", the baseline stayed at HEAD over a
# file nobody compared.
d=$(mk state_landing_cmp_fails)
stub_tool "$d" cmp "'-s '*'/state-work '*'/state-base'" 2
expect_stubbed "a comparison cmp cannot make fails the landing check" "$d" FAIL \
	"landing check: could not compare docs/STATE.md with HEAD — it judged NOTHING"

# A state file nobody can read: measured raw it printed `0 KB, within the band`.
d=$(mk state_unreadable)
chmod 000 "$d/docs/STATE.md"
if [ -r "$d/docs/STATE.md" ]; then
	report skip "an unreadable state file fails its size band (mode 000 is readable on this host)"
else
	expect_fail "an unreadable state file fails its size band" "$d" \
		"could not read docs/STATE.md — its size band and landing were judged NOTHING"
fi
chmod 600 "$d/docs/STATE.md"

# --- ledger volumes past Z, and what counts as a volume at all
#
# One continuation volume whose first row starts at line 5, for a fixture whose cap is 4.
# The suffix is BOTH the file name's and the row prefix's, and that they are the same
# string is precisely what a rollover diagnostic can get wrong, so the fixture derives
# both from one variable rather than spelling them separately. The base volume is never
# written this way: `mk` puts the rows the shipped scripts cite in it, and overwriting it
# would fail the citation guard in a case that is not about citations.
add_volume() { # <fixture dir> <suffix>
	local d=$1 s=$2
	{
		printf '# LEDGER — volume %s\n\n' "$s"
		printf 'padding\npadding\n'
		printf -- '- D%s-001: the first row of this volume.\n' "$s"
	} >"$d/docs/LEDGER_$s.md"
}

# A DENSE chain, which is what a real ledger is: volumes are only reachable through their
# predecessors, so a fixture that wants LEDGER_AA.md live has to have opened the
# twenty-six before it. The names come from brace expansion rather than from a copy of
# the odometer under test — a fixture that computes the answer the same way the code does
# agrees with it by construction.
add_chain() { # <fixture dir> <suffix>... — in order
	local d=$1 s
	shift
	for s in "$@"; do add_volume "$d" "$s"; done
}

# Past Z, with the twenty-six volumes that make AA reachable. Under the shell's collation
# LEDGER_AA.md sorts between LEDGER_A.md and LEDGER_B.md, so a rung taking the last glob
# match reports LEDGER_Z.md as live with AA sitting right there — every subsequent row
# invisible to a cap measuring the wrong file, quietly.
d=$(mk ledger_volume_past_z)
add_chain "$d" {A..Z} AA
expect_pass_saying "a two-letter volume is live once the chain reaches it" "$d" \
	"docs/LEDGER_AA.md: 5 lines"

# Membership is REACHABILITY, not spelling, and this is the case that settles it: an
# all-capitals stray file satisfies every name-shaped rule (`[A-Z]+`, and LONG, so it wins
# any length-first ordering) while belonging to no chain. Ranked, it pins the rung on a
# file nobody writes to and prints `ok` over a volume that is past its cap — one untracked
# one-line file switching the guard off. The cap must still fire on the real live volume.
d=$(mk ledger_volume_archive)
sed_in_place 's/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=4/' "$d/amh.conf"
add_volume "$d" A
printf '# archived notes\n' >"$d/docs/LEDGER_ARCHIVE.md"
expect_fail "an all-caps stray file does not become the live volume" "$d" \
	"docs/LEDGER_A.md: a row starts at line 5"

# The same file, on a tree that is under its cap: the rung reports the chain's volume and
# says out loud that something volume-shaped is unreachable. A warning, not a failure —
# the rung cannot tell a deleted volume from a misnamed file, and it does not guess.
d=$(mk ledger_volume_orphan)
add_volume "$d" A
printf '# archived notes\n' >"$d/docs/LEDGER_ARCHIVE.md"
expect_warn "an unreachable volume-shaped file is named, not silently ignored" "$d" \
	"the chain does not reach: docs/LEDGER_ARCHIVE.md"

# A gap in the chain stops the walk. LEDGER_C.md here is not "the live volume with two
# missing"; it is unreachable, and its rows are read by nothing.
d=$(mk ledger_volume_gap)
add_chain "$d" A C
expect_pass_saying "the walk stops at the first gap" "$d" "docs/LEDGER_A.md: 5 lines"

# The base volume is where the chain starts, so its absence is not "no ledger yet" — that
# rendering is a skip, and a skip reads exactly like a pass. Citations are switched off in
# this fixture so the verdict under test is the only one on trial.
d=$(mk ledger_volume_no_base)
sed_in_place "s/^CITATION_SCAN_PATHS=.*/CITATION_SCAN_PATHS=''/" "$d/amh.conf"
add_volume "$d" A
rm "$d/docs/LEDGER.md"
expect_fail "a missing base volume with continuations fails instead of skipping" "$d" \
	"docs/LEDGER.md is missing while continuation volume(s) exist"

# The row pattern admits any number of volume letters. With the one-letter pattern a
# `DAA-` row matched nothing, so the cap could not fire however long the volume grew —
# the failure this whole scheme change exists to remove, and it was silent.
d=$(mk ledger_volume_multiletter_cap)
sed_in_place 's/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=4/' "$d/amh.conf"
add_chain "$d" {A..Z} AA
expect_fail "a multi-letter row crossing the cap fails instead of passing invisibly" "$d" \
	"docs/LEDGER_AA.md: a row starts at line 5"

# The next volume's name is computed by carry, not looked up in a table that ends at Z.
# One case per transition the odometer has to get right; each is anchored on its own
# message, so no one of them can be deleted while a sibling covers for it. The chains are
# dense because the rung will not call an unreachable file live — which is why the ZZ case
# builds seven hundred volumes rather than one.
d=$(mk ledger_next_base)
sed_in_place 's/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=4/' "$d/amh.conf"
printf -- '- D-003: crossing the cap.\n' >>"$d/docs/LEDGER.md"
expect_fail "the base volume rolls to _A / DA-" "$d" \
	"open docs/LEDGER_A.md, numbering from DA-001"

d=$(mk ledger_next_z)
sed_in_place 's/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=4/' "$d/amh.conf"
add_chain "$d" {A..Z}
expect_fail "Z rolls to AA, which is where the old scheme simply stopped" "$d" \
	"open docs/LEDGER_AA.md, numbering from DAA-001"

d=$(mk ledger_next_az)
sed_in_place 's/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=4/' "$d/amh.conf"
add_chain "$d" {A..Z} A{A..Z}
expect_fail "AZ rolls to BA — the carry advances the letter to its left, not the length" "$d" \
	"open docs/LEDGER_BA.md, numbering from DBA-001"

d=$(mk ledger_next_zz)
sed_in_place 's/^LEDGER_LINE_CAP=800/LEDGER_LINE_CAP=4/' "$d/amh.conf"
add_chain "$d" {A..Z} {A..Z}{A..Z}
expect_fail "ZZ rolls to AAA — a carry off the left end lengthens the suffix" "$d" \
	"open docs/LEDGER_AAA.md, numbering from DAAA-001"

# --- citations
d=$(mk cite_missing)
printf '# see D-099\n' >"$d/scripts/thing.sh"
expect_fail "a citation with no ledger row fails" "$d" "no such ledger row"

d=$(mk cite_unmarked)
printf '# see D-001\n' >"$d/scripts/thing.sh"
expect_fail "a cited row without its [cited] marker fails" "$d" "not marked"

d=$(mk cite_stale)
sed_in_place 's/^- D-002:/- D-002 [cited]:/' "$d/docs/LEDGER.md"
expect_fail "a [cited] marker with no citation fails" "$d" "no longer cited"

d=$(mk cite_ok)
printf '# see D-001\n' >"$d/scripts/thing.sh"
sed_in_place 's/^- D-001:/- D-001 [cited]:/' "$d/docs/LEDGER.md"
expect_pass "a citation with its marker passes" "$d"

# GNU sed accepts escaped BRE `\+` and `\?` as extensions; BSD sed does not. Reject those
# extensions in a shim on every host so the citation-row extractor stays on the shared ERE
# syntax rather than waiting for the macOS job to rediscover the parse failure.
d=$(mk cite_bsd_sed)
printf '# see D-001\n' >"$d/scripts/thing.sh"
sed_in_place 's/^- D-001:/- D-001 [cited]:/' "$d/docs/LEDGER.md"
mkdir -p "$d/bsd-bin"
real_sed=$(command -v sed)
cat >"$d/bsd-bin/sed" <<-EOF
	#!/usr/bin/env bash
	for arg in "\$@"; do
		case \$arg in *'\\+'*|*'\\?'*) exit 64 ;; esac
	done
	exec "$real_sed" "\$@"
EOF
chmod +x "$d/bsd-bin/sed"
started=$SECONDS
out=$(PATH="$d/bsd-bin:$PATH" run "$d")
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
if [ "$rc" -eq 0 ]; then
	report ok "citation row extraction uses BSD/GNU-common sed syntax"
else
	report no "citation row extraction uses BSD/GNU-common sed syntax" \
		"expected exit 0, got $rc" "$out"
fi

# A file name with a space, in the citation guard this time. `secret_spacey` existed
# and this did not, so the word-split hole survived in one guard while being fixed in
# its neighbour — the fixture set marked the boundary of what anyone had thought about.
d=$(mk cite_spacey)
printf '# see D-099\n' >"$d/scripts/thing notes.sh"
expect_fail "a citation in a file name with a space is still seen" "$d" "no such ledger row"

d=$(mk cite_dupe)
printf -- '- D-001: a second row with the same number.\n' >>"$d/docs/LEDGER.md"
expect_fail "duplicate row numbers fail" "$d" "duplicate ledger row numbers"

# Citations resolve for a multi-letter volume, in both directions. Under the one-letter
# pattern `DAA-099` was not an unresolved citation, it was not a citation at all: the
# guard saw nothing to check and printed the same green it prints for a clean tree.
d=$(mk cite_multiletter_missing)
add_chain "$d" {A..Z} AA
printf '# see DAA-099\n' >"$d/scripts/thing.sh"
expect_fail "a multi-letter citation with no ledger row fails" "$d" "no such ledger row"

d=$(mk cite_multiletter_ok)
add_chain "$d" {A..Z} AA
sed_in_place 's/^- DAA-001:/- DAA-001 [cited]:/' "$d/docs/LEDGER_AA.md"
printf '# see DAA-001\n' >"$d/scripts/thing.sh"
expect_pass "a multi-letter citation with its marker passes" "$d"

# Rows are read from the CHAIN, not from every file whose name starts with the basename.
# Globbing, a scratch file could supply a row id the ledger already has — and the rung
# above would refuse to call that same file a volume. Two guards, one question, one answer.
d=$(mk cite_offchain_rows)
printf -- '- D-001: a duplicate row id in an unreachable file.\n' >"$d/docs/LEDGER_notes.md"
expect_pass "rows in an unreachable file are not read" "$d"

# The widened pattern matches whole words only. Unanchored it matches INSIDE one, so
# `README-12` reports an unresolved citation to DME-12 — an id that appears nowhere in the
# tree, which is a diagnostic nobody can act on. Same trap one letter down as the `XL-003`
# → L-003 defect this repository already shipped once.
d=$(mk cite_midword)
printf '# see README-12 and PRODUCTION-1 for details\n' >"$d/scripts/thing.sh"
expect_pass "an id-shaped substring inside a longer word is not a citation" "$d"

# The other direction, which is the real cost of the wider pattern and is stated in the
# upgrade notes: a STANDALONE token of that shape is a citation now, and it fails.
d=$(mk cite_standalone_token)
printf '# see DEBUG-2 for details\n' >"$d/scripts/thing.sh"
expect_fail "a standalone token of the id shape IS read as a citation" "$d" "no such ledger row"

# A BINARY file whose bytes happen to match. grep reports it with a notice instead of the
# match, and which STREAM that notice goes to is version-dependent: stderr on grep >= 3.5,
# where the rung's own `2>/dev/null` eats it, but stdout on <= 3.4 — and Git for Windows ships
# 3.0. There the notice is captured as a citation token, and the rung fails naming two font
# files no ledger row can resolve (reported from a Windows adopter tree, AMH ledger row DC031).
#
# The shim is what makes the case exist at all, exactly as with the `sed` shim below: on a host
# whose grep is >= 3.5 there is nothing to reproduce and this fixture would pass against the
# broken rung. It stands in for the older grep by moving that one notice back to stdout, and it
# leaves every other line — and the exit status — alone. `-I` makes the notice unreachable in
# both versions, which is why the fixture is a pass rather than a message assertion.
#
# The fixture cites a REAL row beside the font, and the assertion reads the count rather than
# the words around it. Without both, this case asserts nothing: `mk` builds its ledger from the
# ids the copied scripts mention, `shipped-citations.sh` forbids a hyphenated id in any of them,
# so the cited set here is pinned at zero — and `0 citation(s) resolve` satisfies a match on the
# phrase alone. Deleting the rung's whole body would then have left this green (D-027(a), which
# is the defect this file already records twice).
d=$(mk cite_binary_notice)
printf 'GDEF\000 D-099 \000glyf\n' >"$d/scripts/font.ttf"
printf '# see D-001\n' >"$d/scripts/cites.sh"
sed_in_place 's/^- D-001:/- D-001 [cited]:/' "$d/docs/LEDGER.md"
mkdir -p "$d/old-grep"
real_grep=$(command -v grep)
if [ -z "$real_grep" ]; then
	# Same check `require_shim` makes below, for the same reason: a shim directory that was
	# never built leaves the fixture testing whatever `grep` the PATH happens to find.
	report no "a binary file is not a citation site, whatever grep says about it" \
		"could not build a grep shim — no grep on PATH?"
	real_grep=/nonexistent
fi
cat >"$d/old-grep/grep" <<-EOF
	#!/usr/bin/env bash
	# A failed mktemp would abort the redirection, real grep would never run, and every
	# caller would read the silence as "no match" — the silent-skip class, inside the tool
	# a fixture is using to prove a guard is not silently skipping.
	err=\$(mktemp) || exit 2
	"$real_grep" "\$@" 2>"\$err"
	rc=\$?
	while IFS= read -r line; do
		case \$line in
		*': binary file matches')
			name=\${line#*: }
			printf 'Binary file %s matches\n' "\${name%: binary file matches}"
			;;
		*) printf '%s\n' "\$line" >&2 ;;
		esac
	done <"\$err"
	rm -f "\$err"
	exit \$rc
EOF
chmod +x "$d/old-grep/grep"
started=$SECONDS
out=$(cd "$d" && PATH="$d/old-grep:$PATH" CI=1 bash scripts/ladder.sh --guards-only 2>&1)
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
if [ "$rc" -ne 0 ]; then
	report no "a binary file is not a citation site, whatever grep says about it" \
		"expected exit 0, got $rc" "$out"
elif ! grep -qE '^   ok    [1-9][0-9]* citation\(s\) resolve' <<<"$out"; then
	# The verdict word AND a non-zero count: a rung that scanned nothing satisfies a bare
	# "did not fail" test, and a rung whose scan set is empty satisfies the phrase alone.
	report no "a binary file is not a citation site, whatever grep says about it" \
		"the citation rung did not report a resolved set it actually found" "$out"
else
	report ok "a binary file is not a citation site, whatever grep says about it"
fi

# --- secret shapes
d=$(mk secret_plain)
tok=$(akia_token)
printf 'key = %s\n' "$tok" >"$d/scripts/deploy.sh"
started=$SECONDS
out=$(run "$d")
elapsed=$((SECONDS - started))
if grep -q 'credential-shaped' <<<"$out"; then
	# The diagnostic must name the file and the position and NOTHING else. A
	# regression to printing the matching line would defeat the whole guard.
	if grep -qF "$tok" <<<"$out"; then
		FIXTURE_ELAPSED_SECONDS=$elapsed
		report no "secret scan is value-free" "the diagnostic printed the token itself" "$out"
	else
		FIXTURE_ELAPSED_SECONDS=$elapsed
		report ok "secret scan is value-free"
	fi
	FIXTURE_ELAPSED_SECONDS=$elapsed
	report ok "secret-shaped string is caught"
else
	FIXTURE_ELAPSED_SECONDS=$elapsed
	report no "secret-shaped string is caught" "not flagged" "$out"
	FIXTURE_ELAPSED_SECONDS=$elapsed
	report no "secret scan is value-free" "(not reached)"
fi

# The ladder's own scratch directory could not be created. Every rung that writes there then
# writes to a path built from the empty string, its reads find nothing, and the citation and
# secret rungs printed `ok` over the defects planted below and the ladder exited 0 (AMH ledger
# row DD072). The shim fails ONLY the first `mktemp` of the run, which is the ladder's own: with
# every call failing, unrelated rungs go red and a fixture built that way passes against the
# broken ladder. The plants are what make exit 0 a false pass rather than a clean tree.
d=$(mk scratch_mktemp_fails)
printf 'key = %s\n' "$(akia_token)" >"$d/scripts/deploy.sh"
printf '# see D-099\n' >"$d/scripts/thing.sh"
shim=$WORK/mktemp_first_fails
mkdir -p "$shim"
real_mktemp=$(command -v mktemp)
{
	printf '#!/usr/bin/env bash\n'
	printf 'if [ ! -e %q ]; then : >%q; printf "mktemp: simulated failure\\n" >&2; exit 1; fi\n' \
		"$shim/tripped" "$shim/tripped"
	printf 'exec %q "$@"\n' "$real_mktemp"
} >"$shim/mktemp"
chmod +x "$shim/mktemp"
out=$(cd "$d" && PATH="$shim:$PATH" CI=1 scripts/ladder.sh --guards-only 2>&1)
rc=$?
if [ ! -e "$shim/tripped" ]; then
	report no "a ladder with no scratch directory checked NOTHING and says so" \
		"the shim never ran, so nothing failed" "$out"
elif [ "$rc" -ne 1 ]; then
	report no "a ladder with no scratch directory checked NOTHING and says so" \
		"expected exit 1, got $rc" "$out"
elif ! grep -qF "checked NOTHING" <<<"$out"; then
	report no "a ladder with no scratch directory checked NOTHING and says so" \
		"exit 1, but the output never says the run checked nothing" "$out"
else
	report ok "a ladder with no scratch directory checked NOTHING and says so"
fi

# A CRLF worktree under a `sed` that is not byte-transparent — which is a stock Windows
# checkout, not an exotic one: Git for Windows sets `core.autocrlf=true` in its system config
# at install time, and the MSYS2 sed it ships rewrites CRLF to LF even for a script that
# matches nothing. The scan is a redact-then-`cmp` against the raw file, so every text file in
# the tree differed from its own filtered stream and was reported as a credential — 529 of
# them, the harness's own shipped scripts included (AMH ledger row DC030).
#
# The shim is what makes the case exist at all: on a platform whose sed IS transparent there is
# nothing to reproduce, and this fixture would pass against the broken ladder. It stands in for
# the MSYS2 build — real sed, CR removed — and it goes on PATH for the whole ladder run,
# because that is the situation being reproduced: on Windows every sed in the run is that one.
sed_shim() { # <name> <post-filter command> -> prints a PATH directory holding that sed
	local dir=$WORK/sed_shim_$1 real
	real=$(command -v sed) || return 1
	mkdir -p "$dir"
	{
		printf '#!/usr/bin/env bash\n'
		# pipefail, so a genuinely failing sed still reports as one: without it the shim
		# returns the post-filter's status and a broken sed inside a fixture reads as
		# success.
		printf 'set -o pipefail\n'
		printf '%q "$@" | %s\n' "$real" "$2"
	} >"$dir/sed"
	chmod +x "$dir/sed"
	printf '%s' "$dir"
}

# A shim that returns nothing leaves `PATH=":$PATH"`, whose empty element is the CURRENT
# DIRECTORY — a fixture that then runs whatever happens to be named `sed` in a fixture repo.
# The suite runs without `set -e`, so this would not abort: it would quietly test something
# else. Checked rather than assumed.
require_shim() { # <name> <dir>
	[ -n "$2" ] && [ -x "$2/sed" ] && return 0
	report no "$1" "could not build a sed shim — no sed on PATH?"
	return 1
}

d=$(mk_unmodified secret_crlf)
printf 'ordinary notes, no credentials here\r\nsecond line\r\n' >"$d/notes.txt"
SHIM_SED=$(sed_shim crlf "tr -d '\\r'")
require_shim "a CRLF file under a non-transparent sed is not a credential" "$SHIM_SED" || SHIM_SED=/nonexistent
started=$SECONDS
out=$(cd "$d" && PATH="$SHIM_SED:$PATH" CI=1 bash scripts/ladder.sh --guards-only 2>&1)
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
if [ "$rc" -ne 0 ]; then
	report no "a CRLF file under a non-transparent sed is not a credential" "expected exit 0, got $rc" "$out"
elif ! grep -qF "   ok    no credential-shaped strings" <<<"$out"; then
	# The verdict word is part of the assertion: a scan that silently checked nothing would
	# satisfy a bare "not flagged" test, and this rung's whole failure mode is a green that
	# was never earned.
	report no "a CRLF file under a non-transparent sed is not a credential" \
		"the scan did not report a clean tree" "$out"
else
	report ok "a CRLF file under a non-transparent sed is not a credential"
fi

# The other end of the same subtraction, and the one that decides whether it is safe: a
# platform whose `sed` TRUNCATES. The filter's stream and the baseline's are both cut off in
# the same place, so they agree — and a scan that trusted the agreement would print a green
# over bytes it never read, with a live credential sitting crossing the cut. The baseline has to
# earn its place as the file's stand-in, which is why the rung compares it against the file
# itself (apart from carriage returns) before subtracting anything.
#
# The credential is planted PAST the truncation point on purpose: a fixture that plants it
# before would be satisfied by the ordinary finding and could not tell the two verdicts apart.
d=$(mk_unmodified secret_truncating_sed)
{
	printf 'line one\nline two\n'
	printf 'key = %s\n' "$(akia_token)"
} >"$d/secrets.txt"
SHIM_SED=$(sed_shim truncate 'head -2')
require_shim "a truncating sed makes the scan refuse rather than report clean" "$SHIM_SED" || SHIM_SED=/nonexistent
started=$SECONDS
out=$(cd "$d" && PATH="$SHIM_SED:$PATH" CI=1 bash scripts/ladder.sh --guards-only 2>&1)
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
if [ "$rc" -eq 0 ]; then
	report no "a truncating sed makes the scan refuse rather than report clean" \
		"the ladder stayed green over a file the filter never read to the end" "$out"
elif ! grep -qF "did not reproduce" <<<"$out"; then
	report no "a truncating sed makes the scan refuse rather than report clean" \
		"it failed for some other reason than the unreadable baseline" "$out"
else
	report ok "a truncating sed makes the scan refuse rather than report clean"
fi

# ...and the control the fix itself now depends on. The scan subtracts `redact.sh --baseline`
# from `redact.sh`, so a redact.sh without that mode leaves it comparing against nothing at
# all. It must refuse to scan and say so, not report the tree clean: "I did not manage to
# look" is the one verdict this rung may never render as a pass (AMH ledger row DC002).
d=$(mk secret_no_baseline)
sed_in_place 's/^--baseline)/--baseline-removed)/' "$d/scripts/redact.sh"
expect_fail "a redact.sh with no --baseline mode makes the scan refuse rather than pass" "$d" \
	"has no working --baseline mode"

# A broken filter that passes the canary through and then prints a long tail. The control
# piped it into `grep -qF` under `pipefail`: grep matched the first line and exited, the filter
# took EPIPE, and the failed pipeline read as "redacted" — every run, the tail being far past a
# pipe buffer (AMH ledger row DD110). The message pins WHICH control refused.
d=$(mk secret_canary_long_tail)
printf '#!/usr/bin/env bash\ncat\nyes "a broken filter appends this line" | head -n 30000\n' >"$d/scripts/redact.sh"
expect_fail "a pass-through filter with a long tail fails the redaction control" "$d" \
	"did not redact a generated test token"

# A file name with a space: the file list must be NUL-separated, or the scan
# silently skips it — a hole that looks exactly like a pass.
d=$(mk secret_spacey)
tok=$(akia_token)
printf 'key = %s\n' "$tok" >"$d/scripts/deploy notes.sh"
expect_fail "a secret in a file name with a space is still caught" "$d" "credential-shaped"

# A file the scan cannot read. grep's "could not read" and "binary or empty" were one
# `continue`, so a credential in a file nobody could read sat behind the section's `ok` (AMH
# ledger row DD148). A tracked one fails; an untracked one is named, as the path guard does. A
# host where mode 000 still reads (root) cannot run either case, and says so.
d=$(mk secret_unreadable_tracked)
printf 'key = %s\n' "$(akia_token)" >"$d/notes.txt"
(cd "$d" && git add notes.txt && git commit -qm "a planted string")
chmod 000 "$d/notes.txt"
if [ -r "$d/notes.txt" ]; then
	report skip "a tracked file the secret scan cannot read fails (mode 000 is readable on this host)"
else
	expect_fail "a tracked file the secret scan cannot read fails" "$d" \
		"could not read notes.txt — the secret scan checked it for NOTHING"
fi
chmod 600 "$d/notes.txt"

# Off git no index tells tracked from untracked, so every listed file is the tree.
d=$(mk secret_unreadable_no_git)
rm -rf "$d/.git"
printf 'key = %s\n' "$(akia_token)" >"$d/notes.txt"
chmod 000 "$d/notes.txt"
if [ -r "$d/notes.txt" ]; then
	report skip "off git, a file the secret scan cannot read fails (mode 000 is readable on this host)"
else
	expect_fail "off git, a file the secret scan cannot read fails" "$d" \
		"could not read ./notes.txt — the secret scan checked it for NOTHING"
fi
chmod 600 "$d/notes.txt"

# Named in a `skip`, and the `ok` beside it claims only the files it read.
d=$(mk secret_unreadable_untracked)
printf 'key = %s\n' "$(akia_token)" >"$d/notes.txt"
chmod 000 "$d/notes.txt"
name="an untracked file the secret scan cannot read is named, and the ok claims only what it read"
if [ -r "$d/notes.txt" ]; then
	report skip "$name (mode 000 is readable on this host)"
else
	started=$SECONDS
	out=$(run "$d")
	rc=$?
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	if [ "$rc" -eq 0 ] &&
		grep -qF "   skip  1 untracked file(s) could not be read and were not scanned: notes.txt" <<<"$out" &&
		grep -qF "   ok    no credential-shaped strings in the tracked or untracked text files it could read" <<<"$out"; then
		report ok "$name"
	else
		report no "$name" "expected exit 0, the skip line and the qualified ok; got exit $rc" "$out"
	fi
fi
chmod 600 "$d/notes.txt"

# --- Claude adapter: AMH hooks pin their shell
# The fixture adapter is written here, in the shipped layout, rather than copied: an adopter
# running this suite has no harness checkout to copy from. It carries one hook of the adopter's
# OWN, unpinned, which the rung must not judge.
write_claude_settings() { # <fixture-dir>
	mkdir -p "$1/.claude"
	cat >"$1/.claude/settings.json" <<-'JSON'
		{
		  "$comment": "fixture adapter; scripts/command-guard.sh is named here and is not a hook",
		  "permissions": { "allow": ["Bash(scripts/command-guard.sh:*)"] },
		  "hooks": {
		    "PostToolUse": [
		      { "matcher": "*", "hooks": [
		        {
		          "type": "command",
		          "shell": "bash",
		          "command": "bash \"${CLAUDE_PROJECT_DIR}\"/scripts/redact-tool-output.sh"
		        }
		      ] }
		    ],
		    "SessionStart": [
		      { "hooks": [
		        {
		          "type": "command",
		          "shell": "bash",
		          "command": "bash \"${CLAUDE_PROJECT_DIR}\"/scripts/session-start.sh"
		        },
		        {
		          "type": "command",
		          "command": "echo my own hook"
		        }
		      ] }
		    ],
		    "PreToolUse": [
		      { "matcher": "Bash|PowerShell", "hooks": [
		        {
		          "type": "command",
		          "shell": "bash",
		          "command": "bash \"${CLAUDE_PROJECT_DIR}\"/scripts/command-guard.sh",
		          "onFailure": "block"
		        }
		      ] },
		      { "matcher": "Task", "hooks": [
		        {
		          "type": "command",
		          "shell": "bash",
		          "command": "bash \"${CLAUDE_PROJECT_DIR}\"/scripts/command-guard.sh --pre-task",
		          "onFailure": "block"
		        }
		      ] }
		    ]
		  }
		}
	JSON
}

# No adapter file is the common case for a repository on another agent, and it costs nothing.
d=$(mk claude_absent)
expect_pass_saying "no Claude settings file skips the hook-shell rung" "$d" \
	"   skip  .claude/settings.json is absent"

# The pinned baseline: four AMH hooks counted, the adopter's own unpinned hook not judged, and
# a script named in a comment and a permission rule not mistaken for a hook.
d=$(mk claude_pinned)
write_claude_settings "$d"
expect_pass_saying "four pinned AMH hooks pass and the adopter's own hook is not judged" "$d" \
	'   ok    4 AMH hook(s) in .claude/settings.json carry "shell": "bash"'

# The hand step undone on one entry — the state an upgrade that skipped it leaves behind.
d=$(mk claude_unpinned)
write_claude_settings "$d"
awk '/"shell": "bash"/ && !done { done = 1; next } { print }' "$d/.claude/settings.json" >"$d/s" &&
	mv "$d/s" "$d/.claude/settings.json"
expect_fail "an AMH hook without the shell pin fails" "$d" "1 of 4 AMH hook(s) do not carry"
# ...and a failing rung prints no `ok` beside its failure.
out=$(run "$d")
if grep -qF '   ok    4 AMH hook(s)' <<<"$out"; then
	report no "a failing hook-shell rung prints no ok line" "the ok line printed beside the failure" "$out"
else
	report ok "a failing hook-shell rung prints no ok line"
fi

# The script is found by its file name, so a path spelled another way is still an AMH hook.
d=$(mk claude_respelled)
write_claude_settings "$d"
awk '/"shell": "bash"/ && !done { done = 1; next } { print }' "$d/.claude/settings.json" |
	sed 's#/scripts/redact-tool-output#/scripts//redact-tool-output#' >"$d/s" &&
	mv "$d/s" "$d/.claude/settings.json"
expect_fail "an unpinned AMH hook with a respelled path still fails" "$d" "1 of 4 AMH hook(s) do not carry"

# A value that is not exactly `bash` is not the pin; to the host it drops the entry outright.
d=$(mk claude_near_value)
write_claude_settings "$d"
sed_in_place 's/"shell": "bash",/"shell": "bash ",/' "$d/.claude/settings.json"
expect_fail "a shell value that is only nearly bash fails" "$d" "4 of 4 AMH hook(s) do not carry"

# A key is a key only after `{` or `,`: a string ending in an escaped `"shell` is not one.
d=$(mk claude_spoofed_key)
write_claude_settings "$d"
sed_in_place 's/"shell": "bash",/"x \\"shell": "bash",/' "$d/.claude/settings.json"
expect_fail "a key spelled inside another key's string is not the pin" "$d" "4 of 4 AMH hook(s) do not carry"

# A misspelled key leaves the entry unpinned, which is what Claude Code does with it too.
d=$(mk claude_misspelled)
write_claude_settings "$d"
sed_in_place 's/"shell": "bash"/"shel": "bash"/' "$d/.claude/settings.json"
expect_fail "a misspelled shell key is read as no pin" "$d" "4 of 4 AMH hook(s) do not carry"

# JSON keeps the LAST of two equal keys, so a later non-bash value is the one in force.
d=$(mk claude_duplicate)
write_claude_settings "$d"
sed_in_place 's/"shell": "bash",/"shell": "bash", "shell": "powershell",/' "$d/.claude/settings.json"
expect_fail "a later duplicate shell key overrides the pin" "$d" "4 of 4 AMH hook(s) do not carry"

# The same file minified: layout is not what the rung reads.
d=$(mk claude_minified)
write_claude_settings "$d"
tr -d '\n\t' <"$d/.claude/settings.json" | sed 's/  */ /g; s/": /":/g; s/, /,/g; s/{ /{/g' >"$d/s" &&
	mv "$d/s" "$d/.claude/settings.json"
expect_pass_saying "a minified adapter is read the same as the shipped layout" "$d" \
	'   ok    4 AMH hook(s) in .claude/settings.json carry "shell": "bash"'

# An AMH command the entry reader cannot reach is UNVERIFIED, never passed.
d=$(mk claude_unreadable)
write_claude_settings "$d"
sed_in_place 's/"onFailure": "block"/"onFailure": "block", "extra": {}/' "$d/.claude/settings.json"
expect_warn "an AMH hook in an entry the rung cannot read flat is reported unverified" "$d" \
	"2 of 4 AMH hook command(s) are not in a flat"

# A settings file that holds no AMH hook at all checked nothing, and says so.
d=$(mk claude_no_hooks)
mkdir -p "$d/.claude"
printf '{ "permissions": { "allow": [] } }\n' >"$d/.claude/settings.json"
expect_warn "a settings file with no AMH hook warns that it checked nothing" "$d" \
	"names no AMH hook script"

# --- repo-local guard extension point
d=$(mk guard_ok)
printf '#!/usr/bin/env bash\nexit 0\n' >"$d/scripts/guards/fine.sh"
expect_pass "a passing repo-local guard passes" "$d"

d=$(mk guard_bad)
printf '#!/usr/bin/env bash\necho "domain rule violated"\nexit 1\n' >"$d/scripts/guards/bad.sh"
expect_fail "a failing repo-local guard fails the ladder" "$d" "domain rule violated"

# The third verdict: exit 2 with a leading WARN marker is a warning, not a failure. It is
# for a rule that is usually right and occasionally, legitimately, wrong — the case where
# failing closed teaches the adopter to delete the guard instead of reading it.
d=$(mk guard_warn)
printf '#!/usr/bin/env bash\necho "WARN domain rule bent"\nexit 2\n' >"$d/scripts/guards/soft.sh"
expect_warn "a repo-local guard can warn instead of failing" "$d" "domain rule bent"

# ...and the marker is what separates a warning from a broken guard, because bash exits 2
# on a syntax error too. Without the marker requirement this fixture's guard — which cannot
# even parse — would report as a mild opinion and the ladder would stay green.
d=$(mk guard_warn_unmarked)
printf '#!/usr/bin/env bash\nif then fi\n' >"$d/scripts/guards/broken.sh"
expect_fail "a guard that exits 2 without the marker is a failure, not a warning" "$d" \
	"without the leading WARN marker"

# A warning longer than one line must not reach the transcript at column zero. The ladder's
# own verdict vocabulary lives there, so an unindented continuation lets a guard's output
# render as the ladder's — `   ok    ...` inside a warning would read as a passing rung.
d=$(mk guard_warn_multiline)
printf '#!/usr/bin/env bash\nprintf "WARN first line\\n   ok    injected verdict\\n"\nexit 2\n' \
	>"$d/scripts/guards/chatty.sh"
out=$(run "$d")
rc=$?
if [ "$rc" -ne 0 ]; then
	report no "a multi-line warning cannot forge a ladder verdict line" "expected exit 0, got $rc" "$out"
elif ! grep -q '^   WARN  chatty.sh — first line$' <<<"$out"; then
	report no "a multi-line warning cannot forge a ladder verdict line" "the warn line was not the guard's first line" "$out"
elif grep -q '^   ok    injected verdict$' <<<"$out"; then
	report no "a multi-line warning cannot forge a ladder verdict line" "the continuation printed at column zero" "$out"
elif ! grep -q '^            ok    injected verdict$' <<<"$out"; then
	report no "a multi-line warning cannot forge a ladder verdict line" "the continuation was dropped entirely" "$out"
else
	report ok "a multi-line warning cannot forge a ladder verdict line"
fi

# The marker is checked at the START of the output, not anywhere in it: a guard whose
# failure text happens to quote the word must still fail.
d=$(mk guard_warn_late_marker)
printf '#!/usr/bin/env bash\necho "rule violated, and no WARN applies"\nexit 2\n' >"$d/scripts/guards/late.sh"
expect_fail "the WARN marker counts only as the first thing printed" "$d" \
	"without the leading WARN marker"

# An extension point with nothing plugged into it. `rm -rf scripts/guards` used to leave
# this rung printing NOTHING AT ALL — no header, no line, no count — and the ladder green,
# which is indistinguishable from a set of guards that all passed. It stays a skip rather
# than a failure: an adopter who has earned no repo-local guards yet is not in error. What
# was wrong was the silence.
d=$(mk guard_dir_absent)
rm -rf "$d/scripts/guards"
expect_pass_saying "an absent scripts/guards says so instead of printing nothing" "$d" \
	"   skip  scripts/guards (directory absent) — 0 repo-local guard(s) ran"
# The section HEADER separately: it used to be printed only on finding a guard, so an
# empty extension point produced no header either and the rung vanished from the
# transcript entirely. Deleting the header alone leaves every other assertion green.
expect_pass_saying "the rung appears in the transcript even with nothing to run" "$d" \
	"▸ Repo-local guards"

# The directory present and empty is the same hole by another route: the loop found no
# file, so nothing was printed there either.
d=$(mk guard_dir_empty)
expect_pass_saying "an empty scripts/guards says so too" "$d" \
	"   skip  scripts/guards holds no *.sh — 0 repo-local guard(s) ran"

# Matched by the glob but not runnable — a broken symlink, or a directory named `x.sh`.
# `[ -f ]` alone dropped these silently and the count line then claimed the directory
# held no *.sh at all, which is not silence but an affirmative false.
d=$(mk guard_unrunnable)
mkdir -p "$d/scripts/guards/adirectory.sh"
if need_symlink "an entry that is not a runnable file is named, not dropped" ../../nowhere "$d/scripts/guards/dangling.sh"; then
	expect_pass_saying "an entry that is not a runnable file is named, not dropped" "$d" \
		"   skip  dangling.sh is not a regular file — NOT run"
fi
# The directory needs no symlink, so it is named on every host.
expect_pass_saying "a directory matched as *.sh is named, not dropped" "$d" \
	"   skip  adirectory.sh is not a regular file — NOT run"
expect_pass_saying "...and the count says nothing ran rather than nothing matched" "$d" \
	"   skip  nothing in scripts/guards was runnable — 0 repo-local guard(s) ran"

# ...and the count must be a count, not a constant. Two guards, and the line must say two:
# a rung that reports how much work it did is only worth reading if the number moves.
d=$(mk guard_count)
printf '#!/usr/bin/env bash\nexit 0\n' >"$d/scripts/guards/one.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$d/scripts/guards/two.sh"
expect_pass_saying "the rung reports how many guards actually ran" "$d" \
	"   ok    2 repo-local guard(s) ran"

# --- session-start.sh: the toolchain bootstrap's three silent skips
# None of these is reachable through the ladder — session-start.sh is the boot sequence,
# not a guard — so they get their own runner. All three used to produce output identical
# to a machine that is simply not remote.
#
# A bootstrap that ANNOUNCES ITSELF is what every case below turns on: the fixture writes
# one that prints a marker, so "did the bootstrap run" is a question about the transcript
# rather than about a side effect.
mk_bootstrap() { # mk_bootstrap <dir> <exit-code>
	printf '#!/usr/bin/env bash\nprintf "BOOTSTRAP RAN\\n"\nexit %s\n' "$2" >"$1/scripts/bootstrap.sh"
	chmod +x "$1/scripts/bootstrap.sh"
}

# `AMH-REMOTE` is a plausible thing to write in amh.conf — it matches the project's own
# naming — and `${!REMOTE_FLAG}` on it is a bad substitution: stderr, exit 0, no bootstrap,
# no word about it. amh.conf documents the flag as free-form, so nothing was stopping it.
d=$(mk ss_flag_invalid)
sed_in_place 's/^REMOTE_FLAG=.*/REMOTE_FLAG=AMH-REMOTE/' "$d/amh.conf"
mk_bootstrap "$d" 0
out=$(cd "$d" && env AMH_REMOTE=1 bash scripts/session-start.sh 2>&1)
# The whole banner, ⚠ and verdict word included — the fixture is asserting how LOUD the
# line is, so grepping a fragment of its middle would leave the loudness untested.
if grep -qF "· ⚠ REMOTE_FLAG 'AMH-REMOTE' is not a valid shell variable name — toolchain bootstrap SKIPPED" <<<"$out"; then
	report ok "an invalid REMOTE_FLAG is announced, not swallowed"
else
	report no "an invalid REMOTE_FLAG is announced, not swallowed" "no banner" "$out"
fi
# ...and it must actually have SKIPPED. The banner and the bootstrap running anyway would
# have satisfied the assertion above, which is why the fixture's bootstrap announces
# itself: the claim under test is a claim about what did not happen.
if grep -qF "BOOTSTRAP RAN" <<<"$out"; then
	report no "an invalid REMOTE_FLAG really does skip the bootstrap" "it ran anyway" "$out"
else
	report ok "an invalid REMOTE_FLAG really does skip the bootstrap"
fi
# ...and it must still be a WARNING. A boot hook that refuses to let the session start
# over a malformed config value is worse than the silent skip it replaces.
if (cd "$d" && env AMH_REMOTE=1 bash scripts/session-start.sh >/dev/null 2>&1); then
	report ok "an invalid REMOTE_FLAG is not fatal"
else
	report no "an invalid REMOTE_FLAG is not fatal" "session-start exited non-zero"
fi

# The exec bit must have no vote. This is D-019's shape in the file that boots everything:
# a bootstrap arriving 0644 from an archive extraction vanished without a line.
d=$(mk ss_bootstrap_noexec)
mk_bootstrap "$d" 0
chmod -x "$d/scripts/bootstrap.sh"
out=$(cd "$d" && env AMH_REMOTE=1 bash scripts/session-start.sh 2>&1)
if grep -qF "BOOTSTRAP RAN" <<<"$out"; then
	report ok "a non-executable bootstrap still runs"
else
	report no "a non-executable bootstrap still runs" "the bootstrap did not run" "$out"
fi

# A failing bootstrap is reported and the session continues — the property the bootstrap's
# own loud-but-non-fatal design depends on, asserted at the caller where it actually holds.
d=$(mk ss_bootstrap_fails)
mk_bootstrap "$d" 1
out=$(cd "$d" && env AMH_REMOTE=1 bash scripts/session-start.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && grep -qF "bootstrap reported a problem" <<<"$out"; then
	report ok "a failing bootstrap warns without killing the session"
else
	report no "a failing bootstrap warns without killing the session" "rc=$rc" "$out"
fi

# The flag set, and nothing to run. Legitimate — an adopter may have no toolchain to
# install — but a remote session skipping a configured step deserves its one line.
d=$(mk ss_bootstrap_absent)
out=$(cd "$d" && env AMH_REMOTE=1 bash scripts/session-start.sh 2>&1)
if grep -qF "does not exist"  <<<"$out"&& grep -qF "SKIPPED" <<<"$out"; then
	report ok "a missing bootstrap under the remote flag says so"
else
	report no "a missing bootstrap under the remote flag says so" "no line about it" "$out"
fi

# The negative control, and the reason the cases above are not just asserting that
# session-start.sh prints a lot: with the flag UNSET the bootstrap must not run at all.
d=$(mk ss_not_remote)
mk_bootstrap "$d" 0
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "BOOTSTRAP RAN" <<<"$out"; then
	report no "a local session does not run the bootstrap" "it ran anyway" "$out"
else
	report ok "a local session does not run the bootstrap"
fi

# Starting a new session rearms the broad `.env` advisory. Without this cleanup,
# the first warning in one container lifetime spends the advisory for later sessions
# in the same repo, which contradicts the diagnostic's session-local promise.
d=$(mk ss_rearms_dotenv_advisory)
out=$(cd "$d" && scripts/command-guard.sh --command 'python3 -c "open('"'"'.env'"'"')"' 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF "This command mentions \`.env\`" <<<"$out"; then
	report ok "the first .env command gets the advisory"
else
	report no "the first .env command gets the advisory" "rc=$rc" "$out"
fi
if (cd "$d" && scripts/command-guard.sh --command 'python3 -c "open('"'"'.env'"'"')"' >/dev/null 2>&1); then
	report ok "the second interpreter .env command reaches normal rails"
else
	report no "the second interpreter .env command reaches normal rails" "it was still blocked"
fi
(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
out=$(cd "$d" && scripts/command-guard.sh --command 'python3 -c "open('"'"'.env'"'"')"' 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF "This command mentions \`.env\`" <<<"$out"; then
	report ok "session-start rearms the one-time .env advisory"
else
	report no "session-start rearms the one-time .env advisory" "rc=$rc" "$out"
fi

# Every category of one-time advisory rearms, not just the one the reset was written for.
# The destructive-command advisory makes the same session-local promise as the `.env` one,
# and for as long as the bootstrap named a single category literally it kept that promise
# only for `.env`: a container's first `rm -rf` spent the advisory for every later session.
d=$(mk ss_rearms_destructive_advisory)
out=$(cd "$d" && scripts/command-guard.sh --command 'rm -rf tmp/build' 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF "This destructive filesystem command" <<<"$out"; then
	report ok "the first destructive command gets the advisory"
else
	report no "the first destructive command gets the advisory" "rc=$rc" "$out"
fi
if (cd "$d" && scripts/command-guard.sh --command 'rm -rf tmp/build' >/dev/null 2>&1); then
	report ok "the second destructive command reaches normal rails"
else
	report no "the second destructive command reaches normal rails" "it was still blocked"
fi
(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
out=$(cd "$d" && scripts/command-guard.sh --command 'rm -rf tmp/build' 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF "This destructive filesystem command" <<<"$out"; then
	report ok "session-start rearms the one-time destructive advisory"
else
	report no "session-start rearms the one-time destructive advisory" "rc=$rc" "$out"
fi

# The markers live under TMPDIR when it is set, and the bootstrap clears them there. A host
# sandbox can leave /tmp read-only while TMPDIR stays writable, and a marker that cannot be written
# makes the advisory fire on every attempt, a rerun never clearing it (AMH ledger rows DD093,
# DD097).
d=$(mk ss_advisory_marker_under_tmpdir)
td="$WORK/ss_tmpdir_markers"
mkdir -p "$td"
out=$(cd "$d" && TMPDIR="$td" scripts/command-guard.sh --command 'rm -rf tmp/build' 2>&1)
rc=$?
n=$(find "$td" -maxdepth 1 -name 'amh-command-guard-*-advisory-*' | wc -l | tr -d ' ')
slug=$(cd "$d" && pwd)
slug=${slug//\//_}
slug=${slug// /_}
marker_name="amh-command-guard-destructive-advisory-${UID:-unknown}-$slug"
if [ "$rc" -eq 2 ] && [ "$n" -ge 1 ] && [ ! -e "/tmp/$marker_name" ]; then
	report ok "the advisory marker is written under TMPDIR, and not under /tmp"
else
	report no "the advisory marker is written under TMPDIR, and not under /tmp" "rc=$rc, markers under TMPDIR: $n, under /tmp: $([ -e "/tmp/$marker_name" ] && echo 1 || echo 0)" "$out"
fi
# The clearing half plants its own marker, named as the guard names one, so it cannot pass on a
# directory that was empty all along.
planted="$td/$marker_name"
: >"$planted"
(cd "$d" && TMPDIR="$td" env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
if [ ! -e "$planted" ]; then
	report ok "session-start clears the markers under TMPDIR"
else
	report no "session-start clears the markers under TMPDIR" "the planted marker is still there"
fi
# A marker the bootstrap cannot remove is a spent advisory the next session inherits, so it is
# reported, naming the directory by its role and printing neither the marker, whose name embeds
# the repository's path (AMH ledger row DD097), nor TMPDIR's value; the boot still exits 0. A directory planted under the marker's name
# is what `rm -f` cannot remove whoever runs it, root included, where an unwritable directory
# would not stop root.
mkdir -p "$planted"
out=$(cd "$d" && TMPDIR="$td" env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ -e "$planted" ] &&
	grep -qF "could not clear the command guard's one-time advisory state under TMPDIR" <<<"$out" &&
	! grep -qF "state under /tmp" <<<"$out" &&
	! grep -qF "$marker_name" <<<"$out" && ! grep -qF "$slug" <<<"$out" && ! grep -qF "$td" <<<"$out"; then
	report ok "session-start reports a marker it cannot clear, by its directory's role, and still exits 0"
else
	report no "session-start reports a marker it cannot clear, by its directory's role, and still exits 0" "rc=$rc" "$out"
fi
rmdir -- "$planted"

# The two fixtures below need a writable /tmp, the fallback they test; under a sandbox that
# leaves /tmp read-only they are reported as skipped, by name, rather than passed.
if [ -w /tmp ]; then
	# A TMPDIR that is missing or unwritable falls back to /tmp, so the advisory stays one-time: a
	# marker the guard cannot write would make it fire on every attempt.
	d=$(mk ss_advisory_tmpdir_missing)
	# The first attempt alone cannot tell the fallback from its failure, since an unwritable marker
	# fires too (AMH ledger row DD097): the rerun must pass, and nothing may say the write failed.
	out=$(cd "$d" && TMPDIR="$WORK/no/such/dir" scripts/command-guard.sh --command 'rm -rf tmp/build' 2>&1)
	rc=$?
	out2=$(cd "$d" && TMPDIR="$WORK/no/such/dir" scripts/command-guard.sh --command 'rm -rf tmp/build' 2>&1)
	rc2=$?
	if [ "$rc" -eq 2 ] && grep -qF "This destructive filesystem command" <<<"$out" &&
		[ "$rc2" -eq 0 ] && ! grep -qF "could not write the marker" <<<"$out$out2"; then
		report ok "a missing TMPDIR still gets the advisory, once"
	else
		report no "a missing TMPDIR still gets the advisory, once" "rc=$rc rerun rc=$rc2" "$out" "$out2"
	fi
	(cd "$d" && env -u TMPDIR -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)

	# A hook outside a host sandbox may see no TMPDIR while the bootstrap or the ladder inside it sees
	# one, so the readers look in /tmp as well as in TMPDIR: a marker the hook wrote under /tmp is
	# reported and cleared from a process that has TMPDIR set.
	d=$(mk ss_advisory_tmp_seen_from_tmpdir)
	(cd "$d" && env -u TMPDIR scripts/command-guard.sh --command 'rm -rf tmp/build' >/dev/null 2>&1)
	out=$(cd "$d" && TMPDIR="$td" scripts/command-guard.sh --advisory-report 2>&1)
	if grep -qF 'tmp/build' <<<"$out"; then
		report ok "a marker under /tmp is reported from a process with TMPDIR set"
	else
		report no "a marker under /tmp is reported from a process with TMPDIR set" "report was: [$out]"
	fi
	slug=$(cd "$d" && pwd)
	slug=${slug//\//_}
	slug=${slug// /_}
	(cd "$d" && TMPDIR="$td" env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
	if [ ! -e "/tmp/amh-command-guard-destructive-advisory-${UID:-unknown}-$slug" ]; then
		report ok "session-start with TMPDIR set clears a marker under /tmp"
	else
		report no "session-start with TMPDIR set clears a marker under /tmp" "the /tmp marker is still there"
		(cd "$d" && env -u TMPDIR -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
	fi
else
	for f in "a missing TMPDIR still gets the advisory, once" \
		"a marker under /tmp is reported from a process with TMPDIR set" \
		"session-start with TMPDIR set clears a marker under /tmp"; do
		report skip "$f (/tmp is not writable here)"
	done
fi

# The `.resumed` sibling rearms too. The bootstrap's pattern stopped at the slug, so it deleted
# the advisory state and left the ledger of what a session went ahead with — and both reports
# built on that file then spanned every session sharing the container. Hook mode is required:
# the guard writes `.resumed` only on the hook path, so a `--command` fixture cannot see this.
#
# Both directions matter and are separately silent. (a) `--advisory-report` must NAME a deletion
# abandoned in the new session even when the same text was resumed in the old one — with the
# stale sibling in place it printed nothing at all, which reads exactly like compliance.
# (b) `--spawn-report` must count only this session's spawns.
d=$(mk ss_rearms_resumed_sibling)
hook_cmd() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1"; }
(cd "$d" && hook_cmd 'rm -rf tmp/build' | scripts/command-guard.sh >/dev/null 2>&1)
(cd "$d" && hook_cmd 'rm -rf tmp/build' | scripts/command-guard.sh >/dev/null 2>&1) # resumed
(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
(cd "$d" && hook_cmd 'rm -rf tmp/build' | scripts/command-guard.sh >/dev/null 2>&1) # advised, abandoned
out=$(cd "$d" && scripts/command-guard.sh --advisory-report 2>&1)
if grep -qF 'tmp/build' <<<"$out"; then
	report ok "an advisory abandoned after the bootstrap is reported, not hidden by the old session"
else
	report no "an advisory abandoned after the bootstrap is reported, not hidden by the old session" "report was: [$out]"
fi

d=$(mk ss_rearms_spawn_count)
(cd "$d" && printf '{"tool_name":"Task","tool_input":{}}' | scripts/command-guard.sh --pre-task >/dev/null 2>&1)
(cd "$d" && printf '{"tool_name":"Task","tool_input":{}}' | scripts/command-guard.sh --pre-task >/dev/null 2>&1) # proceeds
before=$(cd "$d" && scripts/command-guard.sh --spawn-report 2>/dev/null)
(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
after=$(cd "$d" && scripts/command-guard.sh --spawn-report 2>/dev/null)
if [ -n "$before" ] && [ -z "$after" ]; then
	report ok "the spawn count is session-scoped: recorded before the bootstrap, gone after"
else
	report no "the spawn count is session-scoped: recorded before the bootstrap, gone after" "before=[$before] after=[$after]"
fi

# The rearm expands a pattern, and amh.conf is sourced before it runs — so an adopter's
# `set -f` (or a GLOBIGNORE covering /tmp) would leave the pattern unexpanded and `rm -f`
# would swallow the literal without a word. A rail switched off in silence by a config key
# nobody connected to it is the same class of defect as the single-category reset itself.
d=$(mk ss_rearms_advisory_under_noglob)
printf 'set -f\n' >>"$d/amh.conf"
(cd "$d" && scripts/command-guard.sh --command 'rm -rf tmp/build' >/dev/null 2>&1)
(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh >/dev/null 2>&1)
out=$(cd "$d" && scripts/command-guard.sh --command 'rm -rf tmp/build' 2>&1)
rc=$?
if [ "$rc" -eq 2 ] && grep -qF "This destructive filesystem command" <<<"$out"; then
	report ok "the rearm survives a noglob amh.conf"
else
	report no "the rearm survives a noglob amh.conf" "rc=$rc" "$out"
fi

# --- the advisory state's edges: four defects, each silent in its own direction
# (a) Only a regular file is a spent marker. A directory at the `.env` or key-material marker's
# path counted as one, so those advisories never fired again; it is state the guard cannot use,
# and it fires as an unwritable marker does (AMH ledger row DD097). So does a dangling symlink,
# which the write would otherwise follow to create a marker somewhere else. Needs no /tmp. The
# directories must exist first: a marker that cannot be written prints the same sentence.
d=$(mk cg_advisory_marker_not_a_file)
mkdir -p "$d/state.dotenv" "$d/state.keymaterial"
if ! need_symlink "a directory or dangling symlink at the .env or key-material marker's path fires the advisory as unusable state" "$d/no-such-target" "$d/state.dangling"; then
	# The two directories need no symlink, so a host that makes none still judges them.
	out=$(cd "$d" && DOTENV_ADVISORY_STATE="$d/state.dotenv" scripts/command-guard.sh --command 'cat .env.example' 2>&1)
	rc=$?
	out2=$(cd "$d" && KEYMATERIAL_ADVISORY_STATE="$d/state.keymaterial" scripts/command-guard.sh --command 'cat cert.pem' 2>&1)
	rc2=$?
	if [ -d "$d/state.dotenv" ] && [ -d "$d/state.keymaterial" ] && [ "$rc" -eq 2 ] && [ "$rc2" -eq 2 ] &&
		grep -qF 'something other than a regular file at its path' <<<"$out" &&
		grep -qF 'something other than a regular file at its path' <<<"$out2"; then
		report ok "a directory at the .env or key-material marker's path fires the advisory as unusable state"
	else
		report no "a directory at the .env or key-material marker's path fires the advisory as unusable state" "rc=$rc rc2=$rc2" "$out" "$out2"
	fi
else
out=$(cd "$d" && DOTENV_ADVISORY_STATE="$d/state.dotenv" scripts/command-guard.sh --command 'cat .env.example' 2>&1)
rc=$?
out2=$(cd "$d" && KEYMATERIAL_ADVISORY_STATE="$d/state.keymaterial" scripts/command-guard.sh --command 'cat cert.pem' 2>&1)
rc2=$?
out3=$(cd "$d" && DOTENV_ADVISORY_STATE="$d/state.dangling" scripts/command-guard.sh --command 'cat .env.example' 2>&1)
rc3=$?
if [ -d "$d/state.dotenv" ] && [ -d "$d/state.keymaterial" ] && [ -L "$d/state.dangling" ] &&
	[ "$rc" -eq 2 ] && [ "$rc2" -eq 2 ] && [ "$rc3" -eq 2 ] && [ ! -e "$d/no-such-target" ] &&
	grep -qF 'something other than a regular file at its path' <<<"$out" &&
	grep -qF 'something other than a regular file at its path' <<<"$out2" &&
	grep -qF 'something other than a regular file at its path' <<<"$out3"; then
	report ok "a directory or dangling symlink at the .env or key-material marker's path fires the advisory as unusable state"
else
	report no "a directory or dangling symlink at the .env or key-material marker's path fires the advisory as unusable state" "rc=$rc rc2=$rc2 rc3=$rc3" "$out" "$out2" "$out3"
fi
fi

# The three below read /tmp, the second state directory, and are skipped by name without it.
if [ -w /tmp ]; then
	# (b) An explicit override is the only file read, even directly under TMPDIR, where it used
	# to be taken for the default file and a same-named stranger under /tmp was reported too.
	# The stranger is made by `mktemp`, so no entry already under /tmp is touched. An override
	# holding a newline is one path, not two: read as lines, its second line named a file whose
	# contents the report printed.
	d=$(mk cg_advisory_override_under_tmpdir)
	ovr="$WORK/cg_override_tmpdir"
	mkdir -p "$ovr"
	decoy=0
	stranger=$(mktemp /tmp/amh-fixture-override.XXXXXX 2>/dev/null) && [ -f "$stranger" ] &&
		printf 'tmp/stranger\n' >"$stranger" && decoy=1
	base=${stranger##*/}
	printf 'tmp/own\n' >"$ovr/$base"
	printf 'tmp/second-line\n' >"$ovr/second"
	out=$(cd "$d" && TMPDIR="$ovr" DESTRUCTIVE_ADVISORY_STATE="$ovr/$base" scripts/command-guard.sh --advisory-report 2>&1)
	out2=$(cd "$d" && DESTRUCTIVE_ADVISORY_STATE="$ovr/none
$ovr/second" scripts/command-guard.sh --advisory-report 2>&1)
	[ -n "$stranger" ] && rm -f -- "$stranger"
	if [ "$decoy" -eq 1 ] && grep -qxF 'tmp/own' <<<"$out" && ! grep -qF 'tmp/stranger' <<<"$out" &&
		! grep -qF 'tmp/second-line' <<<"$out2"; then
		report ok "an override under TMPDIR is the only file the report reads"
	else
		report no "an override under TMPDIR is the only file the report reads" "decoy=$decoy" "report was: [$out]" "newline override report: [$out2]"
	fi

	# (c) The report is the union of advised minus the union of resumed. `tmp/build` is advised
	# by a hook that saw no TMPDIR and again, then resumed, by one that saw it: it came back, and
	# was reported abandoned. `tmp/other`, advised under /tmp alone, keeps the report honest.
	d=$(mk cg_advisory_union_across_dirs)
	un="$WORK/cg_union_tmpdir"
	mkdir -p "$un"
	(cd "$d" && hook_cmd 'rm -rf tmp/build' | env -u TMPDIR scripts/command-guard.sh >/dev/null 2>&1)
	(cd "$d" && hook_cmd 'rm -rf tmp/other' | env -u TMPDIR scripts/command-guard.sh >/dev/null 2>&1)
	(cd "$d" && hook_cmd 'rm -rf tmp/build' | TMPDIR="$un" scripts/command-guard.sh >/dev/null 2>&1)
	(cd "$d" && hook_cmd 'rm -rf tmp/build' | TMPDIR="$un" scripts/command-guard.sh >/dev/null 2>&1) # resumed
	out=$(cd "$d" && TMPDIR="$un" scripts/command-guard.sh --advisory-report 2>&1)
	slug=$(cd "$d" && pwd)
	slug=${slug//\//_}
	slug=${slug// /_}
	m="amh-command-guard-destructive-advisory-${UID:-unknown}-$slug"
	# The setup, checked: advised in both directories, resumed under TMPDIR alone.
	setup=0
	grep -qF 'tmp/build' "/tmp/$m" 2>/dev/null && grep -qF 'tmp/build' "$un/$m" 2>/dev/null &&
		grep -qF 'tmp/build' "$un/$m.resumed" 2>/dev/null && [ ! -e "/tmp/$m.resumed" ] && setup=1
	rm -f -- "/tmp/$m" "/tmp/$m.resumed"
	if [ "$setup" -eq 1 ] && grep -qF 'tmp/other' <<<"$out" && ! grep -qF 'tmp/build' <<<"$out"; then
		report ok "a deletion resumed in one state directory is not reported abandoned from the other"
	else
		report no "a deletion resumed in one state directory is not reported abandoned from the other" "setup=$setup" "report was: [$out]"
	fi

	# (d) A TMPDIR that is /tmp by another spelling is one directory, read once: the spawn report
	# counted every spawn twice through a symlink to /tmp.
	d=$(mk cg_spawn_count_one_dir_two_spellings)
	if need_symlink "one spawn through a TMPDIR symlinked to /tmp is counted once" /tmp "$WORK/cg_tmp_link"; then
	(cd "$d" && printf '{}' | TMPDIR="$WORK/cg_tmp_link" scripts/command-guard.sh --pre-task >/dev/null 2>&1)
	(cd "$d" && printf '{}' | TMPDIR="$WORK/cg_tmp_link" scripts/command-guard.sh --pre-task >/dev/null 2>&1) # proceeds
	out=$(cd "$d" && TMPDIR="$WORK/cg_tmp_link" scripts/command-guard.sh --spawn-report 2>&1)
	slug=$(cd "$d" && pwd)
	slug=${slug//\//_}
	slug=${slug// /_}
	# The setup, checked: the link is /tmp, and the spawn was recorded there through it, once.
	via=0
	[ -L "$WORK/cg_tmp_link" ] && [ "$WORK/cg_tmp_link" -ef /tmp ] &&
		[ "$(LC_ALL=C grep -c '' "/tmp/amh-command-guard-subagent-advisory-${UID:-unknown}-$slug.resumed" 2>/dev/null)" = 1 ] && via=1
	rm -f -- "/tmp/amh-command-guard-subagent-advisory-${UID:-unknown}-$slug" \
		"/tmp/amh-command-guard-subagent-advisory-${UID:-unknown}-$slug.resumed"
	if [ "$via" -eq 1 ] && [ "$out" = 1 ]; then
		report ok "one spawn through a TMPDIR symlinked to /tmp is counted once"
	else
		report no "one spawn through a TMPDIR symlinked to /tmp is counted once" "via=$via" "spawn report was: [$out]"
	fi
	fi
else
	for f in "an override under TMPDIR is the only file the report reads" \
		"a deletion resumed in one state directory is not reported abandoned from the other" \
		"one spawn through a TMPDIR symlinked to /tmp is counted once"; do
		report skip "$f (/tmp is not writable here)"
	done
fi

# --- the working-memory line: newer state on top of this checkout, judged by no branch name
# The incident (AMH ledger row DD049): a unit finished in a second worktree was pushed with a
# `<local>:<remote>` refspec, so the remote branch moved and the main checkout's branch did not,
# and the next session read the old state file and reported the finished unit as not started.
#
# Each direction is separately silent, so each has its own case. With commits of its own, HEAD
# is judged against everything built on it: (a) that shape is reported — the remote ref the push
# moved WITHOUT a fetch, one line per commit with every name for it, origin/HEAD not listed as a
# second name, no detached worktree that does not build on HEAD or whose directory is gone, and
# no path; (b) a branch on top that changes no state file is not, which pins the state file
# against an ancestry-only test. With none, siblings cannot be told from a continuation: (c)
# sibling unit branches are not reported and the line says they were not judged; (d) a default
# branch with a newer state file is, and a bot branch on top of it is not. (e) A shallow clone's
# "nothing" is hedged. (f) Every way git can fail to answer is "NOT checked", never "nothing".
# (g) A repository with no commit yet prints no line and still boots.
ss_git() { git -C "$1" -c user.email=f@example.invalid -c user.name=fixture "${@:2}"; }
ss_state_commit() { # <dir> <line>
	printf '%s\n' "$2" >>"$1/docs/STATE.md"
	ss_git "$1" commit -qam "$2" 2>/dev/null
}
ss_code_commit() { # <dir> <line>
	mkdir -p "$1/e2e" && printf '%s\n' "$2" >>"$1/e2e/requirements.txt" &&
		ss_git "$1" add e2e/requirements.txt 2>/dev/null && ss_git "$1" commit -qm "$2" 2>/dev/null
}
ss_banner() { (cd "$1" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1); }
# A git that fails exactly the calls matching a `case` pattern over its arguments and runs the
# real git for everything else, so the rest of the banner still boots.
ss_shim() { # <dir to create> <case pattern>
	mkdir -p "$1" || return 1
	# The shim's `$*`/`$@` are literal text for the shim, so they must NOT expand here.
	# shellcheck disable=SC2016
	printf '#!/usr/bin/env bash\ncase "$*" in %s) exit 128 ;; esac\nexec %q "$@"\n' \
		"$2" "$(type -P git)" >"$1/git" && chmod +x "$1/git"
}

d=$(mk ss_newer_state_worktree)
bare="$WORK/ss_newer_state_origin.git"
wt="$WORK/ss_newer_state_wt"
det="$WORK/ss_newer_state_detached"
off="$WORK/ss_newer_state_offpath"
gone="$WORK/ss_newer_state_gone"
if ! git clone -q --bare "$d" "$bare" 2>/dev/null ||
	! ss_git "$d" remote add origin "$bare" 2>/dev/null ||
	! ss_git "$d" checkout -q -b session/x 2>/dev/null ||
	! ss_state_commit "$d" "- unit 1" ||
	! ss_git "$d" push -q origin session/x 2>/dev/null ||
	! ss_git "$d" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/session/x 2>/dev/null ||
	! ss_git "$d" worktree add -q -b wt-unit2 "$wt" session/x 2>/dev/null ||
	! ss_state_commit "$wt" "- unit 2" ||
	! ss_git "$wt" push -q origin wt-unit2:session/x 2>/dev/null ||
	! ss_git "$d" worktree add -q --detach "$det" wt-unit2 2>/dev/null ||
	! ss_state_commit "$det" "- unit 3" ||
	! ss_git "$d" worktree add -q --detach "$off" "origin/$DEFAULT_BRANCH_FIXTURE" 2>/dev/null ||
	! ss_state_commit "$off" "- a sibling" ||
	! ss_git "$d" worktree add -q --detach "$gone" wt-unit2 2>/dev/null ||
	! ss_state_commit "$gone" "- unit 3b" || ! mv "$gone" "$gone.moved"; then
	printf '  SKIP 2 working-memory cases: could not build the worktree fixture (clone, worktree or push failed)\n' >&2
else
	out=$(ss_banner "$d")
	rc=$?
	if [ "$rc" -eq 0 ] &&
		grep -qF "· ⚠ working memory: docs/STATE.md here is OLDER than on work that builds on this checkout:" <<<"$out" &&
		grep -qE ' \(origin/session/x, wt-unit2\): 1 newer commit\(s\) change it$' <<<"$out" &&
		[ "$(grep -c 'a detached worktree' <<<"$out")" -eq 1 ] &&
		grep -qE ' \(a detached worktree\): 2 newer commit\(s\) change it$' <<<"$out"; then
		report ok "a stale checkout under a worktree's refspec push is reported, with no fetch"
	else
		report no "a stale checkout under a worktree's refspec push is reported, with no fetch" "rc=$rc" "$out"
	fi
	# Only the worktree paths: the pre-push rail's install line names the repository itself.
	if grep -qF -e "$wt" -e "$det" -e "$off" -e "$gone" <<<"$out"; then
		report no "the working-memory line names no worktree path" "a path was printed" "$out"
	else
		report ok "the working-memory line names no worktree path"
	fi
fi

d=$(mk ss_newer_state_code_only)
if ! ss_git "$d" checkout -q -b session/x 2>/dev/null || ! ss_state_commit "$d" "- unit 1" ||
	! ss_git "$d" checkout -q -b wip 2>/dev/null || ! ss_code_commit "$d" "pillow==13.0.0" ||
	! ss_git "$d" checkout -q session/x 2>/dev/null; then
	printf '  SKIP 1 working-memory case: could not build the code-only fixture\n' >&2
else
	out=$(ss_banner "$d")
	if grep -qF "· working memory: nothing that builds on this checkout changes docs/STATE.md (refs as last fetched)." <<<"$out" &&
		! grep -qF "OLDER" <<<"$out"; then
		report ok "a branch on top that changes no state file is not reported"
	else
		report no "a branch on top that changes no state file is not reported" "it was, or no verdict" "$out"
	fi
fi

d=$(mk ss_newer_state_siblings)
ss_ok=1
for w in alice bob; do
	ss_git "$d" checkout -q -b "session/$w" 2>/dev/null && ss_state_commit "$d" "- $w" &&
		ss_git "$d" update-ref "refs/remotes/origin/session/$w" HEAD 2>/dev/null &&
		ss_git "$d" checkout -q - 2>/dev/null && ss_git "$d" branch -q -D "session/$w" 2>/dev/null || ss_ok=0
done
if [ "$ss_ok" = 0 ]; then
	printf '  SKIP 1 working-memory case: could not build the sibling fixture\n' >&2
else
	out=$(ss_banner "$d")
	if grep -qF "· working memory: origin/main has no newer docs/STATE.md (refs as last fetched). This checkout" <<<"$out" &&
		grep -qF "a sibling unit" <<<"$out" && ! grep -qF "OLDER" <<<"$out"; then
		report ok "sibling unit branches off a HEAD with no commits of its own are not reported, and the line says so"
	else
		report no "sibling unit branches off a HEAD with no commits of its own are not reported, and the line says so" "they were, or no verdict" "$out"
	fi
fi

d=$(mk ss_newer_state_behind_default)
if ! ss_git "$d" checkout -q -b tmp 2>/dev/null || ! ss_state_commit "$d" "- merged unit" ||
	! ss_git "$d" update-ref "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE" HEAD 2>/dev/null ||
	! ss_code_commit "$d" "pillow==13.0.0" ||
	! ss_git "$d" update-ref refs/remotes/origin/dependabot/pip/bump HEAD 2>/dev/null ||
	! ss_git "$d" checkout -q - 2>/dev/null || ! ss_git "$d" branch -q -D tmp 2>/dev/null; then
	printf '  SKIP 1 working-memory case: could not build the behind-the-default-branch fixture\n' >&2
else
	out=$(ss_banner "$d")
	if grep -qF "· ⚠ working memory: docs/STATE.md here is OLDER than on origin/main, and this checkout has no" <<<"$out" &&
		grep -qF "1 newer commit(s) there change it" <<<"$out" && ! grep -qF "dependabot" <<<"$out"; then
		report ok "a newer state file on the default branch is reported, and a bot branch on top of it is not"
	else
		report no "a newer state file on the default branch is reported, and a bot branch on top of it is not" "it was not" "$out"
	fi
fi

src=$(mk ss_newer_state_shallow_src)
sh="$WORK/ss_newer_state_shallow"
if ! ss_git "$src" checkout -q -b session/x 2>/dev/null || ! ss_state_commit "$src" "- unit 1" ||
	! ss_git "$src" checkout -q -b session/y 2>/dev/null || ! ss_state_commit "$src" "- unit 2" ||
	! ss_state_commit "$src" "- unit 3" || ! ss_state_commit "$src" "- unit 4" ||
	! ss_git "$src" checkout -q session/x 2>/dev/null ||
	! git clone -q --depth 2 --no-single-branch --branch session/x "file://$src" "$sh" 2>/dev/null; then
	printf '  SKIP 1 working-memory case: could not build the shallow-clone fixture\n' >&2
else
	out=$(ss_banner "$sh")
	if grep -qF "· working memory: nothing found, but this clone is shallow and cannot see a branch whose history was cut off — NOT checked" <<<"$out" &&
		! grep -qF "nothing that builds on this checkout" <<<"$out"; then
		report ok "a shallow clone's empty answer is hedged, never an affirmative nothing"
	else
		report no "a shallow clone's empty answer is hedged, never an affirmative nothing" "it was not" "$out"
	fi
fi

# (f) One shim per call the step depends on. The listing and counting calls need a HEAD with
# commits of its own, or the step never makes them; the count needs something built on it.
ss_unanswered() { # <name> <case pattern> <expected fixed text> <setup: own|built-on|none>
	local d shim out
	d=$(mk "ss_newer_state_$1")
	shim="$WORK/ss_newer_state_$1_shim"
	if { [ "$4" = none ] || { ss_git "$d" checkout -q -b session/x 2>/dev/null && ss_state_commit "$d" "- unit 1"; }; } &&
		{ [ "$4" != built-on ] || { ss_git "$d" branch -q next 2>/dev/null && ss_git "$d" checkout -q next 2>/dev/null &&
			ss_state_commit "$d" "- unit 2" && ss_git "$d" checkout -q session/x 2>/dev/null; }; } &&
		ss_shim "$shim" "$2"; then
		out=$(cd "$d" && PATH="$shim:$PATH" env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
		if grep -qF "$3" <<<"$out" && ! grep -qE 'nothing that builds|has no newer|OLDER' <<<"$out"; then
			report ok "$1: reported as NOT checked, never as an answer"
		else
			report no "$1: reported as NOT checked, never as an answer" "it was not" "$out"
		fi
	else
		printf '  SKIP 1 working-memory case: could not build the %s fixture\n' "$1" >&2
	fi
}
ss_unanswered unreadable_repo 'rev-parse --git-dir' \
	"· working memory: git could not read this repository — NOT checked" none
ss_unanswered refs_unlistable 'for-each-ref*' \
	"· working memory: could not list what builds on this checkout — NOT checked" own
ss_unanswered worktrees_unlistable 'worktree*' \
	"· working memory: could not list what builds on this checkout — NOT checked" own
ss_unanswered continuation_uncountable 'rev-list*' \
	"· working memory: could not count the commits that build on this checkout — NOT checked" built-on
ss_unanswered default_uncountable 'rev-list*' \
	"· working memory: could not count what origin/main adds to docs/STATE.md — NOT checked" none

# A count that failed, ahead of 200 KiB of others. The check asked `printf | grep -q '^x '` under
# `pipefail`: grep matched the first line and exited, the writer took EPIPE, and the banner
# printed `x newer commit(s)` as an answer instead of NOT checked — on every run, past two pipe
# buffers (AMH ledger row DD110). A thousand branches, each on its own commit built on this
# checkout, made in one fast-import; the shim fails every count, so every line is a failed one.
# Each loose ref's path passes Windows' 260-character limit under a temporary directory, and
# Git for Windows refused them as "Filename too long" until `core.longpaths` was set; Git
# elsewhere ignores it (AMH ledger row DD135).
d=$(mk ss_newer_state_uncountable_many)
shim="$WORK/ss_newer_state_uncountable_many_shim"
pad=$(printf '%0180d' 0)
if ss_git "$d" config core.longpaths true && ss_git "$d" checkout -q -b session/x 2>/dev/null && ss_state_commit "$d" "- unit 1" &&
	head=$(ss_git "$d" rev-parse HEAD) &&
	for ((i = 1; i <= 1000; i++)); do
		printf 'commit refs/heads/many/%s-%04d\ncommitter f <f@example.invalid> 0 +0000\ndata 5\nc%04d\nfrom %s\n\n' \
			"$pad" "$i" "$i" "$head"
	done | ss_git "$d" fast-import --quiet 2>/dev/null &&
	[ "$(ss_git "$d" for-each-ref --contains HEAD refs/heads/many | wc -l)" -eq 1000 ] &&
	ss_shim "$shim" 'rev-list*'; then
	out=$(cd "$d" && PATH="$shim:$PATH" env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
	if grep -qF "· working memory: could not count the commits that build on this checkout — NOT checked" <<<"$out" &&
		! grep -qE 'nothing that builds|has no newer|OLDER' <<<"$out"; then
		report ok "a failed count ahead of 200 KiB of others is reported as NOT checked"
	else
		report no "a failed count ahead of 200 KiB of others is reported as NOT checked" \
			"it was read as an answer — an early-exiting reader under pipefail" "$out"
	fi
else
	report no "a failed count ahead of 200 KiB of others is reported as NOT checked" \
		"setup: could not build a thousand branches on the checkout"
fi

d=$(mk ss_newer_state_unborn)
ss_git "$d" checkout -q --orphan unborn 2>/dev/null
out=$(ss_banner "$d")
rc=$?
if [ "$rc" -eq 0 ] && ! grep -qF "working memory:" <<<"$out"; then
	report ok "a repository with no commit yet prints no working-memory line and still boots"
else
	report no "a repository with no commit yet prints no working-memory line and still boots" "rc=$rc" "$out"
fi

# --- the protocol pointer names only documents that exist
# Not every install profile ships a runbook — the smallest one, which is the default,
# deliberately does not. The banner used to name docs/RUNBOOK.md unconditionally, so the
# first thing a fresh session in such a repo read was a pointer to a file that is not
# there. The adopter cannot fix it either: this script is overwritten on every upgrade.
#
# Both directions, because each is separately silent: a banner that never names the runbook
# would satisfy the absent case while breaking every repo that has one.
d=$(mk ss_no_runbook)
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "docs/RUNBOOK.md" <<<"$out"; then
	report no "the protocol pointer omits a runbook the repo does not have" "it named it anyway" "$out"
else
	report ok "the protocol pointer omits a runbook the repo does not have"
fi

d=$(mk ss_with_runbook)
printf '# RUNBOOK\n' >"$d/docs/RUNBOOK.md"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "playbook in docs/RUNBOOK.md" <<<"$out"; then
	report ok "the protocol pointer names the runbook when there is one"
else
	report no "the protocol pointer names the runbook when there is one" "it did not" "$out"
fi

# --- the release-window line: tagged, untagged, off, and misconfigured
# The line exists because merged-but-untagged is invisible to every check in the harness: a
# version-consistency guard compares strings inside the tree, and a release workflow keyed on a
# tag runs after the tag exists (DA-010). A queue item about the tagging then outlives the
# tagging itself, and the next session restates it as pending (DA-011).
#
# Four cases, because each failure is silent in a different direction: claiming a tag that is
# not there, missing one that is, printing at all for the adopter who never set the keys, and
# asserting a version out of a file that does not exist.
mk_git_repo() { # <dir> [tag]
	git -C "$1" init -q 2>/dev/null || return 1
	git -C "$1" -c user.email=f@example.invalid -c user.name=fixture \
		commit -q --allow-empty -m fixture 2>/dev/null || return 1
	[ -z "${2:-}" ] || git -C "$1" tag "$2" 2>/dev/null || return 1
}

# An `origin` that is a local directory, so the remote branches are exercised with no network:
# <dir> gets an origin pointing at a bare repo that either carries the tag or does not.
mk_origin_with() { # <dir> <tag-or-empty>
	local src="$WORK/origin_src_$$_$RANDOM" bare="$WORK/origin_$$_$RANDOM.git"
	mkdir -p "$src" || return 1
	mk_git_repo "$src" "${2:-}" || return 1
	git clone -q --bare "$src" "$bare" 2>/dev/null || return 1
	git -C "$1" remote add origin "$bare" 2>/dev/null || return 1
}

set_release_keys() { # <dir> <version-file-path> <prefix>
	printf 'VERSION_FILE=%s\nRELEASE_TAG_PREFIX=%s\n' "$2" "$3" >>"$1/amh.conf"
}

d=$(mk ss_release_tagged)
printf '3.1.0\n' >"$d/VERSION"
set_release_keys "$d" VERSION v
d2=$(mk ss_release_untagged)
printf '3.1.0\n' >"$d2/VERSION"
set_release_keys "$d2" VERSION v

d3=$(mk ss_release_on_origin)
printf '3.1.0\n' >"$d3/VERSION"
set_release_keys "$d3" VERSION v
d4=$(mk ss_release_unreachable)
printf '3.1.0\n' >"$d4/VERSION"
set_release_keys "$d4" VERSION v

# These need real repos to hold real refs, and a local bare repo as `origin` so the remote
# branches run with no network. `git` is in the harness's stated baseline, so this is not a tool
# gate like the hasher one — but a sandbox that forbids `git init`/`clone` or has no committer
# identity would fail them for a reason that is not the code, so they are gated and COUNTED.
if ! mk_git_repo "$d" v3.1.0 || ! mk_git_repo "$d2" ||
	! mk_git_repo "$d3" || ! mk_origin_with "$d3" v3.1.0 ||
	! mk_git_repo "$d4" || ! mk_origin_with "$d2" ""; then
	printf '  SKIP 4 release-window case(s): could not build the git fixture repos (init, clone or commit failed)\n' >&2
else
	# (a) Local ref present: the fast path answers without touching the network.
	out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
	if grep -qF "tag v3.1.0 is in this clone" <<<"$out"; then
		report ok "an existing local release tag is reported as present"
	else
		report no "an existing local release tag is reported as present" "it was not" "$out"
	fi

	# (b) The state the line EXISTS for: no such tag anywhere. Only this one may say UNRELEASED.
	out=$(cd "$d2" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
	if grep -qF "NO tag v3.1.0 exists on origin — UNRELEASED" <<<"$out"; then
		report ok "a version with no tag on origin is reported as unreleased"
	else
		report no "a version with no tag on origin is reported as unreleased" "it was not" "$out"
	fi

	# (c) The regression this suite previously LOCKED IN: tagged on origin, absent locally.
	# A clone that never fetched tags is the steady state, not an incident, and reporting it as
	# unreleased made the line cry wolf on every session in the repo that ships it. It must
	# name the tag as existing and must NOT say UNRELEASED.
	out=$(cd "$d3" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
	if grep -qF "tag v3.1.0 exists on origin"  <<<"$out"&&
		! grep -qF "UNRELEASED" <<<"$out"; then
		report ok "a tag on origin but not in the clone is reported as existing, not as unreleased"
	else
		report no "a tag on origin but not in the clone is reported as existing, not as unreleased" \
			"it was not, or it cried unreleased" "$out"
	fi

	# (d) Cannot ask is not an answer. A repo with no origin at all must say so and must make no
	# claim in either direction — the failure being refused is "unreachable" rendering as "absent".
	out=$(cd "$d4" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
	if grep -qF "not be reached to check"  <<<"$out"&&
		! grep -qF "UNRELEASED" <<<"$out"; then
		report ok "an unreachable origin is reported as unreachable, with no tag claim"
	else
		report no "an unreachable origin is reported as unreachable, with no tag claim" \
			"it claimed something anyway" "$out"
	fi
fi

# The empty-version branch, which had no fixture for as long as the comment above it claimed the
# case was refused. Without the branch the banner prints "says , and NO tag v ... UNRELEASED" —
# a confident verdict about a version nobody stated.
d=$(mk ss_release_empty_version)
: >"$d/VERSION"
set_release_keys "$d" VERSION v
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "no version on its first line"  <<<"$out"&&
	! grep -qF "UNRELEASED" <<<"$out"; then
	report ok "an empty VERSION_FILE is reported and no tag claim is made"
else
	report no "an empty VERSION_FILE is reported and no tag claim is made" "it claimed one anyway" "$out"
fi

# Half-configuration is a typo, and silence would render it identically to the adopter who
# deliberately set neither key.
d=$(mk ss_release_half_configured)
printf '3.1.0\n' >"$d/VERSION"
printf 'VERSION_FILE=VERSION\n' >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "needs BOTH VERSION_FILE and RELEASE_TAG_PREFIX" <<<"$out"; then
	report ok "setting one release key and not the other is reported"
else
	report no "setting one release key and not the other is reported" "it was silent" "$out"
fi

# A directory is not a missing file, and saying so costs one branch.
d=$(mk ss_release_dir_version)
set_release_keys "$d" docs v
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "is a directory, not a file" <<<"$out"; then
	report ok "a VERSION_FILE that is a directory says so"
else
	report no "a VERSION_FILE that is a directory says so" "it reported something else" "$out"
fi

# --- session-start.sh: the runtime inventory (AMH ledger row DA024)
# The vocabulary is the behaviour under test here, not the presence check. Two states per
# list, and the asymmetry between the lists is what the refused capability manifest was
# refused FOR: a tool probe runs, an adapter file only ever states an intention.

# Both keys empty (and an adopter's amh.conf predating them entirely) must print no line at
# all. This is the upgrade path: `set -u` plus an unset key would kill the whole banner, and
# a repo that declares neither list gets no inventory rather than an empty one.
d=$(mk ss_inventory_off)
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if ! grep -qE '^· (tools|adapters):' <<<"$out" &&
	grep -qF "AMH session start" <<<"$out"; then
	report ok "unset inventory keys print no inventory and do not kill the banner"
else
	report no "unset inventory keys print no inventory and do not kill the banner" "a line appeared or the banner died" "$out"
fi

# A tool that IS on PATH is `observed` — and the resolved path must never appear. `command -v`
# prints /usr/bin/sh or /home/<someone>/bin/sh, and a username in the transcript is a leak
# with no diagnostic value (P17).
d=$(mk ss_inventory_tool_present)
printf "REQUIRED_TOOLS='sh'\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qxF "· tools: sh observed"  <<<"$out"&&
	! grep -qE '· tools:.*/' <<<"$out"; then
	report ok "a present tool is observed, by name only"
else
	report no "a present tool is observed, by name only" "state wrong or a path leaked" "$out"
fi

# A tool that is NOT on PATH is `unavailable` — the probe ran and answered. Distinct from the
# adapter case below, and the fixture asserts the exact word because the whole point of the
# vocabulary is that these two are not interchangeable.
d=$(mk ss_inventory_tool_absent)
printf "REQUIRED_TOOLS='amh-no-such-tool-xyz'\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qxF "· tools: amh-no-such-tool-xyz unavailable" <<<"$out"; then
	report ok "an absent tool is unavailable"
else
	report no "an absent tool is unavailable" "state wrong" "$out"
fi

# A tool name that resolves as a shell FUNCTION or builtin rather than a PATH entry must read
# `unavailable`. `say` is this script's own output helper, defined ~180 lines above the probe,
# so under `command -v` — which resolves functions, builtins and aliases before it looks at
# PATH — the banner reported its own internals as an installed tool, and `printf` as `observed`
# on a machine with no binaries at all. `observed` is the state whose whole warrant is that the
# answer is a fact about the ENVIRONMENT; a builtin makes it a fact about this bash. The
# fixtures pin `unknown`→`unavailable` in the adapter direction; this pins the symmetric
# hazard, a non-fact becoming `observed`.
d=$(mk ss_inventory_tool_is_a_shell_function)
printf "REQUIRED_TOOLS='say'\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qxF "· tools: say unavailable" <<<"$out"; then
	report ok "a shell function is unavailable, never observed"
else
	report no "a shell function is unavailable, never observed" "the probe resolved a non-PATH name" "$out"
fi

# A whitespace-only value splits to nothing. Gating the line on the raw config value rather than
# on what the loop produced prints a bare header — and for adapters, two lines of gloss
# explaining zero states.
d=$(mk ss_inventory_blank_value)
printf "REQUIRED_TOOLS='   '\nADAPTER_FILES='   '\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if ! grep -qE '^· (tools|adapters):' <<<"$out" &&
	! grep -qF "never observed firing" <<<"$out"; then
	report ok "a whitespace-only list prints no header and no gloss"
else
	report no "a whitespace-only list prints no header and no gloss" "an empty inventory was printed" "$out"
fi

# A glob in the list must not expand against the working directory. Unguarded, `set -f`
# absent, `REQUIRED_TOOLS='*'` reports every file in the repo root as a missing tool.
d=$(mk ss_inventory_glob)
printf "REQUIRED_TOOLS='*'\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "· tools: * unavailable"  <<<"$out"&&
	! grep -qF "amh.conf unavailable" <<<"$out"; then
	report ok "a glob in REQUIRED_TOOLS is not expanded against the tree"
else
	report no "a glob in REQUIRED_TOOLS is not expanded against the tree" "it globbed" "$out"
fi

# A present adapter file is `configured` and must NEVER be `observed`. Presence is a request
# for an integration; nothing in this script can see a hook fire, which is why the lifecycle
# probe layer was refused rather than deferred.
d=$(mk ss_inventory_adapter_present)
mkdir -p "$d/.agent-a"
printf '{}\n' >"$d/.agent-a/settings.json"
printf "ADAPTER_FILES='.agent-a/settings.json'\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qxF "· adapters: .agent-a/settings.json configured"  <<<"$out"&&
	! grep -qE '^· adapters:.*observed' <<<"$out"; then
	report ok "a present adapter is configured, never observed"
else
	report no "a present adapter is configured, never observed" "state wrong" "$out"
fi

# An ABSENT adapter file is `unknown`, never `unavailable`. This is the assertion the whole
# section exists for: an adapter configured at user level is invisible from inside the tree,
# so `unavailable` would be a claim about the world derived from a fact about the repo, and
# `unknown` is never translated into `unavailable`, `disabled` or `safe`.
d=$(mk ss_inventory_adapter_absent)
printf "ADAPTER_FILES='.agent-a/settings.json'\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qxF "· adapters: .agent-a/settings.json unknown"  <<<"$out"&&
	! grep -qE '^· adapters:.*unavailable' <<<"$out"; then
	report ok "an absent adapter is unknown, never unavailable"
else
	report no "an absent adapter is unknown, never unavailable" "state wrong" "$out"
fi

# The gloss ships with the states. Without it `configured` reads as "the hook works", which
# is the single misreading this vocabulary exists to prevent.
d=$(mk ss_inventory_gloss)
printf "ADAPTER_FILES='.agent-b/config.toml'\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "never observed firing"  <<<"$out"&&
	grep -qF "Nothing reads these states." <<<"$out"; then
	report ok "the adapter states ship with their gloss"
else
	report no "the adapter states ship with their gloss" "the gloss is missing" "$out"
fi

# The two lists are independent: declaring one must not switch the other on.
d=$(mk ss_inventory_independent)
printf "REQUIRED_TOOLS='sh'\n" >>"$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qE '^· tools:'  <<<"$out"&&
	! grep -qE '^· adapters:' <<<"$out"; then
	report ok "REQUIRED_TOOLS and ADAPTER_FILES are independent"
else
	report no "REQUIRED_TOOLS and ADAPTER_FILES are independent" "one switched on the other" "$out"
fi

# Only the first line is the version: a trailing note would otherwise be concatenated into a tag
# name no release can match, and the banner would report that mangled string as unreleased.
d=$(mk ss_release_multiline_version)
printf '3.1.0\nnotes about the release\n' >"$d/VERSION"
set_release_keys "$d" VERSION v
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "says 3.1.0"  <<<"$out"&& ! grep -qF "notes" <<<"$out"; then
	report ok "only the first line of VERSION_FILE is read"
else
	report no "only the first line of VERSION_FILE is read" "the rest leaked into the version" "$out"
fi

# The negative control, and the one that protects every existing adopter: amh.conf files
# written before these keys existed leave them empty, and an empty key means silence — not a
# line about a tag prefix nobody chose. A VERSION file is present to make the case sharp.
d=$(mk ss_release_off)
printf '3.1.0\n' >"$d/VERSION"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qiF "release:" <<<"$out"; then
	report no "the release line stays off when the keys are unset" "it printed anyway" "$out"
else
	report ok "the release line stays off when the keys are unset"
fi

# Misconfiguration is loud and makes no claim about the tag either way. The failure mode being
# refused is a banner that reads a missing file, gets an empty version, and announces that the
# tag for "" is absent.
d=$(mk ss_release_no_version_file)
set_release_keys "$d" harness/VERSION v
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "does not exist — release line SKIPPED"  <<<"$out"&&
	! grep -qF "in this clone" <<<"$out"; then
	report ok "a VERSION_FILE that does not exist is reported and no tag claim is made"
else
	report no "a VERSION_FILE that does not exist is reported and no tag claim is made" \
		"it claimed something anyway" "$out"
fi

# --- the secret scan cannot be switched off by a file mode
# The scan IS the repo's entire secret defence (D-004), so the ways it can vanish are
# worth more fixtures than the ways it can fire. Losing the exec bit — an archive
# download, core.fileMode=false, a stray chmod — used to turn it into `skip` and left
# the ladder green with a live credential in the tree.
d=$(mk secret_noexec)
tok=$(akia_token)
printf 'key = %s\n' "$tok" >"$d/scripts/deploy.sh"
chmod -x "$d/scripts/redact.sh"
expect_fail "a non-executable redact.sh still scans" "$d" "credential-shaped"

d=$(mk secret_absent)
rm -f "$d/scripts/redact.sh"
expect_fail "a missing redact.sh fails rather than skips" "$d" "IS this repo's secret scan"

# --- rail self-tests (the rung that catches the above)
# The unmodified copied rails really run once before any mutation cases. This is the suite's
# coverage boundary: ordinary fixtures may skip the repeated work only because this assertion
# proves that the actual dispatcher and actual command-guard self-test ran successfully.
d=$(mk_unmodified rail_baseline)
expect_runner_saying "unmodified copied rails run their real self-tests once" run_rails "$d" 0 \
	"   ok    scripts/command-guard.sh"

# Mutation: a rail whose self-test fails must turn the ladder red. Without this the
# whole section could print nothing and no fixture would notice.
d=$(mk_unmodified rail_regressed)
# Mutate the fixture matrix itself, not the tail of the file: a function appended
# after the dispatcher is defined too late to ever run, which is a mutation that
# proves nothing.
sed_in_place 's/^\tst_allowed .cat README.md./\tst_allowed "cat .env"/' "$d/scripts/command-guard.sh"
expect_runner_saying "a regressed rail self-test fails the ladder" run_rails "$d" 1 \
	"self-test failed"

d=$(mk_unmodified rail_noexec)
sed_in_place 's/^\tst_allowed .cat README.md./\tst_allowed "cat .env"/' "$d/scripts/command-guard.sh"
chmod -x "$d/scripts/command-guard.sh"
expect_runner_saying "a non-executable rail is still self-tested" run_rails "$d" 1 \
	"self-test failed"

# A self-test that stands down (no interpreter on the host) exits 0 having tested nothing. It
# must read as `skip` with its own reason, never as `ok`: had the Windows fix only turned that
# leg's six failures into a stand-down, an `ok` there would have called an untested rail tested.
# command-guard.sh is stubbed to a clean exit because its real self-test is not on trial here and
# costs close to a minute on the Windows leg; the rung under test runs unmodified.
d=$(mk_unmodified rail_self_test_skipped)
printf '#!/usr/bin/env bash\nexit 0\n' >"$d/scripts/command-guard.sh"
printf '#!/usr/bin/env bash\nprintf "fixture self-test\\n  SKIP no interpreter on this host\\n"\n' >"$d/scripts/redact-tool-output.sh"
expect_runner_saying "a self-test that stood down is reported as a skip, not a pass" run_rails "$d" 0 \
	"   skip  scripts/redact-tool-output.sh self-test did not run: no interpreter on this host"

d=$(mk_unmodified rail_missing)
rm -f "$d/scripts/command-guard.sh"
expect_runner_saying "a missing rail script loudly says that nothing self-tested it" run_rails "$d" 0 \
	"   skip  scripts/command-guard.sh is not a readable file — nothing self-tested it"

# --- command-guard.sh: the self-test split across AMH_JOBS workers (AMH ledger row DD126)
# Concurrency may change when a case runs, never which cases run or what they say. Three of these
# run a copy whose `self_test` is a six-case stub put before the dispatcher, so each costs about
# a second; the verdict comparison runs the real matrix twice, serially and in three workers.
# The stub's first line says how many workers ran it: once with `ST_JOBS=1` is a serial run.
st_stub() { # st_stub <name> -> prints the path of a guard copy whose matrix is six cases
	local f="$WORK/$1.command-guard.sh"
	cp "$ROOT/scripts/command-guard.sh" "$f"
	# shellcheck disable=SC2016 # sed program text for the copy: nothing here is for this shell.
	sed_in_place '/^case "\${1:-}" in$/i\
self_test() {\
printf "stub matrix run with ST_JOBS=%s\\n" "$ST_JOBS"\
st_allowed "ls"\
st_allowed "pwd"\
st_blocked "printenv"\
st_allowed "git status"\
st_blocked "env"\
st_allowed "date"\
st_verdict\
}' "$f"
	printf '%s' "$f"
}

# A worker that leaves a case unjudged: worker 1 of 3 skips case 5, as a broken share would.
f=$(st_stub st_split_dropped)
# shellcheck disable=SC2016 # sed program text for the copy: nothing here is for this shell.
sed_in_place '/^[[:space:]]*ST_JUDGED=\$((ST_JUDGED + 1))$/i\
[ "$ST_IDX" -ne 5 ] || return 1' "$f"
out=$(AMH_JOBS=3 bash "$f" --self-test 2>&1)
rc=$?
if [ "$rc" -ne 0 ] &&
	grep -qF 'coverage check FAILED across 3 workers: the workers judged 5 of 6 cases' <<<"$out" &&
	! grep -qF 'self-test: ok' <<<"$out"; then
	report ok "a split self-test fails, naming the shortfall, when a worker judges fewer cases than its share"
else
	report no "a split self-test fails, naming the shortfall, when a worker judges fewer cases than its share" "rc=$rc" "$out"
fi

# A failing case in the LAST worker (case 6 of 6 falls to worker 2 of 3) fails the run, and the
# failure is named in the replayed output and counted once.
f=$(st_stub st_split_failing)
sed_in_place 's/^st_allowed "date"$/st_allowed "printenv"/' "$f"
out=$(AMH_JOBS=3 bash "$f" --self-test 2>&1)
rc=$?
if [ "$rc" -eq 1 ] &&
	grep -qxF 'SELF-TEST FAIL: should have been ALLOWED: printenv' <<<"$out" &&
	grep -qxF 'command-guard.sh self-test: 1 failure(s)' <<<"$out" &&
	! grep -qF 'self-test: ok' <<<"$out"; then
	report ok "a failing case in any worker fails a split self-test and is named"
else
	report no "a failing case in any worker fails a split self-test and is named" "rc=$rc" "$out"
fi

# The real matrix, serially and in three workers, verdict for verdict. The ~1,500 cases log about
# 2,000 verdicts, so a log far shorter than that is a wrapper that stopped logging, not a match.
vlog_serial="$WORK/st_split_verdicts.serial"
vlog_split="$WORK/st_split_verdicts.split"
out=$(AMH_JOBS=1 AMH_SELF_TEST_VERDICT_LOG="$vlog_serial" bash "$ROOT/scripts/command-guard.sh" --self-test 2>&1)
rc=$?
out3=$(AMH_JOBS=3 AMH_SELF_TEST_VERDICT_LOG="$vlog_split" bash "$ROOT/scripts/command-guard.sh" --self-test 2>&1)
rc3=$?
vlines=$(wc -l <"$vlog_serial" 2>/dev/null | tr -d ' ')
if [ "$rc" -eq 0 ] && [ "$rc3" -eq 0 ] && [ "${vlines:-0}" -ge 1000 ] && cmp -s "$vlog_serial" "$vlog_split"; then
	report ok "a serial self-test and one split three ways return the same verdicts, case by case"
else
	report no "a serial self-test and one split three ways return the same verdicts, case by case" \
		"serial rc=$rc, split rc=$rc3, serial log ${vlines:-no} line(s)" "$out" "$out3" \
		"$(diff "$vlog_serial" "$vlog_split" 2>&1 | head -6 | cut -c1-200)"
fi

# An AMH_JOBS that is not a positive integer runs the cases serially and says so, never fewer.
f=$(st_stub st_split_unusable)
bad_jobs=''
for jobs in abc 0; do
	out=$(AMH_JOBS=$jobs bash "$f" --self-test 2>&1)
	rc=$?
	if [ "$rc" -ne 0 ] ||
		! grep -qxF "command-guard.sh self-test: AMH_JOBS='$jobs' is not a positive integer; running the cases serially" <<<"$out" ||
		[ "$(grep -c '^stub matrix run with ' <<<"$out")" != 1 ] ||
		! grep -qxF 'stub matrix run with ST_JOBS=1' <<<"$out" ||
		! grep -qxF 'command-guard.sh self-test: ok' <<<"$out"; then
		bad_jobs="$bad_jobs AMH_JOBS=$jobs: rc=$rc"$'\n'"$out"
	fi
done
if [ -z "$bad_jobs" ]; then
	report ok "an unusable AMH_JOBS runs the self-test serially and says so"
else
	report no "an unusable AMH_JOBS runs the self-test serially and says so" "$bad_jobs"
fi

# AMH_JOBS=1 is the serial path itself: one pass through the matrix with ST_JOBS=1, and no note.
f=$(st_stub st_split_serial)
out=$(AMH_JOBS=1 bash "$f" --self-test 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "stub matrix run with ST_JOBS=1"$'\n'"command-guard.sh self-test: ok" ]; then
	report ok "AMH_JOBS=1 runs the self-test once, serially, with no note"
else
	report no "AMH_JOBS=1 runs the self-test once, serially, with no note" "rc=$rc" "$out"
fi

# Each coverage check on its own: a stub split three ways that only the named check can catch.
st_split_fails_naming() { # <fixture name> <guard copy> <what the coverage failure must name>
	local out rc
	out=$(AMH_JOBS=3 bash "$2" --self-test 2>&1)
	rc=$?
	if [ "$rc" -ne 0 ] &&
		grep -qF "coverage check FAILED across 3 workers: $3" <<<"$out" &&
		! grep -qF 'self-test: ok' <<<"$out"; then
		report ok "$1"
	else
		report no "$1" "rc=$rc" "$out"
	fi
}
# No case counted: every gate lets every case through uncounted, so the totals, the judged counts
# and the case-number sums are all 0 and agree with each other.
f=$(st_stub st_split_uncounted)
sed_in_place 's/= self_test ] || return 0$/= no_such_caller ] || return 0/' "$f"
st_split_fails_naming "a split self-test in which no case was counted fails, named" "$f" \
	"worker 0 counted no cases"
# Worker 1 alone sees a seventh case, which falls to worker 0: the judged counts and case numbers
# still add up to the six the others saw.
f=$(st_stub st_split_totals)
# shellcheck disable=SC2016 # sed program text for the copy: nothing here is for this shell.
sed_in_place '/^st_verdict$/i\
[ "$ST_WORKER" -ne 1 ] || st_allowed "true"' "$f"
st_split_fails_naming "a split self-test fails, named, when the workers saw different totals" "$f" \
	"worker 1 saw 7 cases where an earlier worker saw 6"
# Worker 1 judges case 4, which is worker 0's, instead of its own case 5: six cases judged of six.
f=$(st_stub st_split_twice)
# shellcheck disable=SC2016 # sed program text for the copy: nothing here is for this shell.
sed_in_place '/% ST_JOBS )) -eq "\$ST_WORKER"/i\
[ "$ST_WORKER:$ST_IDX" != 1:5 ] || return 1\
if [ "$ST_WORKER:$ST_IDX" = 1:4 ]; then ST_JUDGED=$((ST_JUDGED + 1)); ST_IDXSUM=$((ST_IDXSUM + ST_IDX)); return 0; fi' "$f"
st_split_fails_naming "a split self-test fails, named, when one case is judged twice and another never" "$f" \
	"the workers judged 6 cases, but not each case exactly once"

# A worker that exits 0 without reporting fails the run in the guard's own words, not the shell's.
f=$(st_stub st_split_unreported)
# shellcheck disable=SC2016 # sed program text for the copy: nothing here is for this shell.
sed_in_place 's/^st_verdict$/[ "$ST_WORKER" -eq 1 ] || st_verdict/' "$f"
out=$(AMH_JOBS=3 bash "$f" --self-test 2>&1)
rc=$?
if [ "$rc" -ne 0 ] &&
	grep -qxF 'command-guard.sh self-test: coverage check FAILED across 3 workers: worker 1 reported no counts' <<<"$out" &&
	! grep -qF 'report.1' <<<"$out" &&
	! grep -qF 'self-test: ok' <<<"$out"; then
	report ok "a split self-test fails, named, when a worker reports no counts, and leaks no shell error"
else
	report no "a split self-test fails, named, when a worker reports no counts, and leaks no shell error" "rc=$rc" "$out"
fi

# --- shipped-script integrity
# The manifest is the only thing in an adopter's tree that can tell an upgraded script from
# an edited one. Every branch below is a different way for that answer to be wrong, and the
# two that matter most are the ones that must NOT be failures: an adopter with no manifest,
# and a machine with no hashing tool. Both stay green and both say so out loud.
if [ -z "$HASHER" ]; then
	printf '  SKIP 12 shipped-integrity case(s): no sha256sum or shasum on this machine, so no fixture manifest could be built\n' >&2
else
	d=$(mk_integrity integrity_ok)
	expect_pass_saying "an untouched tree matches the manifest and says how many it checked" "$d" \
		"   ok    4 shipped script(s) match the published hashes"

	# The whole point of the rung: a local edit to a shipped script. session-start.sh is the
	# subject because nothing else in this suite executes it during a `--guards-only` run, so
	# the only rung that can react is the one under test.
	d=$(mk_integrity integrity_edited)
	printf '\n# a local edit to a shipped script\n' >>"$d/scripts/session-start.sh"
	out=$(run "$d")
	rc=$?
	if [ "$rc" -eq 0 ]; then
		report no "an ordinary content mismatch retains the normal remediation without claiming CRLF" \
			"expected a failure, ladder passed" "$out"
	elif ! grep -qF "If you edited it:" <<<"$out"; then
		report no "an ordinary content mismatch retains the normal remediation without claiming CRLF" \
			"the normal edited-file remediation was absent" "$out"
	elif grep -qF "CRLF worktree" <<<"$out"; then
		report no "an ordinary content mismatch retains the normal remediation without claiming CRLF" \
			"the diagnostic claimed CRLF without Git establishing it" "$out"
	else
		report ok "an ordinary content mismatch retains the normal remediation without claiming CRLF"
	fi

	# Git's eol report is authoritative for what its checkout machinery put in the worktree.
	# Convert one tracked script after the manifest and commit are established: the published
	# hash remains LF while `git ls-files --eol` now reports w/crlf for the affected path.
	d=$(mk_integrity integrity_script_crlf)
	crlf_endings "$d/scripts/session-start.sh"
	out=$(run "$d")
	rc=$?
	if [ "$rc" -eq 0 ]; then
		report no "a CRLF shipped-script mismatch names line endings and .gitattributes" \
			"expected a failure, ladder passed" "$out"
	elif ! grep -qF "CRLF worktree" <<<"$out" || ! grep -qF ".gitattributes" <<<"$out"; then
		report no "a CRLF shipped-script mismatch names line endings and .gitattributes" \
			"the targeted line-ending remediation was incomplete" "$out"
	else
		report ok "a CRLF shipped-script mismatch names line endings and .gitattributes"
	fi

	# Absence is not a failure — an adopter who upgraded by copying *.sh before the manifest
	# existed has none, and failing them for following the documented path would be a fix
	# billed to the person it broke. It is a WARN and not a `skip`, and `expect_warn` is what
	# asserts that: deleting the manifest is also the documented way to live with a deliberate
	# local patch, so it is the one off-switch an adopter reaches on purpose, and `skip` is
	# counted by nothing and vanishes from the summary line.
	d=$(mk_integrity integrity_absent)
	rm -f "$d/scripts/MANIFEST.sha256"
	expect_warn "an absent manifest warns that the rung checked nothing" "$d" \
		"   WARN  scripts/MANIFEST.sha256 is absent"

	# A manifest that outlived the script it names. Same signature as a deleted rung, which is
	# why it is a failure and not a skip.
	d=$(mk_integrity integrity_script_gone)
	rm -f "$d/scripts/session-start.sh"
	expect_fail "a manifest entry with no file behind it fails" "$d" \
		"which is not in this tree"

	# The manifest as a Windows checkout hands it over: every line ending in CRLF. The hash
	# field comes FIRST, so it still measures 64 characters and the corruption arm below never
	# fires; only the filename carries the CR, so the rung looked for `scripts/ladder.sh<CR>`,
	# reported five present scripts as deleted, and told the reader to re-run the init script
	# to restore them — the "true verdict wrapped in a false description of what was checked"
	# this rung's own comment says it must avoid (AMH ledger row DC030).
	d=$(mk_integrity integrity_crlf)
	crlf_endings "$d/scripts/MANIFEST.sha256"
	expect_pass_saying "a CRLF manifest names the same files a LF one does" "$d" \
		"   ok    4 shipped script(s) match the published hashes"

	# A manifest this cannot parse verifies nothing, so it must not be read past in silence.
	d=$(mk_integrity integrity_malformed)
	printf 'not-a-hash scripts/ladder.sh\n' >>"$d/scripts/MANIFEST.sha256"
	expect_fail "a malformed manifest line fails rather than being skipped over" "$d" \
		"is not a sha256 entry naming a shipped script"

	# ...and the degenerate case the parser makes possible: a file whose every line is a
	# comment parses cleanly, checks nothing, and would otherwise print `ok 0 shipped
	# script(s)`. A green earned by an empty manifest is the one verdict this rung may never
	# give.
	d=$(mk_integrity integrity_empty)
	printf '# nothing but a comment\n' >"$d/scripts/MANIFEST.sha256"
	expect_fail "a manifest listing no scripts fails instead of passing vacuously" "$d" \
		"lists no scripts"

	# Deleting ONE line excuses ONE script, and the entry for the ladder is the one deletion
	# that excuses the file deciding whether anything else is excused. Refused, or every other
	# verdict this rung gives is worth nothing — and this fixture is what stops a later
	# simplification from dropping the self-check as redundant.
	d=$(mk_integrity integrity_self_excused)
	grep -v ' scripts/ladder\.sh$' "$d/scripts/MANIFEST.sha256" >"$d/m" &&
		mv "$d/m" "$d/scripts/MANIFEST.sha256"
	printf '\n# a rung I quietly deleted\n' >>"$d/scripts/ladder.sh"
	expect_fail "a manifest that does not cover the ladder itself fails" "$d" \
		"does not cover scripts/ladder.sh"

	# The residue that leaves, asserted rather than left to be discovered: any OTHER line can
	# be removed, and the only signal is the count. The assertion is on the count, because a
	# count nobody reads is not a signal — and if this rung ever grows a way to refuse this
	# case, this fixture is what will notice.
	d=$(mk_integrity integrity_one_excused)
	grep -v ' scripts/session-start\.sh$' "$d/scripts/MANIFEST.sha256" >"$d/m" &&
		mv "$d/m" "$d/scripts/MANIFEST.sha256"
	printf '\n# a local edit nobody will hear about\n' >>"$d/scripts/session-start.sh"
	expect_pass_saying "an excused script is unreported except in the count, which drops" "$d" \
		"   ok    3 shipped script(s) match the published hashes"

	# A manifest entry may name a shipped script and nothing else. Left unconstrained the rung
	# will hash any path it is handed and then describe /etc/hostname as a shipped script the
	# harness will restore — a true hash comparison wrapped in a false account of what was
	# checked.
	d=$(mk_integrity integrity_stray_path)
	printf '%s  ../outside.sh\n' "$(fixture_sha256 "$d/scripts/ladder.sh")" \
		>>"$d/scripts/MANIFEST.sha256"
	expect_fail "a manifest entry pointing outside scripts/ is refused, not hashed" "$d" \
		"is not a sha256 entry naming a shipped script"

	# No hashing tool on PATH. This is AMH ledger row D019's shape again — the rung is switched
	# off by a property of the MACHINE, which is not its subject — so it warns rather than
	# skipping, and it must stay non-fatal. The PATH is CONSTRUCTED from the tools the ladder
	# needs rather than filtered, because subtracting the directory holding sha256sum deletes
	# /usr/bin on most machines and every rung then dies at exit 127.
	nohash_tools='bash sh env git grep sed awk sort uniq comm xargs cmp diff mktemp wc tr head cut find basename dirname cat rm mv cp chmod ls'

	# The same case where `rm` is first a wrapper that runs the next `rm` on PATH, as in a
	# hosted session: the ladder removing its own scratch directory looped under one process
	# id until killed, and the case then reported ok (AMH ledger row DD166). The `rm` must go
	# through the wrapper, and nothing the shim adds to PATH may hold a hasher.
	d=$(mk_integrity integrity_no_hasher_delegating_rm)
	deleg_dir="$WORK/nohash_delegating_rm"
	delegating_wrapper "$deleg_dir" rm
	SHIM="$WORK/nohash_delegating_path"
	# shellcheck disable=SC2086 # the list is one word per tool, by construction above
	PATH="$deleg_dir:$PATH" shim_bin "$SHIM" $nohash_tools
	if [ -n "$(find "$SHIM" \( -name sha256sum -o -name shasum \) -print)" ]; then
		report no "no hashing tool is not fatal, with rm a wrapper that hands on" "the shim's tree contains a hasher"
	else
		out=$(cd "$d" && env -i PATH="$SHIM" CI=1 HOME="$WORK" TMPDIR="${TMPDIR:-/tmp}" bash scripts/ladder.sh --guards-only 2>&1)
		rc=$?
		if [ -e "$deleg_dir/looped" ]; then
			report no "no hashing tool is not fatal, with rm a wrapper that hands on" \
				"rm handed on to itself through the shim: a loop" "$out"
		elif [ ! -e "$deleg_dir/ran" ]; then
			report no "no hashing tool is not fatal, with rm a wrapper that hands on" \
				"the ladder's rm never went through the wrapper" "$out"
		elif [ "$rc" -ne 0 ]; then
			report no "no hashing tool is not fatal, with rm a wrapper that hands on" "expected exit 0, got $rc" "$out"
		elif grep -qF "   WARN  neither sha256sum nor shasum is on PATH" <<<"$out"; then
			report ok "no hashing tool is not fatal, with rm a wrapper that hands on"
		else
			report no "no hashing tool is not fatal, with rm a wrapper that hands on" "no such warning" "$out"
		fi
	fi

	d=$(mk_integrity integrity_no_hasher)
	SHIM="$WORK/nohash_path"
	# shellcheck disable=SC2086 # the list is one word per tool, by construction above
	shim_bin "$SHIM" $nohash_tools
	if [ -n "$(find "$SHIM" \( -name sha256sum -o -name shasum \) -print)" ]; then
		report no "the no-hasher fixture really has no hasher" "the shim PATH contains one"
	else
		out=$(cd "$d" && env -i PATH="$SHIM" CI=1 HOME="$WORK" TMPDIR="${TMPDIR:-/tmp}" bash scripts/ladder.sh --guards-only 2>&1)
		rc=$?
		if [ "$rc" -ne 0 ]; then
			report no "no hashing tool is not fatal" "expected exit 0, got $rc" "$out"
		elif grep -qF "   WARN  neither sha256sum nor shasum is on PATH" <<<"$out"; then
			report ok "no hashing tool is not fatal"
		else
			report no "no hashing tool warns that the rung checked nothing" "no such warning" "$out"
		fi
	fi
fi

# --- the branch-train history line
# Under a squash-merge train the default branch's log is a list of merges rather than a record
# of decisions, and a session that reads it gets a plausible wrong answer. Both directions,
# because each is separately silent: printed unconditionally the line is FALSE for every
# branch-per-change repo, and dropped entirely it is missing for every train.
d=$(mk ss_merge_mode_train)
sed_in_place 's/^MERGE_MODE=.*/MERGE_MODE=branch-train/' "$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "merge mode: branch-train — main's history is squashed" <<<"$out"; then
	report ok "a branch-train repo is told its default branch's log does not record a train's inside"
else
	report no "a branch-train repo is told its default branch's log does not record a train's inside" "no line" "$out"
fi

# The negative control, and the reason the key is read at all: under branch-per-change the
# default branch's history IS the record, so the line would be a lie.
d=$(mk ss_merge_mode_per_change)
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
if grep -qF "branch-train" <<<"$out"; then
	report no "a branch-per-change repo is not told its history is squashed" "it said so anyway" "$out"
else
	report ok "a branch-per-change repo is not told its history is squashed"
fi

# An amh.conf with no MERGE_MODE line at all. `amh.conf.example` ships the key, so this is not
# the state a fresh instantiation is in — it is the state an adopter can put their own file in
# at any time, because that file is theirs and the harness cannot upgrade it. Without the
# default in the script the banner dies under `set -u`, entirely, at the top of the session.
d=$(mk ss_merge_mode_unset)
grep -v '^MERGE_MODE=' "$d/amh.conf" >"$d/t" && mv "$d/t" "$d/amh.conf"
out=$(cd "$d" && env -u AMH_REMOTE bash scripts/session-start.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && grep -qF "AMH session start"  <<<"$out"&&
	! grep -qF "branch-train" <<<"$out"; then
	report ok "a conf with no MERGE_MODE key still boots"
else
	report no "a conf with no MERGE_MODE key still boots" "rc=$rc" "$out"
fi

# --- poison tokens
# This guard resolves origin/<default> and prints `skip` without one, which is how it
# ran inert in the reference repo for its whole life. mk() now creates the ref.
d=$(mk poison_token)
(
	cd "$d" || exit 1
	printf 'a change\n' >>docs/STATE.md
	git commit -qam "checkpoint [skip ci]"
)
expect_fail "a poison token in a commit message fails" "$d" "[skip ci]"

d=$(mk poison_clean)
(
	cd "$d" || exit 1
	printf 'a change\n' >>docs/STATE.md
	git commit -qam "an ordinary checkpoint"
)
expect_pass "an ordinary commit message passes" "$d"

# The same rung over a message stream crossing the pipe buffer, which is where it fails OPEN.
# `git log --format=%B` prints the NEWEST commit first, so a token in the newest commit is
# matched almost immediately and everything behind it is still pending — grep exits, the
# writer takes EPIPE, `pipefail` makes a successful match a failed pipeline, and the token
# is silently not reported. Commit messages are inherently multi-line, so unlike the rail's
# payload case size alone is enough here.
#
# One commit with a long body rather than thousands of commits: the rung reads the message
# STREAM, so what matters is its total size and where the token sits in it, and a
# four-thousand-commit fixture would cost minutes to buy the same bytes.
d=$(mk poison_token_long_stream)
(
	cd "$d" || exit 1
	printf 'a change\n' >>docs/STATE.md
	{
		printf 'checkpoint [skip ci]\n\n'
		awk 'BEGIN { for (i = 0; i < 4000; i++) print "padding line to push this stream crossing the pipe buffer" }'
	} >"$d/msg"
	# `-F`, never `-m "$(cat ...)"`: a message this long as a single argv element is over
	# MAX_ARG_STRLEN and git dies with "Argument list too long", leaving no commit and a
	# rung that reports "no new commits to check" — green, for a reason the fixture is not
	# about. It failed exactly that way once before this comment existed.
	git commit -qa -F "$d/msg"
)
# Same reason as the payload case above: the stream's size IS the fixture. Verified against the
# pre-fix ladder, which reported the token (hollow) on a 563-byte stream and printed `ok clean`
# on this one.
msg_bytes=$(wc -c <"$d/msg")
rm -f "$d/msg"
if [ "$msg_bytes" -le 131072 ]; then
	report no "a poison token early in a long message stream still fails" \
		"message stream is only $msg_bytes bytes — too small to reach the defect, so this case would pass against the unfixed ladder too"
else
	expect_fail "a poison token early in a long message stream still fails" "$d" "[skip ci]"
fi

# --- git author identity
# mk() commits as amh@test.invalid and points origin/<default> at that commit, so the
# guard's window is EMPTY in every fixture that adds no commit of its own — including the
# baseline, which is why none of the cases above had to care about this rung. Each case
# below adds exactly one commit carrying the identity on trial.
identity_commit() { # <dir> <author-email> <committer-email>
	(
		cd "$1" || exit 1
		printf 'a change\n' >>docs/STATE.md
		GIT_AUTHOR_EMAIL="$2" GIT_COMMITTER_EMAIL="$3" git commit -qam "an ordinary checkpoint"
	)
	# The environment already exports both variables for the whole suite, so a fixture
	# that meant to override one and did not would commit as amh@test.invalid and assert
	# against a guard that had nothing to find. Read the commit back: the fixture's
	# premise is checkable in one command, and a premise that is merely probable is the
	# flake this suite has already shipped once.
	local got want="$2 $3"
	got=$(cd "$1" && git log -1 --format='%ae %ce')
	if [ "$got" != "$want" ]; then
		printf 'FIXTURE ERROR: commit carries identities [%s], wanted [%s]\n' "$got" "$want" >&2
		exit 1
	fi
}

# A rebase or an amend by another tool rewrites the committer and leaves the author
# alone, so a guard reading %ae only would see nothing here.
d=$(mk identity_committer_only)
identity_commit "$d" amh@test.invalid dev@localhost
# `dev@`, not `root@`: with a root address this fixture is matched by the `root@*` arm
# first and the localhost arm never executes — it could be deleted with the suite green.
# The assertion names the FIELD, the COMMIT and the arm in one string, which is the whole of
# what the diagnostic may say: where the bad address is and what is wrong with it.
expect_fail "an invented identity in the committer field alone is caught" "$d" \
	"committer identity on commit $(git -C "$d" log -1 --format=%h) names localhost"

d=$(mk identity_not_an_address)
identity_commit "$d" amh-test amh@test.invalid
expect_fail "an identity with no @ fails" "$d" "is not an email address"

# ONE FIXTURE PER INVENTED SHAPE, and the reason is worth stating: with a single fixture
# behind the whole set, four of the five patterns could be deleted and the suite stayed
# fully green — proven by mutation, not supposed. Each case below feeds a shape no other
# pattern matches, and asserts the wording belonging to that pattern alone.
d=$(mk identity_root_account)
identity_commit "$d" root@buildbox root@buildbox
expect_fail "the machine's root account fails" "$d" "is the machine's root account"

d=$(mk identity_mdns_local)
identity_commit "$d" dev@laptop.local dev@laptop.local
expect_fail "an mDNS .local machine name fails" "$d" "names a local-only host"

d=$(mk identity_localdomain)
identity_commit "$d" dev@box.localdomain dev@box.localdomain
expect_fail "a .localdomain machine name fails" "$d" "names a local-only host"

# git's own fallback when the hostname has no resolvable domain — the identity of every
# unconfigured container, and the likeliest thing this half will ever catch.
d=$(mk identity_none_placeholder)
identity_commit "$d" 'builder@host.(none)' 'builder@host.(none)'
expect_fail "git's (none) placeholder fails" "$d" "carries git's '(none)' placeholder"

# git accepts an empty address and stores it, so the empty field is reachable and needs
# its own wording rather than sharing the placeholder's.
d=$(mk identity_empty_field)
identity_commit "$d" '' amh@test.invalid
expect_fail "an empty identity field fails" "$d" "is EMPTY"

# ...and an allowlist does not admit it, even one whose stray `|` matches the empty string. The
# rung hands the address to the match as it was recorded, so an empty one is no line at all; a
# here-string there would add a newline, make it one empty line, and admit it.
d=$(mk identity_empty_field_allow_matches_empty)
printf "AUTHOR_EMAIL_ALLOW='amh@test\\\\.invalid|'\n" >>"$d/amh.conf"
identity_commit "$d" '' amh@test.invalid
expect_fail "an allowlist that matches the empty string does not admit an empty address" "$d" "is EMPTY"

# `case` globs are case-sensitive and git stores what it was handed, so without the
# lower-casing step the entire section above is bypassed by holding down shift. Deleting
# that one line left the suite green until this fixture existed.
d=$(mk identity_uppercase)
identity_commit "$d" ROOT@LOCALHOST ROOT@LOCALHOST
expect_fail "an invented identity in capitals is still caught" "$d" "is the machine's root account"

# The pair below is the whole opt-in half, and it only means something as a pair: SAME
# address, once with the key absent and once with it set. Absent must pass — an adopter
# upgrading on an amh.conf that cannot contain the key gets the zero-config half and
# nothing else, which is the entire reason the default lives in the script. Set must
# fail on that same address, or the default is permissive because the config is never
# read rather than because empty means unset.
d=$(mk identity_allow_absent)
identity_commit "$d" someone@other.example someone@other.example
expect_pass_saying "a conf without AUTHOR_EMAIL_ALLOW applies no allowlist and says so" "$d" \
	"   ok    2 distinct field/address pair(s) over 1 commit(s); all well-formed. AUTHOR_EMAIL_ALLOW is unset, so no allowlist was applied"

d=$(mk identity_allow_miss)
printf "AUTHOR_EMAIL_ALLOW='.*@test\\\\.invalid'\n" >>"$d/amh.conf"
identity_commit "$d" someone@other.example someone@other.example
expect_fail "the same address fails once AUTHOR_EMAIL_ALLOW is set" "$d" \
	"does not match AUTHOR_EMAIL_ALLOW"

d=$(mk identity_allow_match)
printf "AUTHOR_EMAIL_ALLOW='.*@test\\\\.invalid'\n" >>"$d/amh.conf"
identity_commit "$d" amh@test.invalid amh@test.invalid
expect_pass_saying "an address inside AUTHOR_EMAIL_ALLOW passes and the rung says the list ran" "$d" \
	"   ok    2 distinct field/address pair(s) over 1 commit(s); all well-formed and admitted by AUTHOR_EMAIL_ALLOW"

# The allowlist is matched anchored, so a pattern the adopter wrote for a substring must
# not quietly allow the addresses around it.
d=$(mk identity_allow_anchored)
printf "AUTHOR_EMAIL_ALLOW='amh@test\\\\.invalid'\n" >>"$d/amh.conf"
identity_commit "$d" not-amh@test.invalid.example not-amh@test.invalid.example
expect_fail "the allowlist matches the whole address, not a substring of it" "$d" \
	"does not match AUTHOR_EMAIL_ALLOW"

# An unclosed group is the adopter typo that matters: `grep -E` exits 2 on it, which an
# `if` reads as "no match", so the pattern would fail every identity in the repository
# while the config looked like an allowlist. Warn, ignore it, keep the half that works.
d=$(mk identity_allow_malformed)
printf "AUTHOR_EMAIL_ALLOW='.*@(corp\\\\.example'\n" >>"$d/amh.conf"
identity_commit "$d" someone@other.example someone@other.example
expect_warn "a malformed AUTHOR_EMAIL_ALLOW warns and is ignored rather than failing everything" "$d" \
	"is not a valid extended regex"
# ...and the verdict line must not then claim the key is UNSET. It is set; it is invalid.
# A green line contradicting the warning above it is how a reader concludes the repository
# never configured one.
# The verdict word is part of the pattern deliberately: `expect_warn` requires SOME warn
# line and then greps the whole output, so without `   ok    ` in the pattern this text
# could migrate onto the WARN line and the assertion would still pass — the helper's name
# would be checking a condition it never asserted.
expect_warn "...and the ok line says it was ignored, not that it was never set" "$d" \
	"   ok    2 distinct field/address pair(s) over 1 commit(s); all well-formed. AUTHOR_EMAIL_ALLOW was IGNORED as malformed"

# The allowlist is consulted BEFORE the invented-identity patterns, so an address the
# repository has explicitly named is admitted whatever shape it has. Without this ordering
# `alice@corp.local` — a real Active Directory domain — is rejected, adding it to the key
# does not help, and the only remedy left is editing a shipped script. The fixture is what
# stops a later simplification from reordering the two halves back.
d=$(mk identity_allow_overrides_invented)
printf "AUTHOR_EMAIL_ALLOW='alice@corp\\\\.local'\n" >>"$d/amh.conf"
identity_commit "$d" alice@corp.local alice@corp.local
expect_pass_saying "a named address overrides the invented-shape patterns" "$d" \
	"   ok    2 distinct field/address pair(s) over 1 commit(s); all well-formed and admitted by AUTHOR_EMAIL_ALLOW"

# The diagnostic names WHERE and never WHAT. Every address this rung rejects is by definition
# unapproved, and the constitution forbids rendering one — the personal address it exists to
# catch is the one that must not then be printed into a CI log. EVERY rejecting arm is on trial,
# each fed an address with a marker no other part of the output can contain: the allowlist miss
# (riding TWO commits, so the count arm runs), the root account, `(none)`, localhost, `.local`,
# `.localdomain` and the bare name. The empty field has nothing to leak. The positive check
# comes first and counts the arms that fired: an absence assertion over output that never
# reached a failure line would prove nothing, and neither would one over a single arm.
d=$(mk identity_never_rendered)
printf "AUTHOR_EMAIL_ALLOW='.*@test\\\\.invalid'\n" >>"$d/amh.conf"
identity_commit "$d" fixture.person@personal.example amh@test.invalid
identity_commit "$d" fixture.person@personal.example amh@test.invalid
identity_commit "$d" amh@test.invalid Root@Buildbox.Example
identity_commit "$d" 'nonemarker@host.(none)' lhmarker@localhost
identity_commit "$d" mdnsmarker@laptop.local ldmarker@box.localdomain
identity_commit "$d" barenamemarker amh@test.invalid
started=$SECONDS
out=$(run "$d")
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
personal_sha=$(git -C "$d" log -5 --format=%h | tail -1)
root_sha=$(git -C "$d" log -4 --format=%h | tail -1)
fired=$(grep -cE '^   FAIL  (author|committer) identity on commit ' <<<"$out")
name="a rejected address is located by field and commit, and never rendered, on every arm"
if [ "$rc" -eq 0 ] || [ "$fired" != 7 ] ||
	! grep -qF "author identity on commit $personal_sha (and 1 other commit(s)) does not match AUTHOR_EMAIL_ALLOW" <<<"$out" ||
	! grep -qF "committer identity on commit $root_sha is the machine's root account" <<<"$out"; then
	report no "$name" "expected 7 located identity failures; rc=$rc, fired=$fired" "$out"
elif grep -qiF -e 'fixture.person' -e 'personal.example' -e 'buildbox' -e 'nonemarker' \
	-e 'lhmarker' -e 'mdnsmarker' -e 'ldmarker' -e 'barenamemarker' <<<"$out"; then
	report no "$name" "an address, or part of one, reached the output" "$out"
else
	report ok "$name"
fi

# The forge's test merge (AMH ledger row DD036). A pull-request CI run checks out a merge the
# forge composed — the branch merged into the default, HEAD detached on it, no branch pointing
# at it — whose author the forge took from an account rather than from any commit, so no amend
# or force-push can change it. Every case builds the topology for real: a branch `feature` off
# the base carrying one commit by <branch-author>, then a HEAD by <head-author> in the shape
# named, with the committer left at the suite's allowed identity as the forge's own stands in.
#   test-merge  a --no-ff merge, detached, first parent the base, no branch at it: the forge's
#               shape, and the only one narrowed
#   on-branch   the same merge with HEAD on a branch
#   branch-tip  the same merge where only an `origin/` branch points, checked out detached —
#               what a CI that tests the branch tip rather than a test merge sees
#   reverse     detached, but the base merged INTO the branch: first parent the branch
#   octopus     detached, first parent the base, two branches merged at once
#   single      detached on an ordinary one-parent commit on top of the base
# Each case after the first pins one condition of the shape: delete it and that case goes green.
merge_fixture() { # <dir> <shape> <head-author> <branch-author>
	# Merge chatter goes to /dev/null: `-q` does not silence an octopus's strategy output.
	if ! (
		cd "$1" || exit 1
		base="origin/$DEFAULT_BRANCH_FIXTURE"
		# Whatever the case appended to amh.conf joins the base first, so every shape reads it.
		# Left uncommitted, the `commit -a` below files it on `feature` alone, and a HEAD that
		# does not carry `feature` runs with no allowlist at all — which is how `single` once
		# passed a disallowed address as merely well-formed.
		if ! git diff --quiet; then
			git commit -qam "fixture configuration"
			git update-ref "refs/remotes/$base" HEAD
		fi
		git checkout -q -b feature "$base"
		printf 'feature work\n' >>docs/STATE.md
		GIT_AUTHOR_EMAIL="$4" git commit -qam "feature work"
		case $2 in
		test-merge)
			git checkout -q --detach "$base"
			GIT_AUTHOR_EMAIL="$3" git merge -q --no-ff -m "Merge feature into base" feature
			;;
		on-branch)
			git checkout -q -b integration "$base"
			GIT_AUTHOR_EMAIL="$3" git merge -q --no-ff -m "Merge feature into integration" feature
			;;
		branch-tip)
			git checkout -q -b integration "$base"
			GIT_AUTHOR_EMAIL="$3" git merge -q --no-ff -m "Merge feature into integration" feature
			git update-ref refs/remotes/origin/integration HEAD
			git checkout -q --detach HEAD
			# Only the remote-tracking ref is left, as in a CI clone, so this case pins the
			# `origin/` half of the ref check and `on-branch` pins the local half.
			git branch -q -D integration
			;;
		reverse)
			# The base has to move, or merging it into the branch is a no-op.
			git checkout -q --detach "$base"
			printf 'base work\n' >notes.txt
			git add notes.txt
			git commit -qm "base work"
			git update-ref "refs/remotes/$base" HEAD
			git checkout -q --detach feature
			GIT_AUTHOR_EMAIL="$3" git merge -q --no-ff -m "Merge base into feature" "$base"
			;;
		octopus)
			git checkout -q -b feature2 "$base"
			printf 'more work\n' >notes.txt
			git add notes.txt
			GIT_AUTHOR_EMAIL="$4" git commit -qm "more work"
			git checkout -q --detach "$base"
			GIT_AUTHOR_EMAIL="$3" git merge -q --no-ff -m "Merge two branches into base" feature feature2
			;;
		single)
			git checkout -q --detach "$base"
			printf 'single work\n' >notes.txt
			git add notes.txt
			GIT_AUTHOR_EMAIL="$3" git commit -qm "single work"
			;;
		esac
	) >/dev/null 2>&1; then
		printf 'FIXTURE ERROR: building the %s topology failed\n' "$2" >&2
		exit 1
	fi
	# The premise, read back: HEAD exists, carries the author on trial, and has the shape
	# asked for. A case whose merge quietly fast-forwarded, whose HEAD stayed on a branch, or
	# whose tip no `origin/` branch carried would assert against a topology it never built.
	local got want parents detached first_in_base=no referenced
	got=$(git -C "$1" log -1 --format=%ae)
	parents=$(git -C "$1" log -1 --format=%p | wc -w | tr -d ' ')
	detached=$(git -C "$1" symbolic-ref -q HEAD >/dev/null && printf no || printf yes)
	git -C "$1" merge-base --is-ancestor HEAD^1 "origin/$DEFAULT_BRANCH_FIXTURE" && first_in_base=yes
	referenced=$([ -n "$(git -C "$1" for-each-ref --points-at HEAD refs/heads refs/remotes/origin)" ] && printf yes || printf no)
	case $2 in
	test-merge) want="yes 2 yes no" ;;
	on-branch) want="no 2 yes yes" ;;
	branch-tip) want="yes 2 yes yes" ;;
	reverse) want="yes 2 no no" ;;
	octopus) want="yes 3 yes no" ;;
	single) want="yes 1 yes no" ;;
	esac
	if [ "$got" != "$3" ] || [ "$detached $parents $first_in_base $referenced" != "$want" ]; then
		printf 'FIXTURE ERROR: %s HEAD is [detached parents first-in-base referenced: %s], wanted [%s]; author matched: %s\n' \
			"$2" "$detached $parents $first_in_base $referenced" "$want" "$([ "$got" = "$3" ] && echo yes || echo no)" >&2
		exit 1
	fi
}

# The reported case, rebuilt: every commit on the branch is admitted, and only the forge's
# merge carries an address outside the allowlist. It must pass, say why the merge went
# unjudged, count only the branch's commit — and, like every line this rung prints, never
# render the address it set aside.
d=$(mk identity_test_merge)
printf "AUTHOR_EMAIL_ALLOW='.*@test\\\\.invalid'\n" >>"$d/amh.conf"
merge_fixture "$d" test-merge fixture.person@personal.example amh@test.invalid
expect_pass_not_saying "the forge's test merge is not judged, and the rung says so without the address" "$d" \
	'fixture\.person|personal\.example' \
	"   note  HEAD ($(git -C "$d" rev-parse --short HEAD)) is a detached merge into main"
expect_pass_saying "...and the window it judges instead is the branch the merge carries" "$d" \
	"   ok    2 distinct field/address pair(s) over 1 commit(s); all well-formed and admitted by AUTHOR_EMAIL_ALLOW"

# Not judging the merge must not mean not judging the branch: the window moves to HEAD^2,
# it does not empty.
d=$(mk identity_test_merge_branch_bad)
printf "AUTHOR_EMAIL_ALLOW='.*@test\\\\.invalid'\n" >>"$d/amh.conf"
merge_fixture "$d" test-merge amh@test.invalid fixture.person@personal.example
expect_fail "under the forge's test merge the branch's own commits are still judged" "$d" \
	"author identity on commit $(git -C "$d" rev-parse --short HEAD^2) does not match AUTHOR_EMAIL_ALLOW"

for shape in on-branch branch-tip reverse octopus single; do
	d=$(mk "identity_merge_$shape")
	printf "AUTHOR_EMAIL_ALLOW='.*@test\\\\.invalid'\n" >>"$d/amh.conf"
	merge_fixture "$d" "$shape" fixture.person@personal.example amh@test.invalid
	expect_fail "a HEAD shaped '$shape' is not the forge's test merge and is judged like any commit" "$d" \
		"author identity on commit $(git -C "$d" rev-parse --short HEAD) does not match AUTHOR_EMAIL_ALLOW"
done

# The branch-ref probe's own failure. Read as "no branch points here", an error from
# `for-each-ref` would narrow the window, and nothing about the output would say so. The
# topology IS the forge's shape, so only that probe's error separates this FAIL from the
# narrowed pass above; the stub fails `for-each-ref` alone, which nothing else the ladder
# runs calls.
d=$(mk identity_test_merge_ref_probe_fails)
printf "AUTHOR_EMAIL_ALLOW='.*@test\\\\.invalid'\n" >>"$d/amh.conf"
merge_fixture "$d" test-merge fixture.person@personal.example amh@test.invalid
mkdir -p "$d/stub-bin"
real_git=$(command -v git)
cat >"$d/stub-bin/git" <<STUB
#!/bin/sh
case "\$1" in for-each-ref) exit 128 ;; esac
exec "$real_git" "\$@"
STUB
chmod +x "$d/stub-bin/git"
name="a branch-ref probe that errors reads as a branch pointing here, never as narrowing"
started=$SECONDS
out=$(cd "$d" && CI=1 env PATH="$d/stub-bin:$PATH" scripts/ladder.sh --guards-only 2>&1)
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
if [ "$rc" -ne 0 ] && ! grep -q '^   note  HEAD (' <<<"$out" &&
	grep -qF "author identity on commit $(git -C "$d" rev-parse --short HEAD) does not match AUTHOR_EMAIL_ALLOW" <<<"$out"; then
	report ok "$name"
else
	report no "$name" "rc=$rc" "$out"
fi

# AMH ledger row D019's shape, in the branch whose whole purpose is to be LOUDER when
# the guard is switched off by something that is not its subject. Nothing covered it —
# not for this guard and not for the poison-token scan it was modelled on — so demoting
# the warn to a skip stayed green.
d=$(mk identity_no_upstream)
git -C "$d" update-ref -d "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE"
# Verdict word AND subject, and both halves are load-bearing. Deleting the ref makes the
# poison-token rung warn in nearly the same words, so a pattern matching only the shared
# condition is satisfied whichever rung printed it; and the message text alone survives a
# demotion to `skip` unchanged, so grepping the text proved only that the words exist
# somewhere. Both mistakes were made here before this line read the way it does.
expect_warn "with no upstream ref the guard says it checked NOTHING" "$d" \
	"   WARN  author identity is unguarded locally: no main reference"

# The recovery the two missing-ref warnings print has to RECOVER. In a single-branch clone a
# bare `git fetch origin <default>` exits 0 and creates no remote-tracking ref, so advice in
# that spelling leaves both rungs exactly as inert as before. The advice is read back out of
# the ladder's own output and run in a real single-branch clone of a local remote — no
# network — and the ref must exist afterwards. The premise is checked too: a clone that
# already had the ref would pass whatever the advice said.
d=$(mk fetch_advice)
# The remote needs a branch actually NAMED like the fixture's default: `mk` leaves whatever
# name `git init` chose (init.defaultBranch varies by host), and the fetch would then fail for
# a reason that has nothing to do with the advice.
git -C "$d" update-ref "refs/heads/$DEFAULT_BRANCH_FIXTURE" HEAD
git -C "$d" branch -q feature
git clone -q --bare "$d" "$WORK/fetch_advice_remote.git"
clone="$WORK/fetch_advice_clone"
git clone -q --single-branch --branch feature "$WORK/fetch_advice_remote.git" "$clone"
name="the missing-ref advice creates the ref in a single-branch clone"
started=$SECONDS
out=$(cd "$clone" && CI=1 scripts/ladder.sh --guards-only 2>&1)
# Both rungs print the advice, and both copies are on trial: they must be the same command,
# so one run of it settles the pair.
# shellcheck disable=SC2016 # the backticks are the ladder's markdown quoting around the command
advice=$(sed -n 's/^   WARN  .*Fetch it (`\(git fetch [^`]*\)`).*/\1/p' <<<"$out" | sort -u)
read -ra advised <<<"$advice"
if git -C "$clone" rev-parse --verify -q "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE" >/dev/null; then
	report no "$name" "FIXTURE ERROR: the single-branch clone already has the ref, so this proves nothing"
elif [ "$(grep -c '^   WARN  .*Fetch it (' <<<"$out")" != 2 ] || [ "$(printf '%s\n' "$advice" | wc -l)" -ne 1 ]; then
	report no "$name" "expected the poison-token and identity rungs to print ONE identical fetch" "$out"
elif [ "${#advised[@]}" -lt 3 ] || [ "${advised[0]}" != git ] || [ "${advised[1]}" != fetch ]; then
	report no "$name" "the advice is not a git fetch: $advice" "$out"
elif ! (cd "$clone" && "${advised[@]}" >/dev/null 2>&1); then
	report no "$name" "the advised command failed: $advice"
elif ! git -C "$clone" rev-parse --verify -q "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE" >/dev/null; then
	report no "$name" "the advised command succeeded and the ref is still absent: $advice"
else
	FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
	report ok "$name"
fi

# --- local advisories
# Warn-only and skipped in CI, so `run()` can never reach them: assert on the text.
d=$(mk advisory_rules)
sed_in_place "s|^RULE_FILES=''|RULE_FILES='amh.conf'|" "$d/amh.conf"
printf '\n# an uncommitted legislation edit\n' >>"$d/amh.conf"
started=$SECONDS
out=$(run_local "$d")
elapsed=$((SECONDS - started))
FIXTURE_ELAPSED_SECONDS=$elapsed
if grep -qF "touches legislation" <<<"$out"; then
	report ok "an uncommitted legislation edit warns"
else
	report no "an uncommitted legislation edit warns" "no rule-review warning" "$out"
fi

# A completed plan may now retire whole into the optional archive. The advisory is coaching,
# not enforcement, but deletion-only coaching directly contradicts P2/P16 at the action point.
d=$(mk advisory_plan_lifecycle)
mkdir -p "$d/docs/plans"
printf '# completed plan\n' >"$d/docs/plans/completed.md"
started=$SECONDS
out=$(run_local "$d")
elapsed=$((SECONDS - started))
FIXTURE_ELAPSED_SECONDS=$elapsed
if grep -qF "Move a completed plan worth retaining whole to docs/history/ when that archive tier exists; otherwise delete it" <<<"$out"; then
	report ok "an orphaned plan is coached toward archive-or-delete"
else
	report no "an orphaned plan is coached toward archive-or-delete" "no archive-or-delete warning" "$out"
fi

# The abandoned-advisory line: the only visible consequence of clearing a destructive
# prompt by dropping the deletion. Both directions matter — an advisory that was
# re-attempted must NOT be listed, or the line degrades into "you used rm today" and
# stops meaning anything. The state file is pointed at the fixture's own directory, so
# this asserts the ladder's plumbing to the guard rather than whatever /tmp happens to hold.
d=$(mk advisory_destructive_abandoned)
started=$SECONDS
# Driven through the HOOK path, not `--command`, because that is the only path where a pass
# means the command runs next — and therefore the only one that records a re-attempt. Using
# `--command` here would leave the resumed target listed, which is exactly what the rail now
# says about an inspection: asking the guard about text twice is not doing anything twice.
hook() { printf '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"%s"}}' "$1"; }
out=$(cd "$d" && DESTRUCTIVE_ADVISORY_STATE="$d/dstate" bash -c '
	h() { printf "{\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$1\"}}"; }
	h "rm -rf /tmp/fixture-abandoned" | scripts/command-guard.sh >/dev/null 2>&1
	h "rm -rf /tmp/fixture-resumed"   | scripts/command-guard.sh >/dev/null 2>&1
	h "rm -rf /tmp/fixture-resumed"   | scripts/command-guard.sh >/dev/null 2>&1
	env -u CI scripts/ladder.sh --guards-only 2>&1')
elapsed=$((SECONDS - started))
FIXTURE_ELAPSED_SECONDS=$elapsed
if ! grep -qF "never re-attempted under this exact text" <<<"$out"; then
	report no "an abandoned destructive advisory is named in the ladder" "no note line" "$out"
elif ! grep -qF "/tmp/fixture-abandoned" <<<"$out"; then
	report no "an abandoned destructive advisory is named in the ladder" "the note omitted the abandoned target" "$out"
elif grep -qF "/tmp/fixture-resumed" <<<"$out"; then
	report no "an abandoned destructive advisory is named in the ladder" "the note listed a re-attempted target" "$out"
elif grep -qE "(WARN|FAIL) +destructive advisories" <<<"$out"; then
	report no "an abandoned destructive advisory is named in the ladder" "the line is a verdict; it must be a note" "$out"
elif ! grep -qF "guards clean (0 warning(s))" <<<"$out"; then
	# The label is not the property. `note` earns its place only by touching no counter,
	# so this asserts the COUNT in the verdict line: a `note` that increments WARNS reads
	# identically above and turns this fixture red — which the label check alone did not.
	report no "an abandoned destructive advisory is named in the ladder" "the note moved the warning count" "$out"
else
	report ok "an abandoned destructive advisory is named in the ladder"
fi

d=$(mk advisory_ci)
sed_in_place "s|^RULE_FILES=''|RULE_FILES='amh.conf'|" "$d/amh.conf"
printf '\n# an uncommitted legislation edit\n' >>"$d/amh.conf"
started=$SECONDS
out=$(run "$d")
elapsed=$((SECONDS - started))
FIXTURE_ELAPSED_SECONDS=$elapsed
if grep -qF "Local advisories" <<<"$out"; then
	report no "advisories stay out of CI" "the advisory section ran under CI=1" "$out"
else
	report ok "advisories stay out of CI"
fi

# A state file listed FIRST among more changed paths than two pipe buffers hold. The advisory
# asked `printf | grep -qF` under `pipefail`: grep matched the first line and exited, the writer
# took EPIPE, and the pipeline's failure read as "the state file is not among them" — on every
# run, because 64 KiB is all the pipe can hold before grep has read anything (AMH ledger row
# DD110). The paths are DELETED on the branch, so the scan rungs have no files to read and the
# case stays fast. "Local advisories" is checked first, so the absence below is not over nothing.
d=$(mk advisory_state_file_long_list)
(
	cd "$d" || exit 1
	# Git for Windows cannot index a path past 260 characters without this (AMH ledger row
	# DD135); Git elsewhere ignores it.
	git config core.longpaths true || exit 1
	mkdir zz || exit 1
	pad=$(printf '%0200d' 0)
	for ((i = 1; i <= 1000; i++)); do : >"zz/$pad-$i" || exit 1; done
	git add -A && git commit -qm "a thousand long paths" &&
		git update-ref "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE" HEAD &&
		git rm -rq zz &&
		printf -- '- 2026-01-02 — the long paths removed.\n' >>docs/STATE.md &&
		git commit -qam "the long paths removed, with a changelog line"
) >/dev/null 2>&1
# The setup is checked, not trusted: a branch with no diff prints the advisory section too, and
# this case would then pass over a predicate it never reached.
listing=$(git -C "$d" diff --name-only "origin/$DEFAULT_BRANCH_FIXTURE...HEAD" 2>/dev/null)
started=$SECONDS
out=$(run_local "$d")
elapsed=$((SECONDS - started))
FIXTURE_ELAPSED_SECONDS=$elapsed
if [ "${listing%%$'\n'*}" != docs/STATE.md ] || [ "${#listing}" -le 131072 ]; then
	report no "a state file listed first among 200 KiB of changed paths is seen" \
		"setup: the branch does not list docs/STATE.md first among more than 128 KiB of paths (${#listing} bytes)"
elif ! grep -qF "Local advisories" <<<"$out"; then
	report no "a state file listed first among 200 KiB of changed paths is seen" "the advisory section did not run" "$out"
elif grep -qF "changelog line is probably missing" <<<"$out"; then
	report no "a state file listed first among 200 KiB of changed paths is seen" \
		"the advisory read the listed state file as missing — an early-exiting reader under pipefail" "$out"
else
	report ok "a state file listed first among 200 KiB of changed paths is seen"
fi

# The section's `ok` waited on the GLOBAL warning count, so another rung's WARN — here the size
# band's — left it with no line at all (AMH ledger row DD150).
d=$(mk advisory_ok_beside_another_warn)
state_bytes "$d" $((15 * 1024))
(cd "$d" && git commit -qam "grow crossing the compression trigger" &&
	git update-ref "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE" HEAD)
started=$SECONDS
out=$(run_local "$d")
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
rc=$?
section_out=$(printf '%s\n' "$out" | sed -n '/^▸ Local advisories/,/^▸ /p')
if [ "$rc" -ne 0 ]; then
	report no "the advisories print their ok beside another rung's warning" "expected exit 0, got $rc" "$out"
elif ! grep -q '^   WARN ' <<<"$out"; then
	report no "the advisories print their ok beside another rung's warning" "setup: no other rung warned" "$out"
elif ! grep -qF "   ok    nothing to flag" <<<"$section_out"; then
	report no "the advisories print their ok beside another rung's warning" "no ok line in the advisory section" "$out"
else
	report ok "the advisories print their ok beside another rung's warning"
fi

# With no remote-tracking ref for the default branch, the first two advisories skipped in silence.
d=$(mk advisory_no_origin)
git -C "$d" update-ref -d "refs/remotes/origin/$DEFAULT_BRANCH_FIXTURE"
started=$SECONDS
out=$(run_local "$d")
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
if [ "$rc" -eq 0 ] &&
	grep -qF "   skip  no origin/main here — the missing-changelog-line and behind-the-default-branch advisories did not run" <<<"$out" &&
	grep -qF "   ok    nothing to flag in the advisories that ran" <<<"$out"; then
	report ok "with no origin ref the advisories say which two did not run"
else
	report no "with no origin ref the advisories say which two did not run" "expected exit 0, the skip line and the qualified ok; got exit $rc" "$out"
fi

# The other direction: an advisory of its own that warns leaves no `ok` in the section.
d=$(mk advisory_own_warn_no_ok)
sed_in_place "s|^RULE_FILES=''|RULE_FILES='amh.conf'|" "$d/amh.conf"
printf '\n# an uncommitted legislation edit\n' >>"$d/amh.conf"
started=$SECONDS
out=$(run_local "$d")
rc=$?
FIXTURE_ELAPSED_SECONDS=$((SECONDS - started))
section_out=$(printf '%s\n' "$out" | sed -n '/^▸ Local advisories/,/^▸ /p')
if [ "$rc" -eq 0 ] && grep -qF "touches legislation" <<<"$section_out" &&
	! grep -qF "nothing to flag" <<<"$section_out"; then
	report ok "an advisory that warns leaves the section without its ok"
else
	report no "an advisory that warns leaves the section without its ok" "expected exit 0, the warning and no ok; got exit $rc" "$out"
fi

# --- the verdict's subject: which commit, and whether the tree IS that commit
# The ladder printed "green" for three releases without ever saying green OF WHAT
# (AMH ledger row DA025). Every case below is asserted on the VERDICT LINE, because that
# is the line a reader takes away, and each of the four states is separately silent: the
# dirty rendering and the clean one are one word apart, and the two "cannot tell" states
# read exactly like a clean tree if the code collapses them.
d=$(mk subject_clean)
sha=$(git -C "$d" rev-parse --short HEAD)
# The real short sha, not a pattern. Grepping `HEAD ` alone would be satisfied by a line
# that printed the word and no commit — which is the defect, spelled differently.
expect_verdict "the verdict names its commit and a clean worktree" run "$d" 0 \
	" — HEAD $sha, worktree clean"

# Dirty is the case the line exists FOR: the ladder verifies the working tree, so a green
# run attributed to HEAD alone is a claim about a commit nobody verified. The count is
# asserted too — a constant here would report every dirty tree as one path.
d=$(mk subject_dirty)
sha=$(git -C "$d" rev-parse --short HEAD)
printf '\n# an uncommitted edit\n' >>"$d/amh.conf"
printf 'untracked\n' >"$d/untracked-file"
expect_verdict "a dirty worktree is named, counted, and NOT attributed to HEAD" run "$d" 0 \
	" — HEAD $sha + 2 uncommitted path(s) — the tree just verified is NOT that commit"

# The probe honours .gitignore. Without that the first adopter with a build directory gets
# "dirty" on every run, learns the line means nothing, and the clean/dirty distinction is
# dead on arrival.
d=$(mk subject_ignored_is_clean)
printf 'ignored/\n' >"$d/.gitignore"
mkdir -p "$d/ignored"
printf 'x\n' >"$d/ignored/artifact"
git -C "$d" add -A >/dev/null 2>&1
git -C "$d" commit -qm "ignore rule" >/dev/null 2>&1
sha=$(git -C "$d" rev-parse --short HEAD)
expect_verdict "an ignored path does not make the worktree dirty" run "$d" 0 \
	" — HEAD $sha, worktree clean"

# ...but `status.showUntrackedFiles=no` must NOT make it clean, and this is the case the
# probe is built the way it is for. The key is settable in .git/config or in a user-level
# ~/.gitconfig, neither of which is in the tree, so nothing else in this suite or in the
# ladder can see it. With `git status --porcelain` as the probe the ladder FAILS on the
# untracked file below while its verdict line calls the tree clean — a guard failing on
# content the verdict attributes to a commit that does not contain it.
d=$(mk subject_untracked_hidden_from_status)
sha=$(git -C "$d" rev-parse --short HEAD)
git -C "$d" config status.showUntrackedFiles no
printf 'untracked\n' >"$d/not-in-head"
expect_verdict "an untracked file hidden from git status still reads as dirty" run "$d" 0 \
	" — HEAD $sha + 1 uncommitted path(s) — the tree just verified is NOT that commit"

# No repository at all. Naming no commit is the honest answer; the failure mode being
# closed is a line that says "worktree clean" about a tree git was never asked about.
#
# NOTE the assumption this fixture rests on, since it is not local to the fixture: $WORK
# comes from `mktemp -d`, and if TMPDIR pointed inside a git checkout, `has_git` would
# resolve the ENCLOSING repository and this case would go red rather than silently green.
d=$(mk subject_no_git)
rm -rf "$d/.git"
expect_verdict "with no repository the verdict names no commit" run "$d" 0 \
	"git names no repository from here, so this verdict names no commit"

# An initialised repository with nothing committed. Distinct from the case above — there
# IS a repository — and distinct from clean, which is what it would collapse into if the
# empty `rev-parse` output were treated as a sha.
d=$(mk subject_unborn_head)
rm -rf "$d/.git"
git -C "$d" init -q
expect_verdict "an unborn HEAD is named as such, not rendered as clean" run "$d" 0 \
	"no commit yet (unborn HEAD)"

# State (b): git present, git refusing to answer. A corrupt index is the reachable trigger
# — verified, and unlike a stale index.lock, which leaves `git diff` exiting 0. Without
# this case the whole rc branch could be deleted with the suite green, and the rendering
# would silently become "worktree clean" for a tree nobody could read: D-019's rule, in the
# one place where the honest answer is that there is no answer.
#
# Exit 0 is the expectation and it is not an oversight: a fixture's guards survive a corrupt
# index (the scans that read it fall back or go vacuous), so this case isolates the RENDERING
# rather than riding on a failure. The red verdict gets its own fixture below.
d=$(mk subject_git_unreadable)
sha=$(git -C "$d" rev-parse --short HEAD)
printf 'JUNKJUNKJUNK' >"$d/.git/index"
expect_verdict "an unreadable worktree state is UNKNOWN, never clean" run "$d" 0 \
	" — HEAD $sha, worktree state UNKNOWN (git would not report it)"

# The `✗ guards:` red verdict. Committed rather than left untracked, so the assertion is
# about the red rendering and not about the dirty one it would otherwise pick up.
d=$(mk subject_red_guards)
printf '#!/usr/bin/env bash\nexit 1\n' >"$d/scripts/guards/always-fails.sh"
chmod +x "$d/scripts/guards/always-fails.sh"
git -C "$d" add -A >/dev/null 2>&1
git -C "$d" commit -qm "a failing repo-local guard" >/dev/null 2>&1
sha=$(git -C "$d" rev-parse --short HEAD)
expect_verdict "the red guards verdict names its subject" run "$d" 1 \
	"✗ guards: 1 failure(s), 0 warning(s) — HEAD $sha, worktree clean"

# The two `✗ ladder red` verdicts below rung 3, which --guards-only can never reach.
d=$(mk subject_red_no_verify)
sha=$(git -C "$d" rev-parse --short HEAD)
expect_verdict "the missing-verification-rung verdict names its subject" run_full "$d" 1 \
	"✗ ladder red — HEAD $sha, worktree clean"

d=$(mk subject_red_verify_fails)
printf '#!/usr/bin/env bash\nexit 1\n' >"$d/scripts/verify.sh"
chmod +x "$d/scripts/verify.sh"
git -C "$d" add -A >/dev/null 2>&1
git -C "$d" commit -qm "a failing verification set" >/dev/null 2>&1
sha=$(git -C "$d" rev-parse --short HEAD)
expect_verdict "the failed-verification verdict names its subject" run_full "$d" 1 \
	"✗ ladder red (verification set failed) — HEAD $sha, worktree clean"

# The green full-ladder verdict, for the same reason: it is a different printf from the
# guards-only one and nothing else in this suite reaches it.
d=$(mk subject_green_full)
printf '#!/usr/bin/env bash\nexit 0\n' >"$d/scripts/verify.sh"
chmod +x "$d/scripts/verify.sh"
git -C "$d" add -A >/dev/null 2>&1
git -C "$d" commit -qm "a passing verification set" >/dev/null 2>&1
sha=$(git -C "$d" rev-parse --short HEAD)
expect_verdict "the full green verdict names its subject" run_full "$d" 0 \
	"✓ ladder green"

# =============================================================================
printf '\n%d passed, %d failed, %d skipped\n' "$PASSED" "$FAILED" "$SKIPPED"
print_timing_summary
[ "$FAILED" -eq 0 ]
