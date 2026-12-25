package com.tideo.autobrightness.app.probe

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import java.util.Locale
import kotlin.math.abs

interface ProbeDisplay {
    fun setting(): Int
    fun putSetting(value: Int)
    fun percent(): Float
    fun setPercent(value: Float)
}

class BrightnessProbe(
    private val display: ProbeDisplay,
    private val pause: suspend (Long) -> Unit,
) {
    suspend fun run(): String {
        val lines = mutableListOf<String>()
        val setting = display.setting()
        val percent = attempt { percent() }
        lines += "Start: setting $setting, ${show(percent)}"
        try {
            lines += "Whole settings (what Tideo writes today):"
            val whole = listOf(1, 2, 3).map { level ->
                val read = attempt {
                    display.putSetting(level)
                    pause(SETTLE_MS)
                    percent()
                }
                lines += "  $level -> ${show(read)}"
                read.getOrNull()
            }
            lines.add(0, probeBetween(whole[0], whole[1], lines))
        } finally {
            withContext(NonCancellable) { lines += restore(setting, percent.getOrNull()) }
        }
        return lines.joinToString("\n")
    }

    private suspend fun probeBetween(first: Float?, second: Float?, lines: MutableList<String>): String {
        if (first == null || second == null) return "RESULT: unclear, the slider position could not be read"
        val gap = second - first
        if (gap < MIN_GAP) return "RESULT: unclear, settings 1 and 2 are only ${number(gap)} % apart"
        lines += "In-between percentages (the new call):"
        val margin = gap / 10
        fun landed(asked: Float, read: Float?) = read != null && abs(read - asked) <= margin
        val hits = STEPS.count { step ->
            val asked = first + gap * step
            val read = attempt {
                display.setPercent(asked)
                pause(SETTLE_MS)
                percent()
            }
            lines += "  ${number(asked)} % -> ${show(read)}, setting ${attempt { display.setting() }.getOrNull()}"
            landed(asked, read.getOrNull())
        }
        pause(HOLD_MS)
        val held = attempt { percent() }
        lines += "Last one after ${HOLD_MS / 1000} s more: ${show(held)}"
        val stayed = landed(first + gap * STEPS.last(), held.getOrNull())
        return when {
            hits == STEPS.size && stayed -> "RESULT: works, all $hits in-between levels held"
            hits == 0 && !stayed -> "RESULT: does not work, no in-between level was reached"
            else -> "RESULT: partly, $hits of ${STEPS.size} in-between levels reached, last one held: $stayed"
        }
    }

    private suspend fun restore(setting: Int, percent: Float?): String {
        attempt { display.putSetting(setting) }
        if (percent != null) attempt { display.setPercent(percent) }
        pause(SETTLE_MS)
        if (attempt { display.setting() }.getOrNull() != setting) attempt { display.putSetting(setting) }
        return "Restored: setting ${attempt { display.setting() }.getOrNull()}, ${show(attempt { percent() })}"
    }

    private fun percent(): Float =
        display.percent().also { check(it.isFinite() && it >= 0f) { "invalid reading $it" } }

    private inline fun <T> attempt(block: () -> T): Result<T> =
        runCatching(block).onFailure { if (it is CancellationException) throw it }

    private fun show(read: Result<Float>): String = read.fold(
        { "${number(it)} %" },
        { error -> (error.cause ?: error).let { "${it.javaClass.simpleName}: ${it.message?.lineSequence()?.first()}" } },
    )

    private fun number(value: Float) = String.format(Locale.US, "%.2f", value)

    companion object {
        const val SETTLE_MS = 1_000L
        const val HOLD_MS = 3_000L
        const val MIN_GAP = 1f
        val STEPS = listOf(0.2f, 0.4f, 0.6f, 0.8f, 0.5f)
    }
}
