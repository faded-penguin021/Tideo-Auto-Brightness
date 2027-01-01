# DEVIATIONS & DISCOVERIES LEDGER F — permanent registry (DF-001…)

> **Append-only registry — NEVER archived, compressed, or truncated.** The continuation of
> `LEDGER_E.md`, which closed at its 1000-line cap (D-153 mechanism, DA-001 line-based
> cap). Code comments and docs cite entries as bare `DF-0NN` and must always resolve here, so no
> entry may ever be deleted or summarized away. **Append new maintenance deviations as DF-001,
> DF-002, … at the bottom** — one continuous sequence, never restart numbering. Code + golden
> vectors are ground truth; an entry that conflicts with current code is historical, and the code
> settles present behaviour. **Search before appending (DA-006):** grep the ledger files for the topic
> first — extend or cite an existing row rather than append a near-duplicate.
>
> **Rows are immutable (AMH 10.0.0).** The ` [cited]` marker is metadata and may be synchronized in
> place — the citation rung requires it to track the citation set in BOTH directions, so any
> append-only guard must permit adding AND dropping it (AMH 10.3.0). Otherwise correct a detail with
> a new row and append `Corrected by <ID>.` to the old row, or replace its whole conclusion with a
> new row and append `Superseded by <ID>.` The first pointer is final; which verb is honest is the
> reviewer's call, not a guard's.
>
> **Paths in rows (AMH 14.0.0).** A row's immutability covers its text, not the lifetime or location
> of a file it names. A new path reference must resolve in the tree where the row is authored; a
> committed row's target may later move or disappear, and that drift leaves the historical text
> alone. A new path that does not resolve, and any citation of a plan's path (PROTOCOLS **Session
> discipline** 5), are both forbidden — and both are **prose-only here**: this repository ships no
> path-reference guard and nothing scans rows for plan paths, so the rule-review pass is the whole
> enforcement.
>
> **Boundaries determine when machinery intervenes, not how much content an author should produce
> (AMH 12.0.0/13.0.0).** `LEDGER_ROW_SENTENCE_CAP` and `LEDGER_ROW_CHAR_CAP` are rejection
> boundaries for new rows; `LEDGER_LINE_CAP` is a rollover boundary; this volume's byte size is
> measurement only, reported and never judged. Crossing a rejection boundary rejects the row;
> passing one proves no more than the absence of obvious oversizing, and is not a verdict on
> concision, scope or quality. Never merge sentences, repunctuate, or drop useful qualifiers solely
> to move a counter; nearing a boundary is a classification signal, so split the material or reduce
> it to its durable conclusion. The keys are
> named here and deliberately not restated as a number, because nothing checks this preamble
> against the config and a copied number goes stale the first time a cap moves. Read them from
> `amh.conf`; a green ladder deliberately does not print the limits. Bytes are counted with
> `LC_ALL=C` over the whole row, line breaks included, so ASCII is one
> byte per character and non-ASCII UTF-8 is charged by encoded bytes. Capture the durable lesson,
> not the whole debugging narrative — the narrative stays in the commit and its PR body (which
> survive the squash as the merged commit's message) and `docs/history/` is frozen (DB-010). But
> the SEQUENCE of work does not survive: intermediate states inside a train are destroyed, so
> anything a later session must be able to look up belongs in the row, not in the history around
> it. Rows already present at HEAD are historical and exempt.
>
> **File cap & rollover.** THIS FILE holds at most `LEDGER_LINE_CAP` lines from `amh.conf`,
> named rather than restated for the same reason as the row cap above; the ladder prints the
> live count against it on every run. The FINAL row may finish past the cap, but no row
> may ever START past it: when this file stands at more than that many lines, create
> **`LEDGER_F.md`** with this same header discipline and start numbering at **DF-001**.
> The suffix advances as an odometer over A–Z without limit (`_Z` → `_AA`, `_AZ` → `_BA`,
> `_ZZ` → `_AAA`). The volumes form a chain walked from `LEDGER.md`; a volume after a missing
> link is unreachable and is not a volume, however well its name is shaped. The ladder computes
> and prints the next reachable volume name when rollover is due.
> Existing rows are never moved, renumbered, or rewritten by a rollover.
- DF-001: **AMH 18.0.0 -> 18.0.1 (2026-12-14): `scripts/test-ladder-guards.sh` and its
  manifest line copied from the tag, both version keys raised together as in DE-069, no seed prose
  owed.** The tagged patch chains each no-hasher and no-Python shim to the next real copy of its
  tool, which ends DE-109's hang, and makes the queue-item cap case ignore `800` inside a commit
  hash, which also settles DE-091's flake that DE-109 expected 18.0.1 to leave. Both Owner-queue
  items are closed; no behaviour of this repository changed.
- DF-002: **Four ladder failures seen only on the Windows host are fixed (2026-12-14); claude-dev
  and CI passed the same commit.** Git for Windows sets `core.autocrlf=true`: 35.txt read 501
  codepoints against `fdroid-changelog.sh`'s 500 (493 committed), and `OpenSourceNoticesTest` met
  a CRLF `IBM-Plex-OFL.txt`; both paths are now pinned LF in `.gitattributes`, as `map.json` is. The
  codemap tests' `shutil.rmtree` could not unlink git's read-only objects, and the two no-python3
  fixtures' linked `bash.exe` found no DLL beside the link; a chmod retry and `tool_dir`'s exec shims
  fix them, no assertion changed; each suite was rerun green on the host. A checkout made earlier
  keeps CRLF until re-checked-out.
- DF-003 [cited]: **The Shizuku and Android 17 fast-paths plan ships its new paths behind one
  experimental opt-in, off by default (owner, 2026-12-15).** The owner judged OEM breakage likely:
  the testability rule checks one phone, and the per-fingerprint probe catches a path that throws, not
  one that returns a wrong value (DE-007's 4095 cap). The switch gates Units 6, 7 and 9–12, sits
  on Privileged Display with an ⓘ that asks for reports, and keeps three states so a later default
  flip leaves an explicit off alone. Graduation is per path and evidence-based. Whether the switch
  is removed after graduation is the plan's Q7; the recommendation is to keep it as a kill switch.
  Amended by DF-004.
- DF-004 [cited]: **DF-003's opt-in switch moves to Live Debug and stays as a kill switch after
  graduation (owner, 2026-12-15).** Live Debug is reached from every tier, so BASIC users can opt
  in to Units 9 and 12's public-API paths; Privileged Display is ELEVATED-only (D-149). It already
  holds Brightness scale's device switch with ⓘ help (DE-078) and the helper card reports quote.
  The preference is device-local like DE-066's, so no backup carries an opt-in to another phone.
- DF-005 [cited]: **DF-003's opt-in gets a copyable report and two GitHub issue forms, in the fast-paths
  plan's new Unit 4b (owner, 2026-12-15).** One builder owns the report, and each gated unit adds
  its section. Generating it reads each gated path beside its fallback, because the probe misses a
  value that is plausible but wrong. It is clipboard-only like D-158's crash log, bounded, and
  holds no Wi-Fi name, package, location, rule name or raw `dumpsys`. The forms, labelled
  `experimental-works` and `experimental-broke`, give graduation a countable query.
- DF-006: **Neon's review of the fast-paths plan (2026-12-16): of 16 findings, 14 amend the plan,
  one confirms no Decided non-item returns, and Unit 4b's renumbering is declined as churn on
  DF-005; Unit 8 is dropped and Unit 6 made conditional.** The premise was stale: DE-001 already
  keeps the helper resident, so Unit 6 runs only if Unit 4's `dumpsys meminfo` earns an idle
  release, and a reflective 36.1 seam in Unit 9 replaces Unit 8, since F-Droid's SDK is checked
  only at PR time (Q2). Also amended: the version rule defers to the session banner (1.17.1
  untagged, DE-108); Unit 11 never waits on the helper inside `stop()`'s main-thread
  `runBlocking` (DC-058); Unit 7 keeps the dumpsys calibration field, so switch-off needs no
  recalibration; each gated unit names its switch-off and report section; the report keeps
  exception classes only; Unit 5 splits authorisation out and bumps the grant service; Unit 10
  requires Usage Access and follows Q6's split-screen, PiP and keyguard rules; steps are §23 from
  79, and Unit 7 owes no rule review. Q3 sets a 15 s safety poll and keeps calibration's 150 ms.
  Declined: dropping Unit 12 (Q4), already gated on F8 and the owner reopening DC-026, as Tideo
  writes 0–255 on this phone too (DC-025); and an issue-form path checklist (Q7), since graduation
  now counts a report only for a path its pasted report shows answering.
- DF-007: **RUNBOOK playbook 9 on 1.17.1-debug vc36 (fabdb98's tree; the owner's CPH2653 on
  ColorOS 17, `CPH2653_17.0.1.202(EX01)`, SDK 37, 2026-12-16), the fast-paths plan's Unit 2
  baseline: 19 pass, 5 skip by rule, 0 fail.** The debug package was gone, so the owner installed
  it through the install guard as a first install, and its DUMP, WRITE_SECURE_SETTINGS and
  WRITE_SETTINGS came over adb on the owner's word; an adb `SERVICE_ON` broadcast was refused as a
  background foreground-service start and marked degraded, so the owner started the service in the
  app. The skips were the unattended wake pair, the owner's manual mode (s02_10c), the held grant
  (s06_16) and AOSP's daltonizer 0 (s11_32c), DE-097's set less s19_65, which passed at Log level
  8; s02_10b passed under unsteady cloud light. The journal ended empty, and step 7 found only
  explained churn: brightness following the light, three stores created at their defaults, and
  the saved mode cleared by the stop and panic scenarios on a phone already in manual mode.
- DF-008: **The fast-paths plan's Unit 2 device facts on the owner's CPH2653 under ColorOS 17
  (2026-12-16, cloudy, indoors): no fact drops a unit, and the sunlight and night facts wait in
  the units they gate.** F1 reads SDK 37 and `sdk_full` 37.0, so no 37.2 member exists; F2's
  `aflags` needs root, so Unit 9's own device step decides whether the event fires; F3 shows all
  five shell permissions granted; F6 shows the release build holding DUMP, WRITE_SECURE_SETTINGS,
  Usage Access and the battery exemption. F4: `OplusAutomaticBrightnessController` still drives
  auto with AOSP's HBM controller off, and BrightnessInfo equals the auto target with
  `brightnessMax` 4095 under a 4674 range, so DD-083 and the `BrightnessConfiguration` exclusion
  stand; HDR state is `user_disabled_hdr_formats` (empty) and
  `are_user_disabled_hdr_formats_allowed` (1), shown in dumpsys only as DisplayInfo's
  `userDisabledHdrTypes`. F5: in automatic mode the setting tracks the controller's target (1407,
  384, 1166, 629 over 20 s) while `mScreenBrightness` ramps to it, mode and setting restored to 0
  and 578; F7: two Kelvins written to `night_display_color_temperature` left the service at 3084,
  so the key is still ignored and DC-057's binder route stays. Even Dimmer reports no data and
  BrightnessTracker no dump section, so both exclusions stand. F4's sunlight run (Unit 7's gate),
  F5's slider-at-top read (the display's normal maximum is still 4095) and F8's night test
  (Unit 12's gate) wait for light the day did not give.
- DF-009: **DF-008's slider-at-top read, taken by the owner the same day: `screen_brightness`
  4095 and `mScreenBrightness` 4095.0 in manual mode, so ColorOS 17 keeps the CPH2653's stored
  maximum and `e2e/devices/CPH2653.toml` stays at 4095 (DC-025).**
- DF-010: **The owner recalibrated the display range on ColorOS 17 in both builds (2026-12-16);
  the debug record, read with `run-as`, is linear at about 16.06 panel units per app step (1 → 16,
  100 → 1606, 128 → 2056), read from `mScreenBrightness` and stamped with the new fingerprint.**
  This is the scale the fast-paths plan's Unit 7 maps BrightnessInfo onto (DD-077, DC-025).
- DF-011: **Each fast-paths unit now ends with a Neon review sized to the unit (owner,
  2026-12-16): `-e low` for docs-only or small non-runtime diffs, `-e medium` by default, and
  `-e high` for the Shizuku helper, IPC, lifecycle or concurrency, or cross-layer or large diffs.**
  The larger tier wins at a boundary; one run may also serve as a unit's glue review.
- DF-012: **The fast-paths plan's Unit 4: Live Debug's Shizuku helper card counts binds,
  helper starts, answered, failed and timed-out calls and answered-call times since the process
  started, kept in `ShizukuHelperMonitor` so a reader never counts as a Shizuku use.** Answered
  means the helper replied, even to say a command failed; an outer cancellation counts nothing.
  Baseline on the CPH2653 (ColorOS 17, 2026-12-17, s23_79's Tools force-dark reads): 1 bind and
  1 start for 6 calls, 362 ms with the launch and about 100 ms warm; the fresh debug helper holds
  104 MB PSS unswapped, the release helper, resident 19 h, 53 MB with 48 MB swapped. No
  hand-off figure: DUMP answers the readout here, so a hand-off never calls the helper.
- DF-013: **The fast-paths plan's Unit 6, releasing an idle Shizuku helper, is dropped (owner,
  2026-12-17); DE-001's resident helper stands.** An idle helper sleeps in `epoll_wait`: 1.0 s of
  CPU in 19 h on the CPH2653, with 48 of its 53 MB swapped (DF-012), so releasing it saves no
  battery and costs a 362 ms relaunch plus DE-001's rebind race. Neon found no significant
  objection; the helper also outliving a service stop until the process dies is accepted as is.
- DF-014: **#170's reporter confirmed the proximity switch on v1.17.0 (comment seen 2026-12-17): on
  the POCO X8 Pro Max `2602BPC18G`, now HyperOS 4 `OS4.0.2.0.XPLMIXM` on Android 17, switching it
  off releases `Elliptic Proximity`, keeps `tsl2525_als`, and "Hey Google" works on the unlocked
  screen, across a screen off and on too.** With the switch on, its default, the fault still
  reproduces, so the switch is the fix DE-072 chose and the default stays on. The MediaTek audio
  HAL's logcat at the switch-off shows DE-072's mechanism: Elliptic deactivates, the HAL sets
  `ultrasound-proximity=0`, then `AudioALSAVoiceWakeUpController` turns voice wake-up on. This
  answers DE-098's parked question; DE-099…DE-102 stay parked.
- DF-015: **The fast-paths plan's Unit 4b: Live Debug carries the experimental switch, its copyable
  report and the two issue forms; nothing is gated yet.** `ExperimentalPathsPrefs` in `:platform` is
  the one policy owner: an absent key is unset and follows the default, so a later default flip
  leaves an explicit off alone. "Report on GitHub" asks which of the two forms to open, since a user
  whose problem went away has the switch off when reporting. GitHub drops a form's label if the
  repository lacks it, so both labels must exist before the forms reach `main`.
- DF-016: **`docs/PROTOCOLS.md` is read by section: Session discipline except item 5 at every start,
  the rest on the triggers in AGENTS.md's Session protocol 4 (owner's patch).** Neon's rule review
  found the two AGENTS.md trims lossless, but item 5 held four rules that also bind sessions doing
  no plan work, and "a unit set to change" missed unplanned edits. So items 3, 7 and 11 now state
  three of those rules, the triggers cover multi-unit work and any actual change, and the rule
  review hunts a relocation that repeals. The fixes came after that one pass and were not
  re-reviewed.
