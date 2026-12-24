**Six runtime uses of Shizuku.** Tideo never needs Shizuku: every use below is optional, and
Tideo works without it. Beyond the one-time grant, Shizuku is used at runtime in exactly six
places, each through Shizuku's privileged process, and only once you allow Tideo in Shizuku:

- **No-Location Wi-Fi SSID.** It runs `cmd wifi status`, so Wi-Fi-based context rules can read
  the SSID *without* the Location permission.
- **Global force dark.** It sets the `debug.hwui.force_dark` system property, which isn't
  reachable through secure settings.
- **Night Light temperature.** The temperature is also sent to the display service on devices
  (such as OxygenOS) that ignore the temperature setting, once Tideo has seen the device ignore
  it. It is also sent while a profile's **Go beyond temperature limits** option is on, which
  widens the range to 686–7308 K whatever the device's own limits are, and once more just after
  it, so the display leaves the wider range.
- **Display brightness readout.** It runs `dumpsys display` while Android's Adaptive Brightness
  is in control and during a display calibration, so Tideo can show the brightness Android chose,
  above 255 when High Brightness Mode boosts it. Tideo first tries the DUMP permission, then root,
  then Shizuku, and keeps using whichever answered while it keeps answering. Only the brightness
  lines leave Shizuku's process.
- **The app in front (experimental, off by default).** With **Live Debug → Experimental fast
  paths** on, an app rule and usage access, Android tells the helper when the app in front
  changes, and the helper passes Tideo that app's package name and nothing else. App rules then
  react at once instead of at the next check, up to 2.5 seconds later. Without Shizuku, or if this
  fails, Tideo goes back to checking through usage access.
- **Disable HDR at once (experimental, off by default).** With the same switch on, changing
  **Disable HDR** also tells Android's display service, so it takes effect without a reboot. Tideo
  still stores the setting itself first; without Shizuku, or if this fails, a reboot applies it.

Once one of these has used Shizuku, its small helper process stays running until Tideo's own
process ends, so back-to-back uses do not wait for a new one to start.

**The one-time grant.** "Use Shizuku" grants Tideo the `WRITE_SECURE_SETTINGS` permission once,
as the adb command or root would. After that, super dimming and the Privileged Display toggles
write their settings directly, without Shizuku; only the Night Light temperature and Disable HDR
uses above also go through it. If you granted that permission over adb or root instead, **Privileged Display** shows
"Use Shizuku" while Shizuku runs, and there it only asks you to allow Tideo in Shizuku.

**Other one-tap changes.** While Shizuku runs, three more controls each make one lasting change to
Tideo itself, asking you to allow Tideo in Shizuku first if you have not:

- **Grant with Shizuku**, in the Wi-Fi name help, grants the DUMP permission.
- **Allow with Shizuku**, in Setup, turns on usage access for per-app rules.
- **Exempt Tideo**, the switch in Tools → Battery optimization, lets automation apps start Tideo
  in the background; switching it off takes that back.
