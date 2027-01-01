package com.tideo.autobrightness.platform.brightness

import android.content.Context
import android.os.Build
import java.util.UUID

enum class FinerBrightnessStatus { UNTRIED, WORKING, REFUSED, FAILED_FOR_NOW }

class FinerBrightnessPrefs(
    context: Context,
    private val build: String = Build.FINGERPRINT,
    private val process: String = PROCESS,
) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    var enabled: Boolean
        get() = prefs.getBoolean(KEY_ENABLED, false)
        set(value) {
            val edit = prefs.edit().putBoolean(KEY_ENABLED, value)
            if (value && !enabled) edit.remove(KEY_OUTCOME)
            edit.apply()
        }

    var maximum: Double?
        get() = prefs.getString(KEY_MAXIMUM, null)?.takeIf { it.startsWith("$build|") }
            ?.removePrefix("$build|")?.toDoubleOrNull()?.takeIf { it > 0.0 && it <= 1.0 }
        set(value) {
            val edit = prefs.edit()
            if (value == null) edit.remove(KEY_MAXIMUM) else edit.putString(KEY_MAXIMUM, "$build|$value")
            edit.apply()
        }

    var status: FinerBrightnessStatus
        get() {
            val stored = prefs.getString(KEY_OUTCOME, null)
            return FinerBrightnessStatus.entries.find { it.stamped() == stored } ?: FinerBrightnessStatus.UNTRIED
        }
        set(value) {
            if (value != status) prefs.edit().putString(KEY_OUTCOME, value.stamped()).apply()
        }

    private fun FinerBrightnessStatus.stamped(): String =
        "$name|" + if (this == FinerBrightnessStatus.FAILED_FOR_NOW) process else build

    companion object {
        private val PROCESS = UUID.randomUUID().toString()
        internal const val PREFS_NAME = "finer_brightness"
        internal const val KEY_ENABLED = "enabled"
        internal const val KEY_MAXIMUM = "maximum"
        internal const val KEY_OUTCOME = "outcome"
    }
}