- DF-017 [cited]: **The fast-paths plan's Unit 5: four one-tap Shizuku grants share one request path,
  and an adb-elevated user is now offered Shizuku's authorisation (#157, DE-017).** Success is
  reported only once Android's own state agrees, since a command's exit status is not proof of the change.
  Shizuku 13.1.5 caches one client connection per tag, or per class name when untagged (read from
  its bytecode), so the untagged grant helper shared `ShizukuShell`'s: harmless before ELEVATED,
  but later a grant would join and end the resident helper's connection. The grant helper now takes
  a fresh tag per request, which also avoids DE-001's rebind race; on the CPH2653,
  exempting and undoing back to back took about 0.5 s a tap (owner, 2026-12-22).
  → Usage access and the battery exemption also work as root, see DF-042.
- DF-018 [cited]: **`verify.sh` runs the shipped fixture suite in the background beside Gradle and
  reports it last (owner, 2026-12-22).** The suite had grown to 181–295 s in the last 10 CI builds
  (timestamps in their logs), against 16–354 s for Gradle. Measured on a 4-core cloud container with
  every task rerun: Gradle 126 s and suite 275 s alone, 297 s overlapped, Gradle itself 124 s; with
  Gradle cached there is little to gain. CI and the laptop are unmeasured; its QEMU tests have timed
  out under load and `nice` may not shield a Gradle daemon, so a new timeout there points here first.
  Three `local-guards.sh` cases hold the overlap and both verdicts.
