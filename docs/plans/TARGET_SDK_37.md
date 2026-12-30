# Target SDK 37 (Android 17)

## Status

- **Reviewed draft, no unit has run.** The owner asked for this plan on 2026-12-29, to start once the minor
  redesign (`docs/plans/DESIGN_TELLS_REDESIGN.md`) is finished. That request covers the plan only.
- The owner was away while it was written and asked for forks to be decided here. D1–D9 are the
  session's choices, each with its reason. They hold unless the owner changes one.
- Gemini 4 Carbon reviewed it the same day; "The review" holds each finding and what became of it.
- Every claim is marked **measured** (run on 2026-12-29, "The spike"), **read** (a source under Sources) or
  **assumed** (listed under Assumptions, with the unit that tests it).

## The short version

- **No change in Android 17 needs new app code.** Of the 43 rows on Google's summary page, 12 touch
  something Tideo has. All 12 are no-ops for the code as it stands (the impact matrix).
- **The build chain is the real work.** API 37 needs AGP 9.1.1 or later (read), and our 8.13.2 cannot
  find the platform at all (measured). AGP 9 brings Gradle 9 and built-in Kotlin with it.
- **It has been tried.** In a throwaway clone, AGP 9.5.3, Gradle 9.9.4, Kotlin 2.4.21, Robolectric 4.18.1
  and Espresso 3.7.0 built Tideo on compile and target 37. All 1,622 tests passed, two release builds came
  out byte-identical, and no rendered screen changed (measured).
- **Tests get much better on the way.** Robolectric now runs natively in the ARM64 container, and GitHub's
  runners can run an Android 17 emulator, where an agent can inject light, reboot and take screenshots.
- **Nothing forces a date.** Tideo ships through GitHub and F-Droid, so Google Play's target deadlines do
  not apply. If a unit fails its gate, target 36 keeps shipping.

## The spike

A clone of `bca12a9` with a private SDK, in the Linux ARM64 container with the native JDK 21. Nothing from
it was committed. The full change is listed here so that a later session can repeat it.

| Step | Result (measured) |
|---|---|
| `compileSdk = 37` on today's AGP 8.13.2 | Fails: `Failed to find target with hash string 'android-37'`. Google's package is now named `platforms;android-37.0`. |
| AGP 9.5.3, Gradle 9.9.4, Kotlin 2.4.21, `compileSdk = 37`; `kotlin-android` and `kotlinOptions` removed | All main code compiles without a source change. AboutLibraries 15.3.0 and Compose BOM 2024.12.01 still work, and so does the configuration cache. |
| Unit tests, first try | Do not compile: `kotlin.test.Test` is unresolved, because built-in Kotlin no longer adds `kotlin-test-junit` by itself. One explicit dependency, without a version like `kotlin-test`, fixes it. |
| `targetSdk = 37` | `:domain` 175 and `:platform` 269 tests pass. 357 of 1,178 `:app` tests fail with `NoSuchMethodException: InputManager.getInstance()`, from Espresso 3.5.0, which Compose's test library pulls in. |
| Espresso 3.7.0 added as a test dependency | All 1,178 `:app` tests pass, plus 12 scratch renders. |
| Lint, both modules | One new finding: `MissingPermission` on `queryEvents` (`ForegroundAppMonitor.kt:88`). Declaring the permission in `:platform`'s manifest clears it. The other findings are today's. |
| Kotlin warnings, which fail our ladder (DE-096) | 8 places in main code and about 11 in tests: needless `!!`, `?.`, `?:` and conversions, redundant casts, and Robolectric's deprecated `ShadowSensor`. |
| `ScreenRenderTest`, target 36 against target 37 | 44 of 47 screens are pixel-identical. The other three are Circadian, whose "Now" line follows the clock. Every file differs in bytes, because the PNG encoder changed. |
| Release APK built twice, in two paths, once limited to 2 CPUs | The whole files have the same SHA-256. `fdroid-check.py compare`: 502 entries match. `zipalign -c -P 16` passes. |
| Robolectric 4.18.1 alone, on today's toolchain and target 36 | All 269 `:platform` and 1,178 `:app` tests pass natively in 2 minutes 7 seconds. `.orch/LOCAL_LADDER.md` records 15–17 minutes for the whole ladder with the emulated JDK, which is not the same measurement. |

