# STATE — project state & session memory

> **Length guard (DA-004).** Thresholds are in `amh.conf`; the compression rules, and the rule for
> what may sit in `Current state` at all, are `docs/PROTOCOLS.md` → **Working-memory compression**,
> and they bind whether or not you follow this pointer. Prose-only — no guard judges it.

## Project

Native Kotlin/Compose rebuild of Tasker `Advanced_Auto_Brightness_V3.3`: `:domain` pure JVM,
`:platform` Android adapters, `:app` Compose/DataStore/FGS. BASIC runs core brightness; ELEVATED
adds super dimming and Privileged Display.

## Current state

Harness AMH 17.0.0, scripts and hand-applied seed prose together (DE-042); the live ledger is
`LEDGER_E.md`. **Release standing is NOT recorded here:** the session banner computes it
(`scripts/session-facts.sh`, DC-030), settled by hand with
`git ls-remote --tags --refs origin 'refs/tags/v*'`.

The tree declares 1.16.0 / vc34; whether that is already tagged, so that the next code unit owes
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
  [x] 0 plan · [ ] 1 Neon review · [ ] 2–13, none started, named in the plan.
- **Display calibration** — `docs/plans/DISPLAY_CALIBRATION_CEILING.md`, Units 1–4 shipped
  (DE-005, DE-015, DE-027…DE-032).
  [ ] 5 device checks and close-out: the Pixel calibrates (DE-037); its HBM check and the F4 trace
  stay open and do not block release.
- **HyperOS brightness scale** — `docs/plans/HYPEROS_SETTING_SCALE.md`, issue #157 (DE-014,
  DE-016…DE-018).
  [x] 0 plan · [x] 1 one scale (DE-023) · [ ] 2 reporter's device checks · [ ] 3 close-out.
- **Minor redesign: remove the AI design tells, keep the good design** —
  `docs/plans/DESIGN_TELLS_REDESIGN.md`, spec only (owner, 2026-11-16); Unit 1 is the owner's
  Neon `-e high` review of every decision.
  [x] 0 plan · [ ] 1 Neon review · [ ] 2–10, none started, named in the plan.
- **Flash visibility (#161)** — `docs/plans/FLASH_VISIBILITY_TOGGLE.md` (DE-040, DE-041). Unit 1
  made the train's one bump, 1.16.0 / vc34 (DE-043, DE-059). The train's one PR waits until this
  plan is done (owner, 2026-11-21).
  [x] 0 plan · [x] 1 background flashes and bump · [x] 2 three-state setting · [x] 3 §19 steps
  and e2e scenarios · [x] 4 phone run · [ ] 5 close-out.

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
   then.** Ask on #143 for every key the command below lists, and paste the replies into
   `values-b+zh+Hans/strings.xml`. Missing keys fall back to English, so this does not block a
   release (owner, 2026-10-08). Settles it: `comm -23 <(grep -v 'translatable="false"'
   app/src/main/res/values/strings.xml | grep -o 'name="[^"]*"' | sort) <(grep -o 'name="[^"]*"'
   app/src/main/res/values-b+zh+Hans/strings.xml | sort) | wc -l` prints 0 (106 on 2026-12-02).

2. **[2026-10-13] Decide whether to add a check that the output-redaction hook is still wired.**
   Both adapters run `scripts/redact-tool-output.sh` after every tool call, but nothing notices if
   that hook is deleted, rewired or loses its bash pin, and a missing hook looks exactly like
   output with no credential (DD-066). Options: (a) a fact check in `scripts/guards/doc-facts.sh`
   with a fixture in `scripts/tests/local-guards.sh`, under rule review; (b) leave it prose-only.
   Recommendation (a), as upstream checks this in its own repository. Settles it: `grep -c
   redact-tool-output scripts/guards/*.sh` prints a nonzero count, or a Changelog line records (b).

3. **[2026-11-22] Run the light-refactor follow-up checks on the phone.** Install this train's
   debug APK (`./gradlew :app:assembleDebug`, then `e2e/run.sh --install`) and walk
   `docs/rebuild/DEVICE_TEST_SCRIPT.md` §21, steps 71–74, on the OnePlus 13. It worked if each
   step's **Expected** holds. Two cases a phone cannot stage have only unit tests as evidence
   (DE-052, DE-054, DE-055). Settles it: the owner reports 71–74 passed, or names the step that
   failed; record either as a Changelog line.

4. **[2026-12-02] Wait for #165's reporter to try the Brightness scale switch.** The owner sent
   the Fairphone 6 reporter a release-signed test build on 2026-12-02, so Play Protect need not be
   disabled. They open Live Debug → Brightness scale, pick "0–4095", and check that brightness
   follows the light instead of staying near 0. If it does not, reopen the diagnosis (DE-065).
   Settles it: the reporter's reply, read with `gh issue view 165 --comments`.

5. **[2026-12-02] Shellcheck the repo-local scripts and act only on what is necessary.** Nothing
   here runs shellcheck — not the ladder, `scripts/verify.sh` or CI — though the owner's
   edit-time hook claims the ladder fails on its findings. Fix a real bug, mark a deliberate case
   with `# shellcheck disable=SCxxxx # <reason>`, leave the rest; guard edits are rule changes,
   and shipped scripts are upstream's (rule 27). Settles it: `for f in scripts/guards/*.sh
   scripts/tests/local-guards.sh scripts/session-facts.sh; do shellcheck -x "$f"; done` shows only
   findings a Changelog line says are kept.

6. **[2026-12-02] Watch the first release after Dependabot PR #166 merges.** #166 moves
   `softprops/action-gh-release` to v3.0.4, which only `release.yml` uses, and that workflow runs
   only on a release tag, so no PR check exercised it (RUNBOOK §8 step 5). It worked if that
   release's GitHub Release is published with the APK attached. Settles it: `gh run list
   --workflow release.yml --limit 1 --json conclusion,headSha` shows `success`, and `git show
   <headSha>:.github/workflows/release.yml | grep -c 8a0cd651` prints 1.

## Decided non-items

Binding owner declines live in `docs/rebuild/DECIDED_NON_ITEMS.md` (moved there by the owner's
grant, DD-037), including the `docs/plans/REVIEW_TRIAGE_1.9.0.md` declines. Read it before
proposing work; changing it is legislation under PROTOCOLS' rule-review protocol.

## Changelog

Newest first; ledger rows are the durable detail.

- 2026-12-02 — **RUNBOOK §8's verdict on a Dependabot PR now says when to merge (owner, DE-067).**
- 2026-12-02 — **Dependabot #166 (four action bumps) checked under RUNBOOK §8: each pin is its
  tag's commit, no comment went stale, and its CI was green at `0a221d2` when seen. `setup-java`
  in the release workflows ran at the same SHA in `build`; `action-gh-release` v3.0.4 is
  Owner-queue item 6.**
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
