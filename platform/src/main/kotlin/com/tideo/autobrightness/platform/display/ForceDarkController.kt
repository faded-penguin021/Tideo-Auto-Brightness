package com.tideo.autobrightness.platform.display

import android.content.Context
import com.tideo.autobrightness.platform.privilege.RootShell
import com.tideo.autobrightness.platform.privilege.ShizukuShell
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Global "force dark" rendering override (D-172): DarQ-style dark-render for apps with no dark theme.
 * Tries Shizuku first (2nd genuine-runtime call, task105), falls back to root. Returns null if unavailable.
 * HWUI reads on app renderer startup, so changes visible after re-launch. Resets on reboot (service re-asserts). */
object ForceDarkController {
    const val PROP = "debug.hwui.force_dark"

    // Rapid toggles can complete out of order (D-143 class). Serialize with fair Mutex for last-wins.
    private val shellMutex = Mutex()

    /** Read property value (null if shell unavailable; unset reads as false). */
    suspend fun read(context: Context): Boolean? =
        exec(context, enabled = null)?.let(::parseForceDarkProp)

    /** Write property, return re-read value as verification (null if shell unavailable). */
    suspend fun apply(context: Context, enabled: Boolean): Boolean? =
        exec(context, enabled)
            ?.let(::parseForceDarkProp)

    /** Shizuku first, root second (the task105 order the Wi-Fi SSID strategies also mirror). */
    private suspend fun exec(context: Context, enabled: Boolean?): String? = shellMutex.withLock {
        val shizuku = if (enabled == null) {
            ShizukuShell.read(context, ShizukuShell.ReadOperation.FORCE_DARK)
        } else {
            ShizukuShell.setForceDark(context, enabled)
        }
        shizuku ?: rootExec(enabled)
    }

    private suspend fun rootExec(enabled: Boolean?): String? = withContext(Dispatchers.IO) {
        RootShell.run(if (enabled == null) "getprop $PROP" else "setprop $PROP $enabled && getprop $PROP")
    }
}

/** Mirrors Android ParseBool: only lowercase `1`, `y`, `yes`, `on`, `true` enable it; else false. */
internal fun parseForceDarkProp(raw: String): Boolean =
    raw.trim() in setOf("1", "y", "yes", "on", "true")
