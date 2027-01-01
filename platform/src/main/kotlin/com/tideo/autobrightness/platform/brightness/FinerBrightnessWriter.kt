// DF-065: picks whole steps or fractions once per cycle, checks each write, and falls back by itself.
package com.tideo.autobrightness.platform.brightness

import com.tideo.autobrightness.domain.brightness.FinerBrightness
import com.tideo.autobrightness.domain.brightness.FinerBrightness.MaximumCheck
import com.tideo.autobrightness.domain.brightness.FinerBrightness.WriteCheck

internal class FinerBrightnessWriter(
    private val prefs: FinerBrightnessPrefs,
    private val slider: BrightnessSlider?,
    private val clock: () -> Long,
) {
    data class Kept(val level: Double, val maximum: Double, val percent: Double) {
        val wholeLevel: Int get() = Math.round(FinerBrightness.reachableLevel(level, maximum)).toInt()
    }

    private var cycleMaximum: Double? = null
    private var lastWriteAt: Long? = null
    private var refusalToConfirm = false
    private var previousCheckWasOff = false
    private var changedTo: Int? = null

    @Volatile
    private var wrongReadingAt: Long? = null

    @Volatile
    private var kept: Kept? = null

    val rewriteDue: Boolean get() = wrongReadingAt != null

    val writesFractions: Boolean get() = cycleMaximum != null

    val fractionIsLast: Boolean get() = kept != null

    fun isInUse(settingMaximum: Int): Boolean = slider != null && settingMaximum == BrightnessScalePrefs.STANDARD_MAX &&
        prefs.enabled && prefs.status.let { it == FinerBrightnessStatus.UNTRIED || it == FinerBrightnessStatus.WORKING }

    fun beginCycle(settingMaximum: Int, wholeSetting: () -> Int?) {
        if (lastWriteAt?.let { clock() - it < ScreenBrightnessController.LATE_SYNC_MS } == true) return
        cycleMaximum = null
        if (!isInUse(settingMaximum)) {
            previousCheckWasOff = false
            return
        }
        val whole = wholeSetting() ?: return
        val percent = percentOrNull()
        kept?.let { last ->
            when (
                FinerBrightness.checkMaximum(last.level, last.maximum, whole, last.percent, percent, previousCheckWasOff)
            ) {
                MaximumCheck.HOLDS -> previousCheckWasOff = false
                MaximumCheck.NOT_JUDGED -> Unit
                MaximumCheck.WORK_OUT_AGAIN -> {
                    previousCheckWasOff = true
                    prefs.maximum = null
                    kept = null
                    return
                }
                MaximumCheck.FAILED -> return fail()
            }
        }
        cycleMaximum = prefs.maximum ?: workOutMaximum(whole, percent)
    }

    private fun workOutMaximum(whole: Int, percent: Double?): Double? {
        if (whole != changedTo || percent == null) return null
        return FinerBrightness.maximumFrom(whole, percent)?.also { prefs.maximum = it }
    }

    fun write(level: Double, settingMaximum: Int): Kept? {
        val maximum = cycleMaximum ?: return null
        if (settingMaximum != BrightnessScalePrefs.STANDARD_MAX) return null
        val percent = FinerBrightness.percentFor(level, maximum)
        var isSecondTry = false
        while (true) {
            val readBack = send(percent)
            when (FinerBrightness.checkWrite(percent, readBack, isSecondTry)) {
                WriteCheck.KEPT -> {
                    lastWriteAt = clock()
                    changedTo = null
                    prefs.status = FinerBrightnessStatus.WORKING
                    return Kept(level, maximum, readBack ?: percent).also { kept = it }
                }
                WriteCheck.WRITE_AGAIN -> isSecondTry = true
                WriteCheck.FAILED -> {
                    fail()
                    wrongReadingAt = clock()
                    return null
                }
                WriteCheck.REFUSED -> {
                    refusalToConfirm = true
                    return null
                }
            }
        }
    }

    fun onWholeWrite(result: BrightnessWriteResult, before: Int?) {
        val now = clock()
        val raw = result.requestedSettingValue
        lastWriteAt = now
        cycleMaximum = null
        val landed = result.status == WriteStatus.ACKNOWLEDGED || result.status == WriteStatus.WRITTEN_UNACKNOWLEDGED
        if (refusalToConfirm && landed) prefs.status = FinerBrightnessStatus.REFUSED
        refusalToConfirm = false
        if (!landed) return
        kept = null
        if (wrongReadingAt?.let { now - it >= ScreenBrightnessController.LATE_SYNC_MS } == true) wrongReadingAt = null
        changedTo = when {
            result.settingsApiMax != BrightnessScalePrefs.STANDARD_MAX || result.readBackSettingValue != raw -> null
            before != null && before != raw -> raw
            else -> changedTo?.takeIf { it == raw }
        }
    }

    fun level(wholeLevel: Int, settingMaximum: Int): Double {
        val maximum = cycleMaximum?.takeIf { settingMaximum == BrightnessScalePrefs.STANDARD_MAX }
            ?: return wholeLevel.toDouble()
        val percent = percentOrNull() ?: return wholeLevel.toDouble()
        kept?.let { if (FinerBrightness.isStill(it.percent, percent, FinerBrightness.READ_BACK_TOLERANCE_POINTS)) return it.level }
        return FinerBrightness.restingLevel(FinerBrightness.levelFor(percent, maximum))
    }

    fun isOwnChange(wholeSetting: Int): Boolean = kept?.let {
        !FinerBrightness.isUserMove(it.level, it.maximum, wholeSetting, it.percent, percentOrNull())
    } ?: false

    fun sendFullBrightness() {
        runCatching { slider?.setPercent(100.0) }
    }

    fun forgetLastWrite() {
        kept = null
        changedTo = null
        wrongReadingAt = null
    }

    private fun fail() {
        cycleMaximum = null
        prefs.maximum = null
        prefs.status = FinerBrightnessStatus.FAILED_FOR_NOW
        previousCheckWasOff = false
    }

    private fun send(percent: Double): Double? {
        runCatching { slider?.setPercent(percent) ?: return null }.onFailure { return null }
        return percentOrNull() ?: Double.NaN
    }

    private fun percentOrNull(): Double? = runCatching { slider?.percent() }.getOrNull()?.takeIf { it >= 0.0 }
}