- DF-019: **Maestro is not adopted; the phone E2E suite stays on uiautomator2 + adbutils (owner,
  2026-12-23), extending DD-015.** Its docs (CLI 2.14.0, read, not run) show no command for
  brightness, reading settings or running adb, which the suite relies on, so it could replace
  only part of `ui.py` and the journal and recovery would stay. Worth another look only for UI-only
  flows on a disposable emulator.
- DF-020: **`ScreenRenderTest` draws whole screens to PNG on the JVM, with no emulator and no new
  dependency (owner, 2026-12-23).** DF-017's battery card passed every semantics test while being the
  only Tools card without a description, which one render showed at once. It uses Robolectric's native
  graphics and draws the root view into a bitmap, because Compose's `captureToImage()` timed out here
  waiting for a frame. A render shows no card shadow, dialog, menu, system bar, `WebView` page or
  widget, nothing below the height its case sets, and the debug build's blue (DD-052). It is for
  looking at: nothing compares it with a stored image, and its one assertion only catches a blank picture.
  Amended by DF-050.
- DF-021 [cited]: **Chart marker labels are placed in x order by a pure function, amending D-104's
  stagger.** D-104 compared a label only with the one before it in the list, so "Now", always last,
  was drawn over the sun-event labels, and its rotation pivot left half of each label above the plot.
  Now each label sits right of its own line, or left of it at the plot's right edge, in the first row
  clear of the labels already placed and of horizontal lines, and is drawn after the curves. A
  neighbour's vertical line can still cross a label, since it runs the full height of every row.
