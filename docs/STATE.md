# STATE — project state & session memory

> **Length guard (DA-004).** Thresholds are in `amh.conf`; the compression rules, and the rule for
> what may sit in `Current state` at all, are `docs/PROTOCOLS.md` → **Working-memory compression**,
> and they bind whether or not you follow this pointer. Prose-only — no guard judges it.

## Project

Native Kotlin/Compose rebuild of Tasker `Advanced_Auto_Brightness_V3.3`: `:domain` pure JVM,
`:platform` Android adapters, `:app` Compose/DataStore/FGS. BASIC runs core brightness; ELEVATED
adds super dimming and Privileged Display.

## Current state

Harness AMH 18.0.0, scripts and hand-applied seed prose together (DE-069); the live ledger is
`LEDGER_E.md`. **Release standing is NOT recorded here:** the session banner computes it
(`scripts/session-facts.sh`, DC-030), settled by hand with
`git ls-remote --tags --refs origin 'refs/tags/v*'`.

The tree declares 1.17.0 / vc35; whether that is already tagged, so that the next code unit owes
a bump, is the session banner's call. Never bump twice in one train. Tideo reads and writes the
brightness setting as 0–255 by default (DE-023); where the device config's maximum is not 255,
Live Debug → Brightness scale lets the user pick it, device-local (DE-065). The light-stall
findings H1/H2 are DD-003/DD-002, no round script is alive (RUNBOOK §6, DB-010), the force-stop
investigation stays closed (DB-051…DB-060), and Scorecard.dev is a run-once local input.

## Active work

Every unit below runs on the owner's go-ahead.

- **Faster Shizuku paths and Android 17 display APIs** — `docs/plans/PRIVILEGED_FAST_PATHS.md`,
  spec only (owner, 2026-10-19); the phone's ColorOS 17 meets its device gate. Unit 5 also lets
  an adb-elevated user authorise Shizuku (#157, DE-017).
  [x] 0 plan · [ ] 1 Neon review · [ ] 2–13, none started, named in the plan. Findings: 0.
- **Minor redesign: remove the AI design tells, keep the good design** —
  `docs/plans/DESIGN_TELLS_REDESIGN.md`, spec only (owner, 2026-11-16); Unit 1 is the owner's
  Neon `-e high` review of every decision.
  [x] 0 plan · [ ] 1 Neon review · [ ] 2–10, none started, named in the plan. Findings: 0.
- **Proximity sensor switch** — `docs/plans/PROXIMITY_TOGGLE.md`, issue #170 (DE-072): a Live
  Debug switch, on by default and device-local, AAB first.
  [x] 0 plan · [x] 1 owner's AAB change and report (v3.4.12, DE-075) · [x] 2 runtime
  gate, 1.17.0 (DE-076) · [x] 3 card, strings, documents · [ ] 4 device check and close-out: §22 passed on the
  owner's phone (DE-082); the reporter's "Hey Google" answer is owed. Findings: 4, all parked.
- **Dependency and privacy follow-ups to DE-083** — `docs/plans/HYGIENE_FOLLOWUPS.md` (DE-084):
  Gradle dependency submission, restart after an update, a generic geo-IP `User-Agent`, the
  `:domain` JVM pin, the R8 decline, no accessibility events, one copyright name.
  [x] 0 plan · [x] 1 R8 decline, copyright (DE-085) · [x] 2 `User-Agent` (DE-086) · [x] 3 update restart,
  accessibility (DE-089, DE-090) · [x] 4 JVM pin, dependency submission (DE-092, DE-093) · [ ] 5 owner
  checks: the phone steps passed (DE-095); the `sbom` count after the merge is owed. Findings: 0.

## Owner queue

> **Protected section (D-167).** Never delete it, and never silently drop items during compression
> — a ladder guard warns if the header vanishes. Items leave only when done, answered or triaged;
> then delete the item and record the outcome as a Changelog line or a ledger row. How to test an
> item before restating it, and why every session's final message must:
> `docs/PROTOCOLS.md` → **Session discipline** 7.
>
> **Plain language here — exempt from the tree's terse, ledger-ID-first register (DB-079, owner,
> 2026-08-23)** because a person decides from it: say what to do, on what, what result means it
> worked, and the command that settles it, with ledger IDs last. Keep the Open questions format —
> fork, options, recommendation (D-167), dated (DA-006); credential leaks and external-content
> escalations land here too.

