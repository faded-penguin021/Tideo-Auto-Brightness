# How Tideo uses Shizuku

**You do not need Shizuku to use Tideo.** Every use on this page is optional, and Tideo works
without it.

Shizuku is a separate app. It lets other apps run certain system commands that Android does not
normally allow them to run. Tideo can use it only after you allow Tideo in Shizuku.

Tideo uses Shizuku in two ways:

- **While Tideo runs**, for [six optional features](#six-features-that-use-shizuku-while-tideo-runs).
- **When you tap a button or switch**, to make [a lasting change](#one-tap-changes), such as
  granting Tideo a permission.

## If your phone is rooted

Root can stand in for Shizuku in most places. When Tideo needs it, your root manager asks whether to
allow Tideo.

| Feature | With root and no Shizuku |
|---|---|
| 1. Wi-Fi name without Location | Works |
| 2. Global force dark | Works |
| 3. Night Light temperature | Works |
| 4. Display brightness readout | Works |
| 5. Faster app rules | Needs Shizuku |
| 6. Disable HDR at once | Works |
| The one-time grant | Works: tap **Try root** |
| Usage access | Works: after the one-time grant, tap **Allow with root** in Setup |
| Battery exemption | Works |
| The `DUMP` permission | Needs Shizuku or adb, but with root Tideo does not need it |

To use everything, start Shizuku with root and allow Tideo in it.

## Six features that use Shizuku while Tideo runs

These are the only six places where Tideo uses Shizuku at runtime. Each one works through Shizuku's
privileged process, which has more rights than a normal app.

### 1. Reading the Wi-Fi name without Location

Context rules can depend on the Wi-Fi network you are connected to. With Shizuku, Tideo can read
the network's name (its SSID) *without* the Location permission. It runs `cmd wifi status`. If
Shizuku is not available, Tideo tries root, then the `DUMP` permission.

### 2. Global force dark

Tideo sets the system property `debug.hwui.force_dark`. The secure settings that Tideo can write
by itself do not include it. If Shizuku is not available, Tideo tries root.

### 3. Night Light temperature

Tideo normally stores the temperature in Android's settings. It also sends it to Android's display
service, through Shizuku or else root, in these cases:

- **Your device ignores the setting.** Some devices do, such as those with OxygenOS. Tideo does
  this only once it has seen the device ignore the setting.
- **A profile's "Go beyond temperature limits" option is on.** This option widens the range to
  686–7308 K, whatever the device's own limits are. When it is no longer on, Tideo sends the
  temperature once more, so the display leaves the wider range.

### 4. Display brightness readout

Tideo can show the brightness that Android chose, including values above 255 when High Brightness
Mode boosts the screen. To read it, Tideo runs `dumpsys display`:

- while Android's Adaptive Brightness is in control
- during a display calibration

Shizuku is the last of three ways to do this. Tideo first tries the `DUMP` permission, then root,
then Shizuku. It keeps using the one that answered for as long as it answers.

Only the brightness lines leave Shizuku's process.

### 5. Faster app rules (experimental, off by default)

App rules react to the app in front, the one you are using. Normally Tideo checks which app that
is, so a rule can react up to 2.5 seconds late. With Shizuku, Android reports the change and the
rule reacts at once.

- **What it needs:** **Live Debug → Experimental fast paths** switched on, at least one app rule,
  and usage access.
- **What Tideo receives:** the package name of the app in front (such as `com.android.chrome`),
  and nothing else.
- **Without Shizuku, or if this fails:** Tideo goes back to checking through usage access.

### 6. Disable HDR at once (experimental, off by default)

Normally, a change to **Disable HDR** takes effect after a reboot. With Shizuku, or
else root, Tideo also tells Android's display service, so the change takes effect at once.

- **What it needs:** **Live Debug → Experimental fast paths** switched on.
- **Without Shizuku or root, or if this fails:** a reboot applies the change. Tideo always stores the
  setting itself first.

### The helper process

The first time one of these features uses Shizuku, a small helper process starts. It stays running
until Tideo's own process ends, so the next use does not have to wait for a new one.

## One-tap changes

These controls are separate from the six features above. Each makes one lasting change.

### Use Shizuku: the one-time grant

**Use Shizuku** grants Tideo the `WRITE_SECURE_SETTINGS` permission. You need to do this only once,
and the adb command or root gives the same result.

After that, super dimming and the **Privileged Display** toggles write their settings directly,
without Shizuku. Only Night Light temperature (3) and Disable HDR (6) also go through Shizuku or
root, in the cases described above.

**Already granted the permission over adb or root?** **Privileged Display** still shows
**Use Shizuku** while Shizuku runs. There, it only asks you to allow Tideo in Shizuku.

### Three more controls

These work while Shizuku runs. If you have not allowed Tideo in Shizuku yet, they ask for that
first. When Shizuku is not running, the last two work through root instead, once your root manager
has allowed Tideo.

| Control | Where | What it does |
|---|---|---|
| **Grant with Shizuku** | The Wi-Fi name help | Grants Tideo the `DUMP` permission, which lets it read system diagnostics. |
| **Allow with Shizuku** or **Allow with root** | Setup | Turns on usage access, which app rules need. |
| **Exempt Tideo** | Tools → Battery optimization | Lets automation apps start Tideo in the background. Switching it off takes that back. |
