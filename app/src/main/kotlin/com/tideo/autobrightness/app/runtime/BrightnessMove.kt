package com.tideo.autobrightness.app.runtime

import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.domain.brightness.BrightnessPolicyOutput
import com.tideo.autobrightness.domain.brightness.FinerBrightness
import com.tideo.autobrightness.platform.brightness.BrightnessWriteResult
import com.tideo.autobrightness.platform.brightness.ScreenBrightnessController
import kotlinx.coroutines.delay

internal class BrightnessMove(val from: Double, val to: Double, private val inFractions: Boolean) {
    suspend fun fade(runner: AnimationRunner, steps: Int, waitMs: Long, detectOverrides: Boolean): AnimationOutcome =
        if (inFractions) {
            runner.animateExact(from, to, steps, waitMs, detectOverrides)
        } else {
            runner.animate(from.toInt(), to.toInt(), steps, waitMs, detectOverrides)
        }

    fun fellBack(brightness: ScreenBrightnessController): Boolean = inFractions && !brightness.writesFractions

    fun wholeGoal(lastWrite: BrightnessWriteResult?): Int =
        lastWrite?.takeIf { inFractions && it.exactLevel == to }?.acknowledgedDomain ?: Math.round(to).toInt()
}

internal fun ScreenBrightnessController.planMove(
    wholeTarget: Int,
    output: BrightnessPolicyOutput,
    settings: AabSettings,
): BrightnessMove {
    val inFractions = writesFractions
    if (!inFractions) return BrightnessMove(read().toDouble(), wholeTarget.toDouble(), inFractions = false)
    val goal = FinerBrightness.restingLevel(output.exactBrightness)
    val floored = if (settings.pwmSensitive) goal.coerceAtLeast(settings.dimmingThreshold.toDouble()) else goal
    return BrightnessMove(readExact(), floored, inFractions = true)
}

internal suspend fun ScreenBrightnessController.settleOnWhole(target: Int): BrightnessWriteResult {
    if (rewriteDue) delay(ScreenBrightnessController.LATE_SYNC_MS)
    return writeWhole(target)
}
