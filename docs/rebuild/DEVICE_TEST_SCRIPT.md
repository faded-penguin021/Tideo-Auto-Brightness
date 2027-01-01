# DEVICE_TEST_SCRIPT — the standing on-device acceptance pass

**The one permanent device script.** Originally the Gate 3 acceptance pass for v1.0.0; it now covers
the whole shipped app and is the regression sweep for a release. Sections are cited by number from
code and from the ledger — **add sections at the end, never renumber**.

Per-round scripts (`DEVICE_TEST_SCRIPT_<version>.md`) are the *other* kind: one at a time, covering
only what an unreleased train changed, deleted once that version ships — with anything worth keeping
folded in here first (RUNBOOK §6).

Run this end-to-end on a real device (no emulator — the SoC has no KVM here, and the light/proximity/
battery sensors, OEM brightness range, Shizuku binder, and doze are only exercisable on hardware). Tick
each step's **Expected**; log any miss in `../STATE.md` → "Owner queue". Build + install the debug APK
with `./gradlew :app:assembleDebug` → `app/build/outputs/apk/debug/app-debug.apk` (or grab a published
build from Releases). Install it over adb (`adb install` or `e2e/run.sh --install`): Play Protect
blocks a debug build opened from a file manager with "App not installed" (DD-081). The debug
install learns its own device facts in `display_prefs` (the DC-057 verdict, the display
calibration), apart from the release install's; before a step that depends on one, make the debug
install hold what the release install holds, or it may take a path the release never does (DE-002).

Legend: **[BASIC]** needs only WRITE_SETTINGS · **[ELEVATED]** needs WRITE_SECURE_SETTINGS · **[opt]**
optional.

## 0. Install & onboarding (task563)

E2E auto: `s00_tier`; the other rows, with reasons, are in `e2e/scenarios.toml`.

1. Install the APK; launch. **Expected:** onboarding starts (tier == NONE) → notifications prompt →
   "Modify system settings" → optional Location → optional Elevated step → optional usage-access.
2. Grant POST_NOTIFICATIONS and WRITE_SETTINGS. Return to the app. **Expected:** tier badge shows
   **BASIC**; first-run lands on the User Guide, Back → Menu.
3. Disable the system's stock Adaptive Brightness (Settings → Display). **Expected:** no fighting
   between Tideo and the OS.

## 1. Core loop — sensor → brightness (prof760/task554/544/535/661/543/696)

E2E auto: `s01_4`; the other rows, with reasons, are in `e2e/scenarios.toml`.

4. From the Dashboard, flip the **master switch** on. **Expected:** a persistent foreground
   notification appears (live lux/target); the QS-tile/widget (if added) shows Active.
5. Cover the light sensor with a finger. **Expected:** brightness animates **down smoothly** (no jump);
   the Dashboard's big number **rolls** to the new value and the teal bar depletes.
6. Shine a light on the sensor. **Expected:** brightness animates **up smoothly**.
7. Hold the light steady ~15 s. **Expected:** no flicker/oscillation (reactivity dead band); Live Debug
   shows the throttle climbing to its ceiling in stable light.

## 2. Manual override detect / resume (prof755/task567)

E2E auto: `s02_8` `s02_9` `s02_10a` `s02_10b` `s02_10c` `s02_10e`; the other rows, with reasons,
are in `e2e/scenarios.toml`.

8. With Override Detection on (Reactivity screen), drag the **system** brightness slider mid-run.
   **Expected:** Tideo **pauses**, posts a vibrating high-priority "manual override" notification +
   teal flash; the Dashboard shows the Resume card.
