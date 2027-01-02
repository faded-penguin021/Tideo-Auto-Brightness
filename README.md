# Tideo Auto Brightness

![Tideo Auto Brightness — the auto brightness that shows its work](docs/banner.png)

[![Build](https://github.com/faded-penguin021/tideo-auto-brightness/actions/workflows/build.yml/badge.svg)](https://github.com/faded-penguin021/tideo-auto-brightness/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/faded-penguin021/tideo-auto-brightness?display_name=tag&sort=semver)](https://github.com/faded-penguin021/tideo-auto-brightness/releases)
[![Downloads (GitHub)](https://img.shields.io/github/downloads/faded-penguin021/tideo-auto-brightness/total?logo=github)](https://github.com/faded-penguin021/tideo-auto-brightness/releases)
[![Stars](https://img.shields.io/github/stars/faded-penguin021/tideo-auto-brightness?logo=github)](https://github.com/faded-penguin021/tideo-auto-brightness/stargazers)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![minSdk](https://img.shields.io/badge/minSdk-31-success)](https://developer.android.com/about/versions/12)
[![Kotlin](https://img.shields.io/badge/Kotlin-Compose-7F52FF?logo=kotlin&logoColor=white)](https://kotlinlang.org)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-support-FF5E5B?logo=kofi&logoColor=white)](https://ko-fi.com/fadedpenguin021)

**A glass-box replacement for Android's adaptive brightness.** You taught Android your brightness
preferences and it is *still* wrong. Tideo replaces the opaque on-device machine learning with deterministic,
inspectable math (more info, see [`MATH_EXPLAINED.md`](MATH_EXPLAINED.md)): a tunable lux-to-brightness curve you can see and shape, smooth animated transitions,
circadian (time-of-day) scaling, per-context overrides, and an optional privileged super dimming
mode that allows the screen to go below the system minimum.

Tideo is a ground-up Kotlin/Compose rebuild of the **[Advanced Auto Brightness][aab]** (AAB) Tasker
project, ported to a native app with exact behavioural parity. The math and
decision logic are golden-tested against a transcription of the original Tasker engine.

> The Tasker project [Advanced Auto Brightness][aab] is the upstream **source of truth**. Feature discussion, bug triage, and most contributions happen there. Please read
> [Contributing](#contributing).

## Features

- **Three-zone perceptual brightness curve** with a live, editable graph (low-light √, mid-range
  ∛-ish, high-light asymptotic tail. The curve is C0-continuous).
- **Automatic curve fitting** when override detection is enabled on the Reactivity screen, adjusting brightness manually pauses the service and logs a data point. After >8 points across varied lighting conditions the wizard suggests a fitted curve.
- **Reactivity control** sets sensor dead zones (dark / dim / bright) that allow balancing jitter with reactivity.
- **Smooth animated transitions** with customization for animation duration and steps.
- **Circadian scaling** shifts the whole curve brighter/dimmer based on local solar events (GPS, manual latitude/longitude or IP-geolocation
  fallback).
- **Super dimming** (requires WRITE_SECURE_SETTINGS) can set brightness below the hardware floor and a PWM-flicker-aware software-dimming mode (locks hardware brightness to a user defined point and dims using Android's Extra Dim functionality).
- **Privileged display toggles** (requires WRITE_SECURE_SETTINGS): Night Light with color
  temperature, grayscale / color correction, color inversion, always-on display, stay-awake while
  charging, and **Disable HDR (experimental)** on Android 14+.
- **Profiles** are stored settings. Tideo ships with five built-in presets.
- **Context automation** can automatically load profiles based on: foreground app, time window, location,
  charging state, Wi-Fi SSID, or day of week, with priority-based conflict resolution.
- **Live Debug scene**: a glass-box that shows relevant inputs and outputs.
- **Emergency recovery**, a safety feature for when the screen is too dark, flip the phone upside-down and shake to force brightness to maximum. It also resets all supported privileged display toggles to their defaults.
- **Automation control (optional, off by default)**: an opt-in broadcast surface so apps like Tasker
  or MacroDroid can turn Tideo on/off, pause, reset, or load a profile, and react to its state
  changes. See **[Automation](docs/AUTOMATION.md)**.


<p align="center">
  <img src="docs/screenshots/dashboard.png" width="300" alt="Tideo Dashboard">
  <br>
  <em>The Dashboard: perceived brightness (86/255), the raw and smoothed ambient lux feeding it, the
  current circadian multiplier (1.15×), the active profile and context, and the master service
  toggle.</em>
</p>

## How it works

- **Three-zone model.** Screen brightness is determined by a C0-continuous piecewise function. Each zone has its own formula and exposed settings. The graph below is live and and shows the curve based on the current setting, the reference, and the recorded overrides.
- **Curve fitting.** With override detection on, your manual overrides become training points; the wizard under Tools fits the three-part function and reports extensive quality metrics.

<p align="center">
  <img src="docs/screenshots/curve.png" width="300" alt="Curve & Brightness editor">
  <br>
  <em>The Curve &amp; Brightness editor: the teal line is the current lux-to-brightness curve, the dashed line is the static reference, and the red cross-hairs mark the live point (after scaling is applied): 416 lux mapping to brightness 86. The fields below are user definied zone scaling factors and zone boundaries.</em>
</p>

- **Event-driven runtime.** The app reacts to state changes (a light change beyond the sensor dead zone or rule-based, e.g. an app switch, a battery change, a location change). The event-driven architecture aims to minimize battery impact. 
- **Context precedence.** When multiple context rules match at once, highest priority wins. If priorities are equal the most specific rule wins.
- **Circadian scaling.** A time-of-day multiplier follows your local sunrise/sunset (GPS, manual latitude/longitude, or IP fallback). 

<p align="center">
  <img src="docs/screenshots/circadian.png" width="300" alt="Circadian scaling editor">
  <br>
  <em>Circadian scaling across the day: the plateau shows the daytime scale, tapering toward dawn and
  dusk (the red line is now and the x-axis is in UTC). The settings below control shape of this graph. The
  location panel can be used to track a certain date and/or location.</em>
</p>

## Install

<p align="center">
  <a href="https://f-droid.org/packages/com.tideo.autobrightness/"><img src="https://f-droid.org/badge/get-it-on.png" alt="Get it on F-Droid" height="80"></a>
</p>

1. **Disable** the system's stock Adaptive/Auto Brightness (Settings → Display).
2. Install from **[F-Droid][fdroid]** (recommended — automatic updates), or grab the APK directly
   from [Releases][releases]. Both are the **same APK**: F-Droid rebuilds each tagged release from
   this repo's source, verifies it byte-for-byte against the published release APK, and distributes
   that binary with its original developer signature (a *reproducible build* — `Binaries:` +
   `AllowedAPKSigningKeys` in the F-Droid recipe). So the two sources are interchangeable: you can
   switch either way, or update from whichever is faster, with no uninstall and no loss of settings.
3. Launch Tideo, complete onboarding (grant notifications + *Modify system settings*), and toggle the **main service** on from the Dashboard.

`minSdk` 31 (Android 12) · `target`/`compile` SDK 36.

<p align="center">
  <img src="docs/screenshots/menu.png" width="300" alt="Tideo settings home">
  <br>
  <em>Once installed and permissions are granted, everything can be accessed from the home Menu.</em>
</p>

## Privilege tiers

Tideo uses two privilege tiers. The core functionalities only require **BASIC** privilege.

| Tier | Permission | Unlocks |
|---|---|---|
| **BASIC** | `WRITE_SETTINGS` (user-grantable, in-app) | Curve, animation, reactivity, circadian, contexts |
| **ELEVATED** | `WRITE_SECURE_SETTINGS` (one-time `pm grant`) | Super dimming (Reduce Bright Colors below the floor) + supported Privileged Display profile toggles (Night Light, color correction/inversion, AOD, stay-awake) |

### Granting ELEVATED privilege 

- **ADB**:

```bash
adb shell pm grant com.tideo.autobrightness android.permission.WRITE_SECURE_SETTINGS
```

- **Shizuku**: start the Shizuku app, then use the one-tap grant in Tideo's onboarding (Elevated step).
- **Root**: Tideo can run the same `pm grant` via `su` from the onboarding screen.

After the grant, Tideo writes the secure setting **directly** (no Shizuku binder needed for dimming).
The grant is detected the next time the screen turns on or when the app is opened.

To find out more about the use of Shizuku in this project, please read [`SHIZUKU_USAGE.md`](SHIZUKU_USAGE.md).

## Troubleshooting

- **Stuck on a black/too-dark screen?** Flip the phone upside-down (charging port up) and shake it. The phone will emit an SOS vibration, force brightness to maximum, and reset supported privileged display toggles to defaults.
- **Service stops adapting after a while.** Aggressive OEM battery management may kill the foreground
  service. Exempt Tideo from battery optimization. Please see [dontkillmyapp.com][dkma] for device-specific
  steps.
- **Super dimming doesn't visibly darken** on some OEMs. A few vendors rename or relocate the `reduce_bright_colors` secure keys. That is not a Tideo bug. Enable
  *Live Debug* (debug level: Super Dimming Info) to see when it's on.
- **A Settings key is not proof that a display feature is supported.** Tideo reproduces Android's
  framework capability gates before exposing or writing Night Light and always-on display. Some
  supported OEM implementations can still ignore Night Light temperature changes.
- **Brightness range looks off.** Tideo writes Android's brightness setting on its documented 0–255 scale by default, whatever the device's `config_screenBrightnessSettingMaximum` says. Where that maximum is not 255, *Live Debug* → *Brightness scale* can switch this phone to its reported range: use it only if Tideo's brightest setting stays very dim or near 0. If your screen is still much brighter or dimmer than the dashboard's value, please open an issue with your device model.
- **Brightness jumps at the dark end.** Android's brightness setting only takes whole steps, and the lowest ones are large: on a Pixel 8 Pro, going from 1 to 2 moves the slider by about 14 %. On Android 16 QPR2 or later, *Live Debug* → *Finer brightness steps* → *Use finer steps* lets Tideo use the levels in between. It is off by default. If you don't see it, your phone doesn't offer this, or *Brightness scale* isn't on 0–255. Some phones, such as a OnePlus 13, refuse it: Tideo then keeps using whole steps and says so there. For the darkest levels, also lower *Min brightness*.
- **Tideo doesn't notice a small move of the brightness slider in the dark.** With *Use override detection* on, Tideo ignores a change of one step of Android's setting, so that rounding doesn't pause it. In the darkest steps that is a visible part of the slider, up to about 15 % on a Pixel 8 Pro, with or without *Finer brightness steps*. Move the slider further and Tideo pauses as usual.
- **"Hey Google" or another wake word stops working while Tideo runs.** Some phones with an ultrasonic proximity sensor, such as a MediaTek POCO ([#170](https://github.com/faded-penguin021/Tideo-Auto-Brightness/issues/170)), turn voice wake-up off while any app listens to that sensor. Turn off *Live Debug* → *Proximity sensor* → *Use the proximity sensor*: Tideo then stops listening to it and keeps using the light sensor. The only cost is that covering the top of the phone no longer slows down brightness changes or guards the panic gesture in a pocket.
- **Context rules not firing.** For per-app rules, grant Usage Access when prompted; for location/Wi-Fi
  rules, grant and enable Location (unless you run Shizuku). Live Debug (set to Context Automation) shows the active context and any priority conflicts. Please note that this requires the Global Flashes to be enabled. 

## Privacy

Tideo is local first and has no analytics, ads, or accounts. It makes **one** outbound network
request, and only as a last resort:

- **IP-geolocation fallback (optional, off by default, HTTPS).** Circadian scaling needs an approximate location to compute local sunrise/sunset. Tideo tries, in order: a fixed latitude/longitude you pin → the device's
  last-known location → a fresh GPS/network fix. Only if *all* of those are unavailable does it fall
  back to a single `GET https://ipwho.is/` (HTTPS), disclosing your public IP to that third party so it
  can estimate your city. The request identifies itself only as `Tideo-Auto-Brightness`, never by
  your phone's model or Android build. **You can turn it off** under
  **Circadian → Date & location → "IP-based location fallback"**, and it is **off until you opt in**. When
  it is off, Tideo never contacts ipwho.is. Automatic acquisition is attempted at most once per day;
  successful approximate coordinates are stored only in the app's on-device preferences so circadian
  state survives a restart. The same opt-in fallback also backs the Circadian **"Use current location"**
  button when no on-device fix is available; each user tap can make one additional request.

Everything else runs entirely on-device.

## Automation (Tasker / MacroDroid)

Tideo can be driven by automation apps through an **opt-in** broadcast surface: commands to turn the
service on/off, pause/resume, reapply, reset, or load a profile, plus outbound state-change events so
your macros can *react* to Tideo. It is **off until you enable it** under
**Tools → Automation control** (there is no password, so any app can send commands while it is on).

**See [`docs/AUTOMATION.md`](docs/AUTOMATION.md)** for the full list of actions, the profile-name
extra, the outbound `STATE_CHANGED` event, and `adb`/Tasker/MacroDroid examples.

## Module layout

A 3-module Gradle build:

- **`:domain`**: pure JVM/Kotlin. All brightness math and decision logic (smoothing, curve mapping,
  thresholds, animation, circadian scale, context resolution). No Android dependencies.
- **`:platform`**: Android library. Real system adapters behind small interfaces: light sensor, brightness writer (the 0–255 setting), secure-dimming writer, tiered privilege manager, brightness-override observer, and battery/Wi-Fi/location/foreground-app readers.
- **`:app`**: Compose Material 3 UI, DataStore settings, the foreground monitoring service, a Quick Settings tile, a home-screen widget, a boot and update receiver, and interactive notification.

## Building

Requires JDK 21+ (`:domain` compiles to Java 21 bytecode, `:app` and `:platform` to 17) and the
Android SDK (`local.properties` with `sdk.dir`, or run `scripts/setup-android-sdk.sh`).

```bash
./gradlew :domain:test              # pure-JVM engine + golden parity tests
./gradlew :platform:test            # Robolectric adapter tests
./gradlew :app:testDebugUnitTest    # app unit + Robolectric tests
./gradlew :app:assembleDebug        # debug APK → app/build/outputs/apk/debug/
./gradlew build                     # everything: all modules, all tests, lint
```

## Project docs

The rebuild is complete. Maintenance is driven by these documents:

- [`AGENTS.md`](AGENTS.md) — the constitution for any coding agent (`CLAUDE.md` points here).
- [`docs/HARNESS_LOCAL.md`](docs/HARNESS_LOCAL.md) — how this repo extends the upstream
  [Agentic Maintenance Harness](https://github.com/faded-penguin021/AMH), and every local delta.
- [`docs/STATE.md`](docs/STATE.md) — current project state and session memory.
- [`docs/RUNBOOK.md`](docs/RUNBOOK.md) — maintenance playbook (change-type guides).
- [`docs/rebuild/PARITY_CHECKLIST.md`](docs/rebuild/PARITY_CHECKLIST.md) — every Tasker artifact tracked
  to a disposition.
- [`docs/LEDGER.md`](docs/LEDGER.md) — permanent append-only
  registry of numbered deviations (D-001…); consult to avoid repeating solved mistakes.
- [`docs/rebuild/DEVICE_TEST_SCRIPT.md`](docs/rebuild/DEVICE_TEST_SCRIPT.md) — the on-device acceptance
  script.
- [`docs/AUTOMATION.md`](docs/AUTOMATION.md) — the external automation (Tasker / MacroDroid) reference.
- [`docs/history/`](docs/history/) — frozen record of the migration (segment briefs, gate findings).

## Contributing

Tideo is the build artifact; the **[Advanced Auto Brightness][aab]** Tasker project is where the
brightness math and feature direction live.

- **App-layer / Android-Kotlin bug fixes are welcome here** as pull requests, e.g. crashes, OEM
  brightness/secure-key quirks, battery-saver kills, Compose/UI leaks, packaging.
- **Translations are welcome here** — the UI is fully localizable. Human translations and
  AI-assisted ones that a fluent speaker reviewed string by string are accepted; unreviewed machine
  translation is not. See `CONTRIBUTING.md` for the policy and how to add a `values-<lang>/strings.xml`.
- **Features and brightness-logic changes go to AAB**: Please open an issue there first.

See [`CONTRIBUTING.md`](CONTRIBUTING.md) and the **Bug report** issue template.

## Credits

- **Tasker** developed by João Dias (AAB was built in Tasker and was ported over into Tideo. Tideo is not affiliated with Tasker).

### Translations 
Many thanks to [Tsuk1ko](https://github.com/Tsuk1ko) for translating the app into Simplified Chinese, and to [alanchan-io](https://github.com/alanchan-io) for the AI-assisted, human-reviewed Traditional Chinese translation!

[![简体中文 (zh-Hans) translation coverage](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Ffaded-penguin021%2FTideo-Auto-Brightness%2Fbadges%2Fzh-Hans.json&label=%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87)](CONTRIBUTING.md#translations-are-welcome-here)
[![繁體中文 (zh-Hant) translation coverage](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Ffaded-penguin021%2FTideo-Auto-Brightness%2Fbadges%2Fzh-Hant.json&label=%E7%B9%81%E9%AB%94%E4%B8%AD%E6%96%87)](CONTRIBUTING.md#translations-are-welcome-here)

Strings that are not translated yet show in English.

## License

[MIT](LICENSE) © 2026 faded-penguin021 (u/v_uurtjevragen on Reddit).

The app ships open-source code and assets: AndroidX, Kotlin and other Apache-2.0 libraries, the MIT
[Shizuku-API](https://github.com/RikkaApps/Shizuku-API) client library (not the Apache-2.0 Shizuku
app, which it only talks to), the IBM Plex fonts (SIL OFL 1.1) and three Material Design icons
(Apache-2.0). Their notices and full license texts are in the app under About → Open-source
licenses, generated at build time from `app/aboutlibraries/` and the Gradle dependency graph.

[aab]: https://github.com/faded-penguin021/AdvancedAutoBrightness
[releases]: https://github.com/faded-penguin021/tideo-auto-brightness/releases
[fdroid]: https://f-droid.org/packages/com.tideo.autobrightness/
[dkma]: https://dontkillmyapp.com
