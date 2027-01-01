package com.tideo.autobrightness.app.runtime

import android.content.Context
import android.provider.Settings
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.domain.brightness.FinerBrightness
import com.tideo.autobrightness.platform.brightness.AndroidScreenBrightnessController
import com.tideo.autobrightness.platform.brightness.BrightnessSlider
import com.tideo.autobrightness.platform.brightness.FinerBrightnessPrefs
import com.tideo.autobrightness.platform.brightness.FinerBrightnessStatus
import com.tideo.autobrightness.platform.observe.AndroidBrightnessObserver
import com.tideo.autobrightness.platform.observe.BrightnessObserver
import com.tideo.autobrightness.platform.sensor.LightSample
import com.tideo.autobrightness.platform.sensor.LightSensorSource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import kotlin.math.pow
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
class FinerBrightnessPipelineTest {

    private class FakePhone(private val context: Context, private val scope: CoroutineScope, private val now: () -> Long) :
        BrightnessSlider {
        var panelMaximum = 0.63
        var syncMs = 200L
        var syncSpreadMs = 0L
        var refuses = false
        var dropsToMinimum = false
        var onSetting: (Int) -> Unit = {}
        val sent = mutableListOf<Double>()
        val wholeWrites = mutableListOf<Int>()
        val wholeWriteTimes = mutableListOf<Long>()
        val wholeWriteModes = mutableListOf<Int>()
        val levels = mutableListOf<Double>()
        var lastSentAt = 0L
        var level = 80.0
            set(value) { field = value; levels += value }

        var setting: Int
            get() = Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, -1)
            set(value) {
                val changed = value != setting
                Settings.System.putInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, value)
                if (changed) onSetting(value)
            }

        var mode: Int
            get() = Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, 0)
            set(value) { Settings.System.putInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, value) }

        fun writeSetting(raw: Int): Boolean {
            wholeWrites += raw
            wholeWriteTimes += now()
            wholeWriteModes += mode
            if (raw == setting) return true
            setting = raw
            scope.launch { delay(syncMs); level = FinerBrightness.reachableLevel(raw.toDouble(), panelMaximum) }
            return true
        }

        fun userMovesTo(newLevel: Double) {
            level = newLevel
            setting = Math.round(newLevel).toInt()
        }

        fun forget() {
            sent.clear(); wholeWrites.clear(); wholeWriteTimes.clear(); levels.clear()
        }

        override fun percent(): Double = FinerBrightness.percentFor(level, panelMaximum)

        override fun setPercent(percent: Double) {
            sent += percent
            lastSentAt = now()
            if (refuses) throw SecurityException("Package android does not belong to 10123")
            val stored = if (dropsToMinimum) 1.0 else FinerBrightness.levelFor(percent, panelMaximum)
            level = stored
            val arrival = syncMs + syncSpreadMs * sent.size
            scope.launch { delay(arrival); setting = Math.round(stored).toInt() }
        }
    }

    private class Rig(private val test: TestScope, var settings: AabSettings, androidsObserver: Boolean, startingMode: Int) {
        val scope = CoroutineScope(UnconfinedTestDispatcher(test.testScheduler))
        private val context: Context = ApplicationProvider.getApplicationContext()
        private val now = { 10_000L + test.testScheduler.currentTime }
        private val light = MutableSharedFlow<LightSample>(extraBufferCapacity = 16)
        val external = MutableSharedFlow<Int>(extraBufferCapacity = 64)
        val phone = FakePhone(context, scope, now).apply { userMovesTo(80.0); mode = startingMode }
        val prefs = FinerBrightnessPrefs(context).apply { enabled = true }
        val brightness = AndroidScreenBrightnessController(
            context, rawWrite = phone::writeSetting, finerPrefs = prefs, slider = phone, clock = now,
        )
        val recorded = mutableListOf<Double>()
        val pipeline = BrightnessPipelineController(
            lightSensor = object : LightSensorSource {
                override fun samples(onRegistered: (Boolean) -> Unit, onCallback: (LightSample) -> Unit): Flow<LightSample> =
                    light.onStart { onRegistered(true) }
            },
            brightness = brightness,
            brightnessObserver = if (androidsObserver) AndroidBrightnessObserver(context, brightness) else object : BrightnessObserver {
                override fun externalChanges(): Flow<Int> = external
            },
            settingsProvider = { settings },
            scope = scope,
            clock = now,
            overrideSink = object : OverridePointSink {
                override suspend fun record(lux: Double, brightness: Double) { recorded += brightness }
                override suspend fun discard(lux: Double, brightness: Double) = Unit
            },
        )
        val state: PipelineState get() = pipeline.state.value

        init {
            phone.onSetting = { raw ->
                if (androidsObserver) {
                    context.contentResolver.notifyChange(Settings.System.getUriFor(Settings.System.SCREEN_BRIGHTNESS), null)
                } else if (!brightness.isSelfWrite(raw)) {
                    external.tryEmit(raw)
                }
            }
            pipeline.start()
        }

        fun sleepAndWake() {
            pipeline.onScreenOff()
            pipeline.onScreenOn()
            test.advanceTimeBy(5_000)
        }

        fun lightFor(level: Double) {
            sleepAndWake()
            light.tryEmit(LightSample((level / 10.0).pow(2).toFloat(), 3, 0L, 0))
        }

        fun cycle(level: Double) {
            lightFor(level)
            test.advanceUntilIdle()
        }

        fun cycleInFractions(level: Double) {
            cycle(40.0)
            cycle(level)
            phone.forget()
        }
    }

    private val settings = AabSettings(
        serviceEnabled = true, detectOverrides = true, trustUnreliableSensor = true, scalingEnabled = false,
        minBrightness = 1, zone1End = 1_000, form1A = 10.0,
    )

    private fun pipeline(
        settings: AabSettings = this.settings,
        androidsObserver: Boolean = false,
        startingMode: Int = Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL,
        body: Rig.(TestScope) -> Unit,
    ) = runTest {
        val rig = Rig(this, settings, androidsObserver, startingMode)
        try {
            rig.body(this)
        } finally {
            rig.scope.cancel()
        }
    }

    @Test
    fun theFirstCycleIsInWholeSteps_theSecondInFractions() = pipeline {
        cycle(40.0)
        assertEquals(0, phone.sent.size)
        assertEquals(40, phone.wholeWrites.last())
        phone.forget()
        cycle(1.4)
        assertEquals(1.4, phone.level, 1e-4)
        assertEquals(0, phone.wholeWrites.size)
        assertEquals(1.4, state.lastBrightnessWrite?.exactLevel)
        assertEquals(1, state.lastAppliedBrightness)
        assertEquals(1, state.targetBrightness, "the readouts stay whole")
        assertEquals(FinerBrightnessStatus.WORKING, prefs.status)
    }

    @Test
    fun switchedOff_nothingGoesThroughTheNewCall() = pipeline {
        prefs.enabled = false
        for (level in listOf(40.0, 1.4, 200.0)) cycle(level)
        pipeline.reapply()
        it.launch { pipeline.emergencyStop() }
        it.advanceUntilIdle()
        assertEquals(0, phone.sent.size)
        assertEquals(255, phone.setting)
    }

    @Test
    fun aFadeFromThirtyToOnePointFour_writesNoWholeNumber_andEndsThere() = pipeline {
        cycleInFractions(30.0)
        cycle(1.4)
        assertEquals(0, phone.wholeWrites.size)
        assertEquals(50, phone.sent.size)
        assertTrue(phone.sent.zipWithNext().all { (a, b) -> b < a })
        assertEquals(1.4, phone.level, 1e-4)
        assertEquals(1, phone.setting)
        assertFalse(state.paused)
    }

    @Test
    fun onePointFourToOnePointOne_isWritten() = pipeline {
        cycleInFractions(1.4)
        cycle(1.1)
        assertEquals(1.1, phone.level, 1e-4)
        assertEquals(0, phone.wholeWrites.size)
    }

    @Test
    fun aLevelAboveThePanelsMaximum_isNotWrittenAgainEachCycle() = pipeline {
        cycleInFractions(200.0)
        assertEquals(161, phone.setting)
        repeat(3) { cycle(200.0) }
        assertEquals(0, phone.sent.size + phone.wholeWrites.size)
        assertEquals(161, state.lastAppliedBrightness, "what the panel reached, not what was asked")
        assertFalse(state.paused)
    }

    @Test
    fun theUsersMoveFromOnePointFourToFour_pauses_andKeepsTheDecimal() = pipeline {
        cycleInFractions(1.4)
        phone.userMovesTo(4.3)
        it.advanceUntilIdle()
        assertTrue(state.pausedByOverride)
        assertEquals(listOf(4.3), recorded)
        val diagnostic = assertNotNull(state.overrideDiagnostic)
        assertEquals(4, diagnostic.settled)
        assertEquals(4.3, diagnostic.settledExact)
    }

    @Test
    fun aMoveOfOneLevel_doesNotPause() = pipeline {
        cycleInFractions(1.4)
        phone.userMovesTo(2.0)
        external.tryEmit(2)
        it.advanceUntilIdle()
        assertFalse(state.paused)
        assertEquals(OverrideDisposition.DISMISSED_DRIFT, state.overrideDiagnostic?.disposition)
    }

    @Test
    fun aLateSync_doesNotPause() = pipeline {
        cycleInFractions(30.0)
        phone.syncMs = 1_000
        cycle(1.4)
        assertEquals(1, phone.setting)
        assertFalse(state.paused)
        assertNull(state.overrideDiagnostic, "every echo was recognised before it became an override")
    }

    @Test
    fun aWholeSettingThatLagsBehindAFastFade_doesNotPause() = pipeline {
        cycleInFractions(100.0)
        phone.syncMs = 2_000
        lightFor(25.0)
        it.advanceTimeBy(400)
        assertEquals(25.0, phone.level, 1e-4)
        assertEquals(100, phone.setting)
        external.tryEmit(100)
        it.advanceTimeBy(1_000)
        assertEquals(OverrideDisposition.DISMISSED_DRIFT, state.overrideDiagnostic?.disposition)
        it.advanceUntilIdle()
        assertEquals(25, phone.setting)
        assertFalse(state.paused)
    }

    @Test
    fun aWholeSettingThatLags_doesNotCutTheNextFadeShort() = pipeline {
        cycleInFractions(200.0)
        phone.syncMs = 1_000
        val outcomes = mutableListOf<AnimationOutcome>()
        scope.launch {
            val runner = AnimationRunner(brightness)
            outcomes += runner.animateExact(200.0, 100.0, steps = 20, waitMs = 5, detectOverrides = true)
            outcomes += runner.animateExact(100.0, 25.0, steps = 20, waitMs = 5, detectOverrides = true)
        }
        it.advanceTimeBy(300)
        assertEquals(161, phone.setting, "far outside the second fade")
        assertEquals(25.0, phone.level, 1e-4)
        assertEquals(2, outcomes.filterIsInstance<AnimationOutcome.Completed>().size)
    }

    @Test
    fun theUserHoldingTheSliderDuringAFade_stillStopsIt() = pipeline {
        cycleInFractions(100.0)
        val outcomes = mutableListOf<AnimationOutcome>()
        scope.launch {
            val runner = AnimationRunner(brightness, sleep = { phone.userMovesTo(150.0) })
            outcomes += runner.animateExact(100.0, 25.0, steps = 20, waitMs = 5, detectOverrides = true)
        }
        it.advanceUntilIdle()
        assertEquals(150, (outcomes.single() as AnimationOutcome.Overridden).triggerObserved)
    }

    @Test
    fun aMaximumThatDropsTenPercentAtLevelTen_doesNotPause() = pipeline {
        cycleInFractions(10.0)
        phone.panelMaximum *= 0.9
        phone.setting = 9
        external.tryEmit(9)
        it.advanceUntilIdle()
        assertEquals(OverrideDisposition.DISMISSED_DRIFT, state.overrideDiagnostic?.disposition)
        assertFalse(state.paused)
    }

    @Test
    fun theSwitchChangedMidFade_countsFromTheNextCycle() = pipeline {
        cycleInFractions(30.0)
        lightFor(1.4)
        it.advanceTimeBy(100)
        assertTrue(phone.sent.size in 2..49)
        prefs.enabled = false
        it.advanceUntilIdle()
        assertEquals(50, phone.sent.size)
        assertEquals(1.4, phone.level, 1e-4)
        assertEquals(0, phone.wholeWrites.size)

        lightFor(30.0)
        it.advanceTimeBy(100)
        prefs.enabled = true
        it.advanceUntilIdle()
        assertEquals(50, phone.sent.size, "and switching on does not reach into a fade in whole steps")
        assertEquals(30, phone.wholeWrites.last())
        cycle(1.4)
        assertEquals(1.4, phone.level, 1e-4)
    }

    @Test
    fun wakingAtOnePointFour_neverLeavesIt() = pipeline {
        cycleInFractions(1.4)
        cycle(1.4)
        pipeline.reapply()
        it.advanceUntilIdle()
        assertEquals(0, phone.wholeWrites.size)
        assertEquals(1, phone.sent.size, "only the reapply writes")
        assertTrue(phone.levels.all { level -> kotlin.math.abs(level - 1.4) < 1e-4 }, "${phone.levels}")
    }

    @Test
    fun panicMidFade_withACallThatThrows_endsAtFullBrightness() = pipeline {
        cycleInFractions(30.0)
        lightFor(1.4)
        it.advanceTimeBy(100)
        phone.refuses = true
        scope.launch { pipeline.emergencyStop() }
        it.advanceUntilIdle()
        assertEquals(100.0, phone.sent.last())
        assertEquals(listOf(255), phone.wholeWrites)
        assertEquals(161.0, phone.level, 0.1, "the screen ends at the panel's maximum")
    }

    @Test
    fun panicMidFade_isNotUndoneByAFractionStillOnItsWay() = pipeline {
        cycleInFractions(30.0)
        lightFor(1.4)
        it.advanceTimeBy(100)
        it.launch { pipeline.emergencyStop() }
        it.advanceUntilIdle()
        assertEquals(100.0, phone.sent.last())
        assertTrue(phone.level > 160.0)
        assertEquals(161, phone.setting, "the last echo is the 100 %, not the fraction before it")
    }

    @Test
    fun aPhoneThatDropsToTheMinimum_endsOnTheWholeTarget_onceTheLateSyncHasLanded() = pipeline {
        cycleInFractions(30.0)
        phone.dropsToMinimum = true
        lightFor(20.0)
        it.advanceTimeBy(5)
        assertEquals(2, phone.sent.size)
        it.advanceUntilIdle()
        assertEquals(2, phone.sent.size)
        assertEquals(20, phone.setting)
        assertEquals(20, state.lastAppliedBrightness)
        assertEquals(FinerBrightnessStatus.FAILED_FOR_NOW, prefs.status)
        assertFalse(brightness.rewriteDue)
        assertFalse(state.paused)
    }

    @Test
    fun theLateSyncsOfAWrongValue_areNotTakenForTheUserMidFade() = pipeline {
        cycleInFractions(30.0)
        phone.dropsToMinimum = true
        phone.syncMs = 98
        phone.syncSpreadMs = 5
        cycle(20.0)
        assertFalse(state.paused)
        assertNull(state.overrideDiagnostic)
        assertEquals(20, phone.setting)
    }

    @Test
    fun aDropOnTheWakeUpWrite_isWrittenAgainToo() = pipeline {
        cycleInFractions(20.0)
        phone.dropsToMinimum = true
        pipeline.reapply()
        it.advanceUntilIdle()
        assertEquals(listOf(20, 20), phone.wholeWrites)
        assertTrue(phone.wholeWriteTimes.last() - phone.lastSentAt >= 250)
        assertEquals(20, phone.setting)
        assertFalse(brightness.rewriteDue)
    }

    @Test
    fun aPhoneThatRefuses_endsOnTheWholeTarget() = pipeline {
        cycleInFractions(30.0)
        phone.refuses = true
        cycle(1.46)
        assertEquals(1, phone.sent.size)
        assertEquals(1, phone.setting, "1.46 is 1.5 in tenths but 1 in whole steps")
        assertEquals(FinerBrightnessStatus.REFUSED, prefs.status)
    }

    @Test
    fun theCalibration_waitsForTheLastFraction_andWritesWholeNumbersOnly() = pipeline {
        cycleInFractions(30.0)
        lightFor(20.0)
        it.advanceTimeBy(5)
        pipeline.calibrateDisplay()
        it.advanceTimeBy(900)
        val sentBefore = phone.sent.size
        assertTrue(phone.wholeWrites.isNotEmpty())
        assertTrue(phone.wholeWriteTimes.first() - phone.lastSentAt >= 250)
        it.advanceUntilIdle()
        assertEquals(sentBefore, phone.sent.size)
        assertEquals(20, phone.setting)
    }

    @Test
    fun pwmMode_keepsItsFloor() = pipeline(settings.copy(pwmSensitive = true, dimmingThreshold = 15)) {
        cycleInFractions(20.5)
        assertEquals(20.5, phone.level, 1e-4)
        cycle(1.4)
        assertEquals(15.0, phone.level, 1e-4)
        assertEquals(15, state.lastAppliedBrightness)
    }

    @Test
    fun skippingAnimations_writesTheFractionOnce() =
        pipeline(settings.copy(debugLevel = DebugCategory.SKIP_ANIMATIONS.level)) {
            cycleInFractions(30.0)
            cycle(1.4)
            assertEquals(1, phone.sent.size)
            assertEquals(1.4, phone.level, 1e-4)
        }

    @Test
    fun panicRightAfterADropToTheMinimum_staysAtFullBrightness() = pipeline {
        cycleInFractions(30.0)
        phone.dropsToMinimum = true
        lightFor(20.0)
        it.advanceTimeBy(5)
        assertTrue(brightness.rewriteDue)
        it.launch { pipeline.emergencyStop() }
        it.advanceUntilIdle()
        assertEquals(255, phone.setting)
        assertFalse(state.serviceOn)
    }

    @Test
    fun panicBeforeAnyFraction_doesNotTryTheNewCall() = pipeline {
        cycle(40.0)
        phone.dropsToMinimum = true
        it.launch { pipeline.emergencyStop() }
        it.advanceUntilIdle()
        assertEquals(0, phone.sent.size)
        assertEquals(255, phone.setting)
    }

    @Test
    fun panicsSecondWrite_comesBeforeAdaptiveBrightnessIsBack() =
        pipeline(startingMode = Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC) {
            cycleInFractions(30.0)
            phone.dropsToMinimum = true
            lightFor(20.0)
            it.advanceTimeBy(5)
            it.launch { pipeline.emergencyStop() }
            it.advanceUntilIdle()
            assertEquals(listOf(255, 255), phone.wholeWrites.takeLast(2))
            assertEquals(List(2) { Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL }, phone.wholeWriteModes.takeLast(2))
            assertEquals(Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC, phone.mode)
        }

    @Test
    fun aPanicThatIsCancelledWhileItWaits_stillEndsAtFullBrightness() = pipeline {
        cycleInFractions(30.0)
        phone.dropsToMinimum = true
        lightFor(20.0)
        it.advanceTimeBy(5)
        val panic = it.launch { pipeline.emergencyStop() }
        it.advanceTimeBy(100)
        assertFalse(state.serviceOn, "nothing may restart the cycles meanwhile")
        panic.cancel()
        it.advanceUntilIdle()
        assertEquals(255, phone.setting)
    }

    @Test
    fun anotherAppsWholeWrite_pauses_throughAndroidsObserver() = pipeline(androidsObserver = true) {
        cycleInFractions(1.4)
        phone.writeSetting(150)
        it.advanceUntilIdle()
        assertTrue(state.pausedByOverride)
        assertEquals(listOf(150.0), recorded)
    }
}
