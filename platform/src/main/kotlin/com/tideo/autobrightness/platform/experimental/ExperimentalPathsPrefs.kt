// DF-003, DF-004: unset follows the default; device-local like DE-065's, so never backed up.
package com.tideo.autobrightness.platform.experimental

import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.conflate

data class ExperimentalPaths(val choice: Boolean? = null) {
    val enabled: Boolean get() = choice ?: ENABLED_BY_DEFAULT

    companion object {
        const val ENABLED_BY_DEFAULT = false
    }
}

class ExperimentalPathsPrefs(context: Context) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun read(): ExperimentalPaths = ExperimentalPaths(
        if (prefs.contains(KEY_ENABLED)) prefs.getBoolean(KEY_ENABLED, false) else null,
    )

    fun choose(enabled: Boolean): ExperimentalPaths {
        prefs.edit().putBoolean(KEY_ENABLED, enabled).apply()
        return read()
    }

    fun changes(): Flow<ExperimentalPaths> = callbackFlow {
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> trySend(read()) }
        prefs.registerOnSharedPreferenceChangeListener(listener)
        trySend(read())
        awaitClose { prefs.unregisterOnSharedPreferenceChangeListener(listener) }
    }.conflate()

    internal companion object {
        const val PREFS_NAME = "experimental_paths"
        const val KEY_ENABLED = "enabled"
    }
}