**What the spike did not show:** F-Droid's own image, a GitHub runner, the new chain with `compileSdk` still
at 36, or any behaviour on a device or emulator.

## Impact matrix

RUNBOOK playbook 7 asks for this. "Everyone" means the change already applies on Android 17 whatever we
target, so the owner's phone (Android 17 since 2026-11-30) already runs with it.

| Android 17 change | Applies to | What Tideo has | Verdict | Shown by |
|---|---|---|---|---|
| Widget bitmap memory limit | target 37 | `DashboardWidgetProvider` sets texts and clicks, no bitmap or icon | No-op | Unit 2: widget on the emulator |
| Memory checks on custom notification views | target 37 | Standard `NotificationCompat` templates only | No-op | Code read |
| Lock-free `MessageQueue` | target 37 | No reflection on it in main code; Espresso did, in tests | Test dependency only | Unit tests; Unit 4's toggle run |
| `static final` fields cannot be changed | target 37 | The reflection in main code calls methods and sets no field | No-op in our code | Unit 4, for the libraries |
| Certificate Transparency on by default | target 37 | One host, `https://ipwho.is/` (opt-in, D-105) | No-op: its certificate carries two timestamps (measured) | Unit 2: one real lookup |
| Encrypted Client Hello on | target 37 | The same lookup | No-op, falls back by itself (read) | Same lookup |
| Local network permission | target 37 | No LAN or socket code. Shizuku uses binder | No-op, no new permission | Code read |
| Stricter activity starts from `IntentSender` | target 37 | One activity `PendingIntent`, the widget's, sent by the launcher | No-op: launcher and notification taps are listed exceptions (read) | Unit 2: tap the widget |
| Large screens ignore size and orientation limits, opt-out removed | target 37 | Tideo sets no limit and uses no opt-out, so target 36 already behaves this way | No-op, but wide windows look stretched today | Redesign Unit 18 |
| Shorter WebView user agent | target 37 | The User Guide loads local HTML, no network | No-op | Code read |
| App memory limits | everyone | A long-running foreground service; no measured problem | Watch | Units 2 and 6: exit reasons |
| Self-broadcasts no longer raise priority | everyone | The widget buttons are sent by the launcher, and the service is a foreground one | No-op | Unit 2: widget toggle with the service off |
| *Not on Google's list:* `queryEvents` is now marked as needing `PACKAGE_USAGE_STATS` | compile 37 | `ForegroundAppMonitor` polls it, also when usage access is off | Declare it in `:platform` (D7) | Lint; Unit 2: an app rule without usage access |

**Looked at, nothing in Tideo:** background audio, contacts, SMS, Bluetooth, keystore, passwords, content
capture, `System.load`, NPU, implicit URI grants, cross-profile loopback, touchpad capture, keyboard
shortcuts. `usesCleartextTraffic` is to be deprecated, and we already use a network security config.
After a rotation Android no longer restores the keyboard; that is for everyone, and Tideo asks for none.

**Not on Google's pages, still checked:**
- **Advanced Protection Mode** in Android 17 takes accessibility access from apps that are not
  accessibility tools (read, press only). It applies to everyone who turns the mode on. The global flash
  overlay then stops, and `AabFlash` already falls back to a toast. Tideo must not claim
  `isAccessibilityTool`, because it is not one. Unit 6 adds one sentence to the README.
- **Foreground service type `specialUse`, `BOOT_COMPLETED`, `ControlReceiver`, Quick Settings tile, light and
  proximity sensors, `Settings` writes, background location, predictive back:** no row in Google's list.
  Absence from that list is not proof, so Unit 2 exercises each one on the emulator.

## Build chain

