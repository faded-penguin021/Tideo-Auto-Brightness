# Faster Shizuku paths and Android 17 display APIs (OnePlus 13 on ColorOS 17)

## Status

- **Spec only. No code has changed.** The owner approved this plan on 2026-10-19. That approval
  authorised **Unit 0 only**: committing this file on the session branch
  `claude/e2e-1.15.0-record`. Every later unit needs the owner's separate go-ahead.
- No unit opens a PR, replies on an issue, tags or releases.
- **Unit 5 gained Shizuku authorisation for an adb-elevated user** (2026-10-31, from issue #157,
  DE-017). It stays under the device gate below unless the owner moves it.
- **Device gate (owner, 2026-10-19).** Units 2–13 start only after the owner's OnePlus 13
  (CPH2653) has updated to **ColorOS 17 (Android 17, API 37)**. OxygenOS has reached its end of
  life, so the plan targets ColorOS 17.
  - Units 0 and 1 need no phone.
  - Unit 3 (docs only) needs no phone either. It may move earlier if the owner says so.
  - **The gate is met (owner, 2026-11-30):** the owner's phone now runs ColorOS 17. That opens
    nothing by itself: no unit has started, and each still waits for the owner's go-ahead.
    Unit 2's F1 confirms it over adb (`getprop ro.build.version.sdk` prints 37).
- **Unit 1's reviewer is Neon** (Gemini 4 Neon, `.orch/neon.sh`), replacing Astra (owner,
  2026-11-30). The agent ran it on 2026-12-16 and this text carries its accepted findings; every
  disposition, rejected ones with their reasons, is in DF-006.
- **Ledger rows** this plan asks for go in the live volume, `docs/LEDGER_F.md` (DF-NNN).
- **The new paths ship as an experimental opt-in, off by default** (owner, 2026-12-15, DF-003):
  see "Experimental opt-in" below. The switch lives in Live Debug and stays as a kill switch after
  graduation (owner, 2026-12-15, DF-004).
- **Testability rule (owner, 2026-10-19).** The plan covers only what works on that phone and can
  be checked there.
  - A unit whose device check fails is dropped and recorded, never shipped untested. The opt-in
    does not relax this: a gated path still passes on that phone before it ships.
  - Root-only paths stay as they are, because the owner has no root.

## Context

**Why.** A brainstorm on 2026-10-19 found that every Shizuku operation started a fresh helper
`app_process` VM and killed it afterwards. **DE-001 has since fixed that** (1.15.2,
device-verified in DE-003): the `:aab_shell` helper is `daemon(false)` and stays bound while
Tideo's process lives, released only after a throw, a timeout, a dead binder or Shizuku turning
unusable. What remains is the work each call does, not the VM start:
- **Hand-off readout.** Whenever Shizuku is the route that answers (DD-077), the 2 s loop
  (`HighBrightnessUpdates.PERIOD_MS`) runs `dumpsys display` through the helper and parses its
  text. Units 7 and 9 would have replaced that; both are dropped (DF-034).
- **Foreground app.** The 2.5 s UsageStats poll (`ContextEngine.APP_POLL_INTERVAL_MS`) while app
  rules exist. Unit 10 replaces it.
- **Live HDR.** DB-044's toggle may need a reboot. Unit 11 fixes that.
- The resident helper's memory: Unit 4 measured it (DF-012), and it did not earn Unit 6, which is
  dropped (DF-013).

**Verified in AOSP `android17-release` (`android-17.0.0_r1`), 2026-10-19.**

| Permission | Who can hold it | Unlocks |
|---|---|---|
| `CONTROL_DISPLAY_BRIGHTNESS` | signature only; **the shell has it** | `getBrightnessInfo` (real level, min/max, HBM mode, max reason, window override) |
| `MANAGE_ACTIVITY_TASKS` | signature/recents; the shell has it | `registerTaskStackListener` (push foreground app) |
| `WRITE_SECURE_SETTINGS` | Tideo has it at ELEVATED; the shell has it | `setUserDisabledHdrTypes` / `setAreUserDisabledHdrTypesAllowed` (live HDR) |
| `DUMP`, `PACKAGE_USAGE_STATS` | `development` flag, so `pm grant`-able; the shell has them | one-tap grants |
| `DEVICE_POWER`, `MANAGE_APP_OPS_MODES` | the shell has them | `cmd deviceidle whitelist`, `appops set` |

Other source facts:
- The display service reads the two HDR settings only in `systemReady()`. That is why DB-044's
  toggle may need a reboot.
- Display callbacks are keyed per calling process (`mCallbacks.get(callingPid)`). So a listener
  must live in Tideo's own helper, never behind `ShizukuBinderWrapper`.
- Subscribing to brightness events needs no permission.

**The DisplayManager change was Android 16 QPR2, not QPR1.** QPR2 is the minor SDK release,
API 36.1 (`BAKLAVA_1`), and Android 17 carries the same set. It made public:
- `DisplayManager.getBrightness(displayId, unit)`. It needs no permission, but it returns the
  **stored setting**, not the level Android chose.
- `setBrightness(displayId, value, unit)`. It needs only `WRITE_SETTINGS`.
  `BRIGHTNESS_UNIT_PERCENTAGE` is the slider's perceptual 0–100 scale over the *current* min–max.
- `EVENT_TYPE_DISPLAY_BRIGHTNESS`, delivered through API 36's
  `registerDisplayListener(Executor, eventFilter, listener)`.

API 36 also added `EVENT_TYPE_DISPLAY_STATE`, but nothing in Tideo needs it. Compiling against
36.1 needs AGP ≥ 8.13.0; the repo has 8.13.2.

**Android 17 QPR2 is API 37.2 (Pixel first, 2026-11-10); read 2026-11-11 from its release notes
and the 37.1→37.2 API diff.**
- Google says the minor SDK release "has no planned behavior changes".
- The diff's only brightness additions:
  - `DisplayManager.BRIGHTNESS_UNIT_RAW`, "the system range [0.0f, 1.0f]", device-dependent, and
    possibly different from the slider's percentage;
  - `WindowManager.LayoutParams.screenBrightnessUnit`, which defaults to RAW, so today's
    `screenBrightness` writes keep their meaning.
- It lists no `BrightnessInfo` change and no brightness key in `Settings.System`.
- ColorOS 17 is Android 17, so the phone has none of this until F1's `sdk_full` reads 37.2 or
  above. Under the testability rule, no unit may depend on a 37.2 API before then.