- DF-022 [cited]: **Selected chips take the `primary` fill through one shared `SelectableChip`, and the
  redesign plan's other layout defects are fixed with it.** Material fills a selected chip with
  `secondaryContainer`, which in this app's dark scheme is a grey 1.22:1 from the page, so the
  unselected, outlined chips looked chosen. In the same unit "Try root", measured 0 and 2.5 dp wide at
  360 dp beside a running Shizuku, wraps to its own line, and Live Debug's radio rows are 48 dp.
  `touchBoundsInRoot` had hidden those rows' 24 dp, since Compose widens it to the minimum target even
  where neighbours overlap, so a stacked list is checked on its layout height.
- DF-023 [cited]: **Privileged Display pins its Apply bar like the other draft screens, and back asks
  only about the user's own edits (owner, 2026-12-23).** The bar was the last row of the scroll and
  back dropped edits silently. `dirty` cannot decide the question: the device read-back (DB-039) or a
  profile a context rule loads makes the draft differ with no edit made. So the view model keeps the
  draft from before the first unapplied edit and compares the display fields with it, which also makes
  an edit undone by hand no reason to ask. `DraftSettingsScaffold` serves this screen too, and takes a
  system back only when it has something to ask.
- DF-024 [cited]: **An edit is known by what it started from, never by comparing the draft with the
  profile.** DB-039's gate took a draft equal to the profile, or to its last read-back, as untouched,
  so a switch the phone has on and the profile off could not be switched off. The read-back now yields
  only to DF-023's tracked edit, Apply is offered for one, and Discard only where it changes the draft.
  With the service on, the coordinator writes only what the profile moves on, so Apply itself writes a
  switch or colour mode put back to the profile's value. Two limits there: a Kelvin dragged back to the
  profile's value does not reach the phone, and a Night Light written this way is not restored when the
  service stops (DD-059).
  Corrected by DF-025.
- DF-025: **Privileged Display's Apply keeps two limits while the service runs, both found by reading and
  left as they are.** A Night Light temperature put back to the profile's value is saved but not written
  to the phone. A Night Light switch put back to the profile's value is written without recording what
  Tideo found, so a service stop leaves it as Apply set it, unless an earlier write in that run had
  already recorded it (DD-059). Both need the phone to have been changed outside Tideo first. Reopens on
  a user's report of either.
  Corrected by DF-026.
- DF-026: **DF-025's limits need the phone and the profile to disagree, which an outside change is only
  one way to reach.** With the profile's Night Light on, elevated access granted while the service runs
  leaves the phone's off, since the coordinator had already counted it as applied. The two limits and
  the reopening condition stand.
- DF-027 [cited]: **The fast-paths plan's Unit 10: with the experimental switch on, the Shizuku helper
  pushes the app in front, the fifth runtime use of Shizuku; UsageStats polling stays the default and
  the fallback.** The helper registers a hidden task-stack listener whose transaction codes differ by
  Android build, so any event only prompts a fresh look at the front task through the public
  `getRunningTasks`, which the shell may read in full. Usage Access stays required and is checked on
  every push, so Shizuku is never a new source of app names. A dead helper means polling at once and a
  retry after 30 s, clear of DE-001's rebind race; a missing interface is remembered per build.
- DF-028: **The fast-paths plan's Units 7 and 9 wait for direct sun (owner, 2026-12-23).** Both are
  gated on a hand-off with `mScreenBrightness` above 4095 (DE-007), which neither the weather nor a
  flashlight gave. They reopen when a hand-off on the CPH2653 shows that in `dumpsys display`; Unit 13,
  the close-out, waits for them, and Units 10 to 12 do not.
  → A flashlight gave that hand-off on 2026-12-27 and both gates were run, see DF-033.
- DF-029 [cited]: **The fast-paths plan's Unit 11 reopens DB-044: with the experimental switch on, the Shizuku
  helper also hands "Disable HDR" to Android's display service, so it applies without a reboot; the
  sixth runtime use of Shizuku.** The settings are still written directly first and the helper is asked
  after, because the service returns early, writing nothing, when its memory already matches. Nothing
  waits for the helper (DC-058), so a service stop and the panic reset undo HDR live too, and of several
  queued changes only the last runs. A helper call that a newer change overtook writes the old value over
  the newer one, so the newer request stores its own again. Clearing after the switch was turned off, or without Shizuku, waits for a reboot as before.
  → Without Shizuku, root now does the same, see DF-041.