| Part | Today | Plan | Why this version |
|---|---|---|---|
| AGP | 8.13.2 | 9.5.3 | 9.1.1 is the lowest that supports 37.0. 9.3.3 fixes "identical input produces different dex", listed for R8, so we take the newest stable rather than the minimum. 9.6 is a release candidate. |
| Gradle | 8.14.9 | 9.9.4 | AGP 9.5 needs 9.6.0, but 9.9.4 is the lowest 9.x without a known advisory (DF-048). F-Droid's transparency log holds it with the same checksum (measured). |
| Kotlin | 2.0.21 | 2.4.21 | Built-in Kotlin needs 2.2.10. CodeQL reads up to 2.4.2x, so 2.5.0 would break `codeql.yml`. |
| Kotlin plugin | `kotlin-android` | removed | AGP 9 compiles Kotlin itself. The opt-out disappears in AGP 10. |
| `kotlinOptions` | in both modules | removed | `jvmTarget` follows `compileOptions`, which stays 17. |
| SDK platform | `android-36` | `android-37.0` | In F-Droid's SDK log. 37.1 and 37.2 add nothing we use, and `targetSdk` has no minor part. |
| Build tools | 35.0.0 | 36.0.0 | AGP 9.5's own default; the build files pin none. `fdroid-compat.yml` keeps 35.0.0, only for the scanner's `dexdump` and `apksigner`. |
| Robolectric | 4.16.1 | 4.18.1 | 4.17 adds SDK 37, 4.18 adds native Linux ARM64. SDK 37 needs JDK 21, which every builder has. |
| Espresso | 3.5.0, through Compose | 3.7.0, test only | Google's stated minimum for target 37. |
| JDK, `minSdk`, Compose BOM, other libraries | 21, 31, 2024.12.01 | unchanged | Not needed. The BOM is D6. |

**F-Droid.** Its recipe needs no edit: it takes Gradle from our wrapper and names no SDK. Its docs name no
AGP 9 problem, and the causes they do name do not apply (no R8, no PNG crunching, `includeInApk = false`).
The gate is `fdroid-compat.yml` on the branch, which already exists on `main` and so can be dispatched
without a PR. The last word stays with F-Droid's build of the first tagged release (DA-026).

## Making tests see more

The owner asked to contest anything that makes testing a chore. Today 24 of the 118 device steps run by
themselves; 28 are partial and 66 manual (measured from `e2e/scenarios.toml`). Many give the reason "light
is physical", "reboot is forbidden" or "outside the allowlist". Those reasons hold for the owner's phone.
They do not hold for a throwaway emulator.

| # | Contested | Where | What changed | Proposal |
|---|---|---|---|---|
| C1 | There is no KVM, so there is no emulator | D-095, `AGENTS.md` Verification, `FDROID_VALIDATION.md`, playbook 7, the device script's header | Still true for the laptop and the containers (no `/dev/kvm`, measured). GitHub's standard Linux runners have KVM (read), and Google publishes API 31, 36 and 37 images. D-095's own trouble was a corrupt emulator download | **Reopen for CI** (D3, Unit 2). OEM brightness ranges, a real Shizuku setup and doze stay phone-only |
| C2 | The phone suite must not reboot, reinstall, load profiles or edit rules | DD-015, `e2e/README.md` | The rules protect the owner's data. An emulator has none | **Keep them for the phone.** The emulator gets its own runner, which refuses anything but an emulator |
| C3 | Wider session-branch CI is declined | `DECIDED_NON_ITEMS.md` | A new workflow cannot be dispatched until it is on `main`, so an agent could not see it run | **Reopen for two workflows, for this train only** (D4) |
| C4 | Robolectric tests need an emulated x86_64 JDK | `.orch/LOCAL_LADDER.md` | Robolectric 4.18 runs natively on Linux ARM64 (measured) | **Retire the workaround in the container** (Unit 1). DC-033 is about Windows on ARM and stands |
| C5 | Compose's accessibility checks wait for a BOM bump made for another reason | DE-071 | Nothing technical, and SDK 37 needs no BOM bump. The owner's request of 2026-12-29 puts what an agent can spot first, and these checks find label and touch-target faults without a person looking | **Ask to waive DE-071's wait** (D6, Unit 5) |
| C6 | Renders are only looked at, never compared | DF-020 | Still right for stored images. But two sets made in one session can be compared by a tool, so an agent opens only the pictures that differ | **Extend, no stored images** (Unit 4) |
| C7 | Three device checks "will never be executed" for lack of hardware | `DECIDED_NON_ITEMS.md` | The Android 12 Wi-Fi fix (DB-074) may be reachable on an API 31 image. The other two still need special hardware | **Try the first one** once in Unit 2. If the image cannot show it, the decline stands |