1. **[2026-10-04] Get the untranslated Chinese strings translated; they show in English until
   then.** #143 lists every key the command below lists (body updated 2026-12-06); paste the replies into
   `values-b+zh+Hans/strings.xml`. Missing keys fall back to English, so this does not block a
   release (owner, 2026-10-08). Settles it: `comm -23 <(grep -v 'translatable="false"'
   app/src/main/res/values/strings.xml | grep -o 'name="[^"]*"' | sort) <(grep -o 'name="[^"]*"'
   app/src/main/res/values-b+zh+Hans/strings.xml | sort) | wc -l` prints 0 (101 on 2026-12-06, after DE-070's aliases; 110 on 2026-12-10, with the six proximity
   card strings and DE-083's three licenses-screen strings that #143's body does not list yet).
2. **[2026-12-11] Report a flaky harness test to AMH upstream.** One check in
   `scripts/test-ladder-guards.sh` fails when its scratch repository's random commit hash happens
   to contain "800", which turned a ladder run red once; the script is upstream's, so this repo
   cannot fix it. Open an issue on AMH naming the case "a new queue item under both caps passes
   and names no cap" and its pattern `CAP|800|bytes`. Settles it: the issue's link, or a later
   AMH release whose script no longer contains `'CAP|800|bytes'` (DE-091).

## Decided non-items

Binding owner declines live in `docs/rebuild/DECIDED_NON_ITEMS.md` (moved there by the owner's
grant, DD-037), including the `docs/plans/REVIEW_TRIAGE_1.9.0.md` declines. Read it before
proposing work; changing it is legislation under PROTOCOLS' rule-review protocol.

## Changelog

Newest first; ledger rows are the durable detail.

- 2026-12-13 — **The device E2E suite ran on the owner's phone, now on ColorOS 17: four s11
  failures were the harness tapping a clipped Apply under the navigation bar, fixed in `e2e/`
  and rerun green; s02_10b stays open on changing light (DE-097).**
- 2026-12-11 — **A Kotlin compiler warning in main or test code now fails the ladder, through
  `-PwarningsAsErrors=true`, never in F-Droid's build; detekt, actionlint and ShellCheck were run
  once and found nothing to fix (owner, DE-096).**
- 2026-12-11 — **The update restart, the screen-off start and the event-less flash overlay passed
  `DEVICE_TEST_SCRIPT.md` §3 steps 12a–12b and §19's overlay on the owner's phone (DE-095).**
- 2026-12-11 — **The Hand-off screen tests wait 30 s, not 10 s, for the preview (owner, DE-094).**
- 2026-12-11 — **`docs/rebuild/DECIDED_NON_ITEMS.md` is in `RULE_FILES`, so a change to its
  declines trips the rule-review advisory (owner, DE-088).**
- 2026-12-11 — **The licence-audit follow-ups (DE-084), Units 1–4: R8 declined and one copyright
  name (DE-085), a fixed geo-IP `User-Agent` (DE-086), a restart after an app update, a screen-off
  start that hibernates at once, and no accessibility events (DE-089, DE-090); `:domain` pinned to
  Java 21 (DE-092) and a Gradle dependency-submission workflow (DE-093); two test flakes are
  queued (DE-087, DE-091).**
- 2026-12-10 — **About → Open-source licenses lists every library and font the APK ships with its
  license text, generated at build time by the AboutLibraries plugin; `OpenSourceNoticesTest`
  fails when a new dependency lacks a notice (owner, DE-083).**
- 2026-12-09 — **#170: the proximity switch passed `DEVICE_TEST_SCRIPT.md` §22, steps 75–78, on
  the owner's phone (DE-082); Unit 4 waits on the reporter's "Hey Google" check.**