- DF-030: **`NotificationChannelLanguageTest` failed two full ladders on 2026-12-24 in its own clean-up: the
  WorkManager worker had not stopped 10 s after `shutdown()`.** That worker made the first SQLite use for the
  simulated Android version, which unpacks Robolectric's native runtime and fonts. An instrumented copy, run
  with `:app:testDebugUnitTest --tests` beside `AabFlashTest`, `AppModuleTest`, `AabApplicationTest` and
  `ControlReceiverTest` under qemu, saw it end 16 s after shutdown, and within 18 ms once the test opened and
  closed an in-memory database before starting WorkManager. Assertions and the 10 s limit are unchanged.
- DF-031: **The fast-paths plan's Unit 12, finer brightness steps, is dropped: the owner saw no
  stepping on the CPH2653 as brightness fell from 10 to 7 (reported 2026-12-25), so DC-026 stands.**
  Levels 1 to 6 were not tried. The default minimum is 10, but the Battery Saver and Night Reading
  profiles go down to 1. It reopens on a report of visible stepping at low brightness.
  → Reopened the same day and then parked: its premise missed the reported gap, see DF-032.
- DF-032: **The owner reopened Unit 12 and DC-026 (2026-12-25) to give Tideo finer resting levels, as
  AdvancedAutoBrightness issue 26 asks, but ColorOS refuses Android's percentage setter, so the unit is
  parked.** DF-031 judged levels 10 to 7 on the wrong phone: the issue reports 1 to 2, on a Pixel
  8 Pro (measured in DE-006). On the CPH2653 (`CPH2653_17.0.1.202(EX01)`, SDK 37) `get-brightness --unit percentage` follows
  AOSP's HLG curve over raw 6–4095: levels 1, 2, 3, 7 and 10 read 8.6, 13.8, 17.6, 27.9 and 33.7 %.
  `setBrightness` in percent failed for the debug build's UID, with WRITE_SETTINGS allowed, and for the
  shell: OPlus's `SettingsProvider.valueFilter` throws "Package android does not belong to" the caller,
  from inside the system, so neither Tideo nor Shizuku can use it there. A Pixel app's own
  call is untested. It reopens when `cmd display set-brightness` in percent works on the owner's phone, or
  when the owner chooses a reporter-tested build.
  → That build was chosen and its test passed on a Pixel 8 Pro, see DF-054.
- DF-033: **A flashlight on the CPH2653's light sensor drove hand-offs past 4095 (2026-12-27, ColorOS 17), so the
  gates of the fast-paths plan's Units 7 and 9 were run: `BrightnessInfo.brightness` still stops at 4095, and
  Android's brightness event does fire there.** Over 107 samples at the cap, `brightness` and the setting held 4095
  while `mScreenBrightness` reached 4212, as in DE-007, but the same dump's `adjustedBrightness` reached 4212.6 and
  matched the panel within 1 once a ramp ended. A system trace counted 319 `BRIGHTNESS_CHANGED` dispatches in 105 s,
  about 46 of them in automatic mode, some while only `adjustedBrightness` moved. The event marks a new target, not
  the panel's ramp: one fall from 4177 settled after about 7 s, and another was unfinished after 8 s. Not shown: an
  ordinary app receiving the event (every logged client, Tideo included, was skipped as not subscribed), the shell
  getting `adjustedBrightness` through the binder call, or heat limiting, which a flashlight does not test.
- DF-034: **The fast-paths plan's Units 7 and 9 are dropped, and the 2 s `dumpsys` readout stays (2026-12-27).** The
  owner asked for whatever works best on most OEMs without unjustified complexity, and the agent chose this on
  DF-033's evidence. Unit 7 fails its gate, and the readout needs no helper where DUMP is granted (DF-012), one tap
  since DF-017. Unit 9's event needs API 36.1, so older phones would keep the 2 s loop beside it, and each event would
  still need repeated reads until the ramp ends: changing light gave about 46 events in 70 s against 35 reads. A whole
  `dumpsys display` took 24 to 37 ms from the adb shell on the CPH2653, and it already prints `adjustedBrightness`
  (AOSP since Android 13), a target that leads the panel. It reopens on a report that the readout costs battery or lags.
- DF-035: **DE-110's leak recurred on 2026-12-25, the second failure DE-111 waits for:
  `AndroidContextSignalSourceTest.batteryFlow_mapsPluggedAndPercent_DD025` failed one full ladder on a cloud
  container; a rerun of the same commit and #175's CI passed.** The leaked `NullPointerException` came from
  `AndroidBatteryStateReader`'s `awaitClose` calling `unregisterReceiver` on a coroutine worker thread while
  Robolectric's `ActivityThread` was null. That points to an earlier test that collected the real
  battery flow and whose clean-up ran only after its teardown. Which test it is, and whether it cancelled
  late or did not wait for the clean-up, is not known.
- DF-036 [cited]: **The leak of DE-110 and DF-035 is fixed: `AmbientMonitoringServiceTest` now waits after
  each test for every service's coroutine scope to finish (2026-12-25).** `onDestroy` cancels that scope
  without waiting, and only a started service collects the real battery flow; no other test starts one.
  Measured with a temporary spin in `AndroidBatteryStateReader`'s `awaitClose` until `ActivityThread` was null,
  running `:app:testDebugUnitTest --tests` on this class, `AndroidContextSignalSourceTest` and other `runTest`
  classes in one fork: without the wait it failed with DF-035's exception, with it all passed. The app is unchanged but for the scope's visibility, `internal` for the test.
- DF-037: **Owner's phone passes on the CPH2653 (ColorOS 17), kept here as STATE's changelog is folded.**
  Device steps 80 (2026-12-21), 81–84 (2026-12-22), 39e, 85, 86 (2026-12-23), 87 and 88 (2026-12-24)
  passed, as did redesign Units 11 and 13 (2026-12-23). Not tried: step 86 after a Shizuku revoke, and
  step 88 by stopping Shizuku instead of turning the switch off.