Left alone on purpose: the scripted `bmgr restore` (DB-013), Maestro (DF-019) and Graph Metrics tests
(DC-001). SDK 37 gives no new reason for any of them.

## Decisions

- **D1. Its own train and release.** Start from `main` after the redesign is merged and 1.18.0 is tagged.
  *Why:* a toolchain change proves itself only at the first F-Droid rebuild. If that fails, it should not
  hold back the redesign.
- **D2. Test tools first, toolchain second, SDK last.** *Why:* the emulator run on target 36 is the
  baseline that shows what 37 changes. Each step can be reverted without the next.
- **D3. An emulator job in GitHub Actions.** It reports but does not block a merge until it has passed five
  runs in a row; making it a required check is then the owner's forge setting. *Why:* a new emulator job may
  be flaky, and a flaky gate gets ignored.
- **D4. While this train is open, the emulator job and `codeql.yml` also run on pushes to
  `claude/target-sdk-37*`.** *Why:* neither can be dispatched from a branch, and both would otherwise first
  run at the final PR. Unit 6 removes the triggers. The rest of the session-branch CI decline stands.
- **D5. AGP 9 without its opt-outs** (`android.builtInKotlin=false`, `android.newDsl=false`). *Why:* both end
  with AGP 10, and the migration is a few lines.
- **D6. The Compose BOM moves only in its own unit, for the accessibility checks,** and the unit may be
  dropped without touching the rest. *Why:* a BOM bump can move pixels, which must not mix with the SDK change.
- **D7. Declare `PACKAGE_USAGE_STATS` in `:platform`'s manifest,** as `:app` already does, rather than suppress
  the lint finding. *Why:* the merged app manifest does not change, and the finding stays able to warn.
- **D8. No `<certificateTransparency>` or `<domainEncryption>` entry.** *Why:* the defaults work for our one
  host. If a lookup ever fails, it already falls back to no location.
- **D9. Not adopted:** Android 17's Handoff, Metric notifications and the memory-budget tools. *Why:* this is
  a compatibility change, and none of them has been asked for.

## Units (sequential)

Each ends as PROTOCOLS Session discipline 3 says, with `scripts/ladder.sh` green, and at most two code units
run in one session. **Reviews owed:** a unit that edits an existing test (1, 3, 5) owes the fresh-context
pass at the strongest tier with no self-review (discipline 12), even if the unit is then dropped
(discipline 10). A unit that edits a `RULE_FILES` path (2, 4, 6) owes the rule review. Units 3 and 4 also
owe the glue review.

**0. This plan. Done when it is committed.**

**1. Robolectric 4.18.1 on today's toolchain. Tests only, no version bump.**
- Bump `robolectric`. Replace the deprecated `ShadowSensor` calls in the three sensor tests, with no
  assertion changed.
- In the Linux ARM64 container only: remove the x86_64 line from
  `~/.gradle/init.d/parallel-test-forks.gradle`, and update `.orch/LOCAL_LADDER.md`. Neither file is in the
  repository. Windows on ARM keeps its x86_64 JDK.
- **Accept:** full ladder green on the native JDK, with its time recorded beside the old one.

**2. The emulator job, first on target 36. Workflow, test code and rules only.**
- New `.github/workflows/emulator.yml`: `ubuntu-26.04`, a timeout, read-only permissions, wrapper validation
  before `./gradlew`, actions pinned by SHA and on Node 24 (the emulator action is, since v2.37), image
  `android-37.0` for `x86_64`. Downloads are cached and retried, because of D-095.
- New runner under `e2e/emulator/`, separate from the phone harness. One module makes every `adb` call: it
  accepts only a serial of the form `emulator-` plus digits, checks that `ro.boot.qemu` is 1, and names that
  serial in each call. A source test fails if any other file there starts a process or uses `adbutils`. No
  serial is written out in the code, or `test_identifiers.py` fails.