- QPR2 also lets the Quick Settings slider move brightness while an app holds a window override,
  and normal behaviour resumes when the app leaves (DE-033).

**OxygenOS 16 priors, re-measured in Unit 2.**
- DD-083: `BrightnessInfo` floats are in panel units (755 of 4095). OPlus's own auto controller
  is in charge, and AOSP's HBM controller is idle. The brightness setting tracks auto mode.
- DE-007: in sunlight, handed off (DE-008), BrightnessInfo's brightness, the setting and
  `cmd display get-brightness` all stop at 4095 while `mScreenBrightness` goes on to 4174. So
  on OxygenOS 16, BrightnessInfo does not carry High Brightness Mode, and the setting tracks
  auto only up to 4095.
- DC-025: apps see 0–255 while the shell sees 0–4095.
- DC-054: the shell holds `CONTROL_DISPLAY_COLOR_TRANSFORMS`.
- DC-057 and DC-058: Night Light goes through `color_display`; Shizuku posts bind callbacks to
  the main looper.

**Decisions this plan reopens.** The owner says flagged decisions can be reopened. Each reopen
becomes a new ledger row in the unit that acts on it:
- DC-057's per-operation binding: DE-001 already replaced it; Unit 6, if it runs, adds only an
  idle release;
- DD-077/DD-078's readout source and AAB's 2 s tick (Units 7 and 9);
- DB-044's "migrate only to a non-hidden API" (Unit 11);
- DC-026's conversion freeze (Unit 12 only, reopened by the owner, parked, DF-032);
- `privilege_tiers.md`'s "the grant path never holds a runtime binder open for secure writes"
  (Unit 11's HDR writes).

**Not reopened:**
- the Decided non-items: refresh-rate/OEM keys, manual Extra Dim, the grayscale quick action;
- D-094 (exact alarms);
- targetSdk, which stays 36. Moving to 37 is playbook 7, separate.

## Execution rules

- **Units.** One unit at a time, following playbook 5 and session discipline. Each unit runs, in
  order:
  - a STATE Changelog line;
  - `scripts/ladder.sh` green (`--guards-only` for docs-only units);
  - the closing Neon review of the staged diff (Reviews, below); any accepted finding is fixed
    and the ladder rerun green;
  - the commit;
  - `--guards-only` again;
  - a push to the session branch.
- **Reviews.**
  - **Every unit ends with a Neon review** (the `neon-review` skill, `.orch/neon.sh`), its effort
    set by the unit's size (owner, 2026-12-16):
    - `-e low`: a docs-only unit, or a diff under about 50 changed lines that touches no runtime
      code;
    - `-e medium`: the default, a code unit within one layer, with its tests;
    - `-e high`: a unit that changes the Shizuku helper process, its binding or IPC, a lifecycle
      or concurrency path, or both `:platform` and `:app` runtime code, or a diff over about 300
      changed lines.
    - The size is read from `git diff --cached --stat` before the review, and the larger tier
      wins when a unit sits between two. The verdict is triage input; the ladder stays the gate.
  - Where a unit owes a glue review, one Neon run at `-e medium` or higher may serve as both.
  - Any change to AGENTS.md or `scripts/guards/doc-facts.sh` gets a rule review: fresh context,
    strongest tier, no self-review fallback. If no fresh context can be spawned, the change waits
    in the Owner queue.
- **Phone (owner, 2026-10-19).** Units run from the owner's Docker container, which reaches the
  phone over wireless adb. The device serial and address stay in the environment, never in a
  file (playbook 9).
  - **Reads.** The agent may run any read-only command: `getprop`, `dumpsys`, `settings get`,
    `pm dump`, `aflags list`, `cmd appops get`, `logcat -d`.
  - **Settings writes.** The agent may run `settings put` when a unit needs it and it can't harm
    the phone.
    - Before each write it records the prior value in the unit's notes, and it restores that
      value before the unit ends.
    - It never touches adb, developer-option, lock-screen, network, display-size or
      provisioning keys.
    - Anything unexpected stops the unit and is restored first.
  - **Harness.** Builds go on only through `e2e/run.sh --install`, and scenario writes go through
    `e2e/run.sh`, so they are journaled. Never `pm clear`, uninstall, reboot or `bmgr`
    (playbook 9).
  - **Owner only.** Every other change stays with the owner: other `pm`/`am`/`cmd`/`appops`
    changes, taps inside Tideo that no E2E scenario performs, and physical actions such as
    sunlight or opening apps.
- **Code.**
  - Hidden-interface calls happen only inside the privileged helper process
    (`privilege_tiers.md`).
  - Every new path probes for capability and keeps its verdict keyed by `Build.FINGERPRINT`, as
    `NightLightVerdictStore` and `DisplayCalibrationStore` do. It falls back to today's path on
    any failure.
  - A gated path runs only while the experimental opt-in is on (next section).
  - BASIC behaviour is unchanged except for the public Android 17 APIs (Units 9 and 12).
  - No new dependencies.
- **Version.** One bump per train, never two. The first code unit bumps only if the session
  banner (`scripts/session-facts.sh`) reports the tree's version already tagged; it then takes
  the next minor and the next free versionCode and adds `changelogs/<vc>.txt` (≤ 500
  characters). If the train's version is still untagged (1.17.1 / vc36 on 2026-12-16, DE-108),
  the plan's features ride it; raising it to a minor is then the owner's choice.
- **Shizuku lockstep.** Any change to the set of Shizuku runtime uses updates all of these in the
  same commit (DD-051: one consumer file per use):
  - AGENTS.md's claim;
  - `SHIZUKU_USAGE.md`;
  - `privilege_tiers.md`;
  - `doc-facts.sh`'s `shizuku_expected`.
- **Device steps and records.**
  - Each unit adds its DEVICE_TEST_SCRIPT.md §23 steps (numbering from 79) and the matching
    `e2e/scenarios.toml` rows in the same commit.
  - New strings go through resources, and each one adds to Owner-queue item 1's Chinese backlog.
  - Code comments cite ledger rows, never this plan, and ledger rows never cite its path.

## Experimental opt-in (owner, 2026-12-15)

**Why.** The testability rule checks every unit on one phone, and these paths go to every OEM.
The per-fingerprint probe catches a path that throws. It does not catch one that succeeds with a
wrong answer: DE-007's BrightnessInfo stopping at 4095 is that kind, and it would quietly kill
the HBM flash. Units 6, 9 and 10 also replace paths that work today for every user. Hidden
interfaces (Units 7, 10 and 11) are where OEMs diverge most.

**What it gates.**
- Gated: the new paths of Units 6, 7, 9, 10, 11 and 12.
- Not gated:
  - Units 3 and 4: docs and diagnostics (Unit 8 is dropped). Unit 4's helper card is what a
    report quotes, so it shows whether the switch is on.
  - Unit 5. Each grant is an explicit tap whose result the user sees, and its authorisation step
    fixes #157.

**Behaviour.**
- Off by default. Off means today's paths exactly: no probe of a new path, and DE-001's helper
  binding as it is.
- One stored preference with three states: unset, on and off. Unset follows the default, so a
  later default flip never overrides a user's explicit off. One policy owner reads it wherever a
  path is chosen (DE-049).
- The preference is device-local, in SharedPreferences like Brightness scale's (DE-065, DE-066),
  so no profile, export or backup carries it. Restoring an opt-in onto another phone would turn it
  on for an OEM the user never tried it on.
- Turning it off at runtime returns to today's paths within one tick. Unit 6, if it runs, goes
  back to DE-001's binding rules; Units 9 and 10 unregister their listeners; Unit 7 goes back to
  the dumpsys readout without a recalibration. Each unit's glue review covers its own teardown.
- A path that misbehaves on one OEM is never excluded by brand (D-048: OEM variance is
  documented, never branched). Either its probe learns to detect the failure, or it stays opt-in.

**UI (owner, 2026-12-15, DF-004).**
- A `SwitchSettingRow` in Live Debug, beside Unit 4's helper card, with an ⓘ help text. The text
  says what the switch changes, that it is experimental, that Tideo falls back by itself, and that
  the faster helper paths need Shizuku while the rest work on any tier. It asks users to report
  what worked as well as what broke, and says: if something got worse, turn the switch off first;
  if that fixes it, copy the report and file it.
- Under the switch, two buttons (owner, 2026-12-15, DF-005): "Copy report", and "Report on
  GitHub", which opens the matching issue form in the browser. These are the app's first
  repository link and its first outbound link from a user tap.
- Why Live Debug. Every tier reaches it from the menu's Info section, while the Privileged group
  is ELEVATED-only (D-149), so a BASIC user can opt in to Units 9 and 12's public-API paths. It
  already holds device behaviour switches (Brightness scale, proximity) with ⓘ help (DE-078), and
  it is where a reporter copies the helper card from.
- The strings join Owner-queue item 1's Chinese backlog.

**The report (owner, 2026-12-15, DF-005).** One builder owns it (DE-049), and each gated unit adds
its own section in its own commit.
- Base section (Unit 4b):
  - Tideo's version and versionCode;
  - the manufacturer, model, `Build.DISPLAY`, `Build.FINGERPRINT`, `SDK_INT` and `SDK_INT_FULL`;
  - the tier, the Shizuku version and whether Tideo is authorised;
  - the switch's state (unset, on or off);
  - Unit 4's helper stats: starts, calls, latency, failures and timeouts.
- Per gated path:
  - its fingerprint verdict;
  - which path answers now, the new one or the fallback;
  - its fallbacks since the process started, and the last failure's exception class, never its
    message: `permission_audit.md` promises that privileged adapters surface no error text.
- A side-by-side read. Generating the report runs each usable gated path once beside its
  fallback and prints both, so a value that is plausible but wrong shows up. The probe misses
  exactly that class, and it is why the switch exists. Examples: Unit 7's BrightnessInfo against
  `mScreenBrightness`; Unit 9's event count against the safety poll's catches; Unit 10's pushed
  app against UsageStats (printed as agree or disagree, never the package); Unit 11's stored HDR
  setting against what the display reports.
- Privacy. Clipboard only, never a share intent or a file, as the crash-log copy does (D-158).
  The report holds no Wi-Fi name, package name, location, rule name or raw `dumpsys` output, and
  it is bounded at 4,000 characters. Nothing is sent by Tideo; the user pastes it.
- Tests: a fixture whose SSID, foreground package and rule names are set produces a report
  containing none of them; the bound holds; each section renders its unprobed state.

**Issue forms (owner, 2026-12-15, DF-005).** Two GitHub issue forms in `.github/ISSUE_TEMPLATE/`,
added in Unit 4b:
- `experimental-works.yml`, labelled `experimental-works`: "What did you use it for?" and the
  pasted report.
- `experimental-broke.yml`, labelled `experimental-broke`: "What got worse?", "Does turning the
  switch off fix it?" (yes, no, not tried), and the pasted report.
- The report is required in both and carries the device facts, so the forms do not ask for them
  again.
- `bug_report.md`'s diagnostics section adds one line: with the experimental switch on, turn it
  off and retry; if that fixes it, use the experimental form instead.
- GitHub serves issue forms from the default branch only. "Report on GitHub" works once the train
  is merged, and the form's rendering is checked on `main` then, not before.

**Reports and graduation.**
- The owner may pin an issue announcing the switch and linking both forms. No agent opens or
  replies to an issue (Status).
- The owner closes an `experimental-works` report once read; a closed one still counts.
- Graduation is the owner's call, per path. It is not a date. Proposed criteria:
  - the switch has shipped in at least two releases;
  - there are working reports from at least three OEMs besides OPlus, counted per path: a report
    counts for a path only if its pasted report shows that path answering;
  - no breakage report on that path is open.
  No reports is not evidence that it works.
- Graduating flips the default to on, and the switch stays as a kill switch (owner, 2026-12-15,
  DF-004): OEM updates keep changing hidden interfaces after graduation, and the fallback code
  stays anyway for users without Shizuku. The ⓘ text then stops calling that path experimental.

## Units (sequential)

**0. Commit the plan (no device).**
- Write this text, minus the approval note at the top, to `docs/plans/PRIVILEGED_FAST_PATHS.md`.
- In STATE `## Active work`, add the item with a one-line unit checklist and the ColorOS 17 gate.
- Add a STATE Changelog line.
- Run `--guards-only`, commit, run `--guards-only` again, push. **Stop.**

**1. Neon review of the plan (done 2026-12-16, DF-006).**
- The agent runs Neon on this file through `.orch/neon.sh` (owner, 2026-12-02), pointing it at
  the "Review brief for Neon" section.
- The agent triages every finding by user-visible impact, as DD-057 did. An accepted
  finding amends the plan; a rejected one gets its reason.
- Commit the revised plan, one ledger row (the findings and each disposition, naming the plan in
  prose) and a STATE line.
- Acceptance: every finding has a recorded disposition.

**2. ColorOS 17 baseline and device facts (done 2026-12-16, DF-007 and DF-008; no unit dropped).**
- Outcome. Playbook 9 passed on 1.17.1-debug vc36 (DF-007), and every fact is recorded in DF-008.
  Two waited for conditions that cloudy day lacked: F4's sunlight run was done with a flashlight on
  2026-12-27 (DF-033), and F8, Unit 12's gate, was answered on 2026-12-25 (DF-031) and overtaken by DF-032. F5's slider-at-top read kept 4095 (DF-009), and the owner
  recalibrated both builds the same day (DF-010). F2 cannot be read without root, so Unit 9's device step is its gate. Night Light
  re-probes passively once Tideo drives it, and F7 already shows the verdict it must reach.
- **Baseline.**
  - The agent runs the playbook-9 E2E suite on the installed build. The owner provides its
    preconditions: phone unlocked, hands off the display settings.
  - The owner recalibrates the display range, because the fingerprint changed (DD-077), and
    lets Night Light re-probe (DC-057).
  - Any failure is fixed under playbook 4 first.
- **Facts (the agent runs them over adb; all read-only except F5's restored mode switch):**
  - F1 `getprop ro.build.version.sdk`, `ro.build.version.sdk_full` and `ro.build.display.id`.
    Expect 37. An `sdk_full` of 37.2 or above means the QPR2 APIs in Context exist on the phone.
  - F2 `aflags list | grep display_listener_performance_improvements`. This gates Unit 9.
  - F3 `pm dump com.android.shell | grep -E 'CONTROL_DISPLAY_BRIGHTNESS|MANAGE_ACTIVITY_TASKS|DEVICE_POWER|MANAGE_APP_OPS_MODES|WRITE_SECURE_SETTINGS'`.
    Each must read `granted=true`. This gates Units 5, 7, 10 and 11.
  - F4 `dumpsys display | grep -E 'mCachedBrightnessInfo|mUserDisabledHdrTypes|mAreUserDisabledHdrTypesAllowed|HdrCapabilities|AutomaticBrightness'`.
    It shows whether BrightnessInfo tracks the panel, whether the HDR fields exist, and which
    auto controller runs. This gates Units 7 and 11 and re-checks the exclusions. For Unit 7,
    also run it handed off in sunlight, with `mScreenBrightness` above 4095 (DE-007).
  - F5 The agent switches `screen_brightness_mode` with `settings put`, recording and restoring
    the prior value, and reads `screen_brightness` in each mode. Does the setting track auto
    (the DD-083 prior)? Then, with the owner's slider at the top, it reads the stored maximum
    (`e2e/devices/CPH2653.toml`, DC-025).
  - F6 `dumpsys package com.tideo.autobrightness | grep -E 'permission\.(DUMP|WRITE_SECURE_SETTINGS)'`,
    `cmd appops get com.tideo.autobrightness GET_USAGE_STATS` and
    `dumpsys deviceidle whitelist | grep -c tideo`. These are Unit 5's baseline.
  - F7 The Night Light verdict on ColorOS 17. It decides how much Unit 6 helps Night Light.
  - F8 The owner's eye test for Unit 12: at night, does a low-brightness transition (domain
    about 2–10) show visible steps?
- **Records.** One ledger row holding the facts and each unit's gate outcome. Update `CPH2653.toml`
  if the stored maximum changed. Drop failed units from this plan and from the STATE checklist.

**3. Split `SHIZUKU_USAGE.md` (docs only; no device).**
- Replace the single 188-word sentence with:
  - a short intro saying Shizuku is optional;
  - one short item per runtime use. Today there are four: no-Location Wi-Fi SSID, force dark,
    Night Light temperature through the display service, and the display brightness readout;
  - one item for the one-time grants.
- Keep the plain language and the same facts. Leave README's pointer unchanged. The text must
  agree with `privilege_tiers.md` and with AGENTS.md "Architecture"'s count.
- From here on, each unit that changes a use edits its own item.
- Acceptance: `--guards-only` green, and the commit body states that the four items match
  `privilege_tiers.md` and AGENTS.md's count.

**4. Open the code train and measure the helper (done 2026-12-17, DF-012; no bump, 1.17.1 untagged).**
- Outcome. The card's counts live in `ShizukuHelperMonitor`, so Live Debug is no fifth Shizuku use
  for `doc-facts.sh`. The device step is s23_79, read-only: Tools' force-dark read stands in for a
  Night Light ramp, which this phone's debug build had no verdict or setting to drive. No hand-off
  figure: DUMP answers the readout on this phone, so a hand-off never calls the helper.
- Do the version bump, if the Version rule says one is owed.
- `ShizukuShell` counts binds, helper starts (`onServiceConnected`), each call's round-trip time
  in ms, and failures and timeouts, and exposes them as a StateFlow.
- Live Debug gets a "Shizuku helper" card (`LiveDebugViewModel`, `LiveDebugScreen`).
- Tests: the stats reducer, and `HardcodedStringCheckTest`. Glue review.
- Device: during a Night Light ramp or a display-range calibration with Shizuku answering,
  record helper starts against calls, and the latency. Also record the helper process's memory
  (`dumpsys meminfo` for `:aab_shell`) at rest and during a hand-off. That is the baseline,
  recorded in a ledger row, and the memory figure is Unit 6's gate.

**4b. The opt-in switch, its report and its issue forms (no behaviour change; done 2026-12-21, DF-015).**
- Outcome. "Report on GitHub" asks "It works" or "Something got worse" and opens that form. While
  no path is gated, the ⓘ text (`experimental_help`) and the report's last line say so: **the first
  gated unit replaces both.** The device step, §23 step 80, passed on
  2026-12-21; only the forms' rendering waits for `main`.
- The experimental opt-in: its device-local three-state preference, its policy owner
  (registered in `codemap/features.toml`), and its switch and ⓘ in Live Debug. It gates nothing
  yet. The helper card shows its state.
- The report builder with its base section, "Copy report" and "Report on GitHub".
- The two issue forms and `bug_report.md`'s line.
- Docs: the preference's file in `datastore_map.md`, beside Brightness scale's; the clipboard
  report and the outbound repository link in `permission_audit.md`.
- Tests: the preference's default and its explicit off, the report's privacy, bound and
  unprobed states, the link's fixed URL, and `HardcodedStringCheckTest`. Glue review.
- Device: the owner copies the report and pastes it into a note; the agent checks the device
  facts against F1 and confirms it holds none of the private fields.

**5. One-tap Shizuku grants and battery-optimization exemption (done 2026-12-22, DF-017; §23 steps
81–84 passed on the CPH2653 that day).**
- Outcome. The battery exemption is one switch on its own Tools card (owner, 2026-12-22). All four grants share
  one request path in `ShizukuGrantGateway`, behind a test seam, and success is reported only once
  Android's own state agrees. Beyond the text below, the grant helper takes its own tag, because
  untagged it shares `:aab_shell`'s connection (DF-017).
- **Authorisation first, for an adb-elevated user too** (added 2026-10-31 from issue #157,
  DE-017; owner: "the Shizuku stuff belongs to the privileged paths plan").
  - The gap. Tideo asks Shizuku for authorisation only from onboarding's elevated step and
    Privileged Display's grant card, and both show their "Use Shizuku" button only below ELEVATED
    (`OnboardingScreen.kt:368`, `PrivilegedDisplayScreen.kt:154`). A user elevated over adb is
    never asked, so every runtime use stays off for them with Shizuku running: the dump fallback
    (DD-077), Night Light's binder route (DC-057), the SSID strategy and force-dark. #157's
    POCO F4 is that case: Shizuku 13.5 running, DUMP granted, Tideo not authorised. This unit's
    own buttons would meet the same wall.
  - The change. While Shizuku runs and Tideo is not authorised, Privileged Display also shows
    "Use Shizuku" at ELEVATED, and each one-tap button below asks for authorisation first.
    Split the authorisation prompt out of `requestGrant` into its own single-flight request with
    the same prompt timeout and string; `requestGrant` and the three grants below call it. An
    ELEVATED user is then never sent through a repeat WRITE_SECURE_SETTINGS grant.
  - The advice that sends users to Shizuku cannot be followed in the app today:
    `calibration_failed_no_access` and `help_handoff_calibration` ("allow root or Shizuku"),
    and `pd_night_light_needs_shizuku` ("Start Shizuku"). The review decides whether they
    change. Display calibration already limits that advice to the cause where
    every source was unavailable (DE-032).
  - Device: the owner removes Tideo's authorisation in the Shizuku app, then Privileged Display
    offers "Use Shizuku" at ELEVATED; after the tap, a Shizuku use answers again (Unit 4's helper
    card counts the call).
- `ShizukuUserService`, in the grant process, gets three fixed operations. Each takes the package
  from its own Context (DA-031), uses argv only and bounds its output:
  - `pm grant <own> android.permission.DUMP`;
  - `appops set <own> GET_USAGE_STATS allow`;
  - `cmd deviceidle whitelist +<own>` / `-<own>`.
  - Bump `ShizukuGrantGateway`'s user-service `.version(1)`, so Shizuku does not reuse a helper
    built from the old AIDL.
- `ShizukuGrantGateway` / `PrivilegeManager` get request methods modelled on `requestGrant`:
  single flight, with prompt and bind timeouts.
- State is read through public calls: `checkSelfPermission(DUMP)`, `hasUsageStatsAccess()`
  (`ForegroundAppMonitor.kt:60`) and `PowerManager.isIgnoringBatteryOptimizations`.
- UI:
  - "Grant with Shizuku" beside the DUMP command (`ContextsViewModel.dumpGrantCommand`);
  - "Allow with Shizuku" in onboarding's usage-access step;
  - "Exempt from battery optimization", with an undo.
  - The adb instructions stay ("ADB always offered").
- Docs: AUTOMATION.md's `SERVICE_ON` note, `privilege_tiers.md`'s grant channels and
  `SHIZUKU_USAGE.md`'s grants item. Grants are not runtime uses, so the constant stays at 4.
- Tests: `PrivilegeManagerTest`, gateway fakes and the UI tests. Glue review.
- Device:
  - the owner taps each button, and the agent's F6 commands confirm each change;
  - with Tideo stopped and exempt, `SERVICE_ON` starts the service. It's sent through the E2E
    automation scenario, or by the owner.

**6. Release an idle helper — dropped (owner, 2026-12-17, DF-013).**
- **Gate.** DE-001 already keeps the helper resident, so this unit saves memory and nothing else,
  and it costs helper starts plus the risk of DE-001's rebind race. It runs only if the owner,
  shown Unit 4's `dumpsys meminfo` figure, judges the helper's memory worth that trade.
  Otherwise it is dropped and DE-001's lifetime stands.
- If it runs, on DE-001's one binding, never a second:
  - release after a long idle window, several minutes and well above the 60 s Night Light tick
    (Neon Q1), and never while a Unit 10 subscription is active;
  - rebind only once the released helper is gone, so a bind never joins Shizuku 13.1.5's stale
    cached connection (DE-001);
  - release on `AmbientMonitoringService` teardown;
  - force dark keeps sharing this binding, never one of its own (Neon Q1);
  - never wait for a bind on the main thread (DC-058); keep the timeout unbind (D-145).
- Gated: switch off restores DE-001's rules within one tick.
- Tests, with a fake-binder connector seam: the idle release, a call during release, death and
  rebind, teardown, and the switch off. Glue review.
- Docs: helper lifetime in `privilege_tiers.md` and the `SHIZUKU_USAGE.md` intro; a ledger row.
- Device: Unit 4's memory figure falls at rest; Night Light, SSID and the readout still work;
  with Shizuku stopped the fallbacks work.

**7. Read the brightness from `BrightnessInfo` through the helper — dropped (2026-12-27, DF-034).**
- **Gate run with a flashlight (DF-033): not met.** `brightness` stopped at 4095 with
  `mScreenBrightness` at 4177. `adjustedBrightness` does pass 4095, but `dumpsys` prints it too, so
  no helper is needed for it. The text below is kept as the record of what was planned.
- **Gate (DE-007).** Run this unit only if F4's sunlight run shows
  `mCachedBrightnessInfo.brightness` passing 4095 together with `mScreenBrightness`. On
  OxygenOS 16 it stopped at 4095, so this source would cap the readout at 255 and the HBM flash
  would never fire. If it still stops, drop the unit; dumpsys stays the readout's source. Unit 2
  ran under cloud (DF-008), so this sunlight run is the unit's first step.
- A new helper operation returns BrightnessInfo as primitives: brightness, min, max, HBM mode,
  transition point, max reason and window override. The helper reads it by reflection, following
  the `ColorDisplayBinder` pattern. F3 shows the shell holds `CONTROL_DISPLAY_BRIGHTNESS`.
- `DisplayBrightnessReader` tries the BrightnessInfo source first whenever the helper is usable.
  - The dumpsys sources stay as the fallback.
  - A calibration record keeps its dumpsys field, which the ceiling-panel corroboration needs
    (DE-030), so the record stays readable with the switch off or the helper gone. The unit
    states how BrightnessInfo maps onto that record's scale, and the side-by-side read checks it.
  - `DisplayCalibrationRun` keeps its 150 ms polls (Neon Q3), which become cheap.
- Gated: switch off returns the readout to dumpsys within one tick, with no recalibration; the
  report's section prints BrightnessInfo beside `mScreenBrightness`.
- Live Debug shows the max reason (thermal capping) and the window override, as diagnostics only.
  From QPR2 the slider can move the level during a window override (DE-033), so the flag no longer
  means the level is fixed.
- This is the same fourth use in the same file, so the count stays at 4. AGENTS.md states only
  the count and `doc-facts.sh` counts files, so neither changes and no rule review is owed; the
  readout's item in `SHIZUKU_USAGE.md` and `privilege_tiers.md` changes.
- A ledger row records the deviation: AAB's `_ReadBrightness` reads dumpsys (DD-078); this has the
  same meaning through a different mechanism.
- Tests: reader order and fallback with fakes, the switch on and off against one calibration
  record, and `HighBrightnessUpdatesTest` unchanged. Glue review.
- Device:
  - handed off outdoors, Live Debug's value equals
    `dumpsys display | grep mCachedBrightnessInfo`;
  - recalibration passes;
  - the HBM flash still fires above 255 in sunlight.

**8. Compile against API 36.1 — dropped (Neon Q2, DF-006).**
- Units 9 and 12 need one constant and one method from 36.1. Unit 9 reaches them reflectively in
  a `:platform` seam, gated on `SDK_INT >= 36` and a reflectively read `SDK_INT_FULL` at or above
  36.1, so Robolectric never touches them. compileSdk, `scripts/setup-android-sdk.sh` and CI stay
  as they are.
- Why: the F-Droid build server's SDK is checked only at PR time, so a missing 36.1 platform would
  surface after Units 9–12 are built on it. The methods are public, so reflection meets no
  hidden-API limit.
- Revisit only if a unit needs a 37.2 member and F1 shows 37.2 on the phone.

**9. Event-driven readout — dropped (2026-12-27, DF-034).**
- **The event fires on the phone, above 4095 too (DF-033), but the 2 s loop stays.** The event marks a
  new target and the panel then ramps for 7 s or more, so repeated reads would still be needed, and
  phones below API 36.1 would keep the loop anyway. The text below is kept as the record.
- While handed off, `HighBrightnessUpdates` reads on `EVENT_TYPE_DISPLAY_BRIGHTNESS` (no
  permission). A 15 s safety poll (Neon Q3; the device step may tune it within 15–30 s) and
  coalescing back it up, and the fixed 2 s loop goes. Calibration keeps its 150 ms polls.
- F2's flag is unreadable without root (DF-008), so the device step below is this unit's gate.
- The 36.1 seam Unit 8 was to make (above) lands here.
- Gated: switch off restores the 2 s loop within one tick; the report prints the event count
  beside the safety poll's catches.
- If the device step shows the event doesn't fire under OPlus's controller, trigger on the
  `SCREEN_BRIGHTNESS` observer instead, but only if F5 showed the setting tracks auto. Build
  only what fires on the phone. The setting holds at 4095 while the panel is above it (DE-007),
  so under that observer only the safety poll moves the readout above 4095.
- Tests, with a fake trigger and virtual time:
  - one read per event;
  - the safety poll;
  - nothing while not handed off;
  - cancellation on hand-back;
  - the switch on and off.
- Glue review. A ledger row and a `parity_gaps.md` entry record the deviation.
- Device: in a sunlight hand-off, the readout follows within about 1 s, above 4095 too, the HBM
  flash still turns on and off, and reads per minute fall against Unit 4's baseline.

**10. Push-based foreground app (fifth runtime use; done 2026-12-23, DF-027; §23 steps 85–86 passed
on the phone, split screen and picture-in-picture included; polling after a revoke not tried).**
- The helper registers `ITaskStackListener` and pushes the front package through a oneway
  callback AIDL.
- `ForegroundAppMonitor` gets a push implementation that it uses while the helper is usable.
  - The 2.5 s UsageStats poll (`ContextEngine.APP_POLL_INTERVAL_MS`) stays as the fallback, and
    a switch between push and poll needs no screen cycle.
  - The gates are unchanged: app rules exist, the screen is on, Usage Access is granted, plus
    D-142 and D-163. Requiring Usage Access keeps the fallback available and means Shizuku never
    becomes a new source of package identities for `permission_audit.md`.
  - The front package matches what UsageStats' `ACTIVITY_RESUMED` would name (Neon Q6): in
    split screen the focused task; a pinned (picture-in-picture) task never counts; keyguard and
    SystemUI tasks keep the last known app, as `ForegroundAppMonitor` does today.
- Gated: switch off unregisters the listener and resumes polling within one tick; the report
  prints agree or disagree against UsageStats, never the package.
- It's a new consumer file, so the constant goes from 4 to 5 and the three docs change. Rule
  review.
- Tests: `ContextEngineTest` with the push source, a fall back to polling when the helper dies,
  stale completion (D-143), the split-screen, PiP and keyguard cases, and the switch on and off.
  Glue review.
- Device:
  - an app rule switches within about 1 s of opening the app;
  - with Shizuku stopped, polling still works.

**11. "Disable HDR" applies live (reopens DB-044; sixth runtime use; done 2026-12-24, DF-029; §23
steps 87–88 passed on the phone, step 88 with the switch off, not with Shizuku stopped).**
- Outcome. The direct settings write always runs first and the helper is asked after, instead of one or the
  other: AOSP's service writes nothing when its memory already matches. The stop path and the panic reset
  therefore also ask the helper, without waiting.
- A helper operation calls `setUserDisabledHdrTypes` and `setAreUserDisabledHdrTypesAllowed`.
  Both are hidden (`@hide`; the first is also `@TestApi`) and need `WRITE_SECURE_SETTINGS`. They
  update the displays at once and write the settings themselves.
- `SecureDisplayController` routes through the helper when it's usable. Otherwise it keeps
  today's settings write, which may need a reboot.
- Never wait on the helper from the main thread (DC-058). `DisplayTogglesCoordinator.stop()` runs
  its writes in `runBlocking` from `onDestroy`, and a bind waiting there would hang until the
  4 s timeout. So the helper write is launched off the main thread, as Night Light's route is on
  `handOffScope`, and `stop()` and the panic reset keep the direct settings write.
- Gated: switch off returns to the settings write; the report prints the stored setting beside
  DisplayInfo's `userDisabledHdrTypes`, as a parsed value, never raw `dumpsys` (F4: ColorOS 17
  prints no `mUserDisabledHdrTypes` line, DF-008).
