package com.tideo.autobrightness.platform.experimental

import android.content.Context
import android.os.Build

open class ExperimentalVerdict(context: Context, private val key: String, build: String = Build.FINGERPRINT) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val prefix = "$PROBE_VERSION|$build|"

    private fun outcome(): String? =
        prefs.getString(key, null)?.takeIf { it.startsWith(prefix) }?.removePrefix(prefix)

    fun unsupported(): String? = outcome()?.takeIf { it != WORKS }

    fun works(): Boolean = outcome() == WORKS

    fun markWorks() = store(WORKS)

    fun markUnsupported(exception: String) = store(exception)

    private fun store(outcome: String) {
        if (outcome() != outcome) prefs.edit().putString(key, prefix + outcome).apply()
    }

    companion object {
        val PERMANENT = setOf(
            "ClassNotFoundException", "NoSuchMethodException", "NoSuchMethodError", "AbstractMethodError",
            "SecurityException", "IllegalArgumentException",
        )
        private const val PROBE_VERSION = 1
        private const val WORKS = "works"
        internal const val PREFS_NAME = "experimental_verdicts"
    }
}