- DF-038: **The experimental fast paths will become opt-out in a future release (owner, 2026-12-27): on for anyone
  who never touched the switch, while an explicit off stays off.** `ExperimentalPathsPrefs` already keeps the two
  apart (DF-015), so the flip is `ExperimentalPaths.ENABLED_BY_DEFAULT` plus the text that says "experimental" or "off by default". One switch gates
  both paths (DF-027, DF-029), so they flip together, not per path as DF-003 had it. The release is the owner's choice.
  The bar proposed for it: working reports for each path from three brands outside OPlus, and no open breakage report.
- DF-039: **RUNBOOK playbook 9 on 1.17.1-debug vc36 (d20c998's app code; the owner's CPH2653, ColorOS 17, 2026-12-27), the
  fast-paths close-out: 18 pass, 6 skip by rule, 1 fail that is the phone's.** s11_36 fails because `pm revoke` reported no
  error while `dumpsys package` kept `WRITE_SECURE_SETTINGS: granted=true`, so Tideo's menu row rightly stayed; it passed on
  DF-007's run, and why ColorOS now ignores the revoke is unknown. s11_32a, s11_34 and s11_39 passed but their clean-up did not:
  recovery restores the Night Light Kelvin before Tideo's preferences, whose Apply writes the profile's 2215 K over the 7308 K
  found, and the pending journal blocked the rest, so 13 ran one by one with `--recover` between. Both harness gaps are parked
  until the next playbook 9 run meets either.
- DF-040: **Manual point editing of the brightness curve is declined (owner, 2026-12-28), answering a PR offered in
  AdvancedAutoBrightness issue 29, closed as not planned.** The owner's reasons: a few meaningful parameters describing
  the whole range is the design both projects are built on, and curve fitting, formula validation, graphs, hand-off
  limits and profiles would each need to support, and the owner to maintain, a second curve type.
- DF-041: **Root stands in for Shizuku wherever that is cheap (owner, 2026-12-29); the pushed foreground app stays
  Shizuku-only.** "Disable HDR" now applies at once as root too, through `app_process` as Night Light does (DC-057), when
  Shizuku is not usable. A push as root would need a resident root process that reports back, for at most 2.5 s gained.
  Both HDR routes share one verdict per build, so a build that refuses the Shizuku helper is not tried as root. JVM-tested
  only: no rooted phone has run it, so a rooted user's report reopens this.
- DF-042 [cited]: **Usage access and the battery exemption can be set as root when Shizuku is not running (owner,
  2026-12-29).** Setup's button appears and Tools' switch works only once root has answered; Setup asks for it only at
  ELEVATED with usage access missing, so nobody at a lower tier meets a root prompt by opening Setup. `DUMP` gets no root option, since every reader
  that uses it also reads as root. JVM-tested only, like DF-041.
- DF-043: **The redesign plan was reviewed by Gemini 4 Carbon and its decisions D1–D14 answered (owner, 2026-12-29), all
  but D7–D9 and D13 provisionally: the owner decides on a look by seeing it, so a before-and-after canvas comes before any
  look-changing code.** Seventeen findings are dispositioned in the plan; the ones resting on a contrast ratio alone were
  rejected, since a computed ratio is not a usability verdict (owner). The five "buzzword" strings turned out to be the
  Tasker project's own text and stay. The next version is 1.18.0 with versionCode still 36, because the untagged 1.17.1
  already carries new features.
- DF-044 [cited]: **The owner answered the redesign's before-and-after canvas (2026-12-29), so DF-043's decisions are no longer
  provisional: all are kept, with three changes.** "PERCEIVED BRIGHTNESS" stays in capitals, written in the string and not
  made in code. The status loses its capsule but keeps its colored dot, because the dot "signalled something useful"; the word
  beside it is neutral in every state. The Menu tagline goes altogether.
  Corrected by DF-045.
- DF-045: **"Perceived brightness" is sentence case like every other label: the owner called its capitals a mistake on seeing
  them (2026-12-29), correcting DF-044.** No string changes for it. The status dot and the dropped tagline stand.
- DF-046 [cited]: **The frozen palette has two exceptions, which the owner kept after seeing them on the canvas (2026-12-29).** In
  light theme `secondary` becomes dark amber #7A5900 with white on it ("kind of bronze, I dig it") and `tertiary` the normal
  teal, since gold and light teal do not read on light surfaces. Light `secondaryContainer`, and `surfaceContainer*` in both
  themes, take the app's own neutrals in place of gold and Material's purple-grey. The values are in the Material 3 audit's §2.4.
- DF-047: **SDK 37 needs AGP 9.1.1 or later, and Tideo passes on it without new app code (measured in a throwaway clone of
  `bca12a9`, 2026-12-29).** AGP 8.13.2 cannot find the platform, now named `android-37.0`. With AGP 9.5.3, Gradle 9.9.4, Kotlin
  2.4.21, Robolectric 4.18.1 and Espresso 3.7.0 all 1,622 tests pass on target 37, two release builds are byte-identical, and 44 of
  47 rendered screens match target 36 by pixel; the three Circadian ones follow the clock. Robolectric 4.18.1 also runs natively on
  Linux ARM64, on today's toolchain too. Not tried: F-Droid's image, a GitHub runner, any device.
- DF-048: **The Gradle wrapper moves from 8.14.4 to 8.14.9, because Dependabot's list for Gradle is not complete (2026-12-30).**
  OSV lists 12 advisories for 8.14.4, two of them critical, and none for 8.14.9; for `main`'s 8.14.3 it lists 16 where Dependabot
  shows two, cause not established. All are build-time risks. On the 9.x line 9.9.4 is the first without one, so the SDK 37 plan no
  longer accepts 9.6.0.
- DF-049 [cited]: **Day names follow `app_language_tag` in the string files, not the phone's locale (2026-12-30).** On a German
  phone Tideo's strings fall back to English while the configuration still says German, so its locale would mix the two. A new
  language sets its own tag, or its day names stay English. `MainActivity` handles a language change in place, so a composable
  that reads `resources` itself must read `LocalConfiguration` too, or it keeps the old language; `currentResources()` does.
