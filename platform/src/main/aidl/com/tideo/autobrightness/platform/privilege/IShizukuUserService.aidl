// Shizuku user-service interface (S11). Bound via Shizuku.bindUserService; the implementation
// runs in a process with shell (uid 2000) or root privileges, so it can execute the same
// `pm grant WRITE_SECURE_SETTINGS` the adb instruction documents (D-016/D-024 grant channel only).
package com.tideo.autobrightness.platform.privilege;

import com.tideo.autobrightness.platform.privilege.IForegroundAppCallback;

interface IShizukuUserService {
    // Special transaction id Shizuku invokes when it tears the user service down.
    void destroy() = 16777114;

    // Grants only the package whose Context constructed the user service. No caller-supplied
    // package or command crosses this privileged boundary.
    boolean grantWriteSecureSettings() = 1;

    // Narrow, allowlisted operations. Implementations use argv arrays (never `sh -c`) and bound
    // process lifetime plus stdout/stderr before returning data to the unprivileged app process.
    String wifiStatus() = 2;

    String readForceDark() = 3;

    String setForceDark(boolean enabled) = 4;

    // DC-057: Night Light Kelvin via the color_display binder; -1 on any failure.
    int readNightDisplayTemperature() = 5;

    int setNightDisplayTemperature(int kelvin) = 6;

    // DD-077: only the brightness lines of `dumpsys display`, never the whole dump.
    String displayBrightnessLines() = 7;

    // DF-017: one-tap grants, for the constructing Context's package only, like transaction 1.
    boolean grantDump() = 8;

    boolean allowUsageAccess() = 9;

    boolean setBatteryExemption(boolean exempt) = 10;

    // DF-027: empty once the callback is registered, else the failure's exception class name.
    String watchForegroundApp(IForegroundAppCallback callback) = 11;

    oneway void unwatchForegroundApp(IForegroundAppCallback callback) = 12;

    // DF-029: empty once the display service took it, else the failure's exception class name.
    String setHdrDisabled(boolean disabled) = 13;
}
