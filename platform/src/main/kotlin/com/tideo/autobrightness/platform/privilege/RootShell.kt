package com.tideo.autobrightness.platform.privilege

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.TimeUnit

object RootShell {
    private const val TIMEOUT_SECONDS = 15L

    internal var exec: (script: String, timeoutSeconds: Long) -> String? = ::su
    internal val answer = MutableStateFlow<Boolean?>(null)

    /** Null until something asks. A failed command never unlearns a root that answered; only [probe] does. */
    val granted: StateFlow<Boolean?> = answer.asStateFlow()

    fun probe(): Boolean = (exec("id", TIMEOUT_SECONDS) != null).also { answer.value = it }

    fun run(script: String, timeoutSeconds: Long = TIMEOUT_SECONDS): String? {
        val out = exec(script, timeoutSeconds)
        if (out != null) answer.value = true else answer.compareAndSet(null, false)
        return out
    }

    fun runClass(context: Context, main: Class<*>, args: String, timeoutSeconds: Long = TIMEOUT_SECONDS): String? =
        run("CLASSPATH=${context.applicationInfo.sourceDir} app_process /system/bin ${main.name} $args", timeoutSeconds)

    // DA-017: stdin is closed so a password prompt ends, and the wait is bounded.
    private fun su(script: String, timeoutSeconds: Long): String? = try {
        val process = Runtime.getRuntime().exec(arrayOf("su", "-c", script))
        process.outputStream.close()
        if (!process.waitFor(timeoutSeconds, TimeUnit.SECONDS)) {
            process.destroyForcibly()
            null
        } else if (process.exitValue() != 0) {
            null
        } else {
            process.inputStream.bufferedReader().use { it.readText() }
        }
    } catch (_: Throwable) {
        null
    }
}