- 2026-12-09 — **The display calibration and HyperOS brightness scale plans are retired and
  deleted; their open device checks are parked by the owner, each with what reopens it (DE-080,
  DE-081).**
- 2026-12-09 — **Live Debug's longer help opens from ⓘ buttons (card titles and the proximity and
  "Only when plugged in" switches), and every help line and note there is the small helper style
  (owner, DE-078).**
- 2026-12-09 — **#170 Unit 3: Live Debug's Proximity sensor card (Near/Far readout, the switch,
  AAB's help line), shown only on a phone with the sensor; `DEVICE_TEST_SCRIPT.md` §22, the e2e
  default and the extraction, parity and DataStore maps follow (DE-072).**
- 2026-12-09 — **The redundant `lines != null` in `DisplayBrightnessReader.kt` is gone, so
  `:platform:compileReleaseKotlin` no longer warns about it; it blocked 1.17.0 (owner).**
- 2026-12-09 — **#170 Unit 2: the proximity switch's runtime gate and `control_prefs` key, default
  on; a flip re-runs Set Initial Brightness through `reapply()` (owner chose AAB's way, DE-076).
  The tree is 1.17.0 / vc35 and the guide re-pinned.**
- 2026-12-09 — **#170 Unit 1 done: re-run with the flashlight profile off, AAB v3.4.12's Variable
  Value gate frees the proximity sensor when switched off, across a wake too (DE-075).**
- 2026-12-09 — **#170: the owner's flashlight profile outside AAB held the proximity sensor, so
  checks (a) and (d) are void and re-run with it disabled (DE-074 supersedes DE-073).**
- 2026-12-09 — **#170's AAB checks: the Variable Value gate fails (a) and (d), since Tasker keeps
  the proximity listener and re-registers it at wake (DE-073); (b) passes, (c) re-latches `near`
  after a delay. The owner keeps "Set Initial Brightness" in `_ToggleProx` and the `far` readout.**
- 2026-12-09 — **#170's AAB change arrived: prof759 gains a Variable Value state on
  `%AAB_ProxEnabled !~ Off` instead of the spec's gated Profile Status actions, which the review
  recommends adopting; checks (a)–(d) and the owner's calls on the review are still owed.**
- 2026-12-07 — **F-Droid rebuilt 1.16.0 / vc34 and it matched our signed APK (seen 2026-12-07).
  Its one code warning, a redundant null check in `DisplayBrightnessReader.kt`, is an Active-work
  item that blocks 1.17.0 (owner); the rest of the log was build-server noise.**
- 2026-12-07 — **#170 planned: holding an ultrasonic proximity sensor blocks "Hey Google" on a
  MediaTek POCO, and the owner chose a device-local Live Debug switch, AAB first (DE-072).**

- 2026-12-06 — **Compose accessibility checks wait for the next Compose BOM bump (DE-071); a
  pointer sits on `composeBom` in `gradle/libs.versions.toml`.**
- 2026-12-06 — **23 duplicate English strings are now `@string/` aliases of 17 canonical keys,
  translated once (DE-070); `CONTRIBUTING.md` says when a new string is an alias.**
- 2026-12-05 — **AMH 17.0.0 → 18.0.0, scripts and seed prose together (DE-069):** finding triage,
  plan retirement and the queue-item rung in `docs/PROTOCOLS.md`, four new `amh.conf` keys, and
  17.1.0's Antigravity adapter under `.agents/`; the Gemini CLI adapter is not taken (owner). The
  queue item on #166 closed: the v1.16.0 `release.yml` run at 25836cd succeeded with
  `softprops/action-gh-release` 8a0cd651 and published `app-release.apk`.
- 2026-12-03 — **`PRIVILEGED_FAST_PATHS.md` review-brief item 12 points at Android 17 QPR2's App
  Memory Budgets (37.2) for Unit 6's memory check; whether they cover the Shizuku helper is
  unchecked.**
- 2026-12-03 — **#165's reporter confirmed Live Debug → Brightness scale on their Fairphone 6:
  with "0–4095" picked on the release-signed test build, brightness no longer sits at 0 (DE-065).
  The Owner-queue item that waited on them is closed.**
- 2026-12-02 — **`MATH_EXPLAINED.md` re-checked from its 1.16.0 pin for the units after the bump:
  §1 names Live Debug → Brightness scale (DE-065), §10's High Brightness Mode toast follows Live
  Debug → Flashes (DE-062); every §15 path exists at HEAD.**
- 2026-12-02 — **Flash visibility (#161) closed out: its plan is deleted, its facts are in
  DE-040, DE-041, DE-059 and DE-062…DE-064 and `parity_gaps.md`; the e2e comments that waited on
  its Unit 4 sample now cite DE-064. The owner closes #161.**
- 2026-12-02 — **`DEVICE_TEST_SCRIPT.md` §21 steps 71–74 passed on the owner's OnePlus 13,
  reported 2026-12-02 for a run some time earlier (DE-052…DE-055); the refused-write and
  pre-1.14.0 profile cases rest on unit tests alone.**
- 2026-12-02 — **`shellcheck -x` (0.9) is clean on every repo-local `scripts/` shell script —
  `guards/*.sh`, `tests/local-guards.sh`, `session-facts.sh`, `verify.sh`, `bootstrap.sh`,
  `setup-android-sdk.sh`, `warm-gradle.sh`. Its 43 findings held no bug: each carries a disable
  with its reason (file-wide for literal backticks in `comment-budget.sh` and `local-guards.sh`),
  and two empty env prefixes are spelled `''`. No in-repo caller runs shellcheck.**
- 2026-12-02 — **`scripts/guards/redaction-wiring.sh` checks both adapters still wire the
  output-redaction hook (owner, DE-068). #143's body now lists all 106 untranslated strings.**
- 2026-12-02 — **RUNBOOK §8's verdict on a Dependabot PR now says when to merge (owner, DE-067).**
- 2026-12-02 — **Dependabot #166 (four action bumps) checked under RUNBOOK §8: each pin is its
  tag's commit, no comment went stale, and its CI was green at `0a221d2` when seen. `setup-java`
  in the release workflows ran at the same SHA in `build`; `action-gh-release` v3.0.4 is the
  Owner-queue item on the first release after #166.**
- 2026-12-02 — **Live Debug → Brightness scale (#165, DE-065, DE-066), device-local, never in a
  profile, export or backup; DE-018's D1 is now (a) plus (b).**
- 2026-11-30..12-01 — **Flash visibility Units 1–4 (#161, DE-059, DE-062…DE-064); §19 steps
  62–66 passed on the owner's phone, step 66 by hand, where the context-load flash proved to
  ignore the Log level.**
- 2026-11-22..30 — **`AGENTS.md`: 30 numbered rules, held under 24,000 bytes (DE-056…DE-061).
  No KVM CI unless the phone E2E suite proves insufficient. F-Droid's rebuild of 1.15.3 matched
  ours (seen 2026-11-22). Plan reviews name Neon, not Astra (owner, 2026-11-30).**
- 2026-11-20..21 — **Light refactor and its follow-ups (DE-043…DE-055)**; the owner's OnePlus 13
  passed `DEVICE_TEST_SCRIPT.md` §20 on 2026-11-21.
- 2026-11-15..19 — **AMH 15.1.0 -> 17.0.0 (DE-042); #161 planned and decided (DE-040, DE-041); the
  design-tells redesign planned; `MATH_EXPLAINED.md` re-checked at every bump (DE-039).**
- 2026-06-23..11-14 — **v1.0.0 → 1.15.3 (D-096…DD-093, DE-001…DE-038); the 1.14.x Night Light
  plan is archived as `docs/history/NIGHT_LIGHT_CIRCADIAN_FIX.md`.** 1.15.2's screen service-off
  Apply is still unverified on device.
