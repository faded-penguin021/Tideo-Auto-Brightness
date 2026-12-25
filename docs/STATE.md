# STATE — project state & session memory

> **Length guard (DA-004).** Thresholds are in `amh.conf`; the compression rules, and the rule for
> what may sit in `Current state` at all, are `docs/PROTOCOLS.md` → **Working-memory compression**,
> and they bind whether or not you follow this pointer. Prose-only — no guard judges it.

## Project

Native Kotlin/Compose rebuild of Tasker `Advanced_Auto_Brightness_V3.3`: `:domain` pure JVM,
`:platform` Android adapters, `:app` Compose/DataStore/FGS. BASIC runs core brightness; ELEVATED
adds super dimming and Privileged Display.

## Current state

Harness AMH 18.0.1, scripts and hand-applied seed prose together (DE-069, DF-001); the live ledger is
`LEDGER_F.md`. **Release standing is NOT recorded here:** the session banner computes it
(`scripts/session-facts.sh`, DC-030), settled by hand with
`git ls-remote --tags --refs origin 'refs/tags/v*'`.

The tree declares 1.17.1 / vc36; whether that is already tagged, so that the next code unit owes
a bump, is the session banner's call. Never bump twice in one train. Tideo reads and writes the
brightness setting as 0–255 by default (DE-023); where the device config's maximum is not 255,
Live Debug → Brightness scale lets the user pick it, device-local (DE-065). The light-stall
findings H1/H2 are DD-003/DD-002, no round script is alive (RUNBOOK §6, DB-010), the force-stop
investigation stays closed (DB-051…DB-060), and Scorecard.dev is a run-once local input.

## Active work

Every unit below runs on the owner's go-ahead.

