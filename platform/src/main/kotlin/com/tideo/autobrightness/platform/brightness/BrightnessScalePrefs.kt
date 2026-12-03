// DE-065: read on every write, so SharedPreferences; never backed up (#157 on a restore).
package com.tideo.autobrightness.platform.brightness

import android.content.Context
import android.content.res.Resources

class BrightnessScalePrefs(
    context: Context,
    private val deviceMaximum: () -> Int? = ::configSettingMaximum,
) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    val offeredMaximum: Int? by lazy { deviceMaximum()?.takeIf { it > 0 && it != STANDARD_MAX } }

    var useDeviceMaximum: Boolean
        get() = prefs.getBoolean(KEY_USE_DEVICE_MAXIMUM, false)
        set(value) { prefs.edit().putBoolean(KEY_USE_DEVICE_MAXIMUM, value).commit() }

    fun settingsApiMax(): Int = offeredMaximum?.takeIf { useDeviceMaximum } ?: STANDARD_MAX

    companion object {
        const val STANDARD_MAX = 255
        internal const val PREFS_NAME = "brightness_scale"
        internal const val KEY_USE_DEVICE_MAXIMUM = "use_device_maximum"
    }
}

internal fun configSettingMaximum(): Int? {
    val id = Resources.getSystem().getIdentifier("config_screenBrightnessSettingMaximum", "integer", "android")
    return if (id != 0) runCatching { Resources.getSystem().getInteger(id) }.getOrNull() else null
}
