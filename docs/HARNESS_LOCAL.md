# HARNESS_LOCAL — what this repo adds on top of stock AMH

This repository runs the **Agentic Maintenance Harness**
([`faded-penguin021/AMH`](https://github.com/faded-penguin021/AMH)), adopted at **amh-v9.1.0**
and upgraded to **amh-v18.0.1** in full — 18.0.1 copied its fixture suite and manifest and owed
no prose (DF-001); the hand-applied seed prose and adapter steps of 17.1.0 and 18.0.0 landed with
their scripts in one commit (DE-069), on top of 17.0.0's (DE-042) and 15.1.0's (DD-066) — under
the `full` profile.
`AGENTS.md` is the constitution, `docs/PROTOCOLS.md` the procedures every session is bound by,
`docs/STATE.md` the working memory, `docs/LEDGER*.md` the permanent registry, `docs/RUNBOOK.md`
the playbooks, `scripts/ladder.sh` the one verification entrypoint.

**This file exists so an upgrade stays a file copy.** It is the single place recording every
way this repo differs from a stock install — so whoever upgrades can diff the shipped scripts,
read `harness/CHANGELOG.md` forward, and know exactly what local surface has to be re-checked
without reverse-engineering it from the tree. Keep it current in the same change that alters
any of it.

## The split, in one table

| | Files | Rule |
|---|---|---|
| **Shipped** | `scripts/{ladder,session-start,command-guard,redact,redact-tool-output,test-ladder-guards}.sh`, `scripts/MANIFEST.sha256` | **Never edit.** Parameter-free, they read `amh.conf` at runtime. The ladder's integrity rung hashes them against the manifest every run, so a local edit is reported rather than discovered a year later by whoever upgrades. |
| **Ours** | `amh.conf`, `scripts/verify.sh`, `scripts/guards/*.sh`, `scripts/bootstrap.sh`, `scripts/session-facts.sh`, `scripts/codemap.py`, `scripts/tests/local-guards.sh`, `scripts/tests/codemap/` | The extension points. Everything repo-specific goes in one of these — if a change fits none of them, the harness is missing an extension point; raise it upstream rather than carrying a local patch. |
| **Ours (prose)** | `AGENTS.md`, `CLAUDE.md`, `docs/{PROTOCOLS,STATE,RUNBOOK,LEDGER*}.md`, `docs/history/` | Seeded once, ours thereafter. Upgrades arrive as hand-applied notes, never a re-sync. |
| **Ours (config)** | `.github/workflows/*`, `.claude/settings.json`, `.codex/*`, `.agents/*` | Written only when absent. Diff each against its upstream template on an upgrade and take what applies. |

## Where our old harness went

The AMH was generalized *from* this repo, spun out, and diverged; converging meant deleting our
copy of everything upstream now owns. Our old ladder ran 11 numbered guards:

| Old guard | Now |
|---|---|
| 1 / 1a — STATE size band + compression landing | shipped `guard_state_size` (plus an edit-delta refinement we never had) |
| 1b — required sections | shipped `guard_state_structure` (also catches duplicate headings) |
| 1c — ledger rollover | shipped `guard_ledger_rollover` |
| 2 — skip-ci tokens | shipped `guard_poison_tokens`, token list in `POISON_TOKENS` |
| 3 / 4 / 7 — checkpoint, stale-branch, rule-review tripwires | shipped `advisories` |
| 5 — citation integrity + `[cited]` sync | shipped `guard_citations` |
| 8 / 10 — redact and command-guard self-tests | shipped `guard_rail_selftests` |
| 9 — secret-shape scan, **worktree half** | shipped `guard_secret_shapes` |
| 9 — secret-shape scan, **staged half** | **ours:** `scripts/guards/staged-secrets.sh` |
| 6 — F-Droid changelog cap | **ours:** `scripts/guards/fdroid-changelog.sh` |
| 11 — falsifiable doc-facts | **ours:** `scripts/guards/doc-facts.sh` |
| 5 — citation *prefix→file* mapping | **ours:** `scripts/guards/ledger-prefix.sh` |
| — no upstream rung — format-arg resolution | **ours:** `scripts/guards/format-args.sh` |

We **gained** three rungs with no local predecessor: `guard_author_identity`,
`guard_shipped_integrity` and `guard_repo_local`.

`docs/AGENTIC_HARNESS_PROMPT.md` — the v1.8 generalization of this harness — was deleted. It is
the AMH repository now, and a stale local snapshot would read as authoritative to a future
session while drifting against every upstream release.

## The ten repo-local guards, and why each is not upstream's job

- **`fdroid-changelog.sh`** — F-Droid flags a `whatsNew` over 500 **characters**, and it measures
  codepoints, not bytes. `wc -c` rejects a legal note full of em dashes. Only the current
  `versionCode`'s file is checked; existence is `release-preflight.yml`'s job, which knows
  whether the PR ships app code.
- **`doc-facts.sh`** — one machine anchor per load-bearing prose claim that has *already* drifted
  in a shipped commit. The incident-only bar is binding (DA-015): this is not a doc-testing
  framework, and a fact proposed without a named drift commit was reviewed out once already.
  Five anchors today: the Shizuku runtime-site count (`d66de4c`), the parenthesised sub-item
  citation form (`3949383` — the whole-word matcher makes the bare-suffixed form resolve to
  nothing, so the shipped citation rung stays green while a row loses its pointer, DB-022),
  the constitution's AMH version against `AMH_VERSION` (DB-019, where the two drifted apart
  because the constitution carried no number to compare), the `AMH_PROSE_VERSION` disclosure
  (`4e22273`, DC-031, the one warn branch below), and `AGENTS.md`'s 24,000-byte cap
  (`ade8486`, which left it at 24,088 and Antigravity's copy truncated, DE-060, DE-061).
- **`staged-secrets.sh`** — the shipped scan reads the working tree, which misses a secret that
  was staged and then edited out of the file on disk. The index is what `git commit` records.
- **`ledger-prefix.sh`** — the shipped citation guard pools every volume and asks only whether an
  ID resolves *somewhere*, which is right for it: it cannot know an adopter's volume naming.
  Here the naming is the rule, so a `DB-` row misfiled into `LEDGER_A.md` resolves cleanly and
  passes upstream.
- **`comment-budget.sh`** — the constitution puts durable prose in the `.md` tier and leaves a
  `D-NNN` pointer in the code, and nothing enforced it: the tree reached 7620 comment lines
  against 40651 lines of Kotlin, much of it re-telling a ledger row verbatim. Upstream cannot own
  this — it ships no language-aware scanner and has no view on an adopter's comment conventions.
  Three checks: a 12-line cap on any contiguous comment block (the structural one — narrative does
  not fit in 12 lines, so it has to go to the `.md` and leave a pointer); a per-module comment-line
  budget (which catches density arriving as hundreds of individually-reasonable two-line comments,
  the way the tree actually got here); and a provenance manifest, described below, which is a floor
  rather than a cap because the first two checks are what endanger it. Counting is a real Kotlin
  scan, not a grep for a leading slash: `//` inside a string is code, a raw string of `//` lines is
  code,
  and block comments nest. The fixture suite's `cb-rawstring` case exists to fail the naive
  implementation, and does. It also runs as a `--hook` mode; see the adapter table below.

  **Its one exemption, and what holds the line.** KDoc tag lines — `@param`, `@return`, `@throws`,
  `@see`, `@sample`, and *only* those five — do not count toward the block cap, because a
  seven-parameter KDoc cannot fit in 12 lines and counting them made deleting the parameter docs
  the cheapest way to pass. That is the guard's only hole, and a hole nobody counts grows one
  individually-reasonable entry at a time, which is precisely how the comment bloat happened.
  So the boundary is pinned three ways: five cases assert each exempt tag passes, two behavioural
  cases assert `@note` and `@property` still **fail**, and one case pins the exemption **regex
  literal** so any change to the set turns it red whatever the new tag is. That literal pin exists
  because the behavioural cases alone were not enough — the DA-005 pass widened the set to
  `@property|@constructor|@receiver`, the three a Kotlin repo would actually reach for, and every
  case stayed green. A prose claim of a tripwire that only covers one arbitrary tag is the
  enforcement asymmetry this file warns about elsewhere. **None of this prevents a session from
  widening the set** — it cannot; editing the guard and the fixtures together passes. What it buys
  is that the widening cannot be silent or accidental: it must appear in the diff of two files
  that are both in `RULE_FILES`, where the rule-review tripwire fires.
  Its third check is a **floor**, not a cap, and it is there because this guard is what endangers
  the thing it protects: `// Tasker` provenance markers are comments, so the budget's downward
  pressure falls on them too, and the first consolidation pass deleted four despite an explicit
  instruction not to. `ProvenanceTest` in `:domain` already floors provenance — but only for
  `BrightnessEngine.kt`, one of the 33 files that carry markers. Everywhere else the constitution's
  rule had nothing behind it.

  **That floor started as a tree-wide count and the count was not enough.** `grep -c '// Tasker' >=
  68` protects the *population*, never any individual marker: delete one from an algorithm, add one
  anywhere else, and the total is unchanged, so the guard passes while the ported logic has silently
  lost its audit trail. That is not an adversarial bypass — it is the shape of an ordinary
  maintenance change that splits or retires one ported path. So the unit is now a **record**, keyed
  by file plus the **Tasker source coordinates** the marker cites (`task535`, `prof759`, `act28`,
  `elements26`, `L15204`, `%AAB_*`) — ONE record per coordinate, so a record fails when and only
  when that reference is gone from that file. Enriching a marker, merging two that cite the same
  coordinate, and adding new provenance are all free; the manifest is a floor, not a whitelist. Its
  record count lives in the guard and is deliberately not restated here. Keying on coordinates
  rather than on the marker's text is what makes it livable: most markers were reworded by the
  consolidation that shipped this guard, each keeping its reference while shortening the prose, and
  a text-keyed manifest would have gone red on every one of them —
  a rule that fires on every honest prose edit gets regenerated by reflex until it means nothing.
  The rewrite paid for itself immediately: normalising this way found two markers in
  `BrightnessPolicyInput.kt` whose `act10/14` and `act26/27/28` coordinates the consolidation had
  dropped, while the tree-wide count sat at exactly 68 and passed. Its residue, stated because an
  overstated coverage claim is what stops the next reader checking: coordinates are normalised, so a
  marker **re-pointed** at a different sub-action of the same task is not detected, and records
  for markers citing no recognised coordinate degenerate to a per-file count (that count is a real
  floor, but it cannot say which marker left).
  Regenerate with `scripts/guards/comment-budget.sh --provenance-records`, which is the guard's own
  extractor — so the manifest cannot be normalised differently from the checker that reads it — and
  baseline it from the merge base, never a tree that is mid-change.
- **`format-args.sh`** — a string resource carrying a format specifier, passed to `toast()` as the
  call's only argument, throws `MissingFormatArgumentException` when the toast is shown. Nothing
  else in the tree can see it: the Kotlin compiler does not read `strings.xml`, the toast unit tests
  assert on resource IDs and discard the args, and lint's `StringFormatInvalid` is not on the
  ladder's path. DB-060 is the incident — a string gained `%1$d` for one caller and the other
  caller, on a screen no device round had exercised, crashed the app against a tagged release that
  did not. Upstream cannot own this: it ships no Android resource scanner.
  **It scans the vararg resolvers and nothing else, and that narrowness is the design.**
  `Resources.getString(int)` does not format — it is `getText(id).toString()`, and Compose's
  `stringResource(id)` delegates to it, so resolving a `%1$d` string through either renders the
  template rather than throwing, and `template.format(…)` afterwards is correct code this tree
  already contains. Only the vararg overload formats, and it formats even when the array is empty.
  **Two functions reach it here** — `Toaster.invoke(resId, vararg)` (D-131) and
  `ControlReceiver.flashDrop` (DB-035) — and `RESOLVERS` must name every one; an unnamed wrapper is
  a silent hole. A guard that also flagged `stringResource` would fail the ladder on correct code,
  which is how a rule gets regenerated away.
  **Three DA-005 rounds, each finding the last one wrong**, which is the honest provenance of this
  guard: the first draft asserted the wrong crash mechanism and scanned three functions that cannot
  produce it; the rewrite that fixed those was blind to `emptyArray()` spreads and to `flashDrop`
  entirely, and shipped two fixture cases whose bodies could not fail either way. The corrections to
  *that* have had no review. Its header states what it still does not catch (ids reaching a resolver
  through a variable or a runtime-empty spread, multi-line call sites, plurals/string-arrays, the
  space flag, wrong arg counts and types past zero, translations).

- **`python-edit.sh`** — the only one here that is not a ladder check at heart: a **pre-execution
  advisory** (DB-062), wired as a second `PreToolUse` hook beside the shipped command guard, which
  is integrity-hashed and so cannot host a repo-local rule. It blocks the FIRST inline-Python file
  edit per marker lifetime — once per container in practice, since the marker lives in `/tmp` with no
  session component (DB-063) — and passes every later one, mirroring the shipped guard's `.env` and
  destructive advisories. The objection is opacity, not danger: `Write`/`Edit` render a diff as the
  change happens, while a `python3 - <<EOF` heredoc is only checkable afterwards by reading the file
  back. One block makes that a choice rather than a reflex. Its ladder mode runs the matcher
  fixtures, because nothing inside the repo can verify the hook still *fires* — only a real command
  shows that. Its header states what it does not match (a script file, `sed -i` and friends,
  runtime-constructed commands, and every edit after the first).

- **`action-pins.sh`** — every remote action `uses:` is a 40-hex commit SHA carrying a `# vX.Y.Z`
  marker, every `docker://` image is a 64-hex sha256 digest, quoted block-mapping `uses` keys are
  included, while flow-style and multiline `uses`, explicit mapping keys, and escaped quoted keys
  fail closed as noncanonical workflow syntax (DB-085). One SHA never wears two markers,
  and one action+version never resolves to two commits (DB-076). Upstream
  cannot own this: the AMH ships no CI-supply-chain opinion, and the Scorecard rails these encode
  are this repository's own RUNBOOK playbook 8. **What it deliberately does not check is the thing
  you would want most**: whether a marker names the tag its SHA really belongs to. That needs
  `git ls-remote`, and the ladder is offline and deterministic, so a pin mislabelled *consistently*
  passes here and playbook 8 step 2 — resolve the tag on GitHub by hand — remains the only layer
  that sees it. What it does catch is the failure that actually happened, twice: Dependabot rewrites
  a SHA but its marker rewrite fails silently on lines with trailing prose after the version
  (DB-038), leaving the same commit labelled two ways across the tree. Both incidents were caught by
  eye, on a PR, by a reviewer who happened to look.

- **`codemap.sh`** — runs `python3 scripts/codemap.py check`: `codemap/features.toml` parses,
  every anchor resolves to exactly one top-level Kotlin symbol, every scanned file scans, and the
  committed `codemap/map.json` equals a fresh generation byte for byte (DE-021). Upstream cannot
  own this: the registry, the scanner and the map are this repository's own (DE-010), and the
  AMH ships no Kotlin reader. The tool holds the semantics and its tests in
  `scripts/tests/codemap/` define them; the guard only maps every non-zero status to exit 1 and
  names a missing `python3`. **It is not a duplication detector**, and it leaves three holes for
  review: deleting an anchor instead of updating it passes (the `features.toml` diff and the
  members it drops from the map diff show it), a feature nobody registers is invisible to every
  query and no check asks, and a Kotlin file not yet `git add`ed is outside the scan.

- **`redaction-wiring.sh`** — the Claude and Codex adapters (Antigravity's has no redaction) still declare `scripts/redact-tool-output.sh` in
  exactly one hook entry, under `PostToolUse`, in a group holding only the all-tools matcher (`*`
  for Claude, `.*` for Codex) and its hooks, and that entry equals the shipped one key for key,
  so an added `async`, `once` or `if`, a changed timeout or a lost shell pin fails; the Claude file
  must not set `disableAllHooks` (owner, DE-068). The hook fails open, so a deleted, narrowed or
  rewired one looks exactly like output that held no credential. Upstream's own `adapter-set.sh`
  checks this in the AMH repository and ships to no adopter. It reads both files with Python's
  `json` and `tomllib`, so it needs `python3` 3.11 or later. It cannot see whether the host loads
  the file or fires the hook, settings outside the tree (`~/.claude`, `settings.local.json`,
  managed policy, `~/.codex`), or other in-tree keys that could switch hooks off or starve them,
  such as a Codex `[features]` flag or a Claude `env`.

`scripts/tests/local-guards.sh` is their fixture suite — 173 cases, run by `scripts/verify.sh`.
Nothing upstream knows these guards exist, so without it their failure paths never execute. Three
of its cases cover `verify.sh` itself, whose background rung could lose a verdict (DF-018). Its
negative cases are the point: each was checked by mutating the guard it covers and confirming
exactly one case turns red.

**A repo-local guard's exit code is an interface, not just pass/fail (AMH 4.2.0, DB-023).**
Three verdicts: exit 0 passes, exit 2 whose *merged* output begins `WARN ` warns without turning
the ladder red, and every other non-zero fails. The marker is mandatory because bash exits 2 on
a syntax error — and `grep` and `diff` exit 2 on trouble — so an unmarked exit 2 is read as a
broken guard rather than a mild opinion. The contract is the **ladder's**: a workflow or script
calling a guard directly still reads any non-zero as failure, which is why nothing here invokes
`scripts/guards/*.sh` outside `scripts/ladder.sh`.

**Nine of the ten fail closed, deliberately, and `doc-facts.sh` carries the one warn branch.** A codepoint count over F-Droid's hard cap, a
secret in the index and a misfiled ledger prefix are wrong every time they fire, so the warn tier
— for a rule with legitimate exceptions nobody has enumerated — does not apply to them.
`action-pins.sh` joins them on the same test: a tag ref where a SHA belongs, an unlabelled pin and
two markers on one commit are each wrong every time, and the one judgement call it might have
wanted — is this marker the right *tag* — is the question it deliberately does not ask.
`codemap.sh` joins them too: a stale generated map or an anchor that resolves to nothing is wrong
every time, and `python3 scripts/codemap.py write` fixes the map in one command.
`redaction-wiring.sh` joins them as an exact pin of the shipped wiring: a few states it rejects
would still filter output, but telling them apart needs the host's rules for every key, and a
deliberate change costs only an edit to the guard.
`comment-budget.sh` was the one real candidate for the warn tier and was refused it: a budget that
only warns is a budget the next session spends, and warn fatigue is the documented failure mode
for exactly this shape of rule. The escape hatch is not a warning, it is the constants in the
guard's own header — raising one is visible in the diff and trips the rule-review tripwire, which
is the reviewable version of the same flexibility.
`doc-facts.sh` is the interesting one, and it is the only guard here that uses both tiers. Its
drift anchors are deliberate approximations and *can* fire on a true claim (an extra file naming
`ShizukuShell` without being a runtime dependency site, per that guard's own header). They stay
fail-closed anyway, because reconciling the prose against the code is the work the anchor exists
to force. Its one **warn** branch is the `AMH_PROSE_VERSION` split (DC-031), dormant while the keys
are equal as they are today: while the two version
keys differ and `AGENTS.md` discloses the gap, the guard prints a leading `WARN ` and exits 2, so
the debt stays audible on every run without holding the branch red for the duration of a state the
owner deliberately chose — failing closed there is how a rule gets deleted instead of obeyed. That
branch is *not* an exception to the fail-closed rule: drop the disclosure paragraph, or let it name
a different version, and the same guard exits 1. Choose the tier when you add a guard, and say here
which you chose and why.

## Every `amh.conf` value that differs from stock

| Key | Ours | Why |
|---|---|---|
| `AMH_PROSE_VERSION` | `18.0.1` (no stock key) | **Ours entirely.** The version whose binding prose the tree follows, against `AMH_VERSION` for the shipped scripts. The two are **equal today** — the 18.0.0 upgrade landed scripts and seed prose in one commit (DE-069), as 17.0.0 (DE-042) and 15.1.0 (DD-066) did and DC-036 had closed the earlier 9.2.0…14.0.0 split, and 18.0.1 owed no prose (DF-001) — so `doc-facts.sh` is silent on the pair. The key stays because the **Upgrading** section below reads the changelog forward from it, which is the reason it exists; while the two differ the guard warns every run and fails if `AGENTS.md` drops its disclosure sentence first. Set them equal only in the commit that lands the prose (DC-031, DC-036). |
| `BRANCH_PREFIX` | `claude` | Session branches are `claude/<topic>`, a short kebab-case name for the work; `AGENTS.md` **Git** overrules a harness-assigned name without the prefix (owner, DE-056). No rail reads the namespace. |
| `MERGE_MODE` | `branch-train` | DA-002: branches are cut from the newest session branch, superseded ones deleted unmerged, only the final superset squash-merged. |
| `REMOTE_FLAG` | `AAB_REMOTE` | Pre-existing neutral flag (D-176). See the adapter note below. |
| `LEDGER_LINE_CAP` | `1000` (stock 800) | The base volume closed at D-176 and `_A.md` at exactly 1000 lines (D-153, DA-001). Since AMH 5.1.0 the volume headers and the RUNBOOK name the key instead of restating the number, so **this cell is the last prose copy** — it is the one that must move with `amh.conf`. |
| `STATE_REQUIRED_SECTIONS` | `+ ## Decided non-items` | Where declined work is recorded; losing it invites re-litigating settled questions (D-162, DA-021). |
| `POISON_TOKENS` | `+ [no ci] [skip actions] [actions skip]` | D-115: `release-preflight.yml` enforces this wider set at PR time; the two must agree. |
| `CITATION_SCAN_PATHS` | `+ scripts` | The repo-local guards and `verify.sh` depend on ledger rows exactly as the Kotlin does. Safe because the shipped scripts name upstream's rows as `AMH ledger row D004` — a form the guard does not read as a citation. |
| `CITATION_EXCLUDE` | the two test paths | Their fixtures carry synthetic IDs by design. Scanning `scripts/` is safe by construction, not by luck: **upstream never writes a bare `D-NNN` in a shipped script** — it spells its own rows `AMH ledger row D004` precisely so an adopter's citation guard cannot resolve them (confirmed by the AMH maintainer, 2026-08-03; since 4.2.0 a guard in AMH's own repository fails if that ever stops being true, so the guarantee is enforced rather than promised). No upgrade check needed. Dropping the key would pull the shipped fixture suite's synthetic IDs into scope and report them as unresolved in a file we may never edit. |
| `AUTHOR_EMAIL_ALLOW` | three no-reply aliases | The owner's forge alias, GitHub's web-UI committer, and the agent's. States which identities are expected; no regex can tell a personal address from a work one. |
| `VERSION_FILE` | empty | This repo's version is a Kotlin DSL assignment in `app/build.gradle.kts`, not the first line of a plain file, so the release-window banner cannot read it. `release-preflight.yml` (D-124) enforces the version invariants instead. |
| `REQUIRED_TOOLS` | `bash git java python3` | The ladder and its fixture suites are shell/Git programs, while the Android verification set requires the JVM. `python3` is there because the output-redaction hook (AMH 15.0.0) stands down silently without it, and the banner is the only place that stand-down is reported. The session banner reports availability; nothing consumes the states. |
| `ADAPTER_FILES` | the Claude, Codex and Antigravity adapter paths; none of the Gemini CLI's (owner declined it, DE-069) | Names every adapter this repository ships. `configured` reports file presence, not that an integration or hook actually ran. |
| `RULE_FILES` | `+ CLAUDE.md`, `scripts/{guards,tests,bootstrap.sh,session-facts.sh,codemap.py,verify.sh}`, `scripts/{MANIFEST.sha256,redact-tool-output.sh}`, **`docs/HARNESS_LOCAL.md`**, **`docs/rebuild/DECIDED_NON_ITEMS.md`** | A repo-local guard is legislation exactly as a shipped one is, and `CLAUDE.md` must never diverge from the constitution it points at. The list must name every extension point `AGENTS.md` **Harness** admits, unshipped repo-local scripts included, or the rule-review tripwire has a hole exactly where local authority is widest. **This file** joined by owner decision (2026-09-04; recorded in the STATE changelog), the fourth doc in the list and the first that is neither constitution nor playbook: it is the authority on which scripts may never be edited, the adapter table saying which rails actually run, and this very table — the last prose copy of `LEDGER_LINE_CAP`. It went uncovered through two units that corrected the Codex-rail claim everywhere else while the most detailed statement of it sat here (DC-032, DC-034). **`DECIDED_NON_ITEMS.md`** joined by owner decision (2026-12-11, DE-088): its binding declines are legislation, and until then nothing prompted their review. |

## Adapter and CI notes

**`.claude/settings.json` translates `CLAUDE_CODE_REMOTE=true` into `AAB_REMOTE=1`.** Claude
Code on the web sets its own variable, and the shipped bootstrap reads only the neutral flag
`amh.conf` names. The translation belongs in the adapter — a vendor's environment variable must
never reach a shipped script or `amh.conf`. Since 16.0.0 its `exec` runs `bash
"${CLAUDE_PROJECT_DIR}"/scripts/session-start.sh`, as the stock hook does, so a lost execute bit
cannot stop the bootstrap.

**No `sandbox` block, by owner decision (2026-11-19, DE-042).** AMH 17.0.0's adapter turns on
Claude Code's shell sandbox; the owner declined it here because sessions already run inside a
Docker container, so a second sandbox inside it adds a layer without a new boundary. So
`.claude/settings.json` has no `sandbox` key and `bwrap socat` are not in `REQUIRED_TOOLS`. The two repo-local hooks
(`python-edit.sh`, `comment-budget.sh`) keep their own spelling and no `onFailure`, because the
16.0.0 note reaches only the four AMH hooks.

**The two AMH `PreToolUse` guards refuse the call when they fail (AMH 16.0.0).** The Claude
adapter anchors its AMH hooks at the project root and gives both pre-execution hooks — the command
guard on `Bash|PowerShell` and its `--pre-task` mode — `"onFailure": "block"`, so a crashed,
timed-out or missing guard is a stop instead of a silent pass. That holds on Claude Code 2.1.295 or
later; an older build ignores the key and lets the call run. Under this adapter on Windows, Git for
Windows is a hard requirement: without Git Bash every shell call is refused, and AMH is not usable.
`AGENTS.md` **Harness** holds the rule this wiring serves (report such a refusal, never work around
it); this paragraph moved here from there (DE-056).

> **Adoption hazard, learned the hard way.** Our pre-AMH `command-guard.sh` took a
> `--claude-hook` flag; the shipped one reads the hook payload on stdin with no flag. The moment
> `amh-init.sh` overwrote the script, the stale `PreToolUse` command began failing on every Bash
> call and blocked the whole session. **Update the adapter in the same step that installs the
> scripts**, before running anything else.

**`.github/workflows/build.yml`** invokes `scripts/ladder.sh` with no arguments. The shipped
ladder forwards nothing to Gradle, so the `--no-daemon --no-configuration-cache` pair that used
to sit on the CI command line now lives in `scripts/verify.sh`, which adds it when `CI` is set
(DA-017: CI's single invocation only ever pays the config-cache *store* cost). `verify.sh` runs
both fixture suites, the shipped one in the background beside Gradle (DF-018), so `build.yml` runs
them separately only after a failed ladder, to tell a red guard from a regressed one (DD-067).
The `ci.yml` that `amh-init` installs was deleted: `build.yml` already runs the ladder and
carries this repo's JDK/SDK/cache setup.

**`scripts/bootstrap.sh`** holds the Android SDK setup and the background Gradle warm-up
(D-173), and runs only when `AAB_REMOTE=1` — never implicitly on a developer machine.

**`scripts/session-facts.sh`** is the second repo-local script the harness does not ship, and it
exists because of a rule rather than a toolchain (DC-030). AMH 14.0.0 makes working memory
tree-relative, so `docs/STATE.md` may no longer record which release is newest or whether this
version is tagged. Striking that sentence and stopping there would just hand the question to
whoever resumes cold, so this script answers it live at every session start: the tree's
`versionName`/`versionCode` read straight from `app/build.gradle.kts`, the newest `v*` tag on
`origin`, whether this version is released, and the branch's position against `origin/main`.

It also fetches `origin` (bounded, and only once the tag probe reached it) and warns when HEAD can
fast-forward to any branch, whatever its name, with the `git merge --ff-only` that settles it: a
checkout left behind work a worktree session pushed under another branch name cost later sessions
their first turns (owner, 2026-10-25). Two exclusions keep it quiet where nothing was left behind:
a tip whose extra commits are all `[bot]`-authored (Dependabot), and, on the default branch, every
ref but its own `origin` counterpart, since each session branch is cut from it. A local-only
candidate is marked so, the suggested ref is shell-quoted, and it reports and never merges.

The shipped banner already has a release line, driven by `VERSION_FILE` and `RELEASE_TAG_PREFIX`,
and both are deliberately left empty: it reads the version from the **first line** of a file, and
this project's version lives inside `app/build.gradle.kts`. Setting them would have meant creating
a `VERSION` file — a second source of truth, free to drift from the build the release actually
ships. Reading the build file is the narrower answer.

It always exits 0 and degrades to an explicit `release status UNKNOWN`, plus the command that
settles it, in two distinct cases: `origin` unreachable, and no `timeout` binary available. The
second case **skips the probe entirely** rather than running it unbounded — the promise is that the
hook cannot stall a session, and an unbounded network call cannot keep that promise. Reachability is
judged by exit status alone, so a reachable origin with no tags reports "no `vX.Y.Z` tag exists yet",
which is a different fact from "could not reach origin"; conflating those two was a real bug caught
in review.

Two limits stated rather than implied: "newest tag" ranks plain `vMAJOR.MINOR.PATCH` only, so a
pre-release tag is ignored for ranking (the released/unreleased test for the current version is an
exact ref match and handles any string); and the ahead/behind counts read `origin/main` as just
fetched, or as last fetched when the fetch failed (the line says which), so a shallow clone
undercounts them.

**Only Claude Code runs it** — the hook is in `.claude/settings.json`, and Codex was not observed to
fire any repository hook (see the adapter table above), so for Codex this paragraph is the whole
of it. Antigravity's adapter wires only the shipped bootstrap, so the same holds there.

It **is** in `RULE_FILES`. The first draft left it out on the grounds that it only reports and
binds no one; the rule-review pass rejected that, and correctly. What it prints is the release
guidance every session reads before deciding whether a version is safe to work on, so wording that
drifts changes what agents believe while producing no advisory at all. Reporting is not the same as
harmless.

**`scripts/codemap.py`** is the third unshipped repo-local script, a stdlib-only Python 3.11+
index of the tracked Kotlin under `{app,domain,platform}/src/{main,debug,test}/kotlin`, so an
agent can find what already owns a feature before writing a second copy (DD-038 is the incident;
DE-010). Its answers are lexical,
never semantic. It answers `declarations`, `who-uses`, `impact`, `features`, `feature` and
`suspects`, and `write` regenerates `codemap/map.json` from `codemap/features.toml`; it fails
loudly, never with a smaller answer, on a git failure, an unreadable tracked file, invalid UTF-8,
unclosed lexical input or unsupported syntax between declarations (a statement inside a
declaration's tail is invalid Kotlin, left to the compiler). `scripts/verify.sh` runs its tests
in `scripts/tests/codemap/`, and `codemap.sh` runs its `check` on every ladder (DE-021). It takes
no parser dependency, CI never commits the map (D1 (a), DE-012), no symbol-level graph is
committed and no LLM audit joins the ladder; these decisions are held by review, not by a guard
(DE-022). It is in `RULE_FILES` because `AGENTS.md` → Harness lists every unshipped
repo-local script there.

## Adding an agent adapter

`AGENTS.md` is the constitution for every agent; an adapter is wiring only, and lives in a
dot-dir (`.claude/`, `.codex/`, `.agents/`). A new one must:

- run `scripts/session-start.sh` at session start;
- translate its own vendor environment variables into the neutral flag `amh.conf` names — **in
  the adapter, never in a shipped script** (that is what the `CLAUDE_CODE_REMOTE` → `AAB_REMOTE`
  line above is);
- mirror the deny rails — environment dumps, force-push, pushing to `main` — if the agent
  supports permission rules;
- wire `scripts/command-guard.sh` as a pre-execution check if the agent supports hooks;
- pipe tool output through `scripts/redact.sh` if the agent has an output-filter hook, using
  `scripts/redact-tool-output.sh` where that hook rewrites a tool RESULT rather than a stream;
- honour one session, one branch;
- add its config file to `RULE_FILES` in `amh.conf`, so a diff to it trips the rule-review
  tripwire;
- classify its dot-dir as `nonships` in `release-preflight.yml`'s `classify_path`, which fails
  closed on any path it does not know (DE-069).

**State which of those layers the adapter actually provides, honestly**, in the adapter's own
`$comment` field, or, for a host whose config admits no comment, in this file and the adapter's
own prose. A false coverage claim is what stops the next reader checking by hand. The three that
exist today:

| Adapter | Bootstrap | Command rail | Deny rails | Output redaction | Comment rail | Inline-Python rail |
|---|---|---|---|---|---|---|
| `.claude/settings.json` | yes (SessionStart hook, with the remote-flag translation; a second hook runs the repo-local `scripts/session-facts.sh`) | yes (PreToolUse on `Bash\|PowerShell`, stdin payload) | yes | configured, **not observed here** (PostToolUse on every tool → `redact-tool-output.sh`, AMH 15.0.0; fail-open, successful calls only, `redact.sh`'s shapes only, needs `python3`; `scripts/guards/redaction-wiring.sh` checks the declaration is still present, never that it fires) | yes (PostToolUse on `Edit\|Write\|MultiEdit` → `comment-budget.sh --hook`, block cap only) | yes (second PreToolUse hook → `python-edit.sh --hook`, first match only) |
| `.codex/config.toml` + `.codex/rules/amh.rules` | declared; **not observed to fire** on codex 0.152.1 or 0.153.2 — see below | declared; **not observed to fire** on either version, which would leave `command-guard.sh` an uncalled script for Codex | yes — the `.rules` prefix policy is loaded (`--ignore-rules` exists to skip it); its path vocabulary is narrower than a hook's | declared (`[[hooks.PostToolUse]]` → `redact-tool-output.sh`, which blocks and substitutes rather than rewriting); **not observed to fire**, like its other hooks; `redaction-wiring.sh` checks the declaration is still present | **no** — neither a shell hook nor a prefix rule can judge a file an edit tool wrote; `AGENTS.md` rule 12 is the immediate layer | **no** — `AGENTS.md` rule 17 is the only layer standing |
| `.agents/hooks.json` (+ `.agents/rules/`, `.agents/agents/`) | declared (`SessionStart` → `session-start.sh --json=inject-steps`); **not observed here** | declared (`PreToolUse` on `run_command`); **not observed here** | **no** — Antigravity keeps permissions in user settings only | **no** — its `PostToolUse` sees no output | **no** | **no** |

**On the comment rail specifically.** The ladder guard is the coverage; the hook is only
*salience*. A rule that lands solely in a ladder run arrives after the narrative is written and
the session has moved on, which is why the same check also runs on the edit that writes it. The
hook cannot block — `PostToolUse` fires after the tool has already run — and it exits 2 because
that is the one code for which Claude Code feeds a hook's stderr back to the model. It is
deliberately silent when it cannot parse its payload: a hook that fires spuriously on every edit
is one the next session deletes, and the ladder still covers the tree either way. Nothing can
detect that the hook stopped firing — `configured` in the session banner means a file is present,
never that a hook ran.

**On the Codex adapter's hooks — declared, but not observed to fire (DC-030).** `.codex/config.toml`
declares a `SessionStart` and a `PreToolUse` hook (and, since AMH 15.0.0, a `PostToolUse` redaction
hook, never measured). On codex CLI 0.152.1, 2026-09-02, neither was
observed to run: `codex doctor` reports its `config.toml` as `~/.codex/config.toml` and lists no
project-level layer, and `scripts/session-start.sh` prints its banner unconditionally yet that
banner appeared in none of roughly ten `codex exec` runs inside this repository. **Re-measured on
codex CLI 0.153.2, 2026-09-04, with the same result** (DC-034): `codex doctor`'s Configuration block
still names `~/.codex/config.toml` as the sole `config.toml` and lists no project layer, and the
banner appeared in none of four `codex exec -s read-only` runs here. That second reading was taken
on Linux aarch64 rather than the Windows host of the first, so the two together also rule out a
Windows-only quirk — but they are two observations, not a proof, and the ceiling below is unchanged. The table above
claimed `yes` for both rails before anyone measured.

Read the strength of that claim exactly. It is an **observation on one version**, not a proof: no
repository check can tell a hook invocation from a manual one, which is why `AGENTS.md` says an
agent's rails cannot be detected from inside the tree at all. What the tree does prove is only that
the hooks are declared. Project execpolicy `.rules` files *are* loaded — `codex exec --ignore-rules`
exists precisely to skip them — so `.codex/rules/amh.rules` is real either way. Re-measure on a
version bump; upstream may add project-config support at any time.

`AGENTS.md` stated the opposite in its Conventions section until 2026-09-02 — that "Codex's
pre-shell hook runs the shipped command guard" and that it has a shell hook. Reconciling those
sentences was a change to the constitution, so it waited on the owner, who directed it; they now
describe a hook that is declared and was not observed to fire, scoped to the version measured, and
Owner-queue item 4 closed with that edit. The adapter comments in `.codex/config.toml` and
`.claude/settings.json` were corrected in the same unit — the second of them in the opposite
direction, having claimed the hooks "do not fire at all", which this file's own paragraph above
forbids anyone from claiming.

**The Antigravity adapter (AMH 17.1.0, DE-069) is copied from its templates and never observed
firing in this repository.** `.agents/hooks.json` can carry no comment, since the host documents no
comment key, so this paragraph and `.agents/rules/amh-host-rails.md` are its honesty text.
Upstream's runbook, **Host rails and what they miss**, records both hooks firing on CLI 1.5.15 on
Linux and App 2.36.0 on Windows; read it before relying on either. Each hook is one
`git -c alias.…=!bash …` string so it runs under `cmd /c` and `sh -c` alike; outside a git work
tree, or under a `safe.directory` refusal, it exits non-zero with nothing on stdout, which blocked
the call on the hosts measured upstream. What it lacks binds as prose: no output redaction
(`AGENTS.md` rule 19 alone), no repo-local deny rules (a write under `.git/hooks/` or a read of a
secret file is stopped by nothing here), and a terminal sandbox set in user or App settings this
tree cannot see. Antigravity truncates a rule file past 24,000 bytes, which is why `AGENTS.md`
keeps under that size. The four `.agents/rules/` files and the reviewer are pointers and
procedure, never rails; each rule names one heading of ours, and nothing checks that it resolves.

**The Gemini CLI adapter is not taken (owner, 2026-12-05, DE-069).** AMH 17.1.0 ships it as
optional, and an `amh-init.sh` run installs its twelve-file set's `.gemini/` half wherever absent:
after such a run, delete `.gemini/` again. Its paths stay in `RULE_FILES`, inert, so adding one
trips the advisory.

**An agent with no pre-execution hook has no command rail at all.** `scripts/command-guard.sh` is
then a script nobody calls, and the constitution's prose is the only layer standing. No check can
detect this: telling a hook invocation from a manual one needs vendor-specific environment
variables the harness will not assume.

## Upgrading

Follow `docs/UPGRADING.md` in the AMH repository. In short: clone the target tag, read
`harness/CHANGELOG.md` forward from **`AMH_PROSE_VERSION`** in `amh.conf` — not from
`AMH_VERSION` — copy `harness/templates/scripts/*` (the **whole** directory — the manifest lives
beside the scripts it hashes), apply the changelog's Upgrading notes by hand, and drive
`scripts/ladder.sh` green.

Read forward from the **prose** key because that is the one naming rules this tree actually
follows. The two keys are equal whenever nothing is owed, so on an ordinary upgrade this reads
exactly as it always did. They differ only while a split upgrade is outstanding, and then
`AMH_VERSION` has already advanced past notes nobody applied: starting there skips them silently,
and no guard can catch it, because reading a changelog is not something a check can observe. This
is the sole reason the second key exists (DC-031). Set both equal in the commit that lands the
owed prose.
A new guard failing on something that was always there is a finding, not upgrade damage: fix
the finding, never weaken the guard. Then re-check every row of the tables above.
