#!/usr/bin/env bash
# Rung 3 of the ladder: this repository's full verification set.
#
# Yours, not shipped — one of the AMH ladder's two extension points, and the reason the
# shipped ladder never needs a local edit (docs/HARNESS_LOCAL.md).
#
# Invoked by scripts/ladder.sh, never directly by CI: CI runs the ladder, so the agent and CI
# execute the same entrypoint by construction and "green locally, red in CI" is never a
# forgotten lockstep (D-166). It is a different input: another commit, a staged or untracked file
# seen differently, the environment, or a step CI adds. The five Gradle rungs are ONE invocation — the same task set
# .github/workflows/build.yml used to spell out, now stated only here.
set -uo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

FAILS=0
step() { printf '\n   · %s\n' "$1"; }
bad() {
	printf '     FAIL %s\n' "$1"
	FAILS=$((FAILS + 1))
}

# DF-018: the shipped suite takes minutes and shares no state with the rungs below, so it runs
# beside them and is collected at the end. `nice` is best effort: it need not yield to a Gradle
# daemon, which runs in a session of its own.
SUITE_LOG=$(mktemp) || { printf '     FAIL no scratch file for the shipped suite\n'; exit 1; }
step "shipped guard fixture suite: started in the background, reported last"
nice -n 19 bash scripts/test-ladder-guards.sh >"$SUITE_LOG" 2>&1 &
SUITE_PID=$!
# Cut short: stop the suite and show how far it got. gradlew's JVM absorbs a Ctrl-C, so without
# the INT trap this script would go on to wait for the suite.
trap 'kill "$SUITE_PID" 2>/dev/null; cat "$SUITE_LOG"; rm -f "$SUITE_LOG"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

step "repo-local guard fixture suite (scripts/tests/local-guards.sh)"
if [ -f scripts/tests/local-guards.sh ]; then
	bash scripts/tests/local-guards.sh || bad "scripts/tests/local-guards.sh"
else
	# Not a skip: scripts/guards/ holds this repo's earned guards, and a suite that has
	# vanished is the one state that must be louder than a pass.
	bad "scripts/tests/local-guards.sh is missing — the repo-local guards under scripts/guards/ are untested"
fi

# -B keeps __pycache__ out of the tree; the suite also scans the real tree once (DE-010).
step "codemap tests (scripts/tests/codemap)"
python3 -B -m unittest discover -s scripts/tests/codemap -t scripts/tests/codemap -q ||
	bad "scripts/tests/codemap"

# If the session-start warm-up (D-173) is still in flight, say so: Gradle's inter-process lock
# serializes this build behind it (total wall time ≈ one cold build — expected, not a hang).
# Informational only — the lock IS the synchronization; no sentinel, no wait (DA-010).
if pgrep -f 'warm-gradle\.sh' >/dev/null 2>&1; then
	printf '     (Gradle warm-up still running — this build queues behind its lock; a long first\n'
	printf '      rung is expected, not a hang. Progress: ~/.gradle-warmup.log)\n'
fi

# CI's single Gradle invocation only ever PAYS the config-cache store cost (nothing reuses
# it), so skip it there; local sessions keep the cache — persistent daemon, repeated
# invocations, which is what it is for (D-161 U4, DA-017). These flags used to sit on
# build.yml's command line, which the shipped ladder has no way to forward.
GRADLE_ARGS=()
[ -n "${CI:-}${GITHUB_ACTIONS:-}" ] && GRADLE_ARGS=(--no-daemon --no-configuration-cache)

# DB-074: BOTH Android modules are linted. `:app:lintDebug` alone left every Android adapter in
# `:platform` unchecked — AGP reports a library's own findings only in that library's report — and
# two NewApi errors sat there unseen. Adding a module means adding its lint task here.
# DE-096: -PwarningsAsErrors=true fails every Kotlin compile on a warning, tests included; the
# build files leave it off, so only this set (and its DB-080 copies) is gated, never F-Droid.
step "domain + platform + app tests, lint (hard gate, both Android modules), debug APK, no Kotlin warnings"
./gradlew -PwarningsAsErrors=true :domain:test :platform:test :app:testDebugUnitTest \
	:platform:lintDebug :app:lintDebug :app:assembleDebug \
	${GRADLE_ARGS[@]+"${GRADLE_ARGS[@]}"} || bad "Gradle verification set"

step "shipped guard fixture suite (scripts/test-ladder-guards.sh)"
wait "$SUITE_PID"
SUITE_RC=$?
trap 'rm -f "$SUITE_LOG"' EXIT
cat "$SUITE_LOG"
[ "$SUITE_RC" = 0 ] || bad "scripts/test-ladder-guards.sh"

if [ "$FAILS" -gt 0 ]; then
	printf '\n   verification set: %d failure(s)\n' "$FAILS"
	exit 1
fi
printf '\n   verification set: clean\n'