- The runner keeps its own list of the device steps it covers. `e2e/scenarios.toml` stays as it is, since its
  schema test rejects a new column.
- First step of the job: list the emulator's sensors. No light sensor means assumption A1 is false, and the
  light steps go back to the phone.
- Then, each with a yes-or-no check read from `settings`, `dumpsys` or the UI tree:
  - fresh install, permissions, service start, and the notification with its actions;
  - inject dark, indoor and bright light: brightness follows and settles without a false pause;
  - write the brightness from outside: Tideo pauses, and Resume works;
  - proximity near and far; the panic gesture through injected motion; charging on and off;
  - screen off and on; reinstall over the running service; **reboot, and the service comes back**;
  - tile and widget added, tapped and drawn; the widget toggle with the service off;
  - one `ControlReceiver` broadcast with external control off (ignored) and on (obeyed);
  - a context rule and a profile load, and the same app rule with usage access refused: no crash;
  - a location set with `adb emu geo fix`, read with the app in the background; the back gesture;
  - the User Guide; the flash overlay; one real `ipwho.is` lookup;
  - every screen once in portrait, landscape and at tablet size.
- Once, outside the job: an API 31 image and the Wi-Fi name read of DB-074 (C7).
- It always uploads screenshots, `logcat`, the app's exit reasons and a JUnit file. The job fails on a crash,
  an ANR, a `MemoryLimiter` exit or a failed check.
- **How an agent uses it:** a push (D4) or, once the file is on `main`, `gh workflow run`; then
  `gh run watch`, `gh run download`, and it opens the screenshots.
- In the same commit, under one rule review: playbook 9 says how to use the job, `AGENTS.md` Verification and
  playbook 7 say "none locally, one in CI", and `DECIDED_NON_ITEMS.md` records D4's exception.
- **Accept:** the job is green twice in a row on target 36; a test branch with the service start disabled,
  never merged, turns it red; `e2e/run.sh tests/unit` green.

**3. AGP 9.5.3, Gradle 9.9.4, Kotlin 2.4.21, SDK level still 36. Version 1.18.1 / vc37.**
- **First, in a cloud session:** run playbook 8's OSV query on Gradle 9.9.4 again. If it now lists an advisory,
  take the lowest later 9.x that is clean and in F-Droid's log. **Never take an older one:** 9.6.0 has 12 known
  advisories, and the last two are fixed only in 9.9.4 (DF-048). Then check that the session can get that
  version, from `/opt/gradle-<version>` or by download; on 2026-12-30 one downloaded 9.9.4 in full, with the
  published checksum (measured). If it cannot, stop and put it in the Owner queue: where sessions can run is
  the owner's call.
- Catalog, wrapper and checksum. Remove `kotlin-android` and `kotlinOptions`. Add `kotlin-test-junit`. The
  `beforeVariants` block that turns off release unit tests is AGP 9's default, so remove it if
  `./gradlew :app:tasks --all` still lists no release unit test.
- Fix the Kotlin warnings by removing what the compiler calls needless; no behaviour changes.
- Stale text: `app/lint.xml` names AGP 8.7.3, and `setup-android-sdk.sh` installs API 35 (now 36) and
  says cloud sessions cannot download Gradle (one could, 2026-12-30).
- Version, F-Droid changelog and `MATH_EXPLAINED.md` pins, per playbook 6. A toolchain change is a patch.
- **Accept:** full ladder green with and without the configuration cache; emulator job and `codeql.yml`
  green; `fdroid-compat.yml`, dispatched on the branch, green with its reproducibility stage; and
  `fdroid-check.py compare` against a build of the previous commit lists only `classes*.dex`,
  `assets/dexopt/baseline.prof` and `.profm`, `*.kotlin_module`, `*.kotlin_builtins` and
  `kotlin-tooling-metadata.json`. Any other entry fails the unit.

**4. API 37, in two commits (playbook 7). Version 1.19.0, still vc37.**
- *Before the flip*, on the emulator and still on target 36: `adb shell am compat enable
  USE_NEW_MESSAGEQUEUE com.tideo.autobrightness.debug`, then the full job. This tests that one change alone.
