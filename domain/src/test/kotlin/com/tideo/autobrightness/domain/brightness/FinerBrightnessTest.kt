package com.tideo.autobrightness.domain.brightness

import com.tideo.autobrightness.domain.brightness.FinerBrightness.MaximumCheck
import com.tideo.autobrightness.domain.brightness.FinerBrightness.WriteCheck
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FinerBrightnessTest {

    private val pixel = 0.63

    private fun step(from: Double, to: Double, maximum: Double) =
        FinerBrightness.percentFor(to, maximum) - FinerBrightness.percentFor(from, maximum)

    @Test
    fun eachWholeSetting_predictsTheOthers() {
        val readings = mapOf(1 to 0.0, 2 to 13.69, 3 to 19.36)
        for (source in listOf(2, 3)) {
            val maximum = assertNotNull(FinerBrightness.maximumFrom(source, readings.getValue(source)))
            assertEquals(pixel, maximum, 0.0005)
            for ((level, percent) in readings) {
                assertEquals(percent, FinerBrightness.percentFor(level.toDouble(), maximum), 0.01, "$level from $source")
            }
        }
    }

    @Test
    fun theReportersPercentages_landOnTheWholeSettingsThePhoneShowed() {
        val shown = mapOf(2.74 to 1, 5.48 to 1, 8.22 to 1, 10.95 to 2, 6.85 to 1)
        for ((percent, whole) in shown) {
            assertEquals(whole, Math.round(FinerBrightness.levelFor(percent, pixel)).toInt(), "$percent %")
        }
    }

    @Test
    fun stepSizes_matchThePublishedTable() {
        val table = listOf(
            Triple(1.0 to 2.0, 13.69, 10.87),
            Triple(2.0 to 3.0, 5.67, 4.50),
            Triple(5.0 to 6.0, 3.23, 2.57),
            Triple(10.0 to 11.0, 2.22, 1.76),
            Triple(15.0 to 16.0, 1.67, 1.43),
            Triple(25.0 to 26.0, 0.86, 0.97),
            Triple(60.0 to 61.0, 0.32, 0.33),
            Triple(1.0 to 1.1, 4.33, 3.44),
            Triple(1.4 to 1.5, 1.02, 0.81),
            Triple(2.0 to 2.1, 0.67, 0.53),
        )
        for ((range, onPixel, onFullPanel) in table) {
            assertEquals(onPixel, step(range.first, range.second, pixel), 0.01, "$range on the Pixel")
            assertEquals(onFullPanel, step(range.first, range.second, 1.0), 0.01, "$range at maximum 1")
        }
    }

    @Test
    fun percentAndLevel_areInverse() {
        for (maximum in listOf(0.377495, pixel, 1.0)) {
            var level = 1.0
            while (level <= 1.0 + 254.0 * maximum) {
                val back = FinerBrightness.levelFor(FinerBrightness.percentFor(level, maximum), maximum)
                assertEquals(level, back, 1e-3, "level $level at maximum $maximum")
                level += 0.1
            }
        }
    }

    @Test
    fun levelsOutsideThePanel_goToItsEnds() {
        assertEquals(0.0, FinerBrightness.percentFor(0.0, pixel))
        assertEquals(0.0, FinerBrightness.percentFor(1.0, pixel))
        assertEquals(100.0, FinerBrightness.percentFor(200.0, pixel), 1e-3)
        assertTrue(FinerBrightness.percentFor(255.0, pixel) <= 100.0)
        assertEquals(1.0, FinerBrightness.levelFor(-1.0, pixel))
        assertEquals(161.02, FinerBrightness.levelFor(100.0, pixel), 1e-3)
    }

    @Test
    fun maximum_comesOnlyFromAReadingThatCanTell() {
        assertNull(FinerBrightness.maximumFrom(1, 0.0), "level 1 is 0 % on any panel")
        assertNull(FinerBrightness.maximumFrom(1, 8.6), "the OnePlus reads 8.6 % there")
        assertNull(FinerBrightness.maximumFrom(200, 100.0), "at the top only a lower bound is known")
        assertNull(FinerBrightness.maximumFrom(50, 0.0), "a screen that dropped to the minimum")
        assertNull(FinerBrightness.maximumFrom(50, Double.NaN))
        assertNull(FinerBrightness.maximumFrom(200, 20.0), "no panel goes past 1")
        val full = assertNotNull(FinerBrightness.maximumFrom(128, FinerBrightness.percentFor(128.0, 1.0) - 1e-6))
        assertEquals(1.0, full, 1e-3)
        assertTrue(full <= 1.0)
    }

    @Test
    fun restingLevels_areTenthsBelow25_andWholeFromThere() {
        assertEquals(1.4, FinerBrightness.restingLevel(1.43))
        assertEquals(1.5, FinerBrightness.restingLevel(1.45))
        assertEquals(24.9, FinerBrightness.restingLevel(24.94))
        assertEquals(25.0, FinerBrightness.restingLevel(24.96))
        assertEquals(25.0, FinerBrightness.restingLevel(25.4))
        assertEquals(26.0, FinerBrightness.restingLevel(25.5))
    }

    @Test
    fun aWriteThatReadsBack_isKept() {
        assertEquals(WriteCheck.KEPT, FinerBrightness.checkWrite(6.85, 6.85, isSecondTry = false))
        assertEquals(WriteCheck.KEPT, FinerBrightness.checkWrite(6.85, 6.94, isSecondTry = true))
    }

    @Test
    fun aWriteThatReadsBackWrong_isTriedOnceMore_thenFails() {
        for (read in listOf(0.0, 8.6, 6.70, 7.0, Double.NaN)) {
            assertEquals(WriteCheck.WRITE_AGAIN, FinerBrightness.checkWrite(6.85, read, isSecondTry = false), "$read %")
            assertEquals(WriteCheck.FAILED, FinerBrightness.checkWrite(6.85, read, isSecondTry = true), "$read %")
        }
    }

    @Test
    fun aCallThatThrows_isARefusalAtOnce() {
        assertEquals(WriteCheck.REFUSED, FinerBrightness.checkWrite(6.85, null, isSecondTry = false))
        assertEquals(WriteCheck.REFUSED, FinerBrightness.checkWrite(6.85, null, isSecondTry = true))
    }

    private fun checkAfter(
        lastLevel: Double,
        whole: Int,
        maximum: Double = pixel,
        moved: Double? = 0.0,
        previousCheckWasOff: Boolean = false,
    ): MaximumCheck {
        val read = FinerBrightness.percentFor(lastLevel, maximum)
        return FinerBrightness.checkMaximum(lastLevel, maximum, whole, read, moved?.let { read + it }, previousCheckWasOff)
    }

    @Test
    fun aWholeSettingWithinOneLevel_confirmsTheMaximum() {
        assertEquals(MaximumCheck.HOLDS, checkAfter(1.4, whole = 1))
        assertEquals(MaximumCheck.HOLDS, checkAfter(1.6, whole = 1))
        assertEquals(MaximumCheck.HOLDS, checkAfter(40.0, whole = 41, previousCheckWasOff = true))
        assertEquals(MaximumCheck.WORK_OUT_AGAIN, checkAfter(1.5, whole = 3))
    }

    @Test
    fun aLevelAboveThePanel_isComparedWithThePanelsOwnTop() {
        assertEquals(MaximumCheck.HOLDS, checkAfter(200.0, whole = 161))
        assertEquals(MaximumCheck.WORK_OUT_AGAIN, checkAfter(200.0, whole = 145))
    }

    @Test
    fun aMaximumThatDropped_isWorkedOutAgain_andFailsTheSecondTime() {
        val lowered = pixel * 0.9
        val whole = Math.round(FinerBrightness.levelFor(FinerBrightness.percentFor(40.0, pixel), lowered)).toInt()
        assertEquals(36, whole)
        assertEquals(MaximumCheck.WORK_OUT_AGAIN, checkAfter(40.0, whole))
        assertEquals(MaximumCheck.FAILED, checkAfter(40.0, whole, previousCheckWasOff = true))

        val again = assertNotNull(FinerBrightness.maximumFrom(40, FinerBrightness.percentFor(40.0, lowered)))
        assertEquals(lowered, again, 1e-6)
        assertEquals(MaximumCheck.HOLDS, checkAfter(40.0, whole = 40, maximum = again, previousCheckWasOff = true))
    }

    @Test
    fun aSliderThatMoved_saysNothingAboutTheMaximum() {
        assertEquals(MaximumCheck.NOT_JUDGED, checkAfter(40.0, whole = 80, moved = 12.0))
        assertEquals(MaximumCheck.NOT_JUDGED, checkAfter(40.0, whole = 80, moved = -0.2, previousCheckWasOff = true))
    }

    private fun userMove(lastLevel: Double, whole: Int, currentPercent: Double?) = FinerBrightness.isUserMove(
        lastLevel, pixel, whole, FinerBrightness.percentFor(lastLevel, pixel), currentPercent,
    )

    @Test
    fun aMoveOfMoreThanOneLevel_isTheUsers() {
        assertTrue(userMove(1.4, whole = 4, currentPercent = FinerBrightness.percentFor(4.0, pixel)))
        assertTrue(userMove(2.4, whole = 1, currentPercent = 0.0), "1.4 levels down")
        assertTrue(userMove(1.5, whole = 3, currentPercent = FinerBrightness.percentFor(3.0, pixel)), "1.5 levels up")
        assertTrue(userMove(40.0, whole = 20, currentPercent = FinerBrightness.percentFor(20.0, pixel)))
    }

    @Test
    fun aMoveOfOneLevel_isMissed_asItIsWithWholeSteps() {
        assertFalse(userMove(1.4, whole = 2, currentPercent = FinerBrightness.percentFor(2.0, pixel)))
    }

    @Test
    fun androidsLateSync_isNotTheUser() {
        for (tenth in 10..250) {
            val level = tenth / 10.0
            val whole = Math.round(level).toInt()
            assertFalse(userMove(level, whole, FinerBrightness.percentFor(whole.toDouble(), pixel)), "level $level")
        }
    }

    @Test
    fun aWholeSettingThatLagsBehindAFade_isNotTheUser() {
        assertFalse(userMove(25.0, whole = 18, currentPercent = FinerBrightness.percentFor(25.0, pixel)))
    }

    @Test
    fun aMaximumThatDropped_isNotTheUser() {
        val shifted = FinerBrightness.percentFor(10.0, pixel * 0.9)
        assertTrue(shifted - FinerBrightness.percentFor(10.0, pixel) > FinerBrightness.USER_MOVE_POINTS)
        assertFalse(userMove(10.0, whole = 10, currentPercent = shifted))
    }

    @Test
    fun aLevelAboveThePanel_isNotTheUser() {
        assertFalse(userMove(200.0, whole = 161, currentPercent = 100.0))
        val cooled = FinerBrightness.percentFor(1.0 + 254.0 * pixel, 0.70)
        assertTrue(100.0 - cooled > FinerBrightness.USER_MOVE_POINTS)
        assertFalse(userMove(200.0, whole = 161, currentPercent = cooled), "the panel's maximum rose, nobody moved")
        assertTrue(userMove(200.0, whole = 120, currentPercent = FinerBrightness.percentFor(120.0, pixel)))
    }

    @Test
    fun theSliderHasToMoveByMoreThanOnePoint() {
        val read = FinerBrightness.percentFor(40.0, pixel)
        assertFalse(userMove(40.0, whole = 38, currentPercent = read - 0.9))
        assertTrue(userMove(40.0, whole = 38, currentPercent = read - 1.1))
    }

    @Test
    fun anUnreadableSlider_confirmsNothing_andLeavesTodaysRule() {
        for (unreadable in listOf(null, Double.NaN)) {
            assertEquals(MaximumCheck.NOT_JUDGED, checkAfter(40.0, whole = 40, moved = unreadable))
            assertTrue(userMove(40.0, whole = 20, currentPercent = unreadable))
            assertFalse(userMove(40.0, whole = 41, currentPercent = unreadable))
            assertFalse(userMove(200.0, whole = 161, currentPercent = unreadable))
        }
    }

    private val engine = BrightnessEngine()

    private fun input(lux: Double, curve: BrightnessCurveConfig, manual: Int? = null) = BrightnessPolicyInput(
        lux = lux, time = TimeContext(secondsOfDay = 12 * 3600.0), curve = curve,
        overrides = BrightnessOverrides(manualBrightness = manual),
    )

    @Test
    fun exactBrightness_roundsToTheTarget_andStaysInTheUsersRange() {
        val base = BrightnessCurveConfig(minBrightness = 1, maxBrightness = 200)
        val curves = listOf(base, base.copy(scalingUse = false, scale = 1.07, offset = -0.35), base.copy(minBrightness = 10))
        for (curve in curves) {
            var lux = 0.0
            while (lux < 60_000.0) {
                val out = engine.evaluate(input(lux, curve))
                assertEquals(out.targetBrightness.toLong(), Math.round(out.exactBrightness), "lux $lux")
                assertTrue(out.exactBrightness in curve.minBrightness.toDouble()..curve.maxBrightness.toDouble())
                lux = lux * 1.03 + 0.01
            }
        }
    }

    @Test
    fun exactBrightness_keepsTheFraction() {
        val curve = BrightnessCurveConfig(minBrightness = 1, scalingUse = false)
        val out = engine.evaluate(input(0.08, curve))
        assertEquals(1, out.targetBrightness)
        assertEquals(5.0 * Math.sqrt(0.08), out.exactBrightness, 1e-9)
    }

    @Test
    fun exactBrightness_followsAManualLevel_andSurvivesACurveWithoutAValue() {
        val curve = BrightnessCurveConfig(minBrightness = 5)
        assertEquals(42.0, engine.evaluate(input(100.0, curve, manual = 42)).exactBrightness)
        val broken = engine.evaluate(input(100.0, curve.copy(scalingUse = false, scale = Double.NaN)))
        assertEquals(5, broken.targetBrightness)
        assertEquals(5.0, broken.exactBrightness)
    }
}