- DF-050: **`ScreenRenderTest` can draw a dialog, amending DF-020 (2026-12-30).** A dialog has its own window, so its
  picture comes from `ShadowDialog.getLatestDialog()`'s decor view, not from the screen's root view. The picture holds the
  dialog alone, without the dimmed screen behind it. First used for the questions before the two resets.
- DF-051: **On a wide window the content is at most 640 dp wide and centred, through `Modifier.readableWidth()`
  (2026-12-30).** It goes last on a scroll column or pinned row, so the bars and the scrolling area keep the full width; a new
  screen with its own scroll column must add it. Material's `AlertDialog` already stops at 560 dp. `ChartCanvas` caps its height
  at 160 dp by window height (under 480 dp), no longer by orientation, so a tablet keeps the full chart.
- DF-052 [cited]: **The home-screen widget has three layouts, and the launcher shows the largest that fits (owner's go on
  pictures, 2026-12-30).** The limits of the two larger ones, in `DashboardWidgetProvider.renderViews`, grow with the font scale, so
  a changed text size takes effect at the next widget update. Its card follows the theme through `values/widget.xml` and
  `values-night`, a copy of the app's colours: `WidgetLayoutTest` compares them with `Color.kt`, but for the teals only the debug
  blues, so a change to the release teals must be copied by hand. The widget keeps
  the system font: the framework loads widget layouts in a restricted context, where `TextView` skips an app's font (read in
  Android 16's bytecode, not tried on a launcher).
  → A fourth layout, and how the launcher picks: DF-055.
- DF-053 [cited]: **The README's and F-Droid's screenshots come from `StoreScreenshotsTest`, not a phone (owner, 2026-12-25; made
  2026-12-30).** Only a release variant draws the teal, so `-PstoreScreenshots` turns release unit tests on for that one run; no
  APK changes, and a debug run skips the class. The app reads the clock directly, so the test instruments the UI package to
  give it Robolectric's, and shifts the default time zone for `Calendar`, which Robolectric does not reach. The three
  screens with live values show one light reading taken through the real engine. No screenshot shows a latitude or longitude, not even an invented one
  (owner): the fields stay empty and the chart uses the app's built-in default.
- DF-054: **An ordinary app can set brightness between whole settings on a Pixel 8 Pro (SDK 37.2; reported on
  AdvancedAutoBrightness issue 26, 2026-12-30), so DF-032's unit reopens, behind an opt-in switch that stays opt-in (owner).**
  `DisplayManager.setBrightness` in percent held 2.74 to 10.95 % between settings 1 (0 %) and 2 (13.69 %). Not tested there: the
  `RAW` unit (37.2), fast fades, and Android's brightness event reaching an app. Read in AOSP's `android17-qpr2-release`:
  Android turns a whole setting into a fraction asynchronously, so a whole write followed at once by a fractional one can overwrite it.
- DF-055 [cited]: **A widget two rows high and full width shows Reset beside the on/off button, in a fourth layout (owner's
  report, 2026-12-30).** Their OnePlus gives 5 × 2 cells 340 × 186 dp and lays the widget out at 402 × 179, under the 190 dp the full
  layout needs, so DF-052's widget dropped Reset there. Android picks the closest size that fits, not the largest, so the full
  layout is listed at both widths; otherwise the wide one would win on a tall widget.
- DF-056 [cited]: **Finer brightness steps turn a level into a slider percentage with DE-006's curve, and work out the panel's
  maximum from one ordinary whole write (2026-12-31).** On DF-054's phone setting 2 read 13.69 % and 3 read 19.36 %: each gives
  0.630 and predicts the other to 0.01 points. A maximum that shifts the setting by one level or less goes unseen. A user's change needs both a whole setting
  more than one level off (DC-005) and a slider more than 1 point off, so small moves in the darkest levels stay unnoticed (owner).
- DF-057 [cited]: **The widget's Reset did nothing after a manual change, because it sent REAPPLY, which leaves a pause in place
  (owner's phone, 2026-12-31; also in v1.17.0).** D-091's G3-F11 moved the Dashboard's "Reset to auto" to RESUME for the same
  reason and missed the widget. Reset now sends RESUME, only while the service is switched on, because RESUME starts a stopped
  service (D-140, D-160).
- DF-058 [cited]: **Three colour fixes from the owner's phone check, chosen on pictures (2026-12-31).** `error` becomes #FF8A80 in
  dark theme and #B3261E in light, everywhere the role is used and in the widget's copy, since #D32F2F did not read on dark cards. The rule
  editor takes the screens' `background`: its tonal elevation mixed in the accent, blue in debug and greenish in release, and hid
  the trigger cards in light theme. The taper graph's night line is dashed, as debug draws both lines blue.
- DF-059: **The icon on the Menu's Profiles & Contexts card follows `secondary`, so it is bronze in light theme (owner, on renders,
  2026-12-31).** The redesign plan's D11 had kept it raw gold as an exception, which the owner had not noticed when approving D11. Dark theme
  is unchanged, and the banner's sun and wordmark stay gold, on a dark ground in both themes.
- DF-060: **The redesign plan is finished and archived: the owner's phone check and recheck passed (2026-12-31), with the two
  Chinese versions and TalkBack skipped.** Four findings are parked. Text cut off or overlapping at font scale 2 (top-bar titles, Menu
  wordmark, chart axes) and the English reason after "Degraded:" each reopen on a user's report; the repeated words on Privileged
  Display and the calibration card reopen when a unit edits those strings. The random failure of
  `apply_snapsDraftToValidatedCommit_soDirtyClears_D164`, which checks `dirty` without waiting for it, reopens when it next fails a
  ladder or CI run; the fix is the file's own `awaitVm`, and it owes the fresh-context pass.