- *Commit 1:* `compileSdk = 37` in both modules, D7, Espresso 3.7.0 for the tests, and `android-37.0` in
  `setup-android-sdk.sh` (with the `.0`, or it downloads again every session). Full ladder.
- *Commit 2:* `targetSdk = 37`, `versionName` 1.19.0 (a target change is a minor bump), the changelog and pins
  again, the README line that names the SDK, and `AGENTS.md` rule 16, which binds "target and compile 36".
- *Compare the renders* of the two commits by decoded pixels, not by file: the spike's PNGs all differed in
  bytes. Draw the three Circadian screens with a fixed clock, or leave them out by name.
- Fix playbook 7: the package is `platforms;android-<N>.0`, the AGP table comes first, and Espresso joins the
  Robolectric bullet.
- **Accept:** full ladder, emulator job, `codeql.yml` and `fdroid-compat.yml` green; no compared screen differs
  by a pixel; `zipalign -c -P 16` passes and every `.so` has 16 KB load segments; every matrix row that names
  Unit 2 or Unit 4 has its evidence.

**5. Compose BOM and automatic accessibility checks (D6, DE-071). Optional.**
- Take the oldest BOM that has `ui-test-junit4-accessibility`, at least 2025.04.01, and turn the checks on in
  the existing accessibility tests. Fix what is a real defect.
- Contrast findings are logged, never failed: a computed ratio alone is not a defect (owner, 2026-12-29), and
  the approved dark theme has pairs below 4.5:1.
- **Trigger to drop it:** more than ten screens differ by pixels, or a fix needs a change to an approved colour.
- **Accept:** full ladder green, `OpenSourceNoticesTest` included; emulator job and `fdroid-compat.yml` green;
  the pixel comparison lists at most ten screens.

**6. The phone and closing.**
- *An agent over adb:* the debug build installed, playbook 9 run, and `dumpsys activity exit-info` read for a
  `MemoryLimiter` line.
- *The owner, about ten minutes, in one Owner-queue item:* a day of normal use with target 37, a real dark
  room and real sunlight, the flash overlay in another app, and Shizuku's one-tap grant.
- README sentence on Advanced Protection Mode. Remove D4's triggers and its exception, under the rule review.
  Correct `FDROID_VALIDATION.md` and the device script's header. D-095 gets a pointer line; DA-026 gets none,
  since it records what was true then.
- **Accept:** full ladder green, and the owner says the phone is fine. Then one ledger row, a Changelog line,
  and this file goes. One Owner-queue item stays for after the tag: F-Droid's log says "successfully
  verified" for vc37 (playbook 6). It does not hold up the closing (discipline 5).

## If something fails

| What | Then |
|---|---|
| F-Droid's image cannot build or reproduce it (Unit 3) | Stay on target 36. Try AGP 9.4, then 9.3.3 or later. Units 1 and 2 stand on their own. |
| The emulator is flaky or has no light sensor | It stays advisory, and the phone suite carries those steps as today. Units 3 and 4 do not wait for it beyond two attempts. |
| A behaviour changes on target 37 | Revert commit 2 of Unit 4. `compileSdk` 37 and the toolchain stay, and 1.18.1 ships. |
| The first tagged release does not verify at F-Droid | Tideo is not delisted; that version is just missing there (DA-026). Fix it in our build and release again. |

## Assumptions

| # | Assumed | Tested by | If wrong |
|---|---|---|---|
| A1 | The API 37.0 image has light and proximity sensors that `adb emu sensor set` can drive | Unit 2, first step | Those steps stay on the phone |
| A2 | `android-emulator-runner` accepts `37.0` through `system-image-api-level` | Unit 2 | Install the image with `sdkmanager` and start the emulator by script |
| A3 | The GitHub runner and F-Droid's image build the same APK as each other | Unit 3 | "If something fails" |
| A4 | Cloud sessions can get Gradle 9.9.4 or later, from the image or by download (one could, 2026-12-30) | Unit 3, before any change | Stop; Owner queue |
| A5 | No library changes a `static final` field at runtime | Unit 4, all screens on the emulator | Update that library |
| A6 | Google's list is complete for what we use | Units 2 and 6 | A fix unit, on the owner's word |

