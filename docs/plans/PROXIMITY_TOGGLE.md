# Proximity sensor switch (#170)

## Status

- **Unit 0 is this file, ledger row DE-072 and the STATE entries (2026-12-07).** Every later unit
  needs the owner's go-ahead. The order is AAB first: Unit 1 is the owner's change to the Tasker
  project, and its report feeds Units 2 and 3, which need not copy it one to one.
- The report of record is issue
  [#170](https://github.com/faded-penguin021/Tideo-Auto-Brightness/issues/170), filed 2026-12-07.
  A cloud session checked its diagnosis against the code; this session re-read every pointer, and
  Carbon (Gemini 4 Carbon, `-e medium`) was asked for a check and advice. Its answer is advice,
  never a gate; where this plan departs from it, the text says so.
- It ships in the next release, 1.17.0 / vc35.

## What the reporter showed, and what the tree shows

A POCO X8 Pro Max (MediaTek mt6991, HyperOS, Android 16) on Tideo 1.16.0. Its `TYPE_PROXIMITY`
is "Elliptic Proximity" by Elliptic Labs, which measures with ultrasound through the earpiece and
microphone. While any app holds it, the audio HAL logs `ultrasound-proximity=1` and
`mForceDisableVoiceWakeUpForUsnd=1`, so "Hey Google" is dead whenever the screen is on and Tideo
runs. Screen-off or a force-stop restores it.

| Claim | Verdict | Where |
|---|---|---|
| Tideo holds the sensor while the screen is on | true | `startSensor` calls `proximityTracker.start()` at service start and every wake (`BrightnessPipelineController.kt:228`) |
| It lets go on screen-off, stop and panic | true | `hibernate()` `:281`, `stop()` `:158`, `emergencyStop()` `:200` |
| The listener in their `dumpsys` is ours | true | `SENSOR_DELAY_NORMAL` is 200 000 µs; the class is `AndroidProximitySensorSource` (`ProximitySensorSource.kt:34`) |
| Proximity feeds only the damp and the panic pocket guard | true | `BrightnessEngine.smoothLux` (×0.1, DD-024), its uncover recheck (`LightAdmission.proximityExit`), and `isNear` in `PanicSensorSource.kt:204` (D-116), which registers no proximity sensor itself |
| A phone without the sensor already works | true | the flow closes and `proximityNear` stays false |
| Holding it turns voice wake-up off | not checkable here | rests on the reporter's logcat, which shows the HAL line flip as we register and release |

Two things the issue does not say:

- **A pause keeps the sensor.** `pauseInternal()` never stops the tracker, so today only stopping
  the service brings "Hey Google" back with the screen on.
- **Tasker's pause lets go, Tideo's does not.** The manual-override task runs
  `_QSToggleAABService V2` (task567 act21, L20688), whose OFF path disables "Proximity Detection"
  (task551 act10, L17365). Finding 1 below.

A switch beats the alternatives. The damp needs "near" latched before the shaded readings arrive,
so registering on demand is too late; the HAL reacts to a registration at any rate, so a slower one
does not help; and the sensor's vendor string is a guess, since Elliptic's sensor also ships on
Qualcomm phones where the clash is unreported.

## Decided (owner, 2026-12-07)

1. A switch, **on by default**, so behaviour is unchanged until a user turns it off.
2. It lives in Live Debug and is independent of the saved settings profile.
3. AAB gets it too, first: a new global `%AAB_ProxEnabled` gates the proximity profile. The owner
   also floated testing it in the tasks that read `%AAB_Proximity`; Unit 1 step 4 recommends
   against needing that, and it stays the owner's call.
4. Next release.
5. **A flip re-runs Set Initial Brightness, as `_ToggleProx` does (owner, 2026-12-09, DE-076),**
   never while paused or stopped. It goes through the controller's existing `reapply()`, so no
   controller line and no `dev-05`; the Unit 1 report's review below wrongly priced it at
   controller lines.

## Design this plan adopts unless the owner says otherwise

Each line is a recommendation the go-ahead for Unit 2 accepts; strike any of them there.

- **Store: a `proximity_enabled` key in `control_prefs`, default true** (`ControlPrefsStore`). That
  store already holds the device-local switches (D-157, D-172), gives a `Flow` without a listener,
  and sits outside `data_extraction_rules.xml`'s allowlist, so no profile, export, backup or device
  transfer carries it. Rejected: a global field in `AabSettings` like `panicSensitivity`, since
  `aab_settings.json` travels in backups and the field would cost a schema version; and a
  SharedPreferences file like `brightness_scale`, which is pulled, where this must push.
- **Gate: the sensor flow itself is switched.** Off means no `registerListener` and one "far"; a
  flip while awake takes effect at once in both directions, because cancelling the flow
  unregisters. The gate wraps the source that `AppModule.kt:146` wires, so `ProximityTracker` and
  the controller do not change. Carbon put the switch inside the tracker; the controller
  constructs the tracker and sits at exactly `PipelineFileLayoutTest`'s 315 lines, so that would
  cost a line the cap does not have. **If Unit 2 cannot do it without a controller line, it stops
  and asks; it never raises the cap** (rule 15).
- **Switching off while covered behaves as an uncover:** "far", then DD-024's recheck of the last
  reading, through the tracker's existing callback. A silent clear would strand the damped
  brightness until the light next changes.
- **The panic gesture loses its pocket guard while the switch is off,** exactly as on a phone
  with no sensor. The card's help line says so. "Only when plugged in" remains for anyone worried.
- **Pause is left alone** (finding 1): with the switch on, a paused Tideo still holds the sensor.
- **No vendor detection.** One unconditional help line names voice wake-up.
- **The card shows only where the phone has a proximity sensor,** like Brightness scale. It also
  gains a Near / Far / Off readout: AAB's Debug scene shows `%AAB_Proximity`, Tideo's Live Debug
  never did, and it is how the owner and the e2e suite see the switch work.
- **Parity, not a deviation.** AAB lands first, so this is ported behaviour with `// Tasker`
  coordinates from the Unit 1 report. A `dev-05` is written only for what Tideo ends up doing
  differently from that report.

Draft help text, final wording in Unit 3 after the owner's AAB wording: *"Slows brightness changes
while the phone is covered and keeps the panic gesture from firing in a pocket. Turn it off if
'Hey Google' stops responding while the screen is on: some Xiaomi, Redmi and POCO phones sense
proximity with ultrasound, which blocks voice wake-up."*

## Unit 1 — the AAB change (owner)

**Goal.** With the switch off, Tasker holds no proximity listener while AAB runs, `%AAB_Proximity`
reads far, and nothing else changes. Default on. Never in a profile.

1. **The global.** `%AAB_ProxEnabled`, `On` or `Off`. Spell every test `!~ Off`, never `~ On`, so
   an install that upgrades without re-running the defaults task, where the variable is unset,
   behaves as today. Seed `On` in "Initialize AAB Defaults" (task570) only when it is not set.
   Keep it out of `_ProfileManager` (task637) and the base profile (task592): the profile JSON is
   an explicit schema, so a variable never added there never travels.
2. **Gate the two places that switch the profile on.** Profile Status "Proximity Detection" On in
   `_QSToggleAABService V2` (task551 act37, L17593) and in "Set Initial Brightness (Java) V3"
   (task618 act39, L26170) each get the condition `%AAB_ProxEnabled !~ Off`. The two that switch it
   off (task551 act10, task585 act1) stay as they are.
3. **A toggle task,** `%par1` = `On` or `Off`. Set `%AAB_ProxEnabled`. On `Off`: Profile Status
   "Proximity Detection" Off; then, if `%AAB_Proximity ~ near`, set it to `far` and, only if
   `%AAB_Service ~ On`, Perform Task "Evaluate Light Change (Java) V2" with `%AAB_LastRawLux`,
   which is what "Detect Proximity" (task545) does on exit. That task tests neither the service
   nor the override, so without the condition a switch-off while AAB is off or paused would write
   brightness. On `On`: Profile Status On only if `%AAB_Service ~ On`; otherwise the next start or
   wake switches it on through step 2.
4. **The readers.** With step 3 forcing `far`, the damp in task535 A3b and the panic profile's
   `%AAB_Proximity !~ Near` (prof769, D-116) need no change: the first stops damping and the second
   arms without its pocket guard. An extra `ProxEnabled` test in A3b is harmless and unneeded;
   add it only if check (b) below shows `near` can survive a switch-off.
5. **Debug scene.** A switch beside the Proximity readout, initial state from the global (unset
   reads on), calling the toggle task the way the debug-level selector calls `_SetDebugLevel`. The
   readout shows `Off` while disabled. One help line; Tideo will copy its wording.

**Checks, since Tasker's behaviour here is not known from the docs:**

- (a) `adb shell dumpsys sensorservice`, proximity lines under the active connections: Tasker's
  listener is there with the switch on and gone within a second of switching off, screen still on.
  If it stays, Profile Status does not release the sensor and the design needs another gate.
- (b) Cover the sensor, switch off while covered: the readout must not stay `near`. Whether
  Profile Status Off runs the exit task is the unknown; step 3 covers both answers.
- (c) Switch on while covered: does `near` come back without uncovering first?
- (d) Display off and on with the switch off: still no listener.

**The unit ends with a report back,** which Units 2 and 3 port from:

- the global's name and default, and how its tests are spelled;
- each task, profile and scene element added or changed: name, action, condition;
- the switch's label, the help line and what the readout shows when off;
- the answers to (a)–(d);
- whether A3b or prof769 changed, and which AAB version carries it.

## Unit 1 report (received 2026-12-09; the gate passes)

**The first run's (a) and (d) below are void (DE-074):** the owner's flashlight profile outside
AAB holds the proximity sensor through a Not Proximity Sensor state, so Tasker kept the listener
whatever prof759 did. **Re-run with it disabled and Tideo stopped (DE-075):** the sensor listed
`connections=1` with the switch on and no connection once it was off, and stayed free across a
screen off and on (the owner's report; that output was not shown). The Variable Value gate stands.

The owner sent the change as a Tasker description and the Debug scene's HTML, then ran the checks
with a guided Termux script over adb on the OnePlus CPH2653 (Android 17, Tasker 6.8.0-beta), AAB
v3.4.12, with "Set Initial Brightness" still in `_ToggleProx`. It departs from steps 2 and 3 on
purpose; the session's review follows each part, and the results overturn its verdict on the gate.

**Results**, read from `dumpsys sensorservice`'s registration log (newest first), which agreed with
the script's own reading:

- (a) **fails.** Tasker's MonitorService registered the proximity sensor (handle 0x52) at
  12:19:06 and logged no release after the switch went off near 12:34; the sensor still showed
  `connections=1`.
- (b) passes: covered, switching off turned the readout `far`, with no visible brightness change.
- (c) `near` came back while still covered, after a delay.
- (d) **fails.** Screen-off released it at 12:38:12, as it releases all of Tasker's sensors; the
  wake at 12:38:19 registered it again with the switch off.
- So the Variable Value state deactivates prof759, and its exit task runs, but Tasker keeps
  listening, against its Power Usage page's ordering (DE-073). Untested: whether Profile Status
  Off releases it, which is spec step 2's premise; and whether another profile outside AAB uses
  Proximity Sensor.
- Owner's calls: keep the Variable Value state; keep both "Set Initial Brightness" calls
  (recommendation declined); readout stays `far`; help line takes "covered". Display State `Is:On`
  and task545 A5's `If %SCREEN ~ On` predate this change; task570 does not seed the global; task535
  and prof769 are unchanged.

- **Gate: a third state on prof759,** Variable Value `%AAB_ProxEnabled !~ Off`, beside Proximity
  Sensor and Display State `Is:On`. No Profile Status action gained a condition;
  `_QSToggleAABService V2` is unchanged. Review: adopt it. It is one gate for every Profile
  Status On, and a context going false is an ordinary deactivation, so task545's exit (far, then
  DD-024's recheck) runs on a switch-off while near: step 3's hand-built version and check (b)'s
  unknown fall away. The profile is disabled while the service is off, paused or the screen is
  off, so that exit cannot write brightness then. Tasker's Power Usage page ranks Proximity with
  the sensors in its costliest tier, which "won't become eligible for monitoring until all items
  further up the list are active"; Variable Value is presumably its first tier, "Other State".
  (a) and (d) were to confirm that on the phone; their first run is void (DE-074) and the
  re-run confirmed it (DE-075). Its Proximity Sensor page warns the state "may be
  unreliable in a profile mixed with other contexts".
- **Display State `Is:On` on prof759 and `If %SCREEN ~ On` on task545 A5** are in no extraction
  record; when they were added is owed. Tideo already listens only while awake and gates the
  recheck on the screen, so neither needs porting.
- **Toggle task `_ToggleProx`,** `%par1` `On`/`Off`: Stop if `%par1` is unset. On: set the global
  `On`, then, if `%AAB_Service ~ On & %AAB_Manual_Override !~ true`, Perform Task "Set Initial
  Brightness (Java) V3". Off: set `Off`, set `%AAB_Proximity` `far`, then the same guarded
  Perform Task. Review, recommended: drop both Perform Tasks, leaving the Variable Sets and the
  `far` (a belt, since the exit task sets it). task618 is the wake re-init (`_EvaluateContexts
  V2`, a fresh reading, `%LuxAlpha` 1 and no animation, `%LastAAB` and `%AutoBrightRunning`
  rewritten) and lands on a running cycle mid-session; on Off while near it races the exit task's
  recheck, which task544's cooldown likely drops; and Unit 2 could port it only with controller
  lines the 315-line cap does not have, so Tideo would carry a `dev-05` instead.
- **Debug scene:** a switch beside the Proximity readout, unset reads on, calling `_ToggleProx`
  at priority 10. The readout shows `far` while off, not step 5's `Off`; recommended `Off`, and
  either way Tideo matches. Help line as sent: *"The proximity sensor slows down brightness
  changes while the sensor is active and keeps the panic gesture from firing in a pocket. Only
  disable this if wake word detection (e.g. 'Hey Google') does not work while the screen is
  on."* Recommended: "covered" for "active", which reads as the switch being on.

## Units

- [x] **0 — plan** (this file, DE-072).
- [x] **1 — AAB change and report (owner).** Done 2026-12-09, AAB v3.4.12: see "Unit 1
  report"; the gate passed the re-run of (a) and (d) (DE-075).
- [x] **2 — runtime gate and store.** Done 2026-12-09: `SwitchedProximitySource` in front of the
  sensor, `proximity_enabled` in `ControlPrefsStore`, 1.17.0 / vc35. The guide is re-pinned only;
  its proximity paragraph (§6.5) gains the switch in Unit 3, with the card. As specified:
  The `control_prefs` key, the gated source and its wiring;
  tests seen failing first: default on registers; off registers nothing and reads far; off while
  near clears it and offers the recheck; on again registers; a flip while hibernated is inert
  until wake. Register the owner in `codemap/features.toml`. Fix the comment at
  `PipelineCycleRunner.kt:230`, which says the damp is "never smoothing" against DD-024. Bump to
  1.17.0 / vc35 after settling the tag with `git ls-remote --tags --refs origin 'refs/tags/v*'`,
  with `fastlane/metadata/android/en-US/changelogs/35.txt` and the `MATH_EXPLAINED.md` re-pin
  (DE-039). Owes Neon's glue review (rule 28).
- [x] **3 — Live Debug card, strings and documents.** Done 2026-12-09: a Proximity sensor card
  after Light sensor, only where `hasProximitySensor` finds one, with a Near/Far readout (Far while
  off, as AAB), the switch and AAB's help line with "covered"; §22 is steps 75–78, all manual.
  The help line later moved behind the switch's ⓘ (owner, DE-078).
  The switch writes `control_prefs` only: the running source does the reapply (DE-076). The guide
  is still pinned at 1.17.0, and only §6.5 changed. As specified:
  Read `docs/rebuild/design/m3_audit.md` first. The card,
  switch and readout in `LiveDebugViewModel` and `LiveDebugScreen`, with their screen tests;
  English strings, Chinese
  falling back (#143, whose count in the Owner queue rises). From the Unit 1 report: "owner's
  version, not in this XML" notes on the extraction records it names, `screen_map.md`,
  `PARITY_CHECKLIST.md`, and `// Tasker` coordinates in the code. `datastore_map.md` gains the
  key and loses its stale "ten stores" count, which omits `flash_prefs`. A new §22 in
  `DEVICE_TEST_SCRIPT.md` with its rows in `e2e/scenarios.toml`, and the key in the e2e suite's
  pref defaults: the `dumpsys sensorservice` checks (a) and (d) above against Tideo's listener,
  the readout, off-while-covered catching up, and on again. Run `e2e/run.sh tests/unit`, which
  neither the ladder nor CI does. Re-run the guide's diff from its pin.
  Owes the glue review if it touches runtime wiring.
- [ ] **4 — device check and close-out (owner, then a session).** §22 passed on the owner's
  phone, 2026-12-09 (DE-082). The owner walks §22 on their
  phone and sends the reporter a debug build; whether "Hey Google" answers with the switch off is
  the reporter's to confirm, relayed by the owner. **No session posts on #170** (DB-082). Then the
  ledger rows, the closing triage of the findings below, this file's deletion and its line's
  removal from `docs/STATE.md`.

Fix class: the default (PROTOCOLS Session discipline 5), not widened.

## Findings

1. **Tideo holds the proximity sensor through a pause; Tasker releases it** (task567 act21 →
   task551 act10). Parked. Releasing on pause is not a one-line port: resume re-runs only the
   initial brightness and restarts no sensor, and the panic pocket guard reads the same flag,
   which Carbon read as still armed while paused (unverified here). Reopens on a report
   where the switch is on and a paused Tideo is the complaint, or if the owner wants pause parity.
   Not a fork: nothing here changes, and no unit depends on the answer.
2. **`stop()` leaves `proximityNear` as it was;** `hibernate()` and `emergencyStop()` clear it.
   Parked. Reopens if anything reads the flag while the service is stopped. Not a fork: no
   behaviour a user can see depends on it today.
3. **A switch-off while covered runs both DD-024's recheck and the flip's Set Initial Brightness**
   (Neon's Unit 2 review), as AAB runs task545's exit and `_ToggleProx`'s Perform Task. The second
   can snap after the recheck's animation, and its 1.5 s settle window would swallow a slider move
   made inside it. Parked: it needs the sensor covered while the user taps the switch. Reopens on
   a report of a jump or a lost override right after switching off. Not a fork: the owner chose
   both runs (DE-076).
4. **`reapplyProfile()` never checks `hibernated`,** unlike `calibrateDisplayInternal()`, so a
   reapply queued just before a screen-off runs after `hibernate()` with no lux (Neon, read from
   the code, not reproduced). The switch adds only a flip landing in that instant; the circadian
   refresh and settings apply already reach it. Parked. Reopens on a report of a brightness or
   mode write while the screen is off, or with any change to `reapply()`'s guards.