9. Tap **Resume** (notification or Dashboard). **Expected:** auto control resumes from the current lux.
10. Rapidly swing the light up/down during an animation. **Expected:** NO false "override" pause
    (the task567 settle re-read absorbs the pipeline's own multi-frame writes).
10a. **No false pause on wake (DB-082, issue #123).** Override Detection on, service running, not
    already paused. **Inject the trigger — do not wait for it.** The app cannot tell who wrote
    `SCREEN_BRIGHTNESS`, so an `adb` write is the same event as the OEM's own wake write; waiting
    for the OEM instead makes this a check that passes on any build (DB-083). Pick a value far from
    the current one. Run the last two lines back-to-back so the write lands inside the 1.5 s window:

    ```
    adb shell input keyevent KEYCODE_SLEEP; sleep 3
    adb shell input keyevent KEYCODE_WAKEUP
    adb shell settings put system screen_brightness 200
    ```

    **Expected:** nothing — no pause, no notification, no Resume card. **Then the control, which is
    the half that matters:** the same two commands with `sleep 5` between them. **Expected:** it
    DOES pause, exactly as step 8. A build that stays quiet for both has not fixed the bug, it has
    disabled override detection, which is the worse defect — treat a silent control as a FAIL.
    Both directions were verified this way on 1.9.2-debug (owner, 2026-08-24).

    Optional, and only on a device already known to re-assert brightness on wake: lock and wake ten
    times touching nothing, expecting no pause. **On any other device this observes nothing** — it
    passes whether the fix is present or absent, so record it as SKIPPED, never as evidence.

10b. **The deadband boundary (DC-005, issue #126).** Injected, so it fails on a device that never
    shows the bug. **Mind the coordinate systems:** `settings put system screen_brightness` takes
    RAW device values, while the app's `lastAppliedBrightness` is DOMAIN 0–255. Never type a domain
    number into these commands.

    **Start each injection unpaused (DC-012).** Live Debug → System Status → "Manual override" must
    read `No`; if it reads `Paused`, Resume from the notification first. The latch is sticky — only
    an explicit Resume clears it — and a paused pipeline drops every injected event, so any later
    check passes vacuously. This one's own control pauses on purpose, so re-check between the two
    halves and before 10c.

    **Two scales, and the shell is not on the app's (DC-025).** The card's "Settings API max" (call it M)
    is the app-facing maximum Tideo converts with, fixed at **255** on every device whatever its
    `config_screenBrightnessSettingMaximum` says (DE-023). What `adb settings get/put` speaks is the STORED scale,
    whose ceiling (call it S) is **4095** there — the same setting key, a different scale, with the
    conversion sitting below the app API. Both numbers are right (DC-017, DC-025). Measure S rather
    than assuming it equals M: drag the system brightness slider to maximum, then `adb shell
    settings get system screen_brightness`. A shell value V reaches the app as domain
    round(V × 255 / S), so a raw `+1` is not a domain `+1` and M is not what you inject with.

    **Convert, do not step (DC-010).** A fixed raw offset is not a fixed domain distance wherever
    S ≠ 255, so never inject one. At S = 4095 a domain step is 16.06 raw: a round `+20` lands 1
    domain step from about three quarters of the raw values and 2 from the rest, a single `+16`
    quantises to 0 at 14 of them and tests nothing, and even a doubled `+32` quantises back to 1 at
    28 of them — which would FAIL a correct build. Pick the raw value for the domain value you want.
    With the service running and one cycle completed:

    ```
    adb shell settings get system screen_brightness   # current stored value, call it R
    # d      = round(R × 255 / S)   <- the domain value the app sees   (S = 4095 here)
    # raw(n) = round(n × S / 255)   <- the stored value that lands on domain n
    adb shell settings put system screen_brightness <raw(d + 1)>
    ```

    **Expected:** NO pause — one domain step is representational drift and the ±1 deadband is
    inclusive. **Then the control:** `raw(d + 2)`. **Expected:** it DOES pause. A build quiet for
    both has disabled detection, not fixed anything — FAIL it.

    **Record the disposition after each half, not just whether it paused (DC-015).** Live Debug →
    **Brightness Writes** → "Last override" and "Override seen". A quiet half is two different
    events wearing one face: a fresh `DISMISSED_DRIFT` means `handleOverride` ran and judged it,
    while a stale or absent timestamp means the monitor never delivered the event at all — a closed
    gate, the F64/DB-082 settle window, or the DC-003 self-write adoption. Only the first is this
    check passing. **PASSED on 1.10.0-debug vc24 (owner, 2026-08-31), both halves converted with
    S = 4095 (DC-027).** `raw(d + 1)`: stored `1092` → domain 68 → injected `1108` = domain 69;
    quiet, with `Manual override: No`, `Last override: DISMISSED_DRIFT (OBSERVER)` and
    `Observed / settled / expected: 69 / 69 / 68`. Control `raw(d + 2)`: stored `931` → domain 58 →
    injected `964` = domain 60; it paused, with the notification and `60 / 60 / 58`. `Mode at
    commit` read `Manual` in both halves, so the first was dismissed by the drift rule and not by
    10c's mode branch. The 2026-08-30 round is superseded: it injected on the wrong scale, its two
    `+20` offsets landing 1 and 3 domain apart (DC-010, DC-025).

    **Negative control — v1.9.2 is the known-failing build (DC-028).** The same `raw(d + 1)`
    injection on v1.9.2/vc23, same phone and same conversion, IS detected as a manual override and
    pauses (owner, 2026-08-31), seen as the notification rather than a disposition since the
    Brightness Writes card postdates that release. Expected — the shipped build has no
    `isRepresentationalDrift`, so one step is not in `expectedValues` — and worth having, because
    it is what stops this injected step from being a check a well-behaved phone can never fail
    (DB-083). Re-run it against v1.9.2 if a future build's quiet half is ever in doubt.
10c. **Mode conflict dismisses instead of pausing (DC-006, issue #127).** Service running, override
    detection on, and **not already paused** — check "Manual override" as in 10b (DC-012).

    ```
    adb shell settings put system screen_brightness_mode 1
    adb shell settings put system screen_brightness <a raw value far outside the deadband>
    ```

    **Expected:** NO pause, no "manual override" notification, and the app flips the mode back —
    `adb shell settings get system screen_brightness_mode` reads `0` within a cycle. **That `0` does
    not on its own prove Tideo did it (DC-011):** an OEM build may clear the mode on any manual
    `screen_brightness` write, and then the expected observation arrives whether or not the reclaim
    ran. **The distance is what separates them (DC-013)** — do not use a nearby value. Far outside
    the ±1 deadband the two explanations predict opposite outcomes: had the OEM cleared the mode
    first, Tideo would read MANUAL, fail the drift test and PAUSE. So a quiet run at that distance
    can only be the mode branch, and Live Debug → **Brightness Writes** → "Last override" reading
    `DISMISSED_MODE` confirms it directly. A quiet run at a NEARBY value proves nothing either way
    (the deadband would dismiss it regardless) — record that as SKIPPED. **Control:** with the mode
    already `0`, the same brightness write MUST pause as in step 8. Verified on 1.10.0-debug vc24
    (owner, 2026-08-30): mode 1 + shell value 4000, which is domain ≈ 249 on the S = 4095 stored
    scale (DC-025) — quiet, with `Last override: DISMISSED_MODE (OBSERVER)` on the card confirming
    the branch directly rather than by inference.
10d. **Normalization readout (diagnostic, not pass/fail). ANSWERED on the owner's phone — re-run
    only on new hardware (DC-025).** Live Debug → **Brightness Writes**, at the TOP of the curve
    (bright room, or raise Min/Max Brightness so a high value is written). **A requested value above
    the acknowledged one at the top of the range means the advertised maximum disagrees with what
    the provider stores, and the top of that user's curve is silently flat.** Report the numbers; do
    not change any setting to "fix" it.

    **TIDEO must be what put the brightness at the top — this is the whole step.** A reading taken
    after dragging the system slider to maximum measures the slider, not the app, and one was
    mistaken for a result once already (2026-08-30). So: service running, override detection on,
    **not paused**, force the top from the app side, let the sweep end and **fully settle** for
    several seconds, touch nothing, then read the card and `adb shell settings get system
    screen_brightness`. Do NOT instead pair Live Debug's "Hardware (written)" line (formerly "Current brightness") with that value at one
    instant: a ratio near 16 is produced both by the app converting and by the layer below it
    rescaling an identity write, so it separates nothing (DC-018). `screen_brightness_float` is
    `null` here (DC-024), so do not wait on it; where it exists, ≈1.0 and ≈0.06 corroborate.

    **The reading (owner, 2026-08-31, 1.10.0-debug vc24), Tideo driving at raw lux 2061.5:**

    | Field | Source | Read | If the ceiling were real |
    |---|---|---|---|
    | Requested → acknowledged | card | `255 → 255` | `255 → 255` |
    | Write status | card | `ACKNOWLEDGED` | `ACKNOWLEDGED` |
    | Settings API max | card | `255` | `255` |
    | Settings value requested | card | `255` | `255` |
    | Settled stored value | adb | **4095** | ≈ `255` |

    Only the last row moves, and it was the verdict: **4095 — the 0–4095 scale sits below the app
    API**, Tideo's whole 0–255 domain reaches the whole panel, and the card's five 255s are the
    normal, correct record of that, not a 6.2% ceiling. The app's own read-back returned 255 for the
    same key the shell read as 4095, so the two callers see different scales. The owner's ruling on
    that reality is DC-026: no code fix, and every adb check converts with S (see 10b).

10e. **No pause from a write made while the screen is OFF (DC-042, DC-046).** The sibling of 10a:
    that one covers the write that lands just after wake, this one the write that lands during
    sleep. task585 disables Allow Override with the display, so nothing written between sleep and
    wake is a user adjustment. Override Detection on, service running, "Manual override" reading
    `No` before you start (DC-012). Inject with a STORED-scale value (10b): `2000` suits S = 4095
    on the owner's phone; convert for any other device.

    ```
    adb shell settings get system screen_brightness        # note it, to restore after
    adb shell settings get system screen_brightness_mode
    adb shell input keyevent KEYCODE_SLEEP
    adb shell settings put system screen_brightness 2000
    adb shell settings get system screen_brightness        # confirm the write landed
    adb shell input keyevent KEYCODE_WAKEUP
    ```

    **Expected:** nothing on wake — no pause, no notification, no Resume card. **The control is a
    build without the fix**, where the same sequence DOES pause: run it against 1.9.2 (or any
    pre-DC-042 build) and watch it fail. Without that half a quiet build proves nothing, exactly as
    in 10a — and here the quiet-because-broken failure mode is real, since disabling override
    detection outright would also produce silence. Step 8 is the standing proof that detection
    still works at all; re-run it after this check if you did not run the control.

    Verified both directions by the owner, 2026-09-07: **1.9.2 release pauses, 1.10.0-debug vc24
    (`c550b5f`) does not.** That makes DC-042 a defect that SHIPPED, not one caught in review.

## 3. Screen off/on — hibernate & reinit (prof753/585, prof761/618)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

11. Turn the screen off, wait ~10 s, turn it on. **Expected:** sensing resumes; an initial brightness is
    set for the ambient level; context automation resumes (manual lock cleared on wake).
12. Reboot the device. **Expected:** the service self-starts (foreground notification returns) if it was
    enabled (specialUse FGS is boot-eligible).
12a. **An update restarts the service (DE-089).** Service running, screen on: `adb install -r` the
    same or a newer build. **Expected:** within a few seconds the foreground notification returns
    and brightness follows the light again, without opening Tideo. Repeat with the service
    switched off first. **Expected:** it stays off.
12b. **An update with the screen off starts asleep (DE-089).** Service running: turn the screen
    off, then `adb install -r` the build. **Expected:** the notification returns, and
    `adb shell dumpsys sensorservice` shows no Tideo connection on the light sensor while the
    screen stays off. Turn the screen on. **Expected:** sensing resumes and an initial brightness
    is set, as in step 11.

## 4. Proximity damp (prof759/task545)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

13. With the service running in changing light, cover the **top** of the phone (proximity "near", e.g.
    hold it to your ear). **Expected (DD-024, the owner's task535/task545 parity):** the loop does
    **not** pause, but while near each light change moves brightness only about a tenth of the way per
    cycle: Live Debug's "Smoothing α (LuxAlpha)" drops to a tenth, "Last animation" shows few steps,
    and the "settling" count climbs as Tideo creeps toward the reading. Uncover the sensor:
    brightness catches up within a cycle or two without any change in light, because uncovering
    re-evaluates the last reading. History: DC-064 builds up to DD-022 changed only the α readout;
    DD-022 builds sped the animation up and left smoothing undamped.

## 5. Panic reset (prof769/task528)

E2E auto: `s05_14a`; the other rows, with reasons, are in `e2e/scenarios.toml`.

14. Hold the phone **upside down** (charging port up) and **shake** vertically. **Expected:** an **S.O.S.
    vibration**, brightness forced to **maximum**, the service stops (full reset).
14a. **Every panic entry point confirms (DB-037).** Repeat the reset twice more without the gesture:
    once via the foreground notification's **Reset** action, and once via the intent surface
    (`adb shell am broadcast -a com.tideo.autobrightness.control.PANIC -n com.tideo.autobrightness/.app.control.ControlReceiver`,
    automation toggle ON — §13). **Expected:** the same S.O.S. vibration both times; before DB-037
    only the gesture buzzed. Then fire the gesture once more and confirm it still vibrates **exactly
    once** — the call moved to the shared path, so a leftover call site would double-buzz.
15. **Grab the phone out of a pocket and turn the screen on normally** (do not deliberately invert+shake).
    **Expected:** panic does **NOT** fire — the 3 s post-wake grace + the stricter inversion threshold
    suppress the grab-to-wake false trigger.
15a. **"Only when plugged in"** (Live Debug, under Panic Sensitivity; default **off**, DB-009).
    Unplugged with it **on**, gesture. **Expected:** nothing. Plug in — without locking the screen —
    and gesture. **Expected:** fires, so the toggle takes effect immediately rather than at the next
    screen-off. Unplug and gesture again: nothing.
    **Run that last step twice**: once continuing from the plugged case, and once after stopping and
    re-enabling the service while unplugged. The second shape is the one that broke (DB-011) — the
    gesture started before the settings snapshot resolved and an unresolved snapshot read as "no
    restriction".
    - **The toggle is global, not per-profile (DD-025).** Turn it **off** and save profile P; turn it
      **on** and save profile Q; turn it **off** again and add a rule that loads Q. While the rule is
      active, **Expected:** Live Debug's switch still reads **off** and the gesture fires on battery.
      Flip the switch while the rule is active. **Expected:** the new value survives the rule dropping.
15b. **The accelerometer is released while the screen is off** and re-registered on screen-on
    (DB-009 — it was held at ~50 Hz for the life of the service, including screen-off, where the
    gesture cannot fire). With the toggle off: lock, wait ~10 s, unlock and **immediately** gesture.
    **Expected:** fires first time. **Fail:** it needs a preparatory flip-straight-and-back to arm.
    Then shake it upside down with the screen off and unlock. **Expected:** brightness untouched,
    service still running.

## 6. Super dimming [ELEVATED] (task646/650/645/700/698)

E2E auto: `s06_16` `s06_19a`; the other rows, with reasons, are in `e2e/scenarios.toml`.

16. Grant elevated access:
    `adb shell pm grant com.tideo.autobrightness android.permission.WRITE_SECURE_SETTINGS`
    (or Shizuku one-tap / root from onboarding). **Expected:** tier badge → **ELEVATED** on the next
    screen-on / app resume (S14: the tier is cached and refreshed on resume, not re-checked per cycle).
17. Enable **Super Dimming** (Super Dimming screen). In a dark room below the dimming threshold.
    **Expected:** the screen darkens **below** the normal minimum (Extra Dim engages); raising the light
    above the threshold disengages it cleanly. Live readout shows %AAB_DimmingCurrent/DS.
18. **[opt]** Toggle **PWM-sensitive** mode instead. **Expected:** hardware brightness holds at the PWM
    floor while the secure layer dims below it.
19. **Circadian dimming:** set Spread (Circadian) to 100 with circadian scaling on, in daylight hours.
    **Expected:** super dimming is **suppressed** during the circadian daytime boost (G2R-F90).
19a. **Strength setpoint is clamped where it is stored, not only where it is used** (DB-008).
    65 was always the effective ceiling, but the field kept showing whatever was typed. Set
    **Strength Setpoint = 100** → **Apply**. **Expected:** a message says it was reduced to 65 **and
    the field reads 65**; leave the screen and return, still 65. **64** → Apply: stays 64, no message.
    **65** → Apply: stays 65 and **no message** (the announcement fires only when the value actually
    moved). Then confirm the correction was cosmetic at the value level —
    `adb shell settings get secure reduce_bright_colors_level` at strength 65, threshold 1, circadian
    spread 0, dark room. **Fail:** dimming got *weaker*; the clamp was only ever meant to correct the
    display.
19b. **A grant made while the app is running is picked up without a restart** (DB-012). With the
    service running, the screen on and the room dark enough to dim, grant `WRITE_SECURE_SETTINGS`
    over adb. **Expected:** super dimming starts working within ~10 s, with no app restart. An open
    Dashboard's tier badge does not change; it reads **ELEVATED** once the app is reopened (step
    16), and that is intended (owner, 2026-10-06).
    **Known residual:** `PrivilegeManager` is per-`AppModule` and `AppModule` is built at ~10 call
    sites, so the tier cache is shared only within one instance; DB-012 self-heals the visible symptom
    rather than making it process-wide.
19c. **A failed Extra Dim level write does not leave the previous, stronger level on screen**
    (DB-001). Hard to force deliberately — if a level write ever fails (revoked grant,
    SettingsProvider error) while dimming is engaged, **Expected:** the app deactivates and re-engages
    from scratch on the next cycle, and the debug line reports `ON <level>` only for a write that
    actually landed.

## 7. Circadian scaling (task90)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

20. On the Circadian screen, enable dynamic scaling; check the chart's **"Now"** line and the live curve.
    **Expected:** the scale multiplier tracks the real local sunrise/sunset (not a fixed UTC window).
21. Set a **fixed date/location** (Experiment element). **Expected:** the curve + the live scaling shift
    to that day/place; "Use live data" reverts.
21a. **Live date with a fixed location (DB-084).** From the state left by step 21, tap **Live date**,
    then **Set fixed**. **Expected:** the status line reads "Fixed location: … (live date)" — not
    "Fixed: <a date> @ …" — and the date button shows today with "(live)". Now enter a far-southern
    location (Sydney, `-33.87` / `151.21`) and Set fixed again: sunrise/sunset on the curve jump to
    Sydney's, and in northern-hemisphere summer the daylight window becomes the SHORT one, which is
    only possible if today's date is still in play. Pinning a date as well (step 21) and clearing the
    coordinate fields must still give the date-only case, so all three combinations are reachable.

## 8. Contexts (task43 + prof762–768)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

22. Add a **per-app** rule (grant usage access when prompted) targeting a saved profile; switch to that
    app. **Expected:** the profile loads (a teal context flash); the Dashboard shows the active context.
23. Add an **Only while plugged in** rule; plug/unplug. **Expected:** the rule applies on the plug change.
    - **Charge limit (#139, DD-025).** With the charger in and the rule active, run
      `adb shell dumpsys battery set status 4` (not charging), then `adb shell dumpsys battery reset`.
      **Expected:** the rule stays active and Live Debug shows no context change. On a phone with a real
      charge limit, at the limit, `adb shell dumpsys battery` shows `status: 4` (or 3) with `AC powered`
      or `USB powered` `true`, and the rule stays active. If both read `false` at the limit, that
      device's limit reports the charger as disconnected and no fix here can help: record it, don't
      work around it.
    - **Prompt switch on plug-in (D-132).** With a higher-priority charging rule and a lower-priority
      battery rule both matching (e.g. "Charging" P81 on-power vs "Low battery" P80 ≤30%), at low battery
      plug the charger in (screen can be off). **Expected:** it switches to the charging rule **immediately**,
      not after the next battery % tick (the plug event bypasses the 30 s battery cooldown).
24. **[opt]** Add a **Wi-Fi/SSID** or **location** rule. **Expected:** applies on connect / on entering
    the radius (location rules only run when configured — battery gate).
    - **No-Location SSID read (D-130).** In the rule editor tap **Use current SSID** with Location
      services **off** and no Shizuku/root grant. **Expected:** the SSID-help dialog appears (explains
      the Location requirement + the Shizuku/root and ADB-DUMP alternatives; **Copy ADB command** copies
      `adb shell pm grant <pkg> android.permission.DUMP`). Then grant DUMP (`adb shell pm grant
      com.tideo.autobrightness[.debug] android.permission.DUMP`), keep Location off, tap **Use current
      SSID** again. **Expected:** the field fills with the connected network name (resolved via in-process
      `dumpsys wifi`). With Shizuku or root instead, the same read succeeds via `cmd wifi status`.
      **Run this on Android 12 or 12L if you have one (DB-074):** both of those paths ran through an
      API-33 call whose `NoSuchMethodError` was swallowed, so they returned nothing at all on API
      31/32 while the Shizuku path kept working. A blank field there, with the grant in place, is
      the regression. Nothing below API 33 is reachable from a JVM test — `:platform`'s lint gate,
      not a fixture, is what stands behind this.
24a. **"Use current location", both callers (DB-057…DB-061).** In a Contexts **location rule** tap
    **Use current location**. **Expected:** a toast reading *"Acquiring location — this can take up
    to 45 seconds…"* with the number present, then the two fields filling plus a coordinates toast,
    or a plain failure toast. **Any crash is a regression** — the toast itself once threw
    `MissingFormatArgumentException` (DB-060); if it happens, `adb logcat -b crash` and look for
    `Toaster.invoke`. Repeat on **Menu → Circadian → Use current location**: same number (one shared
    constant, so a wrong number on either screen means the constant broke), and per DB-059 it may
    fill instantly from a last-known fix under an hour old. Then turn the system Location master
    switch **off** and tap the Contexts one again. **Expected:** a *quick* failure, not a 45-second
    hang (DB-057). **Known cosmetic gap, not a FAIL:** the Contexts screen still promises 45 seconds
    before failing fast, where Circadian says "Location is off…" up front.
24b. **A location rule round-trips, in any locale (DB-051/DB-061).** Save a location rule, reopen it.
    **Expected:** the toggle is still on, the coordinates are shown, and the rules list names the
    circle rather than saying "near location". Repeat with the device language set to one using a
    **comma decimal separator** (e.g. Deutsch). **Expected:** identical — the parse/format pair is
    shared by both screens now. Before the fix, Set silently refused and the rule reopened with the
    toggle off.
24c. **Time rules exit on time; solar offsets (DD-035).** Use a profile different from your baseline
    as the rule's target, with no other rule matching.
    - **Exit at end + 1 min.** Keep the **screen on** for the whole check (Stay awake, or a long
      screen timeout), on the Dashboard, in steady light, and don't touch the phone: turning the screen
      on runs its own evaluation, which would hide a late exit. Add a time rule from now to **2 min
      from now** (e.g. 14:00–14:02 at 14:00). **Expected:** it switches on, stays on through the whole
      14:02 minute, and the active profile flips back to your baseline at **14:03:00** (a teal context
      flash). The old build left it on until some later evaluation (a light change, or a screen-on).
    - **Sunset offset.** With location available, add a rule whose From is **Sunset** and whose
      **Offset (min)** puts it about 3 min from now (e.g. sunset 18:30, now 17:57 → `-30`), To a
      clock time an hour later. **Expected:** the gold preview under the offset shows that time
      (18:00 here), the rule switches on at exactly that minute, and reopening the rule shows the
      offset as `-30`. An offset like `5-` refuses to save with "Offset for Start must be…".
25. Manually load a profile (Profiles). **Expected:** context automation **pauses** (Resume banner);
    screen off→on or Resume re-enables it.
    - **Resume re-evaluates, it does not reset (DA-018).** With a rule currently MATCHING, load a
      *different* profile by hand, then tap **Resume**. **Expected:** the **rule's** profile becomes
      active (its name shows as the active context and the settings screens show its values) — not
      the hand-loaded one, and not "Default".
    - **Resume with NO rule matching falls back in sync.** Make sure nothing matches, hand-load a
      non-default profile, tap **Resume**. **Expected:** that profile stays active — the label and
      the Curve & Brightness / Reactivity screens **agree**. The 1.8.1 bug was the label flipping to
      "Default" while the settings screens still showed the loaded profile.
    - **[opt]** With External control on, `com.tideo.autobrightness.control.CONTEXTS_RESUME` must
      behave exactly like the banner's Resume.

## 9. Charts, wizard, calibration, profiles

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

26. Collect ≥ 9 manual overrides (step 8 repeatedly across lighting), then **Tools → Run wizard**.
    **Expected:** a fitted curve + a verbose diagnostics report; **Apply** updates the curve; the Curve &
    Brightness chart shows the recorded points + suggested line + the live "Now" marker.
27. **Tools → Calibrate power draw** (Airplane Mode on, unplugged). **Expected:** the prep dialog → a
    brightness sweep (~1–2 min) → the **Power Draw chart** fills with the measured curve; "Recalibrate"
    re-runs it. Unplugged/charging and no-current-sensor are handled with a message.
28. Save / overwrite / restore-factory profiles, and reset the settings to defaults; **export** then
    **import** (JSON and a legacy Tasker config). **Expected:** restore and reset ask first, and Cancel
    changes nothing; round-trips faithfully; invalid files show an error card.
29. Enter an out-of-range value on a settings screen and **Apply**. **Expected:** it is **clamped** to a
    safe value on commit (S14 — no unsafe value reaches the engine); critical form errors block Apply.

## 10. Surfaces & soak

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

30. Add the **QS tile** and the **home-screen widget** (Dashboard quick actions). **Expected:** both
    reflect Off/Active/Paused and toggle the service; the widget repaints on state changes. Resize the
    widget to its smallest and back, in light and dark theme: the figure, status and on/off button always
    show whole, and the card follows the theme (DF-052). At two rows and full width, Reset shows too (DF-055).
31. **24 h soak:** leave the service running a full day across doze/charging/locations. **Expected:**
    survives doze (service not killed — exempt from battery optimization if needed, see dontkillmyapp),
    acceptable battery drain, **no ANRs/crashes**, brightness stays sensible.

## 11. Privileged Display toggles [ELEVATED] (D-149–D-152)

E2E auto: `s11_32a` `s11_32c` `s11_34` `s11_36` `s11_39` `s11_39b`; the other rows, with reasons,
are in `e2e/scenarios.toml`.

The toggles are `AabSettings` **profile fields** applied on profile change by
`DisplayTogglesCoordinator` (super-dimming model, idempotent only-on-change); with the service OFF,
Apply writes the device directly (`applyNow`). Debug builds need their own grant
(`… com.tideo.autobrightness.debug …`, D-106).

32. **Each toggle writes + reads back.** Service **OFF** (exercises the direct-write path), on
    **Menu → Privileged → Privileged Display** change one field at a time and **Apply**; confirm the
    device reacts AND the system Settings UI agrees (a wrong key would be silently *created*, not
    rejected — visible agreement is the test):
    - **Night Light** (only shown when Android reports it available) on, temperature slider near 2596 K. **Expected:** screen visibly warms;
      Settings → Display → Night Light shows ON with matching intensity. "Use device temperature"
      (unset) leaves the system's own preference untouched. ⚠️ **Known variance (2026-07-05,
      owner's OnePlus):** OxygenOS ignores `night_display_color_temperature` — the tint is the
      same regardless of the Kelvin value (the switch itself works). Precisely: the service does
      not observe the key, so the write lands in the settings table and the service's state
      diverges (DC-053). Since DC-057, with **Shizuku running**, Tideo detects this after two
      Kelvin changes and then also sets the service directly, so the slider and step 38 should
      work there; without Shizuku the screen shows a red "Start Shizuku" note instead. Run the
      spike below once per OS build before trusting it.

      **DC-057 spike (Night Light ON, system Settings closed, debug build installed):**
      ```sh
      APK=$(adb shell pm path com.tideo.autobrightness.debug | head -1 | cut -d: -f2 | tr -d '\r')
      CLI="CLASSPATH=$APK app_process /system/bin com.tideo.autobrightness.platform.privilege.ColorDisplayCli"
      adb shell "$CLI get"
      adb shell settings put secure night_display_color_temperature 3000
      adb shell "$CLI get"
      adb shell "$CLI set 2700"
      ```
      **Expected:** the first `get` prints a Kelvin (exit 0 — shell can reach the service); the
      second does **not** print 3000 on OxygenOS (the getter tells an ignored key apart — if it
      prints 3000 the automatic detection cannot work there); `set 2700` prints 2700 **and the
      panel visibly warms**. Any "exit 1" or no visible change: the fallback is dead on this build.
    - **Color correction:** Grayscale, then Protanomaly/Deuteranomaly/Tritanomaly. **Expected:** the
      filter matches; Settings → Accessibility → Color correction shows the same mode.
    - **Color inversion** on/off. **Expected:** inverts; the Accessibility toggle agrees.
    - **Always-on display** (only shown when Android reports it available) on/off. **Expected:** AOD appears/disappears on the lock screen.
    - **Stay awake while charging** on, short screen timeout, charger in. **Expected:** the screen
      never sleeps while plugged (AC/USB/wireless/dock); off + unplugged, normal timeout returns.
    - **Disable HDR (experimental, Android 14+)** on → read back
      `user_disabled_hdr_formats=1,2,3,4` and
      `are_user_disabled_hdr_formats_allowed=0`; off → allowed returns `1` and formats clears.
      This writes stored preferences, not Android's Force-SDR service API. Either direction may
      require a reboot, and HDR/display-mode changes may briefly blank the screen (DB-044); steps
      87–88 cover the experimental path that needs none.
32a. **Stay awake writes AOSP's whole mask, and says so when the device holds another
    (DB-065/DB-068/DB-070/DB-077/DB-078).** Start from OFF or this proves nothing — Apply skips a
    write the device does not need: `adb shell settings put global stay_on_while_plugged_in 0`,
    toggle ON, Apply → **Expected: `15`** (`AC|USB|WIRELESS|DOCK`), not 7. OFF + Apply → `0`.
    Then set a mask this app does not write (`… put global stay_on_while_plugged_in 7` — what
    Tideo itself wrote up to v1.9.0, so this is the state every upgrading device is in; `1` also
    works) and reopen the screen. **Expected:** the switch keeps Tideo's stored setting (OFF after
    the step above) *and* a notice appears under it saying Android is set to a charger set this
    app did not write (owner, 2026-10-05: not ON). Now Apply with some *other*
    field changed. **Expected:** the mask stays as you set it — an unrelated Apply must not broaden
    a charger set Tideo did not choose. Finally tap **Use Tideo's setting instead** on that notice.
    **Expected:** the mask becomes Tideo's setting (`0` while OFF, `15` while ON) and the notice
    disappears, with no Apply needed. A notice
    that never appears at `7` is the DB-077 regression; a button that needs Apply is DB-078's.
32b. **HDR: an absent row is a default, a partial row is a preference (DB-045/DB-049).** With both
    rows cleared (`adb shell settings delete global user_disabled_hdr_formats` and
    `… delete global are_user_disabled_hdr_formats_allowed`), open the screen. **Expected:** the
    **switch**, off — an untouched device is canonical off. A preservation notice here is the DB-049
    regression. Now produce a *partial* disabled-format set through **Developer options → Disable
    HDR formats**, ticking one or two formats — **never by writing the row by hand**, which is the
    DB-071 ban and not a preference between two allowed routes. **Expected:** the
    switch is replaced by a custom-preference notice, and applying an unrelated field leaves that
    row untouched instead of broadening it to the full set.
32c. **An unrecognised colour-correction mode is READ-ONLY territory (DB-066/DB-069/DB-071).**
    **Never `settings put` a daltonizer value no AOSP path writes** — that class has black-screened
    an owner device. Read only:
    `adb shell settings get secure accessibility_display_daltonizer` (+ `…_enabled`). Values
    `-1, 0, 11, 12, 13` or unset → **SKIP, nothing to observe**, the expected outcome on
    AOSP-faithful hardware. *Only* if a device reports something else on its own: the chips carry a
    preservation notice, an unrelated Apply leaves both keys untouched, an explicit chip pick still
    writes, and **Use Tideo's setting instead** on the notice writes the mode the chips currently
    show without an Apply (DB-078 — that button is the only way to reach the already-selected chip,
    which at a default profile is Off). Otherwise this behaviour is unit-tested only and an accepted
    unverified residual.
32d. **Unsupported Night Light / AOD fail closed (DB-041…DB-043).** Needs hardware that reports the
    feature unavailable — **BLOCKED on every device to hand**, so expect to skip. Where such a
    device exists: the row is hidden entirely (AOD needs `config_dozeAlwaysOnDisplayAvailable` AND a
    non-empty `config_dozeComponent`), and a profile swap, circadian tick, Apply and panic each
    no-op on that field — no write, no crash, no UI claiming a value it cannot hold.
33. **Profile carried by a context rule — engage AND baseline restore.** Keep the baseline's display
    fields all off/default. Set grayscale (+ Night Light) on Privileged Display, **save as a
    profile**, then restore your baseline values. Add a Contexts rule loading that profile (a time
    window a few minutes out, or a per-app rule); service ON. **Expected:** rule matches → grayscale
    + Night Light engage (context flash, Dashboard shows the context); rule ends → the **baseline
    profile's values** return (restore-to-baseline, not a remembered device pre-state — D-151).
34. **Apply with the service OFF hits the device (applyNow).** Master switch OFF; change any display
    field; Apply. **Expected:** the device changes immediately. Then start the service.
    **Expected:** nothing reverts — the coordinator's seed *adopts* the baseline without writing.
35. **Manual/system changes between swaps stick (only-on-change).** Service ON, no display-carrying
    context active, Tideo's display fields at defaults. Toggle Night Light by hand in the system QS;
    let context swaps happen whose profiles don't differ in display fields. **Expected:** your
    manual state survives — equal swaps write nothing, and the system's own Night Light schedule
    keeps working while Tideo's fields stay default.
36. **No-op below ELEVATED.** Revoke:
    `adb shell pm revoke com.tideo.autobrightness android.permission.WRITE_SECURE_SETTINGS`.
    **Expected:** the Menu's "Privileged" row disappears on the next resume; the screen (if open)
    falls back to the 3-channel grant card; a context swap carrying display fields writes
    **nothing** (device toggles untouched; super dimming also inert — same grant). Re-grant →
    toggles assert again from the next change, no restart needed.
    **Do not expect to reach the write-failed banner this way (DB-072):** returning to the app
    re-probes the tier, so the grant card replaces the toggles before there is an Apply to press.
    The banner needs the grant to die *between* opening the screen and applying — a race that
    cannot be staged by hand, and is unit-tested instead.
37. **D-151 accepted residual (process death mid-override).** With a context-loaded profile holding
    grayscale ON, kill the process: `adb shell am force-stop com.tideo.autobrightness`; let the rule's
    window lapse while the app is dead. **Expected:** grayscale REMAINS on the device — there is
    deliberately no latch or residual sweep (D-151 trade). Start the service again. **Expected:** the
    seed adopts silently (grayscale still on); the next **differing** profile swap or a service stop
    returns the device to the baseline's values. Verify the self-heal happens then — this residual is
    as-designed, not a bug.
38. **Circadian temperature tracking (D-154).** On Privileged Display enable Night Light + **Follow
    circadian scaling**, Apply (baseline), service ON, ideally within ~1 h of local sunset/sunrise.
    **Expected:** within a minute the temperature starts moving with the sun —
    `adb shell settings get secure night_display_color_temperature` drifts toward your slider value
    (warmer) as the evening ramp progresses, and toward the device's maximum (4082 on stock) in
    daylight; in stable indoor light too
    (the ticker is independent of brightness cycles). Change the temperature by hand in system
    settings. **Expected:** it is re-overridden within ~1 min — documented behavior while tracking is
    on (every other display field keeps manual changes). Turn the switch off + Apply. **Expected:**
    the ticker stops and the temperature returns to the profile's static value (the slider; with the
    slider unset it simply stays where the ramp left it); manual changes stick again.
38a. **Extended Night Light range (DD-047…DD-050).** With neither Shizuku running for Tideo nor
    root, open Privileged Display. **Expected:** no "Go beyond temperature limits" row. Start
    Shizuku (or have root), reopen the screen. **Expected:** the row shows under "Follow circadian
    scaling". Turn it on. **Expected:** at once, before Apply, the slider hint reads "Extended range
    686–7308 K". Set about 1000 K (below the device's minimum), Night Light on, Apply.
    **Expected:** the panel is visibly redder
    than at the device's own minimum, and `adb shell settings get secure
    night_display_color_temperature` prints 1000 (`dumpsys color_display` may report a clamped
    value, as #142 saw — not a failure). Turn the row off and Apply. **Expected:** the panel returns
    to the device's minimum (2596 on stock) rather than staying at 1000, and the slider label still
    reads 1000 K (a stored setpoint is kept, clamped only when applied). Turn it back on with
    **Follow circadian scaling**, service ON, in daylight. **Expected:** the key sits near 7308 and
    Night Light switching on is barely visible. Turn Night Light, **Follow circadian scaling** and
    the row off and Apply, then turn all three on together and Apply once (#145, DD-064).
    **Expected:** within about 5 s the key reads 7308, with no second Apply, and no dip to a warmer
    tint before it (DD-090 fixed the one DD-065 saw).
    Stop Shizuku (skip this check on a rooted phone, where root still carries the bridge), reopen
    the screen. **Expected:** the
    row stays visible with the "needs Shizuku" note, and with no Apply (there is nothing to apply)
    the next tick drops the key to the top of the device's range (4082 on stock). Turn **Follow
    circadian scaling** off and Apply. **Expected:** the key lands the device's minimum (2596 on
    stock) and the slider still reads the stored setpoint. On a build that ignores the key (DC-057;
    the owner's OnePlus 13) the panel keeps what the display service last held — 4082 in
    `dumpsys color_display` — until Shizuku returns, as the note says (owner run, 2026-10-08).
38b. **A switch-on from a Night-Light-off profile shows no stale Kelvin (DD-090).** With Shizuku or
    root, hold profile A with Night Light on, **Follow circadian scaling** on and the extended range
    on, and profile B with Night Light off, **Follow circadian scaling** off and a warm setpoint
    (about 1000 K, extended range on). Service ON, in daylight. Load B, then A, by hand from
    Profiles; then do the same switch through a context rule (for example A as the baseline and a
    rule that picks B for an app). **Expected:** each time Night Light comes on at the day
    temperature, possibly a moment after the load, with no red frame first. Then the screen's own
    Apply (DD-091): service OFF, Night Light off with the key at a warm Kelvin; in Privileged
    Display turn Night Light on with a visibly cooler setpoint and Apply. **Expected:** Night Light
    comes on at the new setpoint, with no frame at the old one.
    **With the key-ignoring verdict (DE-001).** On a build that ignores the key (DC-057), first
    give the install the verdict with the app's own probe; a debug install works, so this runs
    before a release: force-stop the app; with Shizuku running and the service OFF, open
    Privileged Display, turn the extended range off, Apply an in-range Kelvin that differs from
    the device's, wait 2 s, Apply a second different one, wait 2 s. `adb shell run-as
    com.tideo.autobrightness.debug cat files/datastore/display_prefs.preferences_pb | grep -ac
    night_light_key_not_honoured` prints 1. Restore A's and B's extended range, service ON, and do
    about five context-rule switches B → A while polling `adb shell pidof
    com.tideo.autobrightness.debug:aab_shell`. **Expected:** Night Light comes on at the day
    temperature about 1 s after each switch, never a 4 s pause or a step at 4082 first, and one
    `:aab_shell` PID stays up across them. Leaving A restores the device Kelvin (DC-056);
    after a Shizuku restart the next switch binds a new helper and still lands the day value (one
    4 s fallback right after it is accepted); a force-stop of Tideo ends the helper.
39. **Panic resets the privileged keys (D-155).** With a profile holding grayscale + inversion +
    Night Light engaged (via context rule or Apply), fire the panic gesture (step 14).
    **Expected:** besides the SOS + max brightness + service stop, ALL display toggles return to
    **defaults** (color back, inversion off, supported Night Light/AOD off, stay-awake off)
    — including a pre-existing residual (repeat after a force-stop mid-override: panic still
    clears it). Re-enable the service. **Expected:** the baseline's display fields re-assert on
    start — panic is an escape hatch, not a permanent opt-out.
39a. **The screen shows the DEVICE, not the stored profile (DB-034).** With Privileged Display open,
    flip Night Light (or color inversion) from the system quick-settings tile, then return to Tideo.
    **Expected:** on resume the toggle shows the device's state, and Apply becomes available because
    the draft now differs from the saved profile — the screen no longer asserts a value the device
    does not hold. **Now flip the SAME toggle back from the tile and return again (DB-039).**
    **Expected:** the screen follows a second time. One external change is not enough to test this:
    the first read-back makes the draft differ from the profile, and the original gate refused every
    change after that, so the feature worked exactly once per screen entry. Now change a toggle
    WITHOUT applying, background the app and return.
    **Expected:** your uncommitted edit survives — a read-back never overwrites a dirty draft. Press
    back: "Discard changes?" appears (DF-023). Discard, flip only the tile and reopen the screen:
    Apply is available, Discard is greyed out (DF-024), and back leaves without asking.
    Finally enable **Follow circadian scaling** + Apply, service ON, and reopen the screen.
    **Expected:** the temperature slider still shows YOUR value, not the ramp's current Kelvin (the
    ticker owns that key while tracking is on; reading it back would freeze one sample).
39b. **Apply does not undo itself, on either path (DB-047/DB-048).** Service **ON**: open Privileged
    Display, flip Night Light (or inversion), **Apply**. **Expected:** the toggle stays where you put
    it and Apply greys out to "Applied". A toggle that flips back a moment later — with Apply becoming
    available again — is the read-back rollback: with the service on, the service writes the device a
    moment later, so a pre-Apply snapshot that stayed mergeable replayed over your change. Repeat
    with the service **OFF** (the direct-write path) to cover both halves.
39c. **Apply writes only what differs (DB-068).** Service OFF. Leave Night Light ON in system
    Settings *and* in the app, then change only stay-awake and Apply. **Expected:** Night Light does
    not blink off/on and nothing you set outside the app is re-asserted — only the changed field is
    written.
39d. **A charger set Tideo did not write survives a profile swap and a service stop (DB-077).**
    Step 32a covers the Apply path; this is the **coordinator** path, which reads the device's
    stay-awake state first and skips the write when the device is *already* on the side being asked
    for — so a mask this app cannot represent (`7`, `1`, …) is left alone instead of being broadened
    to `15`. The transition has to be **OFF → ON while the device already holds a custom mask**; an
    ON → ON swap writes nothing on any build and so proves nothing. Prepare two saved profiles,
    **P-off** (stay-awake OFF) and **P-on** (stay-awake ON). Master switch on, **P-off** active, then
    put the device in the state every pre-v1.9.0 upgrade is in, behind the app's back:
    `adb shell settings put global stay_on_while_plugged_in 7`. Switch to **P-on** and read back
    `adb shell settings get global stay_on_while_plugged_in`. **Expected: `7`** — the device was
    already staying awake, so nothing is written and the owner's charger set survives; **`15` is the
    pre-fix regression.** Control, so that cannot pass vacuously: `… put global
    stay_on_while_plugged_in 0`, switch to **P-off** and back to **P-on**. **Expected: `15`** — a
    device that really is off still gets written, so the skip is conditional and not a dead branch.
    Finally the service-stop path: with **P-on** active set `7` again and turn the **master switch
    off** (baseline restore). **Expected:** the baseline's own stay-awake value decides — a
    stay-awake-ON baseline leaves `7` untouched, a stay-awake-OFF baseline writes `0`; both are
    correct, and what must not happen is `7` → `15`. Untouched on purpose: **Use Tideo's setting
    instead** (DB-078) and panic reset still replace the mask outright, so an unexpected `15` is
    worth blaming on an Apply or a panic before the coordinator.
39e. **A switch goes back to the profile's value and reaches the phone (DF-024).** Service **ON**,
    Night Light off in the profile and applied. Turn Night Light on from the system tile, or with
    `adb shell settings put secure night_display_activated 1` where the phone has none, and reopen
    Privileged Display, which shows it on. Switch it off there. **Expected:** it stays off, also after
    leaving the app and returning, and Apply and Discard are both available. Tap **Apply**.
    **Expected:** the screen loses its tint, and the switch is still off after leaving the app and
    returning. Repeat with the service **OFF**.

## 12. Accessibility — TalkBack & touch targets (D-156)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

The a11y backlog (D-156, units A0–A7) is verified in CI by the `SemanticsAudit`
gate + the `TouchTargetsA11yTest` floor, but semantics tests only *approximate* TalkBack, and Compose's
runtime `minimumInteractiveComponentSize()` expansion is **not observable in Robolectric** — so the two
checks below are **owner-verified on-device** (no emulator/KVM). Turn TalkBack on:
Settings → Accessibility → TalkBack → On (or hold both volume keys). Swipe right/left to move the focus,
double-tap to activate.

40. **Every control announces a meaningful name (TalkBack).** Swipe through, in turn: the Dashboard
    (master switch says "Auto brightness service, switch"; the amber Stale / Override / resume banners
    are **announced automatically** when they appear — don't have to be focused), the Menu rows, and a
    representative settings screen of each kind — a slider screen (Curve/Reactivity), a switch-heavy
    screen (Misc/Super Dimming), Tools, Privileged Display (at ELEVATED), and the Contexts rule editor.
    **Expected:** no control focuses as "unlabeled", "button", or a bare symbol; each slider/switch reads
    its field name; the ⓘ help buttons read "Help: <field>"; section headers are reachable via TalkBack's
    heading navigation (swipe up/down with the rotor on "Headings"); the app-picker checkboxes read their
    app name. The chart screens' graphs read a one-sentence summary (e.g. "Brightness curve graph, …");
    the pager ‹ › read "Previous/Next chart".
41. **Touch targets are reachable (Switch Access / large-finger).** Enable Settings → Accessibility →
    Switch Access (or just verify by touch): the primary tap affordances — nav rows, cards, the ‹ › chart
    arrows, Apply/Discard, the back arrow, and the M3 sliders/switches/checkboxes — are each **≥ 48 dp**
    and comfortably hittable. **Known/accepted residual:** the chart **pager position dots** are small
    (~8–10 dp) *indicators*, not a primary control — page with the 48 dp arrows or a horizontal swipe
    instead (they are excluded from the automated floor by design — `TouchTargetsA11yTest`).

## 13. Automation control — intent surface (D-157)

E2E auto: `s13_42` `s13_43` `s13_45`; the other rows, with reasons, are in `e2e/scenarios.toml`.

Opt-in external control (Tasker / MacroDroid). CI covers the gate + verb routing + the outbound event
contract (`ControlReceiverTest`, `AmbientMonitoringServiceTest`), but end-to-end delivery from a real
automation app and the `SERVICE_ON` background-start behavior are **owner-verified on-device**. Full
reference: [`docs/AUTOMATION.md`](../AUTOMATION.md). Use `adb` (no automation app needed) unless noted.

42. **Off by default ⇒ commands ignored.** With **Tools → Automation control** OFF, send
    `adb shell am broadcast -a com.tideo.autobrightness.control.SERVICE_ON -n com.tideo.autobrightness/.app.control.ControlReceiver`.
    **Expected:** nothing happens (service stays off). Turn the toggle ON, resend. **Expected:** the
    service starts (Dashboard shows it running).
43. **Core verbs route.** With the toggle ON and the service running, send `PAUSE`, then `RESUME`, then
    `REAPPLY`, then `PANIC` (same action namespace/component). **Expected:** pause holds brightness,
    resume re-adapts, reapply recomputes now, panic restores brightness + stops (like the notification
    **Reset**). `SERVICE_TOGGLE`/`SERVICE_OFF` flip/stop the service. Then, with the service turned
    **off** (master switch off, automation toggle still ON), send `RESUME`. **Expected:** nothing
    happens — an external RESUME never overrides the master switch (D-160).
44. **`LOAD_PROFILE` + resume.** Send `LOAD_PROFILE` with `--es name "Night"` (a real saved profile).
    **Expected:** that profile loads and the manual lock latches (Dashboard shows the profile);
    `CONTEXTS_RESUME` clears it and hands control back to context rules. An unknown `name` is a no-op.
44a. **Dropped commands explain themselves at level 8 (DB-035).** Set **Live Debug Info → Log Level**
    to **8 — Context Automation**. With the automation toggle **OFF**, send any verb. **Expected:** a
    flash naming the off toggle — and the command still does nothing (the flash must not weaken the
    gate). Turn the toggle ON, then produce each remaining case: `LOAD_PROFILE` with no `--es name`;
    `LOAD_PROFILE --es name "NoSuchProfile"` (the flash quotes the name back); and `RESUME` with the
    master switch off. **Expected:** one flash each, and a verb that *works* (e.g. `REAPPLY`) flashes
    nothing. Now set the level back to **0** and repeat the toggle-OFF send. **Expected:** silence —
    the default configuration keeps D-157's "no side effect before the opt-in gate".
    Deliberately unreported even at level 8: a mistyped action (refused before anything runs) and a
    command dropped by the one-at-a-time admission gate.
45. **`SERVICE_ON` while not running.** With the service OFF (but the toggle ON), send `SERVICE_ON`.
    **Expected:** it starts. If the device is aggressive about background starts and it does **not**
    start (Dashboard shows *degraded*), exempt Tideo from battery optimization and retry — it should
    then start (documented caveat).
46. **Outbound `STATE_CHANGED` events.** Register for `com.tideo.autobrightness.event.STATE_CHANGED`
    (Tasker *Intent Received*, or `adb shell dumpsys` / a logging receiver). Toggle the service, pause,
    resume, load a profile. **Expected:** an event fires on each change carrying
    `enabled`/`running`/`paused`/`profile`; a final `enabled=false` event fires when the service stops.
    With the Automation-control toggle OFF, **no** events are emitted.

## 14. Edge-to-edge + keyboard insets (D-159)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

`MainActivity` now calls `enableEdgeToEdge()` **app-wide** (plus manifest `adjustResize` and the
Scaffold-level `imePadding()`), which changed how EVERY screen receives system-bar and keyboard
insets on API 31–36. CI cannot see insets — this sweep is the only real gate. Test with **gesture
navigation** first, then repeat the marked items with **3-button navigation** (taller nav bar).

47. **Draft-screen keyboard lift (the D-159 bug itself).** On Curve & Brightness, focus the LAST
    field of the scroll and type. **Expected:** the keyboard opens, the sticky Discard/Apply bar sits
    directly ON TOP of the keyboard (lifted once, not twice), and there is NO keyboard-tall empty gap
    between the last field / bar and the keyboard. Scroll the list while the keyboard is open — the
    content ends at the bar, no dead zone. Repeat on Super Dimming ("Circadian dim spread", the
    original repro field). *(both nav modes)*
48. **Dialog editors unaffected.** Open a Contexts rule editor (Dialog window, D-098) and focus a
    text field. **Expected:** Save/Cancel stay visible above the keyboard exactly as in 1.7.0 —
    the activity-level edge-to-edge change must not alter Dialog insets.
49. **All-screens insets spot-sweep.** Visit Dashboard → Menu → each settings screen → Tools →
    Profiles → About/Guide. **Expected:** no content under the status bar, no bottom controls clipped
    by the nav bar (D-100 class), no newly doubled top/bottom padding anywhere. *(both nav modes)*
50. **Keyboard on non-draft surfaces.** Profiles screen → "Save current as…" name field; Contexts
    SSID field. **Expected:** the focused field stays visible above the keyboard; no pan-jump of the
    whole window (adjustResize + inset dispatch, not legacy ADJUST_PAN).

## 15. Force dark via Shizuku/root (D-172)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

Global `debug.hwui.force_dark` toggle in Tools. Live paths try Shizuku (**running and
authorized**) first, then a root shell; the switch itself always persists.

51. **Toggle applies.** Shizuku running → Tools → "Force dark (Shizuku/root)" → switch ON.
    **Expected:** toast "Applied — fully re-open an app to see it"; status line flips to
    "Currently active on this device."; a fully re-opened light-theme-only app (e.g. Bandcamp)
    renders dark. An app that was already running stays light until swipe-killed and re-opened.
    On a rooted device, repeat with Shizuku stopped — the root fallback (one `su` prompt on
    first use) must behave identically.
52. **Toggle reverts.** Switch OFF, swipe-kill + re-open the same app. **Expected:** light again;
    status "Currently inactive on this device."
53. **No privileged shell** (unrooted, or root denied). Stop Shizuku, re-enter Tools.
    **Expected:** after the probe (~4 s max) the gold "Neither Shizuku nor root is available…"
    line shows; flipping the switch still persists and toasts "Saved — will apply once Shizuku
    or root is available". No crash, no hang.
54. **Reboot re-assert.** Switch ON → reboot → start Shizuku → start the Tideo service (or toggle
    it off/on). **Expected:** `adb shell getprop debug.hwui.force_dark` reads `true` again without
    touching the Tools switch; a re-opened target app is dark.
55. **Opt-out leaves the prop alone.** Switch OFF (opt-out), set the prop by hand
    (`adb shell setprop debug.hwui.force_dark true`), restart the service. **Expected:** the prop
    stays `true` — Tideo never writes it while the opt-in is off.

## 16. Settling after a light change (DC-070)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

56. **A transition finishes after the light stops changing.** In a dark room, service running and
    Live Debug on the Light Sensor card, sample `adb shell settings get system screen_brightness`
    first for a dark baseline, then every ~250 ms while flickering a flashlight at the sensor for
    ~10 s, ending dark, and for 20 s after. **Expected:** brightness keeps falling for a few seconds
    after the flicker stops and holds the dark baseline, not a mid-level; the card's last cycle
    reads `SETTLED` or `APPLIED`, and later 0 lx readings are refused as `DEAD_BAND`. The
    "settling" count moves only on a sensor that goes silent; one that keeps reporting settles on
    its own readings (DD-006).

## 17. Discarding an override (DD-011)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

57. **Discard forgets only that adjustment.** Move the brightness slider with the service running.
    **Expected:** the heads-up reads Discard · Resume · Disable, and Curve & Brightness already
    shows the new blue dot. Tapping Discard resumes auto brightness, returns the notification to
    its normal actions (Reset back), and removes that dot, leaving the others. Repeat with Resume:
    it resumes and the dot stays.

## 18. Bright-light hand-off (DD-070…DD-081)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

Needs direct sunlight or a strong torch held at the sensor: on the default curve the hand-off
lux cannot go below 25 132. Before starting, note the phone's own mode with
`adb shell settings get system screen_brightness_mode` (0 = MANUAL, 1 = Adaptive Brightness). On
**Menu → Hand-off Behavior**, switch **Hand off to Adaptive Brightness** on, keep the lux at the
curve's minimum or set one a little above, and Apply; note the card's "Takes back control below
N lx". Watch Live Debug's Light Sensor card for smoothed lux.

58. **Entry and exit at the band edges.** Service running, take the phone from shade into the
    light, then back. Sample `screen_brightness_mode` about once a second throughout.
    **Expected:** the mode reads 1 only once smoothed lux is above the hand-off lux, the flash
    "Adaptive Brightness on — Tideo handed control to Android" shows once, the notification reads
    "Android is controlling brightness · N lx", and the dashboard status, widget and tile read
    "Android". Between the two levels nothing changes. Once smoothed lux is below the hand-off lux
    × the hand-back level, exactly (the card's "Takes back control below N lx" shows it floored,
    so a reading between N and N + 1 may already count as below), the mode reads 0 again, "Adaptive Brightness off — Tideo is back in control" shows once, and
    Tideo's curve drives brightness again. While handed off, `screen_brightness` moves only with
    the OEM's own Adaptive Brightness, never to Tideo's target.
59. **No override pause in sunlight.** Stay handed off for at least two minutes in changing light
    while the OEM moves brightness. **Expected:** no override heads-up (Discard · Resume ·
    Disable), Live Debug's Hand-off still reads Android, and Curve & Brightness shows no new blue
    dot.
60. **Disable restores the original mode.** Start with the phone's own mode at MANUAL (0), get
    handed off as in step 58, then switch Tideo off on the Dashboard while still in the light.
    **Expected:** `screen_brightness_mode` reads 0, the mode noted before starting, not Tideo's
    1, and no "back in control" flash shows. Repeat starting from Adaptive Brightness on (1):
    after Disable it reads 1.
61. **Display calibration and the HBM readout.** With the DUMP grant
    (`adb shell pm grant com.tideo.autobrightness[.debug] android.permission.DUMP`), root or
    Shizuku, the service on and the screen untouched, tap **Calibrate display** on Hand-off
    Behavior. **Expected:** the screen steps through 13 levels for a few seconds, then
    "Calibrated" and its flash. Handed off in direct sunlight, the dashboard and Live Debug show
    Android's brightness, above 255 when the OEM boosts past its normal maximum (`adb shell
    dumpsys display | grep mScreenBrightness` above `mScreenBrightnessNormalMaximum`), with "High
    Brightness Mode activated" flashed once. Uncalibrated, the readout stops at 255.
    **Ceiling panel** (a Pixel, the POCO F4; battery saver off): the sweep stops rising below the
    top, then jumps to 255 for one more window, about 15 s in all. **Expected:** "Calibrated", and
    `adb shell run-as com.tideo.autobrightness.debug cat files/datastore/display_prefs.preferences_pb | grep -a display_calibration`
    shows a last point `255:` at the dump's `hbmTransitionPoint` plus `display_calibration_hbm`;
    `adb logcat -s TideoCalibration` names the plateau. A plateau the dump does not match fails
    the run and stores no boundary (DE-030).
    **Failures name their cause** (DE-032), on the card's banner and in the flash, and the
    summary line ends `cause <NAME>`: with DUMP revoked
    (`adb shell pm revoke com.tideo.autobrightness.debug android.permission.DUMP`), Shizuku stopped
    and no root, the message asks for DUMP, root or Shizuku; paused under Adaptive Brightness, it
    asks to turn Adaptive Brightness off; with battery saver on, it says the calibration was not
    started, and the screen does not change at all. No other cause mentions DUMP.

## 19. Flash visibility (#161; DE-059, DE-062)

E2E auto: `s19_62` `s19_63` `s19_64`; the other rows, with reasons, are in `e2e/scenarios.toml`.

Live Debug Info → **Flashes** chooses where Tideo's short messages show: **On**, **Off (outside
Tideo)** or **Off (everywhere)**. Setup: set **Live Debug Info → Log level** to **8 — Context
Automation** and switch **Tools → Automation control** off. Any verb sent as in step 42 is then
dropped with the flash "Control command ignored — external control is off" (step 44a). Inside
Tideo the flash is the pill at the foot of the screen, or the overlay while the Accessibility
service (Flashes card → Enable) is on, since the overlay comes first; outside Tideo it is the
overlay, else a plain Android toast. Run steps 62–64 once with the service off and once with it
on, and afterwards put back the Log level, the Flashes choice and Automation control. The service
requests no accessibility events (DE-090), so the overlay over the launcher with it on is the check
that it still draws.

62. **On.** Choose **On**, stay on Live Debug Info and send the verb. **Expected:** the flash.
    Press Home and send it again. **Expected:** the flash over the launcher, as the overlay or a
    toast; before 1.16.0 nothing showed there, because the stopped activity still held the flash
    (DE-059). Repeat the Home half with **Developer options → Don't keep activities** on, so the
    activity is destroyed instead, and switch it off after. **Expected:** the same.
63. **Off (outside Tideo).** Choose **Off (outside Tideo)** and repeat both halves of step 62.
    **Expected:** the flash inside Tideo; nothing over the launcher.
64. **Off (everywhere).** Choose **Off (everywhere)**. **Expected:** "Flashes are off, so debug
    messages will not show." under the Log level. Repeat both halves of step 62. **Expected:**
    nothing in either place.
65. **Overlay status (DE-059).** Switch the service on in Android's Accessibility settings and
    return. **Expected:** the Flashes card's **Status** reads **Enabled**. Switch it off there and
    return. **Expected:** **Off**. A service Android lists but has not bound reads **Listed but
    not running**.
66. **The reporter's scenario (#161).** Choose **Off (outside Tideo)**, leave the phone idle for
    an hour, then use another app while context rules switch profiles. **Expected:** no toast.

## 20. Readouts in PWM-sensitive mode [ELEVATED] (DE-044…DE-046)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

Setup: on **Reactivity**, switch **Use override detection** on. On **Super Dimming**, switch
**Use software dimming (PWM-sensitive)** on, set **PWM threshold** to 40, keep **Software exponent
(PWM)** at 0.8 and Misc's Min brightness at 10, and Apply. On **Profiles**, save this as profile P.
Switch PWM-sensitive and Super dimming both off, **Apply** (Save stores the applied settings), save
that as profile Q, and load P. No context rule may match during the run, since a wake ends a
manual load's lock and a rule could replace P. Work in a dark room, below about 4.4 lx, with the
phone lying still: the light then stays inside the dead band, so a light reading publishes
nothing and every change below comes from the step itself. Leave no unapplied edits on Super
Dimming, since its chart plots the draft.

67. **Two values, two labels (DE-045).** **Expected:** Live Debug Info → Core Metrics reads
    **Hardware (written)** 40 and **Perceived** 10, and
    `adb shell settings get system screen_brightness` reads the stored value of 40: 40 itself
    where the shell shares the app's 0–255 scale, and 40 × 4095 / 255 ≈ 642 where it stores
    0–4095 below the Settings API, as the owner's OnePlus does (DC-025, DE-051). The Dashboard's **PERCEIVED
    BRIGHTNESS**, the notification's brightness and Curve & Brightness's "Perceived brightness"
    line show 10, never 40. Super Dimming's Live super dimming card reads "Dimming level (abs) 51.4
    at 40 hardware brightness". **Fail:** a brightness readout shows 40 as the perceived value, or
    is still labelled "Applied brightness", "Current brightness" or "Target brightness".
68. **The PWM chart's marker sits on its curve (DE-046).** Super Dimming → Dimming curve.
    **Expected:** the legend shows one series, **PWM dim level**, not Tasker's reference, dim
    shell and dim % lines. The red **Now** line stands at brightness 10 and crosses the curve at
    about 51, the card's level; `adb shell settings get secure reduce_bright_colors_level` reads 51,
    and the Dashboard shows "Super dimming 51%". Change the software exponent without applying: the
    curve moves and the line stays at 10, since the chart previews the draft. Discard.
69. **Disengage zeroes the readout, and reapply restores it (DE-044).** Move the system
    brightness slider far enough that Tideo pauses for a manual override. **Expected:**
    `adb shell settings get secure reduce_bright_colors_activated` reads 0, the Dashboard's
    "Super dimming" line is gone, the Live super dimming card reads 0.0 on both dimming lines, and
    the chart has no Now line. 1.15.3 kept the last value here, so this half is the one that
    tells the builds apart. Tap **Discard** on the override notification without moving the phone.
    **Expected:** within a few seconds `reduce_bright_colors_activated` reads 1 again at level 51,
    and the Dashboard line, the card and the Now line come back as in step 68. Turn the screen off
    for 10 s and on again: once the sensor's first reading after the wake arrives, the same
    readout is back.
70. **A profile switch publishes at once (DE-044).** With the light unchanged, load Q by hand on
    Profiles. **Expected:** within a few seconds `reduce_bright_colors_activated` reads 0, the
    Dashboard line and the Now line disappear, the card reads 0.0, and Live Debug's Hardware
    (written) and Perceived both read 10. **Fail:** P's dimming value stays on screen until the
    light changes. Load P again: step 68's readout returns within a few seconds. Tap **Resume
    context automation** afterwards, since a manual load pauses it (step 25).

## 21. Light-refactor follow-ups (DE-052…DE-055)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

What a phone cannot show: the fixed path of DE-052 and DE-054 is a secure-settings write that
returns false, which cannot be staged on a stock phone without the settings surgery step 19c
also rules out, so steps 72 and 73 only check that working writes still read as working. The
refused path is covered by `SecureDimmingControllerTest` and `SecureDisplayControllerTest`.
DE-055 needs a profile file from before 1.14.0, which added DD-030's factory revision, upgraded
in place; it has no step here, and `UserProfileStoreTest` is its evidence.

Setup for 71–73 **[ELEVATED]**: service running, no context rule matching, a dark room, the
phone lying still. On **Misc**, set **Min brightness** to 25 and Apply. On **Super Dimming**,
switch Super dimming on and **Use software dimming (PWM-sensitive)** off, set **Dimming
threshold** to 40, and Apply. Wait until the Dashboard shows "Super dimming N%".

71. **The dimming chart survives a threshold below the minimum (light-refactor follow-up 1).**
    Super Dimming → Dimming curve shows the red **Now** line. Type 4 into **Dimming threshold**
    and do not Apply. **Expected:** the banner "Dimming threshold is below minimum brightness."
    appears and the screen stays open. Only the absence of a crash is checked here; the curve
    for this draft may look empty. Switch **Use software dimming (PWM-sensitive)** on, still
    without applying, so the chart redraws in its PWM mode. **Expected:** still no crash.
    **Fail:** the app closes, as 1.15.3 does at the first edit. Tap **Discard**.
72. **Extra Dim writes still read as landed (DE-052).** Leave the setup applied and the room
    dark. **Expected:** `adb shell settings get secure reduce_bright_colors_activated` reads 1,
    `adb shell settings get secure reduce_bright_colors_level` matches the Live super dimming
    card's level, rounded, and the Dashboard shows the same "Super dimming N%". Light the
    sensor above the threshold (a lamp or a torch). **Expected:** within a few seconds
    `reduce_bright_colors_activated` reads 0 and the Dashboard line is gone. **Fail:** a
    dimming level is on screen while `reduce_bright_colors_activated` reads 0, or dimming never
    engages although the card shows a level (a working write read as refused).
73. **Privileged Display writes still read as landed (DE-054).** Re-run step 32 with the service
    off, and step 38. If Shizuku is running for Tideo, also re-run step 38a, which takes the
    Night Light service route (DC-057). **Expected:** as written there, and no Apply reports a
    failure for a change that system Settings shows as made. **Fail:** a toggle the device shows
    as changed is reported as failed, which is the one new risk this fix brings to a phone.
74. **An untouched built-in keeps the Trust choice after a kept global changes (DE-053)
    [BASIC].** Service running, no context rule matching. On **Reactivity**, switch **Trust
    low-accuracy sensor** off and Apply. On **Profiles**, load **Outdoors**. On **Live Debug
    Info**, set **Log Level** to 5. On **Profiles**, **Save current settings as…** "Outdoors" and
    confirm **Overwrite**. The saved copy now differs from the built-in only in globals: the log
    level and the context lock that the load set. On **Reactivity**, switch **Trust low-accuracy
    sensor** on and Apply, then load **Outdoors** again. **Expected:** Reactivity still shows
    **Trust low-accuracy sensor** on. **Fail:** it is off again, which is 1.15.3's behaviour.
    The Quick Settings choice that DD-031 also keeps is set only by a Tasker import and is on
    no screen, so it is not checked here. Afterwards, set Log Level and Trust back as they were
    and tap **Resume context automation** (step 25).

## 22. Proximity sensor switch (#170, DE-072, DE-076)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

Setup **[BASIC]**: a phone with a proximity sensor (Live Debug shows a **Proximity sensor** card;
it is absent without one), service running, screen on, changing light. No other app may hold the
sensor: in Tasker, disable every profile with a Proximity Sensor state, AAB's prof759 included
(DE-074). `adb shell dumpsys sensorservice` lists active connections by package; the debug build's
is `com.tideo.autobrightness.debug`. An Elliptic Labs ultrasonic sensor, as on #170's POCO, lists
as `Elliptic Proximity`, and there step 76 also lets "Hey Google" work on the unlocked screen
(DF-014).

75. **On by default, Tideo listens.** Live Debug → **Proximity sensor**: **Use the proximity
    sensor** is on. **Expected:** `dumpsys sensorservice` shows Tideo's package on the proximity
    sensor; **Proximity** reads **Far**, and **Near** while you cover the top of the phone (§4).
76. **Off lets the sensor go, across a wake too.** Uncovered, switch it off. **Expected:** within
    a second `dumpsys sensorservice` no longer shows Tideo on the proximity sensor, **Proximity**
    reads **Far** and covering it changes nothing. The flip re-runs Set Initial Brightness
    (DE-076), but on a settled screen that lands on the brightness already shown, so nothing
    visible changes; unit tests carry it. Turn the screen off for 10 s and on. **Expected:**
    still no Tideo connection.
77. **Off while covered catches up.** Switch it on, cover the sensor until **Proximity** reads
    **Near** and **Smoothing α** drops to a tenth, then switch it off still covered. **Expected:**
    **Proximity** reads **Far** at once and brightness reaches the level for the light without
    any change in light. **Fail:** it stays damped until the light next changes.
78. **On again listens again.** Switch it on, uncovered. **Expected:** within a second Tideo is
    back on the proximity sensor in `dumpsys sensorservice`, and covering reads **Near**. Restore
    any Tasker profile disabled in the setup.

## 23. Privileged fast paths (DF-012)

E2E auto: `s23_79`.

Setup **[any tier]**: Shizuku running with Tideo authorised in the Shizuku app.

79. **The Shizuku helper card counts calls.** Live Debug → **Shizuku helper**: note the first
    three lines. Open Tools three times, each time waiting for its force-dark status (the read through
    the helper), then Live Debug again. **Expected:** **Answered** rose by at least three (the
    service may call the helper too), **failed** and **timed out** did not change, **binds** and
    **helper starts** rose by at most one (DE-001 keeps the helper resident) and **Call time**
    shows three numbers in ms. Until a call is answered the times read **—**. For a baseline,
    also record `adb shell dumpsys meminfo <package>:aab_shell` TOTAL PSS.
80. **The experimental switch and its report (DF-015).** Live Debug → **Experimental fast paths**:
    the switch is off, and the helper card reads **Off (default)**. Turn it on, force-stop and
    reopen Tideo: still on; turn it off: the helper card reads **Off**. Tap **Copy report** and
    paste it into a note. **Expected:** the device lines match `getprop` (`ro.product.model`,
    `ro.build.display.id`, `ro.build.version.sdk_full`), the tier and Shizuku line are right, the
    switch reads **off**, and there is no Wi-Fi name, app name, location or rule name. **Report on
    GitHub** offers two choices; each opens the browser at this repository (the forms themselves
    render only once they are on `main`).

Steps 81–84 (DF-017) use the debug build; `<package>` is `com.tideo.autobrightness.debug`,
which must hold WRITE_SECURE_SETTINGS.

81. **Shizuku is offered at ELEVATED (DE-017).** In the Shizuku app, remove Tideo's
    authorisation, then open Privileged Display. **Expected:** a **Shizuku is running** card above
    the toggles. Tap **Use Shizuku** and allow it: the card goes away. Open Tools, then Live Debug:
    **Shizuku helper** counts an answered call. **Fail:** the card stays, or no call is counted.
82. **DUMP in one tap.** `adb shell pm revoke <package> android.permission.DUMP`, remove Tideo's
    authorisation again and switch Location off, staying on Wi-Fi. In a Wi-Fi rule tap **Use
    current Wi-Fi**, then
    **Grant with Shizuku** and allow it. **Expected:** **Granted ✓**, and
    `adb shell dumpsys package <package> | grep DUMP` shows `granted=true`.
83. **Usage access in one tap.** With usage access off, Setup → **Allow with Shizuku**.
    **Expected:** the step reads **Granted ✓** and
    `adb shell cmd appops get <package> GET_USAGE_STATS` prints `allow`.
84. **Battery exemption, straight back, and what it is for.** Open Tools and wait for its
    force-dark status, so the resident helper is up. Under **Battery optimization** switch the
    exemption on, off and on again. **Expected:** each lands within a few seconds and
    `adb shell dumpsys deviceidle whitelist | grep <package>` follows it. Leave Tools, open it again,
    then Live Debug: the helper card's **failed** and **timed out** did not rise. Then, with
    **Allow external control** on and Tideo stopped, `SERVICE_ON` starts the service. Switch the
    exemption off afterwards.
85. **An app rule reacts at once (DF-027).** The service on, usage access granted and Shizuku
    running, make a rule for one app with an obvious profile. With **Experimental fast paths** off, open the app from
    the home screen a few times: the profile follows within 2.5 s. Turn the switch on and repeat.
    **Expected:** it follows within about 1 s, both into and out of the app, also from a
    notification, from Recents, and when that app takes the focus in split screen; a
    picture-in-picture window and the notification shade never change it. **Copy report**
    reads **works**, **the helper**, **agree**, and names no app. Lock and unlock inside the app:
    the profile holds.
86. **The fallback.** Still with step 85's rule and the switch on, stop Shizuku: the rule still
    works, at the old pace, and the report reads **UsageStats polling** once the helper has gone. Start
    Shizuku: within about 30 s the report reads **the helper** after the next app change. Turn the switch
    off: the next report reads **UsageStats polling**, with no screen cycle. Revoking Tideo's access
    in Shizuku is a different case: Shizuku force-stops Tideo, service included (seen on ColorOS 17,
    2026-12-23). Reopen Tideo and start the service: the rule works at the old pace. Remove the rule.
87. **Disable HDR applies at once (DF-029).** Battery saver off (with it on, ColorOS 17 shows no HDR whatever
    the switch says; owner, 2026-12-24), Shizuku running, **Experimental fast paths** on, the service
    off, an HDR video playing in another app, or the first side-by-side photo on
    `https://gregbenzphotography.com/hdr/` in the browser (with HDR one side has brighter, more vivid
    lights; without it both sides look the same; the difference is hard to see at full brightness, so lower it a little). In Privileged Display switch **Disable HDR** on and Apply, then
    return to it. **Expected:** it no longer shows in HDR, without a reboot (the screen may blank
    briefly), and `adb shell dumpsys display | grep -o 'userDisabledHdrTypes[^,}]*'` lists the types. Switch it off and
    Apply: HDR is back. **Copy report** reads **works**, **the helper** and **agree** both times.
    Repeat both ways with the service on, then with **Disable HDR** on, use the panic reset: HDR is back.
88. **The HDR fallback.** With the switch off, or Shizuku stopped, change **Disable HDR**: the ⓘ text says a
    reboot may be needed, the two settings of step 32 change, the video does not, and the report reads
    **the stored setting alone** and **disagree**. Turn the switch and Shizuku back on, then flip the control
    on and off again: the display and the settings agree. On a rooted phone stop Shizuku only for step 89.
89. **Disable HDR as root (DF-041; rooted phone only).** Shizuku stopped or not installed, **Experimental fast
    paths** on, Tideo allowed in the root manager. Repeat step 87. **Expected:** the same, but **Copy report**
    reads **works**, **root** and **agree**. Then deny Tideo in the root manager, force-stop and reopen it, open
    Privileged Display and change the control twice: the report reads **the stored setting alone**, and the
    root manager is asked once, when the screen opens, not at each change.
90. **Usage access and the battery exemption as root (DF-042; rooted phone only).** Shizuku stopped or not
    installed, elevated access granted, usage access off in Android's settings. Open Setup and allow Tideo in the
    root manager. **Expected:** step 5 offers **Allow with root**; tapping it shows **Granted ✓** and Android's
    usage access screen agrees. In Tools → Battery optimization, turn **Exempt Tideo** on and off: Android's own
    battery setting for Tideo follows both times.

## 24. Finer brightness steps (DF-056, DF-065…DF-067)

E2E auto: none; every row, with its reason, is in `e2e/scenarios.toml`.

Setup **[BASIC]**: Android 16 QPR2 or later, service running, changing light, **Live Debug → Brightness scale**
(if shown) on 0–255. Without the **Finer brightness steps** card the phone does not have the call: skip this section.

91. **Off by default, and local to the phone.** **Expected:** **Use finer steps** is off and the card shows no
    status. Turn it on: the status reads **Not tried yet**. Load a profile: the switch stays on.
92. **A phone that refuses (OnePlus 13, DF-032).** With the switch on, change the light twice (the first change still
    goes in whole steps, to learn the panel's maximum), both ending above the minimum. **Expected:** the status reads
    **This phone refused, using whole steps**, with no flicker or dark screen; brightness, a manual override and the
    panic gesture work as before. Switch off and on: **Not tried yet**, then refused again after the light changes.
93. **A phone that accepts (Pixel 8 Pro).** **Min brightness** 1, switch on: first some light, then the dark. **Expected:** from the second
    brightness change the status reads **Working**, **Brightness Writes** shows a decimal such as **1.4 → 1**, and fades
    at the dark end have no visible jump. With **Use override detection** on, Tideo does not pause by itself over ten
    minutes of changing light, and a clear move of the slider does pause it.
94. **Locked during calibration, hidden on the phone's own scale.** While the display calibration runs the switch is
    greyed out. On a phone with the **Brightness scale** card, choosing its reported maximum hides the card, and 0–255
    brings it back.

---

**On completion:** flip the affected `PARITY_CHECKLIST.md` rows to `device-verified`; record any failures
in `../STATE.md` → "Owner queue" for a punch-list session.