## The review

Gemini 4 Carbon, `-e medium`, 2026-12-29, on this file, redesign Unit 18 and the STATE entries. It read the
tree and could not run commands or browse. The session checked its claims against the tree. It found the
matrix verdicts and the order of the units sound. Its evidence bundle had no ladder log.

| # | Finding | What became of it |
|---|---|---|
| 1 | Falling back to the laptop would break Gradle for every cloud session | Accepted: Unit 3 checks first, A4 stops |
| 2 | Usage access missing from the matrix; it is not checked before every read, so a suppression would rest on a false reason | Accepted: matrix row, D7 reversed (measured), a refused-access step in Unit 2 |
| 3 | `AGENTS.md` rule 16 binds SDK 36; Units 2 and 4 skipped rule reviews | Accepted: Units 2, 4, 6 |
| 4 | A new `scenarios.toml` column and written-out serials break the phone suite's tests; `adb` calls must name the serial | Accepted; no new column at all |
| 5 | Redesign Unit 18 missed the User Guide and the profile buttons, and belongs before the screenshots | Accepted there |
| 6 | The toolchain unit is a patch, the target change the minor bump | Accepted: 1.18.1, then 1.19.0, both vc37 |
| 7 | Build-chain gaps | Accepted, except two: `kotlin-test` without a version does resolve (measured), and a dispatch trigger on `codeql.yml` cannot be used from a branch, so D4 covers it |
| 8 | Test-change reviews, contrast failures, notices and 16 KB checks were not named | Accepted: Units 3–5 |
| 9 | Some acceptance lines were judgements; the closing waited on a tag | Accepted. Its "no file differs" gate for renders cannot pass (measured), so the gate compares pixels |
| 10 | C1, C4, C5 and C7 misstated their rows or had no step | Accepted: all four rewritten |
| 11 | Workflow details and `ControlReceiver` missing | Accepted: Unit 2 |
| 12 | Unit 0 marked done before its Changelog line | Settled by the commit |

## Findings

None yet. The large-screen finding went to the redesign plan as R22 and Unit 18: it exists today and is no
part of SDK 37.

## Sources

Read on 2026-12-29. Pages marked H were read by a Haiku agent that reported quotes; the rest were read
directly as raw data or through a search summary, as marked.

- Android 17: https://developer.android.com/about/versions/17/behavior-changes-17 (H),
  https://developer.android.com/about/versions/17/behavior-changes-all (H),
  https://developer.android.com/about/versions/17/summary (H, all 43 rows),
  https://developer.android.com/about/versions/17/changes/messagequeue (H; also names the Espresso and
  Robolectric versions)
- Network and activity starts: https://developer.android.com/privacy-and-security/security-config (H),
  https://developer.android.com/guide/components/activities/background-starts (H)
- AGP: https://developer.android.com/build/releases/about-agp (H, the API-level table), the release notes for
  9.0 to 9.5 under https://developer.android.com/build/releases/ (H; 9.0's was cut short), and
  https://developer.android.com/build/migrate-to-built-in-kotlin (H)
- Google's SDK index, https://dl.google.com/android/repository/repository2-3.xml, and its system-image lists
- Robolectric releases 4.17 to 4.19-beta-1: https://github.com/robolectric/robolectric/releases
- CodeQL's languages: https://codeql.github.com/docs/codeql-overview/supported-languages-and-frameworks/
- F-Droid: https://f-droid.org/docs/Reproducible_Builds/ (H), our recipe
  `metadata/com.tideo.autobrightness.yml` in fdroiddata, and the checksums in `gradle-transparency-log` and
  `android-sdk-transparency-log`. Its issue tracker could not be searched, so an open AGP 9 issue is possible.
- Emulator in CI: https://github.com/ReactiveCircus/android-emulator-runner (README and release notes)
- Advanced Protection Mode, press only, from a search summary:
  https://www.androidauthority.com/android-17-beta-2-advanced-protection-mode-accessibility-apps-3648860
- Could not be read: Google's list of compat change IDs (404), so Unit 4 toggles by name.