- **Faster Shizuku paths and Android 17 display APIs** — `docs/plans/PRIVILEGED_FAST_PATHS.md`,
  spec only (owner, 2026-10-19); the phone's ColorOS 17 meets its device gate. Unit 5 also lets
  an adb-elevated user authorise Shizuku (#157, DE-017). Its new paths ship as an experimental
  opt-in in Live Debug, off by default and kept as a kill switch, with a copyable report and two
  issue forms (DF-003…DF-005).
  [x] 0 plan · [x] 1 Neon review (DF-006) · [x] 2 baseline and facts (DF-007, DF-008) ·
  [x] 3 `SHIZUKU_USAGE.md` split · [x] 4 helper card and baseline (DF-012) ·
  [x] 4b opt-in switch, report and issue forms (DF-015) ·
  [x] 5 one-tap grants (DF-017) ·
  [x] 10 pushed foreground app (DF-027) ·
  [x] 11 live "Disable HDR" (DF-029) ·
  [ ] 7 and 9 deferred until direct sun (owner, DF-028) ·
  [ ] 13 close-out, after 7 and 9;
  12 parked, ColorOS refuses the setter (DF-032) · 6 and 8 dropped (DF-013, DF-006).
  Findings: 0.
- **Minor redesign: remove the AI design tells, keep the good design** —
  `docs/plans/DESIGN_TELLS_REDESIGN.md`, spec only (owner, 2026-11-16); Unit 1 is the owner's
  Neon `-e high` review of every decision. Units 11–16 come from the 2026-12-23 render audit.
  [x] 0 plan · [ ] 1 Neon review, next · [x] 11 chart labels (DF-021) ·
  [x] 13 buttons, chips, touch targets (DF-022) ·
  [ ] 15 Privileged Display's Apply bar done (DF-023), the reset confirmations wait on D14 ·
  [ ] 2–10, 12, 14, 16, none started, named in the plan.
  Findings: 20 (8 fixed, 10 proposed, 2 parked).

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

1. **[2026-10-04] Get the untranslated Simplified Chinese strings translated; they show in English until
   then.** #143 lists every key the command below lists (body updated 2026-12-14); paste the replies into
   `values-b+zh+Hans/strings.xml`. Missing keys fall back to English, so this does not block a
   release (owner, 2026-10-08). Settles it: `comm -23 <(grep -v 'translatable="false"'
   app/src/main/res/values/strings.xml | grep -o 'name="[^"]*"' | sort) <(grep -o 'name="[^"]*"'
   app/src/main/res/values-b+zh+Hans/strings.xml | sort) | wc -l` prints 0 (134 on 2026-12-24;
   the 24 newest, Live Debug's Shizuku helper and experimental cards, the one-tap Shizuku
   grants, the battery card's description and the live HDR help, are not on #143 yet).
2. **[2026-12-25] Choose how to fix the big brightness steps at the dark end (issue 26, Pixel 8 Pro).**
   ColorOS refuses the Android call that would fix it, so your phone can't test it: either (a) wait
   for a ColorOS update that accepts it, or (b) build it with the Pixel reporter as tester.
   Recommended: (b), starting with a debug build that only checks the call works on the Pixel.
   Settles (a), and changes the brightness: `adb shell cmd display set-brightness 50 --unit
   percentage` prints no exception (DF-032).
3. **[2026-12-25] Choose whether to fix the test that sometimes turns the ladder red.** It failed a
   second time, which is what you were waiting for: some other test seems to clean up its battery
   listener too late. Either (a) find that test and fix it, which needs a separate review because it
   changes an existing test, or (b) keep rerunning when it happens.
   Recommended: (a), since the error now shows where to look (DE-111, DF-033).

## Decided non-items

Binding owner declines live in `docs/rebuild/DECIDED_NON_ITEMS.md` (moved there by the owner's
grant, DD-037), including the `docs/plans/REVIEW_TRIAGE_1.9.0.md` declines. Read it before
proposing work; changing it is legislation under PROTOCOLS' rule-review protocol.

## Changelog

Newest first; ledger rows are the durable detail.

- 2026-12-25 — **Traditional Chinese added by alanchan-io, AI-assisted and reviewed by them (#175); the
  leaking Robolectric test failed a second time and is queued again (DF-033).**
- 2026-12-25 — **Fast-paths Unit 12, finer brightness steps, dropped (DF-031), then reopened by the
  owner for finer resting levels and parked: ColorOS refuses Android's percentage setter (DF-032).**
- 2026-12-24 — **Fast-paths Unit 11: with the experimental switch on and Shizuku running, "Disable HDR"
  applies at once instead of after a reboot; the settings write stays, as the fallback (DF-029).** Its ladder
  failed twice on a test clean-up that timed out, now fixed (DF-030). §23 step 87 passed on the
  owner's phone the same day with an HDR web photo, service on and off, panic reset included, and
  so did step 88, by turning the experimental switch off; stopping Shizuku instead was not tried.
  Battery saver turns HDR off on that phone by itself, so step 87 now asks for it off.
- 2026-12-23 — **Fast-paths Unit 10: with the experimental switch on, the Shizuku helper tells Tideo
  which app is in front, so app rules react at once; polling stays the default and the fallback
  (DF-027). §23 steps 85–86 passed on the owner's phone the same day, split screen and
  picture-in-picture included; polling after a revoke was not tried. Units 7 and 9 wait for direct sun (owner, DF-028).**
- 2026-12-23 — **Privileged Display keeps a switch you flip back to the profile's value, Apply sends
  it to the phone with the service on too, and Discard is greyed out when only the phone differs
  (R19, R20, owner's go-ahead, DF-024). Two limits with the service on are parked (DF-025, DF-026). Step 39e
  passed on the owner's phone the same day, service on and off, with Night Light switched on over adb.**
- 2026-12-23 — **Redesign Unit 15, first half: Privileged Display's Discard/Apply bar is pinned to the
  bottom like the other settings screens, and back asks before dropping your own edits (R14, owner's
  D13, DF-023). Units 11 and 13 passed the owner's phone check the same day, and an Opus review of all
  three found no defect in them, but an older read-back bug (R19, R20).**
- 2026-12-23 — **Redesign Unit 13: "Try root" is visible on narrow phones, selected chips are filled
  in the primary colour, Live Debug's radio rows are 48 dp, the first row clears the top bar, and
  "Only while plugged in" is a normal switch row (R2, R7, R11, R12, R18, DF-022).**
- 2026-12-23 — **Redesign Unit 11: chart marker labels no longer overlap, stick out of the plot or
  sit on their own line; "Now" gets its own row (R1, DF-021).**
- 2026-12-23 — **Every screen but Tools rendered and audited (owner): 18 findings, four decisions and
  six proposed units added to the redesign plan, amended after an Opus review. `ScreenRenderTest` now
  covers those screens in both themes, except the live Profiles screen and the User Guide.**
- 2026-12-23 — **UI changes are now rendered to PNG and looked at before they are done
  (`ScreenRenderTest`, runbook "Design coherence"); the first render showed Tools' battery card
  lacked the description its neighbours have, now added, and that the wizard card had its own
  header and button style, now the shared ones (owner, DF-020).**
- 2026-12-23 — **Maestro considered for the phone E2E suite and not adopted (owner, DF-019).**
- 2026-12-22 — **The ladder runs the shipped guard fixture suite beside Gradle: 297 s instead of
  401 s for the two when every Gradle task reruns on a cloud container; CI and the laptop are
  unmeasured (owner, DF-018).**
- 2026-12-22 — **Fast-paths Unit 5: one tap through Shizuku grants DUMP, usage access or a
  battery-optimization exemption (with an undo), and Privileged Display offers Shizuku's
  authorisation to an adb-elevated user (#157, DF-017). Comment budgets raised by 2 app lines and
  1 platform line (owner). §23 steps 81–84 passed on the CPH2653 the same day (owner).**
- 2026-12-22 — **`docs/PROTOCOLS.md` is now read by section, on triggers AGENTS.md lists, instead
  of whole at every start (owner's patch, Neon rule review, DF-016).**
- 2026-12-21 — **Fast-paths Unit 4b: Live Debug's experimental switch (off by default, no path uses
  it yet), "Copy report" and two GitHub issue forms (DF-015). §23 step 80 passed on the CPH2653 the same
  day (owner): the report's device lines match `getprop` and it holds no private name. The issue
  links open blank issues until the forms are on `main`. The forms' two labels were created on
  GitHub the same day (owner's go-ahead).**
- 2026-12-17 — **#170's reporter confirmed on v1.17.0 (HyperOS 4, Android 17) that switching the
  proximity sensor off brings "Hey Google" back; the README's Troubleshooting now says so (DF-014).**
- 2026-12-17 — **Fast-paths Unit 6 dropped: an idle helper costs no battery and little resident
  memory, so DE-001's resident helper stands (owner, DF-013).**
- 2026-12-17 — **Fast-paths Unit 4: Live Debug's Shizuku helper card counts the helper's binds,
  starts, calls and call times; s23_79 drives it on the phone. Baseline: one start for six calls,
  about 100 ms a warm call, 104 MB for a fresh debug helper (DF-012).**
- 2026-12-16 — **Each fast-paths unit now ends with a Neon review whose effort follows the
  unit's size (owner, DF-011).**
- 2026-12-16 — **Fast-paths Unit 3: `SHIZUKU_USAGE.md` is a short intro, one item per runtime
  use and one for the grant, with the same four uses as `privilege_tiers.md` and AGENTS.md.**
- 2026-12-16 — **Fast-paths Unit 2 on ColorOS 17: playbook 9 green on 1.17.1-debug (19 pass,
  5 skip, DF-007); the device facts drop no unit, the Night Light key is still ignored, and the
  sunlight and night facts wait in Units 7 and 12 (DF-008). The stored maximum stays 4095
  (DF-009), and the owner recalibrated both builds' display range on ColorOS 17 (DF-010).**
- 2026-12-16 — **The fast-paths plan after Neon's review: DE-001 already keeps the helper
  resident, so Unit 6 waits on a memory figure, Unit 8 gives way to a reflective seam, and
  Unit 11 keeps its stop path off the helper (DF-006).**
- 2026-12-15 — **The fast-paths plan puts its new paths behind an experimental opt-in in Live
  Debug, off by default, graduating per path on users' reports and kept as a kill switch
  afterwards; a copyable report and two issue forms carry the reports (owner, DF-003…DF-005).**
- 2026-12-14 — **AMH 18.0.1, no prose owed; it closes the queue items on the hosted-session hang
  (DE-109) and the `800` flake (DE-091) (DF-001). The ledger rolls over to `LEDGER_F.md`. Four
  Windows-host-only ladder failures fixed: two CRLF checkouts and two test fixtures (DF-002).**
- 2026-12-14 — **The leaking Robolectric test waits for a second failure (owner, DE-111).**
- 2026-12-14 — **The licence-audit follow-ups retired: the dependency graph lists 138 Maven
  packages after #171's merge (DE-107); Gradle 8.14.4 for its first two advisories, as 1.17.1 /
  vc36 after v1.17.0's tag (DE-108). Queued: AMH 18.0.1 for a hosted-session hang (DE-109) and a
  leaking Robolectric test (DE-110).**
- 2026-12-13 — **#170's proximity plan retired without the reporter's check (owner, DE-098), its
  findings parked (DE-099…DE-102). The phone E2E suite on ColorOS 17: four s11 failures were the
  harness tapping a clipped Apply, fixed and rerun green (DE-097). The Hand-off flake recurred
  at 30 s (DE-103); its preview now runs on the test's own dispatcher in UI tests (owner, DE-104). Release preflight
  classifies `app/aboutlibraries/` (DE-105); the PR-time review's follow-ups (DE-106).**
- 2026-12-10..11 — **Licence-audit follow-ups:** an open-source licenses screen (DE-083), R8
  declined, a fixed geo-IP `User-Agent`, a restart after updates, no accessibility events,
  `:domain` on Java 21, dependency submission (DE-085…DE-093), phone-checked (DE-095); a Kotlin
  warning fails the ladder (DE-096).
- 2026-12-07..09 — **#170's proximity switch, 1.17.0 / vc35 (DE-072…DE-076, DE-082); Live Debug
  ⓘ help (DE-078); two device plans retired (DE-080, DE-081); F-Droid's 1.16.0 rebuild matched.**
- 2026-11-30..12-06 — **AMH 18.0.0 (DE-069); Brightness scale for #165 (DE-065, DE-066); flash
  visibility for #161 (DE-059, DE-062…DE-064); string aliases (DE-070).**
- 2026-11-15..30 — **AMH 15.1.0 → 17.0.0 (DE-042); the light refactor (DE-043…DE-055);
  `AGENTS.md` held to 30 rules (DE-056…DE-061).**
- 2026-06-23..11-14 — **v1.0.0 → 1.15.3 (D-096…DD-093, DE-001…DE-038).** 1.15.2's screen
  service-off Apply is still unverified on device.
