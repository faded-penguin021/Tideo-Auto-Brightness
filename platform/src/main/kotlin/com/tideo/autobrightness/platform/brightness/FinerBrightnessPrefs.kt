package com.tideo.autobrightness.platform.brightness

import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.conflate
import java.util.UUID

enum class FinerBrightnessStatus { UNTRIED, WORKING, REFUSED, FAILED_FOR_NOW }

data class FinerBrightnessChoice(
    val enabled: Boolean = false,
    val status: FinerBrightnessStatus = FinerBrightnessStatus.UNTRIED,
)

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

    fun changes(): Flow<FinerBrightnessChoice> = callbackFlow {
        fun read() = FinerBrightnessChoice(enabled, status)
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> trySend(read()) }
        prefs.registerOnSharedPreferenceChangeListener(listener)
        trySend(read())
        awaitClose { prefs.unregisterOnSharedPreferenceChangeListener(listener) }
    }.conflate()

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
