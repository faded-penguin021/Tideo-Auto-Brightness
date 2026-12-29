# Privilege tiers & grant channels (S12.9c #9)

Source of truth: `platform/.../privilege/PrivilegeManager.kt` (+ `ShizukuGrantGateway`). Mirrors Tasker
`task378 _DetectPrivilege`. **Docs only — S14 acts on any change.**

## Tiers (`enum Tier { NONE, BASIC, ELEVATED }`)

Detection is a first-hit probe (`AndroidPrivilegeManager.detectTier`), highest-first, re-run on
`refresh()` each cycle so a post-start grant is picked up:

| Tier | Preflight | Grants | Capability |
|---|---|---|---|
| **ELEVATED** | `checkSelfPermission(WRITE_SECURE_SETTINGS) == GRANTED` | one-time `pm grant` (ADB / Shizuku / root) | Full core pipeline **+ super dimming** (secure `reduce_bright_colors` via `Settings.Secure`) **+ the Privileged Display profile toggles** (D-149/D-151/D-152/DB-044: supported Night Light/AOD, daltonizer/inversion, stay-awake-charging, and experimental HDR disabling on Android 14+). |
| **BASIC** | `Settings.System.canWrite(context)` | user toggle on the "Modify system settings" screen | Full core pipeline (read sensor → curve → write `Settings.System` brightness + animation). No super dimming. |
| **NONE** | neither | — | Degraded: UI + onboarding only; brightness writes throw `SecurityException` and are swallowed (G1-F1), so the app never crashes unprivileged. |

`Tier` is ordered (`ELEVATED > BASIC > NONE`); gates compare with `>=`. The tier is published as a
`StateFlow<Tier>` so onboarding/Dashboard react live.

## ELEVATED grant channels

`WRITE_SECURE_SETTINGS` is `signature|privileged` and cannot be requested at runtime; it must be
*granted* through one of three channels. **For elevation, Shizuku is only a grant channel — the
grant path never holds a runtime binder open for secure writes** (after the grant, super dimming
and the Privileged Display toggles go through `Settings.Secure`/`Global` directly). Shizuku's six
genuine runtime uses (no-Location Wi-Fi SSID via `cmd wifi status`; global force-dark via
`debug.hwui.force_dark`, D-172; Night Light Kelvin via the `color_display` binder on a build
observed to ignore the key, DC-057, while a profile's 686–7308 K extended range is on, and after an
out-of-range write until one lands through it, DD-048/DD-051; the hand-off brightness readout and
display calibration via `dumpsys display`, first tried after the DUMP grant and root and reused while it answers, DD-077; the foreground app pushed from a task-stack listener, behind the
experimental switch, DF-027; "Disable HDR" handed to the display service, behind the same switch, DF-029) are separate optional features, not part of the elevation
path (the count is anchored in AGENTS.md "Architecture" and `scripts/guards/doc-facts.sh`). The third, the
fifth and the sixth reflect on a hidden interface, and do so inside the privileged process, never in the app's own.

**The foreground-app push (DF-027).** `ForegroundTaskWatcher` runs in the helper: any task-stack event
makes it look up the task in front, and it calls back only when the package changed, never for SystemUI.
It listens only while Tideo is subscribed, and Tideo subscribes only with the switch on, an app rule, the
screen on and Usage Access granted. If the helper dies, UsageStats polling resumes at once and the push is
retried after 30 s; a build that lacks the interface is remembered by fingerprint and not asked again.

**Live "Disable HDR" (DF-029).** `AndroidSecureDisplayController` always writes the two HDR settings
directly, then asks `ShizukuHdrLivePath`, which calls `setUserDisabledHdrTypes` and
`setAreUserDisabledHdrTypesAllowed` from the helper or, while Shizuku is not usable, as root through
`app_process` (`HdrFormatsCli`, DF-041). The request returns at once and runs in one
process-wide queue where only the newest counts. Any failure leaves the stored setting for the next reboot; a
build that lacks the interface is remembered by fingerprint and not asked again.

**Root in Shizuku's place.** Every runtime use but the foreground-app push also works as root; the push
would need a root process that stays alive and reports back, for at most 2.5 s gained, so it stays
Shizuku-only (owner, 2026-12-29, DF-041). `RootShell` runs the force-dark, Night Light, HDR and grant commands and
remembers whether root answered; after a refusal "Disable HDR" does not ask again until root answers something else. The Wi-Fi
name and `dumpsys display` keep their own `su` calls, which bound and drain a larger output.

1. **ADB (always offered, the invariant).** `adbGrantInstruction()` returns
   `adb shell pm grant <pkg> android.permission.WRITE_SECURE_SETTINGS`. Requires no companion app and is
   shown regardless of Shizuku state. Tests assert it is always present.
2. **Shizuku** (`ShizukuGrantGateway`). Three-state readiness (`ShizukuAvailability`, S12.9b):
   - `RUNNING` → one-tap "Use Shizuku": request the Shizuku permission, then bind a short-lived user
     service that execs `pm grant`; both steps are time-bounded (D-069, DB-005). No Java reflection
     (owner caution); AIDL `IShizukuUserService`.
   - `INSTALLED_NOT_RUNNING` → "start Shizuku" prompt (PackageManager finds `moe.shizuku.privileged.api`).
   - `NOT_INSTALLED` → Shizuku path hidden; ADB still offered.
3. **Root** (`tryGrantViaRoot()`). `su -c "pm grant …"`; returns success only if the tier actually rises
   to ELEVATED afterward. Best-effort, swallows failure.

After any Shizuku grant request, `refresh()` runs before the result callback so the new tier is
visible immediately.

## Other one-tap Shizuku grants (DF-017)

The same gateway and helper apply three more changes, to Tideo's own package only. Each asks for
Shizuku's authorisation first if it is missing, works only while Shizuku runs (or as root, below), and reports success
only once Android's own state agrees (`PrivilegeManager.isInEffect`):

| Change | Command | Where |
|---|---|---|
| `DUMP` | `pm grant <pkg> android.permission.DUMP` | Contexts' Wi-Fi name help, beside the adb command |
| Usage access | `appops set <pkg> GET_USAGE_STATS allow` | Setup's usage-access step, beside the system screen |
| Battery exemption, and its undo | `cmd deviceidle whitelist +<pkg>` / `-<pkg>` | Tools → Battery optimization, one switch |

**Authorisation alone.** A user elevated over adb or root never meets the grant card, so while Shizuku
runs and Tideo is not authorised, Privileged Display also shows "Use Shizuku" at ELEVATED. It only
asks for the authorisation and grants nothing (DE-017). These are grants, not runtime uses, so the
count of six does not include them.

**The same as root (DF-042).** While Shizuku is not running and root has answered in this process
(`RootShell.granted`), usage access and the battery exemption run the same commands through
`PrivilegeManager.grantViaRoot`, checked by `isInEffect` too. Setup asks root when it opens or resumes, once per process and only at ELEVATED with usage
access missing, so a phone at a lower tier gets no root prompt there. Tools relies on force dark's read, which asks root when the
screen opens without Shizuku; if Shizuku stops while Tools is open, the switch waits until it is reopened. `DUMP` has no root
option: every reader that uses it also reads as root.

## Provenance / invariants

- `task378` first-hit order: WRITE_SECURE → WRITE_SETTINGS → NONE (D-016).
- The Tasker `adbwp` pref MUST NOT be read (D-024); BASIC truth = `canWrite`, ELEVATED truth =
  `checkPermission` — never a stored flag.
- "ADB always offered" is a hard invariant (asserted in `PrivilegeManagerTest`).