- DF-061: **RUNBOOK playbook 9 on 1.18.0-debug vc36 (72033d7's app code; the owner's CPH2653, Android 17, 2026-12-31), for the
  redesign's merge: 20 pass, 4 skip by rule, 1 fail that is the phone's.** s11_36 fails as in DF-039: 48 samples of `dumpsys package`
  during a rerun kept `WRITE_SECURE_SETTINGS: granted=true` after `pm revoke`. Recovery now counts a changed Night Light temperature as
  the run's while Tideo's circadian tracking is on, since each tick moved it and the conflict blocked every later scenario. Most
  scenarios ran one by one with `--recover` between, and s02_10a passed on its second run, the first having found no Discard button to
  clean up with. Recovery still writes Night Light back while Tideo is stopped, so Tideo took the running value as the owner's own
  (off, 2215 K became on, 2196 K); that and an s11_36 that skips when the revoke does not take are parked until before the next playbook 9 run.
- DF-062: **The Carbon review of PR #176 at 67845f9 (2026-12-31) gave 11 findings, each checked against the code, and none blocks
  the merge.** Wrong or meant: on a revoke Shizuku's server force-stops Tideo and removes its helper, so no app listener stays behind;
  `tryRootGrant` does set `rootAvailable`; and a first HDR change asks root by design (DF-041, `RootHdrLivePathTest`). Parked until the
  owner answers STATE's queue: Setup's "Try root" waits for `su` on the main thread, up to 15 s, and the guide says Apply is lost on a
  restart and the tile can pause (all in 1.17.0 too), and the Simplified Chinese `pd_night_light_needs_shizuku` missed its new English
  meaning. Parked until a user reports it, all in 1.17.0 too: rotating closes a running power calibration or an open rule editor, "Add
  home-screen widget" stays after adding one, the widget may keep the old language on Android 12, and Privileged Display misses a root
  granted earlier when Shizuku stops. Parked likewise, new in 1.18.0: with the service off the widget's sizes follow a new font size
  only at its next update, and a third HDR change within one running call briefly stores the second's value. The README's
  troubleshooting and tier wording waits for the next edit there.
- DF-063: **The three fixes DF-062 parked for the owner's answer are in 1.18.0 (owner, 2026-12-31).** Setup's "Try root" runs `su`
  off the main thread through `ShizukuGrantsViewModel.tryRootGrant`, says "Asking for root…" and stays disabled until root answers.
  Accepted: rotating meanwhile loses the outcome until Setup resumes, as "Use Shizuku" beside it does.
  The guide no longer says Apply is lost on a restart or that the tile can pause. Both Chinese guides lose the same words and nothing
  else, so their translations stay instead of being deleted under DD-026: a pure cut leaves nothing outdated. The Simplified Chinese
  `pd_night_light_needs_shizuku` is deleted under DD-026 and shows in English until it is translated.
- DF-064: **Both of DF-015's issue forms open from `main` with the box for the pasted report (owner, 2026-12-31).** #177, the owner's
  own "It works" report, got its label and stays open on purpose, as an example for new users.
- DF-065 [cited]: **`AndroidScreenBrightnessController` writes DF-056's fractions, one method per cycle, and falls back to whole steps by
  itself (2026-12-31 plan, built 2027-01-01).** The panel's maximum comes only from a whole write that changed the setting, since Android
  ignores a repeated value and leaves the old fraction. A throwing setter counts as the phone's refusal, kept for the OS build, only if the whole write
  after it lands, because a revoked permission fails both; any other failure lasts until Tideo's process ends. Switching off and on clears
  either. Seen only on a fake phone so far.
- DF-066 [cited]: **The running service moves brightness in fractions while DF-065's writer allows it, and ends on the whole target in a
  cycle that falls back (2027-01-01).** `BrightnessMove` holds a cycle's start, goal and method; with the switch off the same whole
  numbers are written as before. The fade's band check also skips a whole setting that lags while the slider is still where Tideo left
  it, and any reading while a wrong value's late sync is due: without that, a fade was cut short, and a phone that drops to the minimum
  paused Tideo on a dark screen. Panic sends 100 % before the whole 255, and the
  calibration waits 250 ms and writes whole numbers. Seen only on a fake phone so far. Corrected by DF-069.
- DF-067: **Live Debug's Finer brightness steps card switches DF-065's fractions on (2027-01-01).** It shows only where the phone has
  the call and the scale is 0–255, and is locked while the display calibration runs. The status shows only while the switch is on and
  follows what the service stores, through the preference file's change listener. Brightness Writes shows the fraction asked for and
  the level an override settled on; the whole number after the arrow is what Android's setting should round to, not a read-back.
- DF-068: **Finer brightness steps fall back as meant on the owner's OnePlus, which refuses them, and the plan is closed (owner's
  report on the debug build, 2027-01-01).** The refusal, normal changes, an override, the retry and panic went as
  `DEVICE_TEST_SCRIPT.md` step 92 expects, with no flicker; step 91's profile load and step 94 were not in that test. Tideo's own
  fractions have never been seen on a phone: a fast fade keeping its last one, no pause by itself, level 1 being 0 % on other phones,
  and how it looks. The owner wants no more reporter tests, so step 93 waits for a user's report.
- DF-069 [cited]: **The Carbon review of the finer steps branch at 38c49c9 gave 9 findings; four are fixed, each with a test seen failing
  first (2027-01-01).** Another app's whole write reached the observer before the slider followed it and was taken for Tideo's own, so
  it is read again after 250 ms; during a fade it can still be missed. Panic could end dark on a phone that drops to the minimum: it
  now sends 100 % only when a fraction is the last write, and after a wrong reading writes 255 again, before the mode is restored. A
  hand-off forgets the last fraction, and a reading below 0 is no reading. Not changed: "Try root" stays tappable while Shizuku is asked,
  "until Tideo restarts" means its process, and switching Tideo off within 250 ms of such a drop can leave the screen at the minimum.
