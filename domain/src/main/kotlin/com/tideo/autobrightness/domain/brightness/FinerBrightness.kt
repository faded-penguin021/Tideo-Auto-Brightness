package com.tideo.autobrightness.domain.brightness

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.sqrt

/** DF-056: brightness between whole settings, written as a position on Android's slider. `maximum` is the panel's, 0 to 1. */
object FinerBrightness {
    const val WHOLE_STEPS_FROM = 25.0
    const val READ_BACK_TOLERANCE_POINTS = 0.1
    const val USER_MOVE_POINTS = 1.0

    enum class WriteCheck { KEPT, WRITE_AGAIN, FAILED, REFUSED }

    enum class MaximumCheck { HOLDS, NOT_JUDGED, WORK_OUT_AGAIN, FAILED }

    fun restingLevel(level: Double): Double =
        if (level < WHOLE_STEPS_FROM) Math.round(level * 10.0) / 10.0 else Math.round(level).toDouble()

    fun percentFor(level: Double, maximum: Double): Double {
        val share = ((level - 1.0) / LEVEL_SPAN / maximum).coerceIn(0.0, 1.0)
        return (hlg(share) * 100.0).coerceIn(0.0, 100.0)
    }

    fun levelFor(percent: Double, maximum: Double): Double =
        1.0 + inverseHlg((percent / 100.0).coerceIn(0.0, 1.0)) * maximum * LEVEL_SPAN

    fun maximumFrom(wholeLevel: Int, percent: Double): Double? {
        if (wholeLevel < 2 || !(percent > 0.0 && percent < 100.0)) return null
        val maximum = (wholeLevel - 1) / LEVEL_SPAN / inverseHlg(percent / 100.0)
        return if (maximum <= 1.0 + MAXIMUM_ROUNDING) maximum.coerceAtMost(1.0) else null
    }

    fun checkWrite(requestedPercent: Double, readBackPercent: Double?, isSecondTry: Boolean): WriteCheck = when {
        readBackPercent == null -> WriteCheck.REFUSED
        abs(readBackPercent - requestedPercent) <= READ_BACK_TOLERANCE_POINTS -> WriteCheck.KEPT
        isSecondTry -> WriteCheck.FAILED
        else -> WriteCheck.WRITE_AGAIN
    }

    fun checkMaximum(
        lastLevel: Double,
        maximum: Double,
        wholeSetting: Int,
        readBackPercent: Double,
        currentPercent: Double?,
        previousCheckWasOff: Boolean,
    ): MaximumCheck = when {
        !isStill(readBackPercent, currentPercent, READ_BACK_TOLERANCE_POINTS) -> MaximumCheck.NOT_JUDGED
        isWithinOneLevel(wholeSetting, lastLevel, maximum) -> MaximumCheck.HOLDS
        previousCheckWasOff -> MaximumCheck.FAILED
        else -> MaximumCheck.WORK_OUT_AGAIN
    }

    fun isUserMove(
        lastLevel: Double,
        maximum: Double,
        wholeSetting: Int,
        readBackPercent: Double,
        currentPercent: Double?,
    ): Boolean = !isWithinOneLevel(wholeSetting, lastLevel, maximum) &&
        !isStill(readBackPercent, currentPercent, USER_MOVE_POINTS)

    fun reachableLevel(level: Double, maximum: Double): Double = level.coerceIn(1.0, 1.0 + maximum * LEVEL_SPAN)

    private fun isWithinOneLevel(wholeSetting: Int, level: Double, maximum: Double): Boolean =
        abs(wholeSetting - reachableLevel(level, maximum)) <= OverrideRules.DOMAIN_DRIFT_TOLERANCE

    private fun isStill(readBackPercent: Double, currentPercent: Double?, tolerance: Double): Boolean =
        currentPercent != null && abs(currentPercent - readBackPercent) <= tolerance

    private fun hlg(share: Double): Double {
        val scaled = share * 12.0
        return if (scaled <= 1.0) 0.5 * sqrt(scaled) else HLG_A * ln(scaled - HLG_B) + HLG_C
    }

    private fun inverseHlg(position: Double): Double =
        (if (position <= 0.5) 4.0 * position * position else exp((position - HLG_C) / HLG_A) + HLG_B) / 12.0

    private const val LEVEL_SPAN = 254.0
    private const val MAXIMUM_ROUNDING = 0.001
    private const val HLG_A = 0.17883277
    private const val HLG_B = 0.28466892
    private const val HLG_C = 0.55991073
}