- The UI text says which path applies (DB-044's naming rule).
- DB-045's representability rule and the panic reset are unchanged.
- The constant goes from 5 to 6 and the docs change. Rule review. A ledger row reopens DB-044.
- Tests: `SecureDisplayControllerTest` and `DisplayTogglesCoordinatorTest` with a fake helper,
  including a `stop()` on the main thread that never waits on a bind, and the switch on and off.
  Glue review.
- Device: when the profile toggle applies, an HDR video stops rendering in HDR immediately; when
  it's cleared, HDR returns, with no reboot.

**12. Finer brightness steps — parked: ColorOS refuses the setter (2026-12-25, DF-032).**
- The owner reopened the unit and DC-026 with a wider goal: *resting* levels between whole steps,
  as issue 26 asks. The design below only smooths animation frames, so it needs a redesign first:
  a fractional target, its conversion to the slider's curve, and how `read()` and the override
  check see it. Phones that refuse the call, or are below API 36.1, keep today's steps.
- It resumes when `cmd display set-brightness 50 --unit percentage` works on the owner's phone, or
  when the owner chooses a build the Pixel reporter tests (STATE's Owner queue).
- Measured on the CPH2653: the percentage follows AOSP's HLG curve, with levels 1 and 2 at 8.6 and
  13.8 % (DF-032).
  - A Pixel's mapping is already measured (DE-006): AOSP's HLG gamma curve up to the manual
    ceiling, with setting 2 already at 14 % of the slider. AdvancedAutoBrightness issue 26
    reports the same gap.
- Animation frames *between* Tasker-domain endpoints use the public
  `setBrightness(…, BRIGHTNESS_UNIT_PERCENTAGE)`, which BASIC can call. Endpoints keep today's
  exact domain write.
  - 37.2's `BRIGHTNESS_UNIT_RAW` could replace the percentage and its gamma mapping (DE-020,
    corrected by DE-035). Use it only if `setBrightness` accepts that unit (unconfirmed) and F1
    shows 37.2 on the phone. Otherwise the percentage stays the only option.
- The echo handling (DC-002…DC-008, DB-082) must treat sub-step echoes as self-writes.
- The range comes from the API and is never learned (a Decided non-item).
- Gated: switch off restores whole-step frames within one tick.
- Glue review, and a rule review if any AGENTS.md invariant is touched.
- Device: a night-time A/B of the same transition, and DEVICE_TEST_SCRIPT §2 step 10b re-run.

**13. Close-out.**
- The final changelog (≤ 500 characters).
- §23 and its `e2e` rows complete.
- `parity_gaps.md` deviations.
- `datastore_map.md` for the new verdict keys.
- `permission_audit.md`: confirm the manifest is unchanged.
- A STATE Owner-queue item: "run §23 on `<version>`-debug".
- A STATE Owner-queue item for graduation. It names the criteria, the tracking issue and the
  command that counts its reports by label:
  `gh api 'search/issues?q=repo:faded-penguin021/Tideo-Auto-Brightness+label:experimental-works&per_page=100' --jq '.items[].title'`,
  and the same for `experimental-broke` with `+state:open`. A ledger row holds the criteria, because
  this file goes next.
- The release changelog names the switch and asks for reports.
- The forms render on `main`, checked by the owner after the merge.
- Delete this file. Its durable content lives in ledger rows and changelog lines.

## Review brief for Neon (Unit 1)

**Scope.**
- In scope:
  - this plan's design;
  - the order of its units, its gates and its risks;
  - its test and evidence strategy;
  - its fit with AGENTS.md, the RUNBOOK (playbooks 5, 6 and 9) and PROTOCOLS (glue and rule review);
  - the facts it cites, using the sources at the end.
- Out of scope: code (none is written), the excluded items (check only their reasons), the Tasker
  XML, the release and PR process, and targetSdk 37.

**Considerations.**
1. **Testability and device safety.**
   - There is one phone: a OnePlus 13 on ColorOS 17, with Shizuku at the shell UID and no root.
     The agent reaches it over wireless adb from the owner's container.
   - The agent may read freely. It may write settings only when each write is recorded and
     restored, and never adb, developer-option, lock-screen or network keys.
   - There's no emulator, and local checks are JVM/Robolectric only.
   - A unit that can't be observed on that phone must be dropped, not shipped.
2. **OPlus divergence.** Panel-unit floats (DD-083). The split app/shell scale (DC-025). OPlus's
   own auto controller. HBM running outside AOSP's HBM controller. All OxygenOS facts are priors
   until Unit 2.
3. **Tasker parity.** Every deviation gets a ledger row and a `parity_gaps.md` entry: the 2 s tick
   becoming events, dumpsys becoming BrightnessInfo, polling becoming push, live HDR, and
   sub-steps beyond 0–255. Golden-tested domain math stays untouched.
4. **Reopened decisions.** DC-057, DD-077/DD-078, DB-044, DC-026 and `privilege_tiers.md`. Check
   that no Decided non-item comes back.
5. **Security.**
   - A resident shell-UID process.
   - The AIDL stays a fixed allowlist: package from the Context (DA-031), argv only, bounded
     output.
   - Callback binders.
   - Grants and the deviceidle exemption are explicit, reversible user actions.
6. **Lifecycle and concurrency (the glue-review classes).**
   - Shizuku restarts, `daemon(false)` and the idle unbind.
   - DC-058's main-looper callbacks and D-145's timeout unbind.
   - "Calls never overlap" (DD-077).
   - Stale async results (D-143), sibling gates (D-142) and cancel-before-compensate (D-139).
   - Process death (D-144).
7. **Hidden-API stability.** Reflection happens only in the helper. Verdicts are keyed by
   fingerprint, failures fall back, and unsupported values are never synthesised (DB-071).
8. **Build.**
   - compileSdk 36.1 against a reflective call.
   - The SDK platform in CI and in the F-Droid build, which is verified only at PR time.
   - Robolectric and 36.1.
   - Lint and NewApi with `SDK_INT_FULL`.
   - One bump per train (the Version rule).
9. **Evidence over theory (the owner's stance in DC-026).** Each efficiency claim is measured on
   the phone: Unit 4 against Unit 6, reads per minute in Unit 9, helper memory. A unit with no
   measurable win is dropped.
10. **Guard lockstep.** The Shizuku claim in three documents plus `doc-facts.sh` moves per unit,
    under rule review.
11. **UX, i18n and a11y.** Strings in resources, the Chinese backlog, the a11y tests, and "ADB
    always offered".
12. **Android 17 platform changes.** Per-app memory limits (the resident helper). Reflection
    limits apply only to apps targeting 37, which we don't. No new activity starts are planned
    (BAL hardening). QPR2 (37.2) promises no behaviour change, and its two brightness additions
    are absent on ColorOS 17 (Context). QPR2 also adds App Memory Budgets (`<memory-budget>`,
    `MemoryBudgetManager`, over-budget listener; Google's post, 2026-12-03): soft per-process
    targets that could make Unit 6's memory check measurable. Whether they reach the helper,
    which Shizuku starts outside Tideo's app process, is unchecked; no unit uses them before F1's
    `sdk_full` reads 37.2.
13. **Unit sizing.** About one focused hour each, with binary acceptance. Should anything be
    split, merged or reordered?
14. **The experimental opt-in.** Which units it gates and which it leaves out. Whether a runtime
    off returns every path cleanly. The three-state, device-local preference. Whether Live
    Debug, a diagnostics screen, suits a behaviour switch. Whether the graduation criteria can be
    met by a self-selected group of reporters. Whether the report's side-by-side reads catch the
    plausible-but-wrong class, and whether its field list leaks anything the permission audit
    promises to discard. Whether the two issue forms ask enough without repeating the report.

**Questions.**
- **Q1** The helper's idle window. Should rare operations (force dark) keep per-operation
  binding?
- **Q2** compileSdk 36.1, or a reflective call to the public 36.1 methods?
- **Q3** The safety-poll interval once readout is event-driven. Should calibration keep fast
  polling?
- **Q4** Should Unit 12 exist at all?
- **Q5** Are the one-tap grants correctly kept out of the runtime-use count?
- **Q6** TaskStackListener against UsageStats `ACTIVITY_RESUMED`: split screen, picture-in-
  picture, the lock screen.
- **Q7** Are the proposed graduation criteria the right ones? (The switch stays after
  graduation: the owner decided that, DF-004.)

**Deliverable.** A list of findings, each tagged blocker, should-fix or nit, naming its unit and
consideration. Answers to Q1–Q7. A list of units to drop and of anything missing.

## Excluded (not compatible or not testable on the phone)

- **Even Dimmer** (`even_dimmer_*` keys). It needs a Pixel-style display config. It could come
  back only if `dumpsys display` shows even-dimmer support.
- **`BrightnessConfiguration`** (handing Android the curve). OPlus's auto controller is in
  charge, and Tideo's smoothing and animation would be replaced. It could come back only if F4
  shows AOSP's controller driving auto mode.
- **`setTemporaryBrightness`.** OPlus's float units risk a flash to full brightness or black.
  Unit 12's public setter would cover the same need (parked, DF-032).
- **`ShizukuBinderWrapper` or `HiddenApiBypass` in the app process.** Hidden calls stay in the
  helper, and callbacks are keyed per process.
- **Root launchers (libsu, Sui) and new `su` paths.** They can't be tested; the existing root
  fallbacks stay.
- **BrightnessTracker slider events and ambient-light stats.** It's unknown whether OPlus records
  them, and they would change the wizard's inputs. Revisit after Unit 2.
- **Others:**
  - `EVENT_TYPE_DISPLAY_STATE`: no Tideo problem it solves.
  - SSID through `IWifiManager`: DE-001 already removed the per-call VM.
  - The public `getBrightness`: it returns the setting, not the actual level.
  - Android 17 targetSdk work: that's playbook 7.

## Verification

- **Every unit.**
  - `scripts/ladder.sh`; `--guards-only` for the docs-only units 0, 1 and 3, and for Unit 2
    unless it changes code.
  - Key suites: `:platform:testDebugUnitTest`, `:app:testDebugUnitTest` and `:domain:test`.
  - The closing Neon review's effort and verdict, and any glue and rule review verdicts, in the
    commit body.
  - The commit body says what ran and what couldn't be checked on the device.
  - For a gated unit (6, 7 and 9–12), tests cover the switch both on and off, and the unit adds
    its report section with its privacy test.
- **Device.**
  - Each unit's §23 steps run on the owner's phone on ColorOS 17.
  - For a gated unit, the §23 steps also turn the switch off at runtime and confirm that today's
    path answers again, and copy the report to confirm the unit's section and its side-by-side
    read.
  - The agent confirms them over adb: it reads freely, and writes settings only under the Phone
    rule.
  - The playbook-9 E2E suite runs after Unit 6 (if it runs), after Unit 9 and at close-out.
- **Evidence.** Compare Unit 4's baseline with Unit 6, if it runs (resting memory), with Unit 7
  (read latency) and with Unit 9 (reads per minute). Any unit with no measurable win on the phone is reverted before the
  train closes.

**Sources.**
- AOSP `android17-release` and `android16-qpr2-release`:
  - `core/res/AndroidManifest.xml` and `packages/Shell/AndroidManifest.xml`;
  - `DisplayManagerService.java`, `DisplayManager.java`, `DisplayManagerGlobal.java` and
    `BrightnessInfo.java`;
  - `ActivityTaskManagerService.java`.
- The Android API diffs for 36, 36.1, 37 and 37.2 (`developer.android.com/sdk/api_diff/…`), and
  the Android 17 QPR2 release notes (`developer.android.com/about/versions/17/qpr2/release-notes`).
- The Android 16 QPR2 SDK setup page and the Shizuku-API `Shizuku.java`.
