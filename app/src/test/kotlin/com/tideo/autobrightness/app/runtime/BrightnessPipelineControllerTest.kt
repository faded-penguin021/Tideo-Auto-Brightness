package com.tideo.autobrightness.app.runtime

import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.settings.toBrightnessCurveConfig
import com.tideo.autobrightness.domain.brightness.BrightnessEngine
import com.tideo.autobrightness.domain.brightness.BrightnessPolicyInput
import com.tideo.autobrightness.domain.brightness.SoftwareDimming
import com.tideo.autobrightness.domain.brightness.TimeContext
import com.tideo.autobrightness.domain.circadian.DynamicScaleEngine
import com.tideo.autobrightness.domain.circadian.DynamicScaleInput
import com.tideo.autobrightness.platform.brightness.BrightnessWriteResult
import com.tideo.autobrightness.platform.brightness.ScreenBrightnessController
import com.tideo.autobrightness.platform.brightness.SecureDimmingController
import com.tideo.autobrightness.platform.brightness.WriteStatus
import com.tideo.autobrightness.platform.observe.BrightnessObserver
import com.tideo.autobrightness.platform.privilege.Tier
import com.tideo.autobrightness.platform.sensor.LightSample
import com.tideo.autobrightness.platform.sensor.LightSensorSource
import com.tideo.autobrightness.platform.sensor.ProximitySensorSource
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class BrightnessPipelineControllerTest {

    private class FakeSensor : LightSensorSource {
        val flow = MutableSharedFlow<LightSample>(extraBufferCapacity = 16)
        override fun samples(onRegistered: (Boolean) -> Unit, onCallback: (LightSample) -> Unit): Flow<LightSample> =
            flow.onStart { onRegistered(true) }.onEach(onCallback)
    }

    private class FakeObserver : BrightnessObserver {
        val flow = MutableSharedFlow<Int>(extraBufferCapacity = 16)
        override fun externalChanges(): Flow<Int> = flow
    }

    /** [normalize] models an OEM that stores something other than what we asked for. */
    private class FakeBrightness(
        private val normalize: (Int) -> Int = { it },
        private val status: WriteStatus = WriteStatus.ACKNOWLEDGED,
    ) : ScreenBrightnessController {
        val writes = mutableListOf<Int>()
        var current = 0
        var modeRestores = 0
        var manualModeForced = 0
        var manualMode = true
        var forceManualSucceeds = true
        private var lastWrite: Int? = null
        override fun read(): Int = current
        override fun write(level: Int): BrightnessWriteResult {
            val stored = normalize(level)
            current = stored
            lastWrite = stored
            writes += level
            return if (status == WriteStatus.ACKNOWLEDGED) ackWrite(level, stored)
            else unlandedWrite(level, status)
        }
        override fun forceManualMode(): Boolean {
            manualModeForced++
            if (forceManualSucceeds) manualMode = true
            return forceManualSucceeds
        }
        override fun restoreMode() { modeRestores++ }
        override fun handOffToSystem() = true
        override fun reclaimFromSystem() = true
        override fun reconcileHandoff() = false
        override fun isManualMode(): Boolean = manualMode
        override fun isSelfWrite(rawDeviceValue: Int): Boolean = rawDeviceValue == lastWrite
        override fun clearSelfWriteMarker() { lastWrite = null }
    }

    private class FakeDimming : DimmingCoordinator {
        val applied = mutableListOf<Int>()
        val multipliers = mutableListOf<Double?>()
        var disengaged = 0
        override fun apply(targetBrightness: Int, settings: AabSettings, dimDynamic: Double?) {
            applied += targetBrightness
            multipliers += dimDynamic
        }
        override fun disengage() { disengaged++ }
    }

    private class FakeProximity : ProximitySensorSource {
        val flow = MutableSharedFlow<Boolean>(extraBufferCapacity = 8)
        override fun near(): Flow<Boolean> = flow
    }

    private fun sample(lux: Double, accuracy: Int = 3, seq: Int = 0) = LightSample(lux.toFloat(), accuracy, 0L, seq)

    // Test settings: trustUnreliable, detectOverrides, no scaling.
    private val settings = AabSettings(
        serviceEnabled = true,
        detectOverrides = true,
        trustUnreliableSensor = true,
        scalingEnabled = false,
    )

    // DE-048: dimming gets task90's %AAB_DimDynamic, not one rebuilt from the rounded scale.
    @Test
    fun circadianDimMultiplier_isTask90sDimDynamic_DE049() = runTest {
        val sensor = FakeSensor()
        val dimming = FakeDimming()
        val circadian = settings.copy(scalingEnabled = true, scaleSpread = 1, dimSpread = 100)
        val nowMs = 23_760_000L // 06:36, 30% into the default 06:00–08:00 morning ramp
        val (controller, scope) = newController(sensor, clock = { nowMs }, settingsProvider = { circadian }, dimming = dimming)
        controller.start()
        sensor.flow.emit(sample(lux = 1.0))
        advanceUntilIdle()
        val t = TimeContext(secondsOfDay = 23_760.0)
        val task90 = DynamicScaleEngine.compute(
            DynamicScaleInput(
                nowSecOfDay = t.secondsOfDay, morningStart = t.morningStart, morningEnd = t.morningEnd,
                eveningStart = t.eveningStart, eveningEnd = t.eveningEnd, sunlightDurationMinutes = t.sunlightDurationMinutes,
                isPolar = false, steepness = 6.0, dimSpreadPercent = 100.0, scaleSpreadPercent = 1.0,
            ),
        )
        assertEquals(task90.dimDynamic, dimming.multipliers.last())
        scope.cancel()
    }

    // D-072: task646 applies the multiplier only while %AAB_ScalingUse is on.
    @Test
    fun circadianDimMultiplier_isNoneWithScalingOff_D072() = runTest {
        val sensor = FakeSensor()
        val dimming = FakeDimming()
        val (controller, scope) = newController(sensor, clock = { 23_760_000L }, dimming = dimming)
        controller.start()
        sensor.flow.emit(sample(lux = 1.0))
        advanceUntilIdle()
        assertTrue(dimming.multipliers.isNotEmpty())
        assertTrue(dimming.multipliers.all { it == null })
        scope.cancel()
    }

    @Test
    fun stop_clearsDimmingAndRestoresBrightnessMode_DA038() = runTest {
        val brightness = FakeBrightness()
        val dimming = FakeDimming()
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = FakeSensor(), brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = { settings }, scope = scope, dimming = dimming,
        )

        controller.start()
        controller.stop()

        assertEquals(1, dimming.disengaged)
        assertEquals(1, brightness.modeRestores)
        scope.cancel()
    }

    // Unconfined: collectors subscribe eagerly, emissions synchronous (advanceUntilIdle respects virtual time).
    private fun TestScope.newController(
        sensor: LightSensorSource = FakeSensor(),
        brightness: ScreenBrightnessController = FakeBrightness(),
        observer: BrightnessObserver = FakeObserver(),
        clock: () -> Long,
        animationRunner: AnimationRunner = AnimationRunner(brightness),
        settingsProvider: suspend () -> AabSettings = { settings },
        callbackLog: SensorCallbackLog = SensorCallbackLog(),
        debugSink: DebugSink = NoOpDebugSink,
        dimming: DimmingCoordinator = NoOpDimmingCoordinator,
        overrideSink: OverridePointSink = NoOpOverridePointSink,
    ): Pair<BrightnessPipelineController, CoroutineScope> {
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = sensor,
            brightness = brightness,
            brightnessObserver = observer,
            settingsProvider = settingsProvider,
            scope = scope,
            clock = clock,
            animationRunner = animationRunner,
            callbackLog = callbackLog,
            debugSink = debugSink,
            dimming = dimming,
            overrideSink = overrideSink,
        )
        return controller to scope
    }

    @Test
    fun proximityNear_propagatesToPipelineState() = runTest {
        // prof759/task545: proximity → %AAB_Proximity state → ×0.1 damp.
        val proximity = FakeProximity()
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = FakeSensor(),
            brightness = FakeBrightness(),
            brightnessObserver = FakeObserver(),
            settingsProvider = { settings },
            scope = scope,
            clock = { 0L },
            proximitySource = proximity,
        )
        controller.start()
        advanceUntilIdle()
        assertEquals(false, controller.state.value.proximityNear)

        proximity.flow.emit(true)
        advanceUntilIdle()
        assertTrue(controller.state.value.proximityNear, "near should set %AAB_Proximity in state")

        proximity.flow.emit(false)
        advanceUntilIdle()
        assertEquals(false, controller.state.value.proximityNear, "far should clear it")
        scope.cancel()
    }

    @Test
    fun proximityExit_reEvaluatesTheLastRawReading() = runTest {
        val sensor = FakeSensor()
        val proximity = FakeProximity()
        var nowMs = 1_000L
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = sensor,
            brightness = FakeBrightness(),
            brightnessObserver = FakeObserver(),
            settingsProvider = { settings },
            scope = scope,
            clock = { nowMs + testScheduler.currentTime },
            proximitySource = proximity,
        )
        controller.start()
        sensor.flow.emit(sample(100.0))
        advanceUntilIdle()
        nowMs += 60_000L
        proximity.flow.emit(false)
        advanceUntilIdle()
        val settling = controller.state.value.sensor.settling
        assertEquals(0, settling, "far without a prior near is no exit")

        proximity.flow.emit(true)
        sensor.flow.emit(sample(400.0))
        advanceUntilIdle()
        nowMs += 60_000L
        val before = controller.state.value
        assertEquals(400.0, before.lastRawLux)

        proximity.flow.emit(false)
        advanceUntilIdle()
        val after = controller.state.value
        assertFalse(after.proximityNear)
        assertEquals(before.sensor.admitted, after.sensor.admitted, "the re-evaluation is not a sensor callback")
        assertTrue(after.sensor.settling > before.sensor.settling, "exit should run task544 on the last raw reading")
        assertNotNull(after.sensor.lastCycle)
        assertTrue(after.sensor.lastCycle!!.endMs > before.sensor.lastCycle!!.endMs)
        scope.cancel()
    }

    private class SwitchedRig(val enabled: MutableStateFlow<Boolean> = MutableStateFlow(true)) {
        val proximity = FakeProximity()
        var active = 0
        var flips = 0
        lateinit var controller: BrightnessPipelineController
        private val counted = object : ProximitySensorSource {
            override fun near(): Flow<Boolean> = proximity.flow.onStart { active++ }.onCompletion { active-- }
        }
        val source = SwitchedProximitySource(counted, enabled) { flips++; controller.reapply() }
    }

    @Test
    fun proximitySwitchedOffWhileNear_clearsItAndOffersTheRecheck_DE072() = runTest {
        val sensor = FakeSensor()
        val rig = SwitchedRig()
        var nowMs = 1_000L
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        rig.controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = FakeBrightness(), brightnessObserver = FakeObserver(),
            settingsProvider = { settings }, scope = scope, clock = { nowMs + testScheduler.currentTime },
            proximitySource = rig.source,
        )
        rig.controller.start()
        advanceUntilIdle()
        assertEquals(1, rig.active, "default on registers")
        rig.proximity.flow.emit(true)
        sensor.flow.emit(sample(400.0))
        advanceUntilIdle()
        nowMs += 60_000L
        val before = rig.controller.state.value
        assertTrue(before.proximityNear)

        rig.enabled.value = false
        advanceUntilIdle()
        val after = rig.controller.state.value
        assertEquals(0, rig.active, "off unregisters at once, screen still on")
        assertFalse(after.proximityNear, "off while near must read far")
        assertTrue(after.sensor.settling > before.sensor.settling, "and offer DD-024's recheck")
        assertEquals(1, rig.flips)

        rig.enabled.value = true
        advanceUntilIdle()
        assertEquals(1, rig.active, "on again registers")
        rig.proximity.flow.emit(true)
        advanceUntilIdle()
        assertTrue(rig.controller.state.value.proximityNear)
        scope.cancel()
    }

    @Test
    fun proximityFlip_reRunsInitialBrightness_unlessPaused_DE076() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val rig = SwitchedRig()
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        rig.controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = { settings }, scope = scope, clock = { testScheduler.currentTime },
            proximitySource = rig.source,
        )
        rig.controller.start()
        sensor.flow.emit(sample(400.0))
        advanceUntilIdle()
        val settled = brightness.writes.size

        rig.enabled.value = false
        advanceUntilIdle()
        assertTrue(brightness.writes.size > settled, "switching off re-runs the initial brightness")

        rig.controller.pause()
        advanceUntilIdle()
        val paused = brightness.writes.size
        rig.enabled.value = true
        advanceUntilIdle()
        assertEquals(2, rig.flips)
        assertEquals(paused, brightness.writes.size, "a flip while paused writes nothing")
        scope.cancel()
    }

    @Test
    fun proximityFlipWhileHibernated_isInertUntilWake_DE072() = runTest {
        val brightness = FakeBrightness()
        val rig = SwitchedRig()
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        rig.controller = BrightnessPipelineController(
            lightSensor = FakeSensor(), brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = { settings }, scope = scope, clock = { testScheduler.currentTime },
            proximitySource = rig.source,
        )
        rig.controller.start()
        advanceUntilIdle()
        rig.controller.onScreenOff()
        advanceUntilIdle()
        assertEquals(0, rig.active)

        rig.enabled.value = false
        advanceUntilIdle()
        assertEquals(0, rig.flips, "a flip while hibernated runs nothing")

        rig.controller.onScreenOn()
        advanceUntilIdle()
        assertEquals(0, rig.active, "the wake honours the switch")
        assertEquals(0, rig.flips, "the wake's own init is not a flip")
        rig.enabled.value = true
        advanceUntilIdle()
        assertEquals(1, rig.active)
        scope.cancel()
    }

    @Test
    fun returnToThePreviousLevel_isEvaluated_taskerBandOnCurrentReading() = runTest {
        val sensor = FakeSensor()
        var nowMs = 1_000L
        val pastAnyCooldownMs = 60_000L
        val (controller, scope) = newController(sensor, FakeBrightness(), clock = { nowMs + testScheduler.currentTime })
        controller.start()

        for (lux in listOf(100.0, 30.0, 100.0)) {
            sensor.flow.emit(sample(lux))
            advanceUntilIdle()
            assertEquals(lux, controller.state.value.lastRawLux, "the $lux lx reading must be evaluated")
            nowMs += pastAnyCooldownMs
        }
        scope.cancel()
    }

    @Test
    fun belowTheDynamicThreshold_storesTheBandAndWritesNothing_taskerAct19() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        var nowMs = 1_000L
        val pastAnyCooldownMs = 60_000L
        val (controller, scope) = newController(sensor, brightness, clock = { nowMs + testScheduler.currentTime })
        controller.start()
        for (lux in listOf(100.0, 30.0)) {
            sensor.flow.emit(sample(lux))
            advanceUntilIdle()
            nowMs += pastAnyCooldownMs
        }
        val before = controller.state.value
        val writesBefore = brightness.writes.size

        sensor.flow.emit(sample(45.0))
        advanceUntilIdle()

        val after = controller.state.value
        assertEquals(45.0, after.lastRawLux)
        assertTrue(45.0 in after.threshAbsLow!!..after.threshAbsHigh!!, "act20's band is centred on the reading")
        assertEquals(before.smoothedLux, after.smoothedLux)
        assertEquals(before.lastAcceptedMs, after.lastAcceptedMs, "the cooldown anchor does not move")
        assertEquals(before.targetBrightness, after.targetBrightness)
        assertEquals(writesBefore, brightness.writes.size)
        scope.cancel()
    }

    @Test
    fun externalOverride_pausesPipeline() = runTest {
        val observer = FakeObserver()
        val (controller, scope) = newController(observer = observer, clock = { 1000L })
        controller.start()

        observer.flow.emit(200)
        advanceUntilIdle()

        assertTrue(controller.state.value.paused, "external override should pause")
        assertEquals(1, controller.state.value.overrideHistory.size)
        scope.cancel()
    }

    @Test
    fun resume_clearsPauseAndSetsInitialBrightness() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(sensor, brightness, observer, clock = { 1000L })
        controller.start()

        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()
        assertNotNull(controller.state.value.smoothedLux)

        brightness.current = 200
        observer.flow.emit(200) // Genuine override (after settle wait)
        advanceUntilIdle()
        assertTrue(controller.state.value.paused)

        val writesBefore = brightness.writes.size
        controller.resume()
        advanceUntilIdle()
        assertTrue(!controller.state.value.paused, "resume should clear the pause latch")
        assertTrue(brightness.writes.size > writesBefore, "resume should set an initial brightness")
        scope.cancel()
    }

    @Test
    fun emergencyStop_restoresMaxBrightnessAndFullStops() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(sensor, brightness, clock = { 1000L })
        controller.start()

        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()
        assertTrue(controller.state.value.serviceOn)

        controller.emergencyStop()
        advanceUntilIdle()

        assertEquals(255, brightness.writes.last(), "panic restores max brightness")
        assertTrue(!controller.state.value.serviceOn, "panic is a full stop (%AAB_Service=Off)")
        assertNull(controller.state.value.smoothedLux)

        val writesAfter = brightness.writes.size
        sensor.flow.emit(sample(lux = 5000.0))
        advanceUntilIdle()
        assertEquals(writesAfter, brightness.writes.size, "no writes after emergency stop")
        scope.cancel()
    }

    // D-139: panic effect ordered after in-flight cycle. emergencyStop() JOINS consumer before panic 255.
    @Test
    fun emergencyStop_joinsInFlightCycle_beforePanicWrite_D139() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        var animationUnwound = false
        val scope = CoroutineScope(StandardTestDispatcher(testScheduler))
        // Park animation mid-flight until cancelled, record unwinding.
        val runner = AnimationRunner(
            brightness,
            sleep = {
                try {
                    awaitCancellation()
                } finally {
                    animationUnwound = true
                }
            },
        )
        val controller = BrightnessPipelineController(
            lightSensor = sensor,
            brightness = brightness,
            brightnessObserver = FakeObserver(),
            settingsProvider = { settings },
            scope = scope,
            clock = { 1000L },
            animationRunner = runner,
        )
        controller.start()
        advanceUntilIdle()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle() // Parks in animation sleep()
        assertTrue(brightness.writes.isNotEmpty(), "cycle should be mid-animation")

        controller.emergencyStop()

        assertTrue(
            animationUnwound,
            "emergencyStop must join the in-flight cycle before the panic write (D-139)",
        )
        assertEquals(255, brightness.writes.last(), "panic 255 must be the FINAL write — nothing may trail it")
        assertTrue(!controller.state.value.serviceOn)
        scope.cancel()
    }

    // G2R-F11/F12: settings change reaches pipeline; minBrightness floors target.
    @Test
    fun minBrightness_isHonouredAtRuntime() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val high = settings.copy(minBrightness = 90) // Floors ~5 to 90
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = { high }, scope = scope, clock = { 1000L },
        )
        controller.start()
        sensor.flow.emit(sample(lux = 1.0))
        advanceUntilIdle()
        assertEquals(90, controller.state.value.targetBrightness, "min brightness must floor the target")
        assertEquals(90, brightness.writes.last())
        scope.cancel()
    }

    // G2R-F27/D-050/D-109: PWM-sensitive floors hardware at threshold, readout tracks perceived (un-floored).
    @Test
    fun pwmSensitive_floorsHardwareButReadoutTracksPerceived() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val pwm = settings.copy(minBrightness = 1, pwmSensitive = true, dimmingThreshold = 40)
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = { pwm }, scope = scope, clock = { 1000L },
        )
        controller.start()
        sensor.flow.emit(sample(lux = 1.0)) // Maps to ~5, below threshold 40
        advanceUntilIdle()
        assertEquals(40, brightness.writes.last(), "PWM floor holds the hardware write at threshold")
        assertEquals(40, controller.state.value.lastAppliedBrightness, "hardware-applied value is floored")
        val perceived = controller.state.value.targetBrightness!!
        assertTrue(perceived < 40, "read-out follows the perceived (un-floored) brightness, not the floor; was $perceived")
        scope.cancel()
    }

    // G2R-F26/D-049: handleOverride waits %AAB_CycleTime + RE-READS. Transient must not pause.
    @Test
    fun rapidLightChange_doesNotFalsePause_butRealOverrideDoes() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        var nowMs = 1000L
        val (controller, scope) = newController(sensor, brightness, observer, clock = { nowMs += 50; nowMs })
        controller.start()

        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()
        val applied = controller.state.value.lastAppliedBrightness!!
        assertEquals(applied, brightness.current)

        // Transient: value settles back to our applied during wait.
        brightness.current = applied + 30
        observer.flow.emit(applied + 30)
        brightness.current = applied
        advanceUntilIdle()
        assertTrue(!controller.state.value.paused, "transient settling to our value must not pause")

        // Genuine: value stays external through settle wait.
        brightness.current = applied + 60
        observer.flow.emit(applied + 60)
        advanceUntilIdle()
        assertTrue(controller.state.value.paused, "a real external write must pause")
        assertEquals(1, controller.state.value.overrideHistory.size)
        scope.cancel()
    }

    // S12.7a/F64: Set Initial Brightness suppresses override echo during settle window.
    @Test
    fun initialWrite_suppressesOverrideEcho_thenPausesAfterWindow() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        var now = 1000L
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = brightness, brightnessObserver = observer,
            settingsProvider = { settings }, scope = scope, clock = { now },
        )
        controller.start()

        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        controller.onContextChanged() // Arms settle window (now=1000 → 2500)
        advanceUntilIdle()
        val applied = controller.state.value.lastAppliedBrightness!!

        brightness.current = applied + 80
        observer.flow.emit(applied + 80) // During window: suppressed
        advanceUntilIdle()
        assertTrue(!controller.state.value.paused, "own init-time echo must not pause during the window (F64)")

        now = 4000L // Past window
        observer.flow.emit(applied + 80)
        advanceUntilIdle()
        assertTrue(controller.state.value.paused, "a real external write after the window must pause")
        scope.cancel()
    }

    // S12.7b/G2R-F65: PWM-sensitive floors hardware, but dimming sees UN-FLOORED target.
    @Test
    fun pwmSensitive_superDimmingSeesUnflooredTarget() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val dimming = FakeDimming()
        val pwm = settings.copy(
            minBrightness = 1,
            pwmSensitive = true,
            dimmingThreshold = 40,
            dimmingEnabled = true,
        )
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = { pwm }, scope = scope, clock = { 1000L }, dimming = dimming,
        )
        controller.start()
        sensor.flow.emit(sample(lux = 1.0)) // Maps to ~5, below threshold 40
        advanceUntilIdle()

        assertEquals(40, brightness.writes.last(), "PWM floor holds the hardware write at threshold")
        assertTrue(dimming.applied.isNotEmpty(), "dimming should be asked to apply")
        assertTrue(
            dimming.applied.last() < pwm.dimmingThreshold,
            "dimming must see the un-floored target (< threshold) so Extra Dim engages (F65)",
        )
        scope.cancel()
    }

    // S12.7b/G2R-F35: DETECTED override sets pausedByOverride; user Pause does not.
    @Test
    fun detectedOverride_setsPausedByOverride_userPauseDoesNot() = runTest {
        val observer = FakeObserver()
        val (controller, scope) = newController(observer = observer, clock = { 1000L })
        controller.start()

        observer.flow.emit(200)
        advanceUntilIdle()
        assertTrue(controller.state.value.paused)
        assertTrue(controller.state.value.pausedByOverride, "a detected override flags pausedByOverride")

        controller.resume()
        advanceUntilIdle()
        assertTrue(!controller.state.value.pausedByOverride, "resume clears the override flag")

        controller.pause()
        advanceUntilIdle()
        assertTrue(controller.state.value.paused)
        assertTrue(!controller.state.value.pausedByOverride, "a user Pause is not an override")
        scope.cancel()
    }

    private class RecordingSink : OverridePointSink {
        val points = mutableListOf<Pair<Double, Double>>()
        val discarded = mutableListOf<Pair<Double, Double>>()
        override suspend fun record(lux: Double, brightness: Double) { points.add(0, lux to brightness) }
        override suspend fun discard(lux: Double, brightness: Double) {
            discarded += lux to brightness
            points.remove(lux to brightness)
        }
    }

    @Test
    fun discardOverride_forgetsOnlyThePointThisPauseRecorded_andResumes() = runTest {
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val sink = RecordingSink()
        var nowMs = 1_000L
        val (controller, scope) = newController(
            brightness = brightness, observer = observer, clock = { nowMs }, overrideSink = sink,
        )
        controller.start()
        brightness.current = 90
        observer.flow.emit(90)
        advanceUntilIdle()
        controller.resume()
        advanceUntilIdle()
        val kept = sink.points.single()
        val pastResumesSettleWindowMs = 10_000L
        nowMs += pastResumesSettleWindowMs

        brightness.current = 200
        observer.flow.emit(200)
        advanceUntilIdle()
        val recorded = controller.state.value.discardableOverride
        assertEquals(sink.points.first(), recorded, "the pause remembers the point it just recorded")

        controller.discardOverride()
        advanceUntilIdle()

        val s = controller.state.value
        assertEquals(listOf(recorded!!), sink.discarded)
        assertEquals(listOf(kept), sink.points, "the earlier point survives")
        assertEquals(listOf(kept), s.overrideHistory)
        assertFalse(s.paused, "Discard resumes")
        assertFalse(s.pausedByOverride)
        assertNull(s.discardableOverride)
        scope.cancel()
    }

    @Test
    fun discardOverride_withNothingRecorded_onlyResumes() = runTest {
        val observer = FakeObserver()
        val sink = RecordingSink()
        val (controller, scope) = newController(observer = observer, clock = { 1000L }, overrideSink = sink)
        controller.start()
        observer.flow.emit(200)
        advanceUntilIdle()
        controller.resume()
        advanceUntilIdle()
        assertNull(controller.state.value.discardableOverride, "Resume keeps the point and ends the offer")

        controller.pause()
        advanceUntilIdle()
        controller.discardOverride()
        advanceUntilIdle()

        assertTrue(sink.discarded.isEmpty(), "a user Pause recorded nothing, so nothing is discarded")
        assertEquals(1, sink.points.size)
        assertFalse(controller.state.value.paused)
        scope.cancel()
    }

    // G2R-F71: override settle waits %AAB_CycleTime (task567), NOT %AAB_Throttle.
    @Test
    fun override_settleIsNotGatedByThrottleCooldown() = runTest {
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val longThrottle = settings.copy(throttleDefaultMs = 60_000L)
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = FakeSensor(), brightness = brightness, brightnessObserver = observer,
            settingsProvider = { longThrottle }, scope = scope,
            clock = { testScheduler.currentTime },
        )
        controller.start()

        val before = testScheduler.currentTime
        brightness.current = 200
        observer.flow.emit(200)
        advanceUntilIdle()
        val elapsed = testScheduler.currentTime - before

        assertTrue(controller.state.value.paused, "override must pause even within the throttle cooldown")
        assertTrue(elapsed < 1_000L, "override settle must not borrow the throttle window (was ${elapsed}ms)")
        scope.cancel()
    }

    // G2R-F78: published throttle is ACTUAL engine value (loops×wait+10), not ceiling.
    @Test
    fun publishedThrottle_isActualEngineValue_notCeiling() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(sensor, brightness, clock = { 1000L })
        controller.start()

        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        val st = controller.state.value
        val expected = st.animationSteps!!.toLong() * st.animationWaitMs!! + 10L
        assertEquals(expected, st.throttleMs, "throttle should be the actual steps×wait+10")
        val ceiling = settings.animSteps.toLong() * settings.maxWaitMs + 10L
        assertTrue(st.throttleMs!! < ceiling, "actual throttle must be below the MaxSteps×MaxWait+10 ceiling")
        scope.cancel()
    }

    // G2R-F58: Super Dimming readout populated below threshold; DE-044: only when engaged.
    @Test
    fun dimmingReadout_populatedBelowThreshold() = runTest {
        val rig = DimRig(this)
        rig.controller.start()
        rig.sensor.flow.emit(sample(lux = 1.0)) // maps to ~5, below the threshold 40
        advanceUntilIdle()

        val st = rig.state
        assertTrue(st.dimmingDS > 0.0, "abs dimming level should be positive below the threshold")
        assertTrue(st.dimmingCurrent > 0.0, "relative dimming strength should be positive below the threshold")
        rig.scope.cancel()
    }

    @Test
    fun engagedLevelAndReadout_matchTheTaskFormulas_inBothModes() = runTest {
        val pwm = dimmed.copy(dimmingEnabled = false, pwmSensitive = true)
        for (mode in listOf(dimmed, pwm)) {
            val rig = DimRig(this, active = mode)
            rig.controller.start()
            rig.sensor.flow.emit(sample(lux = 1.0))
            advanceUntilIdle()
            val t = rig.state.targetBrightness!!.toDouble()
            val thr = mode.dimmingThreshold.toDouble()
            val min = mode.minBrightness.toDouble()
            val exp = mode.dimmingExponent.toDouble()
            val expected = if (mode.pwmSensitive) {
                SoftwareDimming.finalDimLevel(t, true, thr, mode.pwmExponent.toDouble()).let { it to it }
            } else {
                val ds = SoftwareDimming.dimShell(t, min, thr, exp, mode.dimmingStrength.toDouble(), null)
                ds * SoftwareDimming.dimProgress(t, min, thr, exp) to ds
            }
            assertEquals(expected, rig.readout)
            assertEquals(Math.round(expected.second).toInt(), rig.secure.levels.last())
            rig.scope.cancel()
        }
    }

    private class FakeSecureDimming : SecureDimmingController {
        var failLevel = false
        var failActivation = false
        val levels = mutableListOf<Int>()
        override fun setLevel(level: Int): Result<Unit> {
            levels += level
            return if (failLevel) Result.failure(SecurityException("revoked")) else Result.success(Unit)
        }
        override fun setActivated(on: Boolean): Result<Unit> =
            if (failActivation) Result.failure(SecurityException("revoked")) else Result.success(Unit)
    }

    private val dimmed = settings.copy(minBrightness = 1, dimmingEnabled = true, dimmingThreshold = 40)

    private inner class DimRig(
        scope: TestScope,
        tier: Tier = Tier.ELEVATED,
        var active: AabSettings = dimmed,
    ) {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val secure = FakeSecureDimming()
        var nowMs = 1000L
        val scope = CoroutineScope(UnconfinedTestDispatcher(scope.testScheduler))
        val controller: BrightnessPipelineController = BrightnessPipelineController(
            lightSensor = sensor, brightness = brightness, brightnessObserver = observer,
            settingsProvider = { active }, scope = this.scope, clock = { nowMs },
            dimming = SuperDimmingCoordinator(secure, readout = { publish(it) }, tierProvider = { tier }),
        )
        private fun publish(readout: DimmingReadout) = controller.publishDimming(readout)
        val state: PipelineState get() = controller.state.value
        val readout: Pair<Double, Double> get() = state.dimmingCurrent to state.dimmingDS
    }

    @Test
    fun readout_followsSetInitialBrightness_onAProfileSwitch() = runTest {
        val rig = DimRig(this)
        rig.controller.start()
        rig.sensor.flow.emit(sample(lux = 1.0))
        advanceUntilIdle()
        assertTrue(rig.state.dimmingDS > 0.0, "precondition: dimming engaged")

        rig.active = dimmed.copy(dimmingEnabled = false)
        rig.controller.reapply()
        advanceUntilIdle()
        assertEquals(0.0 to 0.0, rig.readout, "a profile without dimming must not keep the old readout")

        rig.active = dimmed
        rig.controller.reapply()
        advanceUntilIdle()
        assertTrue(rig.state.dimmingDS > 0.0 && rig.state.dimmingCurrent > 0.0, "reapply publishes the readout")
        rig.scope.cancel()
    }

    @Test
    fun readout_isZeroedByAnOverridePause() = runTest {
        val rig = DimRig(this)
        rig.controller.start()
        rig.sensor.flow.emit(sample(lux = 1.0))
        advanceUntilIdle()
        assertTrue(rig.state.dimmingDS > 0.0, "precondition: dimming engaged")

        rig.brightness.current = 200
        rig.observer.flow.emit(200)
        advanceUntilIdle()
        assertTrue(rig.state.pausedByOverride, "precondition: override pause")
        assertEquals(0.0 to 0.0, rig.readout)
        rig.scope.cancel()
    }

    @Test
    fun readout_isZeroBelowElevated() = runTest {
        val rig = DimRig(this, tier = Tier.BASIC)
        rig.controller.start()
        rig.sensor.flow.emit(sample(lux = 1.0))
        advanceUntilIdle()
        assertTrue(rig.state.targetBrightness!! < dimmed.dimmingThreshold, "precondition: below the threshold")
        assertEquals(0.0 to 0.0, rig.readout, "dimming that was never applied must not be shown")
        rig.scope.cancel()
    }

    @Test
    fun readout_isZeroAfterAFailedLevelWrite_orAFailedActivation() = runTest {
        for (fail in listOf<(FakeSecureDimming) -> Unit>({ it.failLevel = true }, { it.failActivation = true })) {
            val rig = DimRig(this)
            fail(rig.secure)
            rig.controller.start()
            rig.sensor.flow.emit(sample(lux = 1.0))
            advanceUntilIdle()
            assertTrue(rig.state.targetBrightness!! < dimmed.dimmingThreshold, "precondition: below the threshold")
            assertEquals(0.0 to 0.0, rig.readout, "not engaged reads 0")
            rig.scope.cancel()
        }
    }

    @Test
    fun screenOff_hibernatesRuntimeState() = runTest {
        val sensor = FakeSensor()
        val (controller, scope) = newController(sensor, clock = { 1000L })
        controller.start()

        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()
        assertNotNull(controller.state.value.smoothedLux)

        controller.onScreenOff()
        advanceUntilIdle()
        assertNull(controller.state.value.smoothedLux, "hibernate should clear smoothed lux")
        assertNull(controller.state.value.threshAbsLow)
        scope.cancel()
    }

    /** Records the [detectOverrides] each animate call received, then lands on the target. */
    private class SpyAnimationRunner(
        private val brightness: ScreenBrightnessController,
    ) : AnimationRunner(brightness) {
        var lastDetectOverrides: Boolean? = null
        override suspend fun animate(
            from: Int,
            to: Int,
            steps: Int,
            waitMs: Long,
            detectOverrides: Boolean,
        ): AnimationOutcome {
            lastDetectOverrides = detectOverrides
            return AnimationOutcome.Completed(brightness.write(to))
        }
    }

    // D-126: settle window suppresses IN-ANIMATION override detection too.
    @Test
    fun cycleDuringSettleWindow_suppressesInAnimationOverrideDetection_D126() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val spy = SpyAnimationRunner(brightness)
        val fast = settings.copy(animSteps = 1, minWaitMs = 1, maxWaitMs = 1) // Tiny throttle
        var now = 1000L
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = { fast }, scope = scope, clock = { now }, animationRunner = spy,
        )
        controller.start()

        sensor.flow.emit(sample(lux = 10.0))
        advanceUntilIdle()
        assertEquals(true, spy.lastDetectOverrides, "a normal cycle detects overrides")

        controller.onContextChanged() // Arms settle window (1000 → 2500)
        advanceUntilIdle()

        spy.lastDetectOverrides = null
        now = 1100L // Inside window
        sensor.flow.emit(sample(lux = 1000.0))
        advanceUntilIdle()
        assertEquals(false, spy.lastDetectOverrides, "override detection is suppressed during the settle window")
        assertTrue(!controller.state.value.paused, "a cycle in the settle window must not re-pause")

        spy.lastDetectOverrides = null
        now = 10_000L // Past window
        sensor.flow.emit(sample(lux = 100_000.0))
        advanceUntilIdle()
        assertEquals(true, spy.lastDetectOverrides, "after the window, override detection resumes")
        scope.cancel()
    }

    // DB-082 (issue #123): a wake has no lux to re-apply, and must still arm the settle window.
    @Test
    fun frameworkWriteOnWake_isNotAnOverride_DB082() = runTest {
        val brightness = FakeBrightness()
        val observer = FakeObserver()
        var now = 1000L
        val (controller, scope) = newController(
            brightness = brightness, observer = observer, clock = { now },
        )
        controller.start()
        advanceUntilIdle()

        controller.onScreenOff()
        advanceUntilIdle()
        controller.onScreenOn()
        advanceUntilIdle()

        // The display comes back and the framework re-asserts its own brightness.
        observer.flow.emit(200)
        advanceUntilIdle()

        assertTrue(
            !controller.state.value.pausedByOverride,
            "a wake-time framework write must not read as a manual override",
        )
        assertTrue(!controller.state.value.paused, "and must not pause the pipeline")
        scope.cancel()
    }

    // The other half: suppression must not swallow a real override once the wake has settled.
    @Test
    fun genuineOverrideAfterTheWakeWindow_stillPauses_DB082() = runTest {
        val brightness = FakeBrightness()
        val observer = FakeObserver()
        var now = 1000L
        val (controller, scope) = newController(
            brightness = brightness, observer = observer, clock = { now },
        )
        controller.start()
        advanceUntilIdle()

        controller.onScreenOn()
        advanceUntilIdle()

        now = 10_000L // well past the wake settle window
        observer.flow.emit(200)
        advanceUntilIdle()

        assertTrue(controller.state.value.pausedByOverride, "a real slider move still pauses")
        scope.cancel()
    }

    // --- DC-004 / DC-005 / DC-006 / DC-007 ---

    // Change 4's deadband, pinned in BOTH directions: 1 domain step is representational drift, 2 is not.
    @Test
    fun settledWithinOneDomainStep_doesNotPause_butTwoDoes() = runTest {
        for ((drift, shouldPause) in listOf(1 to false, 2 to true)) {
            val sensor = FakeSensor()
            val observer = FakeObserver()
            val brightness = FakeBrightness()
            val (controller, scope) = newController(sensor, brightness, observer, clock = { 1000L })
            controller.start()
            sensor.flow.emit(sample(lux = 50.0))
            advanceUntilIdle()

            val applied = controller.state.value.lastAppliedBrightness!!
            brightness.current = applied + drift
            observer.flow.emit(applied + drift)
            advanceUntilIdle()

            assertEquals(
                shouldPause, controller.state.value.paused,
                "a $drift-step settled deviation: paused should be $shouldPause",
            )
            scope.cancel()
        }
    }

    // #127: a non-MANUAL mode at commit time means Tideo no longer owns the mode it writes against.
    @Test
    fun nonManualModeAtCommit_dismissesAndRecovers_manualModePauses() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(sensor, brightness, observer, clock = { 1000L })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        brightness.manualMode = false
        val forcedBefore = brightness.manualModeForced
        brightness.current = 42
        observer.flow.emit(42)
        advanceUntilIdle()

        assertFalse(controller.state.value.paused, "an ambiguous mode must not be labelled a manual override")
        assertTrue(brightness.manualModeForced > forcedBefore, "the mode must be reclaimed")
        assertEquals(
            OverrideDisposition.DISMISSED_MODE,
            controller.state.value.overrideDiagnostic?.disposition,
        )
        scope.cancel()
    }

    @Test
    fun sameWriteWithManualMode_stillPauses() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(sensor, brightness, observer, clock = { 1000L })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        brightness.manualMode = true
        brightness.current = 42
        observer.flow.emit(42)
        advanceUntilIdle()

        assertTrue(controller.state.value.paused, "the control: MANUAL mode with the same write MUST pause")
        assertEquals(OverrideDisposition.PAUSED, controller.state.value.overrideDiagnostic?.disposition)
        scope.cancel()
    }

    // A mode recovery that FAILS still must not pause — pausing would print the misattribution this fixes.
    @Test
    fun failedModeRecovery_stillDoesNotPause_andIsRecorded() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(sensor, brightness, observer, clock = { 1000L })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        brightness.manualMode = false
        brightness.forceManualSucceeds = false
        brightness.current = 42
        observer.flow.emit(42)
        advanceUntilIdle()

        assertFalse(controller.state.value.paused)
        assertEquals(
            OverrideDisposition.MODE_RECOVERY_FAILED,
            controller.state.value.overrideDiagnostic?.disposition,
        )
        scope.cancel()
    }

    // DC-004: the baseline is what the provider ACKNOWLEDGED, not what we asked for.
    @Test
    fun lastAppliedBrightness_isTheAcknowledgedValue_notTheRequestedOne() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness(normalize = { it - 3 })
        val (controller, scope) = newController(sensor, brightness, clock = { 1000L })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        val requested = brightness.writes.last()
        assertEquals(requested - 3, controller.state.value.lastAppliedBrightness)
        scope.cancel()
    }

    // DC-007: the continuous record must exist on a device that never fires an override at all.
    @Test
    fun lastBrightnessWrite_isPopulatedByAnOrdinaryCycle_withNoOverrideAnywhere() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness(normalize = { it - 3 })
        val (controller, scope) = newController(sensor, brightness, clock = { 1000L })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        val write = controller.state.value.lastBrightnessWrite
        assertNotNull(write, "device check 3 reads this without an override having fired")
        assertEquals(brightness.writes.last(), write.requestedDomain)
        assertEquals(brightness.writes.last() - 3, write.acknowledgedDomain)
        assertNull(controller.state.value.overrideDiagnostic, "nothing was detected, so nothing is recorded")
        scope.cancel()
    }

    // DC-007: the diagnostic reports the detector the EVENT carried, not a re-derivation.
    @Test
    fun observerRoute_recordsOBSERVER_asTheSource() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(sensor, brightness, observer, clock = { 1000L })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        brightness.current = 42
        observer.flow.emit(42)
        advanceUntilIdle()

        assertEquals(OverrideSource.OBSERVER, controller.state.value.overrideDiagnostic?.source)
        scope.cancel()
    }

    @Test
    fun animationAbort_recordsANIMATION_BAND_andTheTriggeringRead() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(
            sensor,
            brightness,
            clock = { 1000L },
            animationRunner = OverridingAnimationRunner(brightness, trigger = 9),
        )
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        val diagnostic = controller.state.value.overrideDiagnostic
        assertEquals(OverrideSource.ANIMATION_BAND, diagnostic?.source)
        assertEquals(9, diagnostic?.observed, "the read that tripped the detector, not a later re-read")
        // DC-004: without the pre-post baseline refresh this PAUSES, so pin the disposition too.
        assertEquals(brightness.current, controller.state.value.lastAppliedBrightness)
        assertEquals(OverrideDisposition.DISMISSED_DRIFT, diagnostic?.disposition)
        assertFalse(controller.state.value.paused, "our own aborted sweep must not pause the pipeline")
        scope.cancel()
    }

    // DC-008: unconfirmed frames must follow the same baseline rule as the direct-write path.
    @Test
    fun animatedCycleWithUnacknowledgedFrames_recordsTheRequestedBaseline() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness(status = WriteStatus.WRITTEN_UNACKNOWLEDGED)
        val (controller, scope) = newController(sensor, brightness, clock = { 1000L })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        val st = controller.state.value
        assertEquals(brightness.writes.last(), st.lastAppliedBrightness, "requested is the only estimate")
        assertEquals(WriteStatus.WRITTEN_UNACKNOWLEDGED, st.lastBrightnessWrite?.status)
        scope.cancel()
    }

    @Test
    fun overrideArrivingWhileTheSettingsReadSuspends_seesTheWakeWindow_andDoesNotPause() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        var armOnNextRead = false
        lateinit var controller: BrightnessPipelineController
        controller = BrightnessPipelineController(
            lightSensor = sensor,
            brightness = brightness,
            brightnessObserver = observer,
            settingsProvider = {
                if (armOnNextRead) { armOnNextRead = false; controller.onScreenOn() }
                settings
            },
            scope = scope,
            clock = { 1000L },
        )
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        armOnNextRead = true
        brightness.current = 42
        observer.flow.emit(42)
        advanceUntilIdle()

        assertFalse(controller.state.value.paused, "the window was armed before the commit gate ran")
        assertNull(controller.state.value.overrideDiagnostic, "nothing was committed, so nothing is recorded")
        scope.cancel()
    }

    @Test
    fun driftDismissalWithAFailedModeReclaim_recordsTheReclaimOutcome() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(sensor, brightness, observer, clock = { 1000L })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        val baseline = controller.state.value.lastAppliedBrightness!!
        brightness.manualMode = false
        brightness.forceManualSucceeds = false
        brightness.current = baseline + 1
        observer.flow.emit(baseline + 1)
        advanceUntilIdle()

        val diagnostic = controller.state.value.overrideDiagnostic
        assertEquals(OverrideDisposition.DISMISSED_DRIFT, diagnostic?.disposition)
        assertEquals(false, diagnostic?.modeRecovered, "the disposition cannot say the mode is still AUTOMATIC")
        scope.cancel()
    }

    @Test
    fun animationThatLandsFramesThenRefuses_keepsThePreviousBaseline() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        var nowMs = 1000L
        val runner = LandThenRefuseAnimationRunner(brightness)
        val (controller, scope) =
            newController(sensor, brightness, clock = { nowMs }, animationRunner = runner)
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()
        val baseline = controller.state.value.lastAppliedBrightness

        runner.armed = true
        nowMs += 600_000L
        sensor.flow.emit(sample(lux = 400.0))
        advanceUntilIdle()

        assertEquals(
            baseline,
            controller.state.value.lastAppliedBrightness,
            "DC-041: the refused tail wins over the landed frames — DC-008 rules, and the owner kept it",
        )
        assertEquals(WriteStatus.REFUSED, controller.state.value.lastBrightnessWrite?.status)
        scope.cancel()
    }

    @Test
    fun anOverrideAdmittedBeforeScreenOff_doesNotCommitAfterIt() = runTest {
        val brightness = FakeBrightness()
        val scope = CoroutineScope(StandardTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = FakeSensor(), brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = { settings }, scope = scope, clock = { 1_000L },
        )
        controller.start()

        controller.onScreenOff()
        brightness.current = 200
        controller.postOverrideDetected(200, OverrideSource.OBSERVER)
        advanceUntilIdle()

        assertFalse(controller.state.value.paused, "an override queued before sleep must not commit after it")
        scope.cancel()
    }

    @Test
    fun screenOffQueuedBeforeStart_leavesNoOverrideDetectionRunning() = runTest {
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        var now = 1_000L
        val (controller, scope) = newController(brightness = brightness, observer = observer, clock = { now })
        controller.onScreenOff() // DE-089: a cold start with the screen off queues this first
        controller.start()
        advanceUntilIdle()
        assertTrue(controller.state.value.hibernated)

        now = 10_000L // past the start's settle window
        brightness.current = 200
        observer.flow.emit(200)
        advanceUntilIdle()
        assertFalse(controller.state.value.paused, "a framework write while hibernated is not an override")
        assertNull(controller.state.value.overrideDiagnostic)
        scope.cancel()
    }

    @Test
    fun hibernateStopsOverrideDetection_andWakeRestartsIt() = runTest {
        val sensor = FakeSensor()
        val observer = FakeObserver()
        val brightness = FakeBrightness()
        var now = 1_000L
        val (controller, scope) = newController(sensor, brightness, observer, clock = { now })
        controller.start()
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        controller.onScreenOff()
        advanceUntilIdle()

        brightness.current = 200
        observer.flow.emit(200)
        advanceUntilIdle()
        assertFalse(
            controller.state.value.paused,
            "a framework write while hibernated is not an override (task585)",
        )
        assertNull(controller.state.value.overrideDiagnostic, "no override event should be recorded")

        controller.onScreenOn()
        advanceUntilIdle()
        now = 10_000L // past the DB-082 wake settle window
        sensor.flow.emit(sample(lux = 50.0))
        advanceUntilIdle()

        val applied = controller.state.value.lastAppliedBrightness!!
        brightness.current = applied + 40
        observer.flow.emit(applied + 40)
        advanceUntilIdle()
        assertTrue(controller.state.value.paused, "after wake a real slider move must pause again")
        scope.cancel()
    }

    private class LandThenRefuseAnimationRunner(
        private val brightness: ScreenBrightnessController,
    ) : AnimationRunner(brightness) {
        var armed = false
        override suspend fun animate(
            from: Int,
            to: Int,
            steps: Int,
            waitMs: Long,
            detectOverrides: Boolean,
        ): AnimationOutcome {
            if (!armed) return super.animate(from, to, steps, waitMs, detectOverrides)
            val landed = brightness.write((from + to) / 2)
            return AnimationOutcome.Completed(
                lastAcknowledged = landed,
                lastResult = unlandedWrite(to, WriteStatus.REFUSED),
            )
        }
    }

    @Test
    fun everyDeliveredReading_landsInOneCounter_withItsReason_DC066() = runTest {
        val sensor = FakeSensor()
        val instant = settings.copy(debugLevel = DebugCategory.SKIP_ANIMATIONS.level)
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime }, settingsProvider = { instant },
        )
        controller.start()

        sensor.flow.emit(sample(10.0))
        sensor.flow.emit(sample(5_000.0))
        sensor.flow.emit(sample(6_000.0))
        var d = controller.state.value.sensor
        assertEquals(listOf(3, 1, 0, 2, 1), listOf(d.received, d.admitted, d.rejected, d.deferred, d.replaced))
        assertNull(d.lastRejection, "a cooldown holds a reading back rather than rejecting it (DC-069)")
        assertNull(d.cycle, "a deferred reading leaves no cycle behind")
        assertEquals(CycleResult.APPLIED, d.lastCycle?.result)

        advanceUntilIdle()
        sensor.flow.emit(sample(6_000.0))
        d = controller.state.value.sensor
        assertEquals(listOf(4, 2, 1, 2, 1), listOf(d.received, d.admitted, d.rejected, d.deferred, d.replaced))
        assertEquals(SampleRejection.DEAD_BAND, d.lastRejection?.reason)
        scope.cancel()
    }

    @Test
    fun midCycleReading_isDeferred_andKeepsTheRunningCycle_DC069() = runTest {
        val sensor = FakeSensor()
        val (controller, scope) =
            newController(sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime })
        controller.start()

        sensor.flow.emit(sample(10.0))
        sensor.flow.emit(sample(5_000.0))
        val during = controller.state.value.sensor
        assertNull(during.lastRejection, "a mid-cycle reading is held, not rejected as MUTEX")
        assertEquals(1, during.deferred)
        assertEquals(CycleStage.ANIMATE, during.cycle?.stage, "the deferral must not erase the cycle in flight")
        assertEquals(1_000L, during.cycle?.startMs)

        advanceUntilIdle()
        val after = controller.state.value.sensor
        assertNull(after.cycle)
        assertEquals(CycleResult.APPLIED, after.lastCycle?.result)
        assertEquals(listOf(2, 2, 0), listOf(after.received, after.admitted, after.rejected))
        scope.cancel()
    }

    @Test
    fun lowAccuracy_isRejectedAsACCURACY_whenTrustIsOff_DC066() = runTest {
        val sensor = FakeSensor()
        val untrusting = settings.copy(trustUnreliableSensor = false)
        val (controller, scope) =
            newController(sensor, FakeBrightness(), clock = { 1_000L }, settingsProvider = { untrusting })
        controller.start()

        sensor.flow.emit(sample(10.0, accuracy = 1))
        advanceUntilIdle()
        assertEquals(
            SampleRejectionRecord(SampleRejection.ACCURACY, 1_000L, trustUnreliable = false),
            controller.state.value.sensor.lastRejection,
            "the trust setting in effect is part of the record (plan §5 attribution)",
        )
        assertEquals(0, controller.state.value.sensor.admitted)
        scope.cancel()
    }

    @Test
    fun pausedAndDisabled_eachNameTheirReason_DC066() = runTest {
        val sensor = FakeSensor()
        var current = settings
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L }, settingsProvider = { current },
        )
        controller.start()
        advanceUntilIdle()
        controller.pause()
        advanceUntilIdle()
        sensor.flow.emit(sample(10.0))
        advanceUntilIdle()
        assertEquals(SampleRejection.PAUSED, controller.state.value.sensor.lastRejection?.reason)

        controller.resume()
        advanceUntilIdle()
        current = settings.copy(serviceEnabled = false)
        sensor.flow.emit(sample(10.0))
        advanceUntilIdle()
        assertEquals(SampleRejection.SERVICE_DISABLED, controller.state.value.sensor.lastRejection?.reason)
        assertEquals(2, controller.state.value.sensor.rejected)
        scope.cancel()
    }

    @Test
    fun act19Stop_isTheLastCyclesResult_DC066() = runTest {
        val sensor = FakeSensor()
        var nowMs = 1_000L
        val (controller, scope) = newController(sensor, FakeBrightness(), clock = { nowMs + testScheduler.currentTime })
        controller.start()
        for (lux in listOf(100.0, 30.0, 45.0)) {
            sensor.flow.emit(sample(lux))
            advanceUntilIdle()
            nowMs += 60_000L
        }
        val d = controller.state.value.sensor
        assertEquals(CycleResult.DEAD_BAND_STOP, d.lastCycle?.result)
        assertEquals(3, d.admitted)
        scope.cancel()
    }

    @Test
    fun eachRegistration_recordsItsCause_andItsFirstCallback_DC066() = runTest {
        val sensor = FakeSensor()
        val log = SensorCallbackLog()
        var offsetMs = 1_000L
        val (controller, scope) =
            newController(sensor, FakeBrightness(), clock = { offsetMs + testScheduler.currentTime }, callbackLog = log)
        controller.start()
        assertEquals(RegistrationCause.START, log.state.value.cause)
        assertEquals(true, log.state.value.listenerRegistered)
        assertNull(log.state.value.first)

        sensor.flow.emit(sample(10.0, seq = 1))
        sensor.flow.emit(sample(20.0, seq = 2))
        advanceUntilIdle()
        assertEquals(10.0, log.state.value.first?.lux)
        assertEquals(20.0, log.state.value.last?.lux)

        controller.onScreenOff()
        advanceUntilIdle()
        offsetMs = 9_000L - testScheduler.currentTime
        controller.onScreenOn()
        advanceUntilIdle()
        assertEquals(RegistrationCause.WAKE, log.state.value.cause)
        assertEquals(9_000L, log.state.value.registeredAtMs)
        assertNull(log.state.value.first, "no event has arrived since the wake")
        assertEquals(20.0, log.state.value.last?.lux, "the last callback survives, stamped before the wake")
        assertEquals(0, controller.state.value.sensor.received, "counters are per registration")

        sensor.flow.emit(sample(0.0, accuracy = 3, seq = 1))
        advanceUntilIdle()
        assertEquals(SensorCallback(0.0, 3, 1, 0L, 0L, 9_000L), log.state.value.first)
        scope.cancel()
    }

    private class EmitOnRegisterSensor(private val initial: LightSample) : LightSensorSource {
        var registrations = 0
        override fun samples(onRegistered: (Boolean) -> Unit, onCallback: (LightSample) -> Unit): Flow<LightSample> =
            flow {
                registrations++
                onRegistered(true)
                emit(initial)
                awaitCancellation()
            }.onEach(onCallback)
    }

    @Test
    fun theReadingEmittedOnRegistration_isEvaluated_whenSettingsLoadLate_DC067() = runTest {
        val sensor = EmitOnRegisterSensor(sample(100.0, seq = 1))
        val brightness = FakeBrightness()
        val gate = CompletableDeferred<AabSettings>()
        val (controller, scope) =
            newController(sensor, brightness, clock = { 1_000L }, settingsProvider = { gate.await() })
        controller.start()
        gate.complete(settings)
        advanceUntilIdle()

        val d = controller.state.value.sensor
        assertNull(d.lastRejection, "the start's first reading must not be dropped as SETTINGS_NOT_LOADED")
        assertEquals(1, d.admitted)
        assertEquals(100.0, controller.state.value.lastRawLux)
        assertTrue(brightness.writes.isNotEmpty(), "the first reading must reach the screen")
        scope.cancel()
    }

    @Test
    fun theSensorRegisters_onlyAfterSettingsResolve_DC067() = runTest {
        val sensor = EmitOnRegisterSensor(sample(100.0, seq = 1))
        val log = SensorCallbackLog()
        val gate = CompletableDeferred<AabSettings>()
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L }, settingsProvider = { gate.await() }, callbackLog = log,
        )
        controller.start()
        assertEquals(0, sensor.registrations)
        assertNull(log.state.value.cause)
        assertEquals(0, controller.state.value.sensor.received)

        gate.complete(settings)
        advanceUntilIdle()
        assertEquals(1, sensor.registrations)
        assertEquals(RegistrationCause.START, log.state.value.cause)
        assertEquals(1, controller.state.value.sensor.received)
        scope.cancel()
    }

    @Test
    fun aStopLandingBetweenSettingsLoadAndRegistration_registersNothing_DC067() = runTest {
        val sensor = EmitOnRegisterSensor(sample(100.0, seq = 1))
        val log = SensorCallbackLog()
        lateinit var controller: BrightnessPipelineController
        val scope = CoroutineScope(StandardTestDispatcher(testScheduler))
        controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = FakeBrightness(), brightnessObserver = FakeObserver(),
            settingsProvider = { controller.stop(); settings }, scope = scope, clock = { 1_000L }, callbackLog = log,
        )
        controller.start()
        advanceUntilIdle()

        assertEquals(0, sensor.registrations, "a stopped service must not be left holding the light sensor")
        assertNull(log.state.value.cause)
        scope.cancel()
    }

    @Test
    fun aFinalReadingDuringTheAnimation_isEvaluatedWithNoFurtherCallback_DC069() = runTest {
        val sensor = FakeSensor()
        val (controller, scope) =
            newController(sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime })
        controller.start()
        sensor.flow.emit(sample(10.0))
        assertEquals(CycleStage.ANIMATE, controller.state.value.sensor.cycle?.stage)

        sensor.flow.emit(sample(5_000.0))
        advanceUntilIdle()

        assertEquals(5_000.0, controller.state.value.lastRawLux, "the final reading must be evaluated")
        scope.cancel()
    }

    @Test
    fun aFinalReadingDuringTheCooldown_isEvaluatedWhenItExpires_DC069() = runTest {
        val sensor = FakeSensor()
        val instant = settings.copy(debugLevel = DebugCategory.SKIP_ANIMATIONS.level)
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime }, settingsProvider = { instant },
        )
        controller.start()
        sensor.flow.emit(sample(10.0))
        val cooldownMs = controller.state.value.throttleMs!!
        assertTrue(cooldownMs > 0, "the first cycle must leave a cooldown")

        sensor.flow.emit(sample(5_000.0))
        assertEquals(10.0, controller.state.value.lastRawLux, "no cycle starts inside the cooldown")
        advanceUntilIdle()

        val s = controller.state.value
        assertEquals(5_000.0, s.lastRawLux, "the final reading must be evaluated once the cooldown ends")
        assertEquals(1_000L + cooldownMs, s.lastAcceptedMs)
        scope.cancel()
    }

    private class EvalTrace(private val now: () -> Long) : DebugSink {
        data class Eval(val lux: Double, val atMs: Long)
        val evals = mutableListOf<Eval>()
        var onEval: (Eval) -> Unit = {}
        val luxes: List<Double> get() = evals.map { it.lux }
        override fun emit(category: DebugCategory, activeLevel: Int, message: () -> String) {
            if (category != DebugCategory.LIGHT_EVAL) return
            val lux = message().substringAfter("lux ").substringBefore("→").toDouble()
            Eval(lux, now()).also { evals += it; onEval(it) }
        }
    }

    @Test
    fun oneSlot_aNewerReadingReplacesIt_andNothingQueues_DC069() = runTest {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime }, debugSink = trace,
        )
        controller.start()
        sensor.flow.emit(sample(10.0))
        for (lux in listOf(1_000.0, 2_000.0, 3_000.0)) sensor.flow.emit(sample(lux))
        advanceUntilIdle()

        assertEquals(listOf(10.0, 3_000.0), trace.luxes, "only the newest held reading runs, and once")
        val d = controller.state.value.sensor
        assertEquals(listOf(4, 2, 0, 3, 2), listOf(d.received, d.admitted, d.rejected, d.deferred, d.replaced))
        scope.cancel()
    }

    @Test
    fun flickerFasterThanTheCooldown_chasesNoGhosts_andEvaluatesTheFinalReading_DC069() = runTest {
        flickerChasesNoGhosts(settings)
    }

    @Test
    fun flickerAtTheV3AnimationTiming_chasesNoGhosts_DD030() = runTest {
        flickerChasesNoGhosts(settings.copy(animSteps = 20, minWaitMs = 25, maxWaitMs = 65, throttleDefaultMs = 1_310L))
    }

    private suspend fun TestScope.flickerChasesNoGhosts(timing: AabSettings) {
        val sensor = FakeSensor()
        val clock = { 1_000L + testScheduler.currentTime }
        val trace = EvalTrace(clock)
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = clock, settingsProvider = { timing }, debugSink = trace,
        )
        var newest = Double.NaN
        val violations = mutableListOf<String>()
        trace.onEval = { e ->
            val s = controller.state.value
            if (kotlin.math.abs(e.lux - newest) > 1e-3) violations += "${e.lux} ran while $newest was newest"
            val since = s.lastAcceptedMs?.let { e.atMs - it }
            if (since != null && since < s.throttleMs!!) violations += "${e.lux} ran ${since}ms into a ${s.throttleMs}ms cooldown"
        }
        var stops = 0
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            var seen: CompletedCycle? = null
            controller.state.collect { st ->
                val c = st.sensor.lastCycle
                if (c != null && c !== seen) {
                    seen = c
                    if (c.result == CycleResult.DEAD_BAND_STOP) {
                        stops++
                        val raw = st.lastRawLux ?: Double.NaN
                        if (!(kotlin.math.abs(raw - newest) <= 1e-3)) violations += "act19 stopped $raw while $newest was newest"
                    }
                }
            }
        }
        controller.start()

        repeat(300) { i ->
            newest = if (i % 2 == 0) 2_000.0 + i else 5.0 + i / 1_000.0
            sensor.flow.emit(sample(newest))
            advanceTimeBy(100L)
        }
        newest = 400.0
        val steadyAt = clock()
        sensor.flow.emit(sample(newest))
        advanceUntilIdle()

        assertEquals(emptyList(), violations)
        val reached = trace.luxes.indexOf(400.0)
        val flicker = trace.luxes.take(reached + 1)
        assertEquals(flicker.distinct(), flicker, "no reading is evaluated twice")
        assertTrue(trace.luxes.drop(reached).all { it == 400.0 }, "DC-070: only the final reading is settled toward")
        assertTrue(trace.evals.size < 150, "cycles are paced by the cooldown, not by the readings: ${trace.evals.size}")
        val s = controller.state.value
        assertEquals(
            s.sensor.admitted + s.sensor.settling, trace.evals.size + stops,
            "every admitted cycle is evaluated or act19-stopped on the newest reading, so none hides a ghost",
        )
        assertFalse(s.unsettled, "DC-070: the run ends settled into the final reading's band")
        val boundMs = 2 * (timing.animSteps.toLong() * timing.maxWaitMs + 10L)
        assertTrue(trace.evals[reached].atMs - steadyAt <= boundMs, "within one cycle plus one cooldown")
        scope.cancel()
    }

    @Test
    fun aReturnIntoTheBand_supersedesAHeldExcursion_soNoGhostRuns_DC069() = runTest {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val instant = settings.copy(debugLevel = DebugCategory.SKIP_ANIMATIONS.level)
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime },
            settingsProvider = { instant }, debugSink = trace,
        )
        controller.start()
        sensor.flow.emit(sample(100.0))
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(1_000.0))
        sensor.flow.emit(sample(10.0))
        sensor.flow.emit(sample(1_001.0))
        advanceUntilIdle()

        assertEquals(listOf(100.0, 1_000.0), trace.luxes, "the light came back before the cooldown ended")
        val d = controller.state.value.sensor
        assertEquals(1, d.replaced)
        assertEquals(SampleRejection.DEAD_BAND, d.lastRejection?.reason, "1 001 lx is judged against the new band")
        scope.cancel()
    }

    @Test
    fun aReturnDuringTheAnimation_isJudgedAgainstTheNewBand_notTheOld_DC069() = runTest {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime }, debugSink = trace,
        )
        controller.start()
        for (lux in listOf(10.0, 100.0)) {
            sensor.flow.emit(sample(lux))
            advanceUntilIdle()
            advanceTimeBy(60_000L)
        }
        sensor.flow.emit(sample(1_000.0))
        assertEquals(CycleStage.ANIMATE, controller.state.value.sensor.cycle?.stage)
        sensor.flow.emit(sample(100.0))
        advanceUntilIdle()

        assertEquals(listOf(10.0, 100.0, 1_000.0, 100.0), trace.luxes.take(4), "100 lx is outside 1 000 lx's band")
        assertTrue(trace.luxes.drop(4).all { it == 100.0 }, "DC-070: then settles toward 100 lx only")
        scope.cancel()
    }

    private class HoldingAnimationRunner(
        private val brightness: ScreenBrightnessController,
        private val holdMs: Long = 1_000L,
    ) : AnimationRunner(brightness) {
        override suspend fun animate(from: Int, to: Int, steps: Int, waitMs: Long, detectOverrides: Boolean): AnimationOutcome {
            kotlinx.coroutines.delay(holdMs)
            val landed = brightness.write(to)
            return AnimationOutcome.Completed(lastAcknowledged = landed, lastResult = landed)
        }
    }

    private suspend fun TestScope.heldReadingAfter(
        resumeAfterwards: Boolean = false,
        control: (BrightnessPipelineController, FakeBrightness) -> Unit,
    ): Pair<List<Double>, PipelineState> {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope) = newController(
            sensor, brightness, clock = { 1_000L + testScheduler.currentTime },
            animationRunner = HoldingAnimationRunner(brightness), debugSink = trace,
        )
        controller.start()
        sensor.flow.emit(sample(10.0))
        sensor.flow.emit(sample(5_000.0))
        assertEquals(1, controller.state.value.sensor.deferred)
        control(controller, brightness)
        advanceUntilIdle()
        val state = controller.state.value
        if (resumeAfterwards) {
            controller.resume()
            advanceUntilIdle()
        }
        scope.cancel()
        return trace.luxes to state
    }

    @Test
    fun aHeldReading_isDiscardedByAQueuedScreenOff_DC069() = runTest {
        val (luxes, s) = heldReadingAfter { c, _ -> c.onScreenOff() }
        assertEquals(listOf(10.0), luxes)
        assertEquals(SampleRejection.SCREEN_OFF, s.sensor.lastRejection?.reason)
    }

    @Test
    fun aHeldReading_isDiscardedByAQueuedPause_DC069() = runTest {
        val (luxes, s) = heldReadingAfter(resumeAfterwards = true) { c, _ -> c.pause() }
        assertEquals(listOf(10.0), luxes)
        assertEquals(SampleRejection.PAUSED, s.sensor.lastRejection?.reason)
    }

    @Test
    fun aHeldReading_isDiscardedByAQueuedOverride_DC069() = runTest {
        val (luxes, s) = heldReadingAfter(resumeAfterwards = true) { c, brightness ->
            c.postOverrideDetected(200, OverrideSource.OBSERVER)
            backgroundScope.launch { kotlinx.coroutines.delay(1_500L); brightness.current = 200 }
        }
        assertTrue(s.pausedByOverride, "the queued override must commit")
        assertEquals(listOf(10.0), luxes)
    }

    @Test
    fun aHeldReading_isDiscardedByStop_DC069() = runTest {
        val (luxes, s) = heldReadingAfter { c, _ -> c.stop() }
        assertEquals(listOf(10.0), luxes)
        assertEquals(SampleRejection.SERVICE_DISABLED, s.sensor.lastRejection?.reason, "counted, not stranded")
    }

    @Test
    fun aHeldReading_isDiscardedAcrossASleepAndWake_DC069() = runTest {
        val (luxes, s) = heldReadingAfter { c, _ -> c.onScreenOff(); c.onScreenOn() }
        assertEquals(listOf(10.0), luxes)
        assertNull(s.lastRawLux, "nothing from before the sleep may run after the wake")
    }

    private suspend fun TestScope.busyConsumer(
        sensor: FakeSensor,
        trace: EvalTrace,
    ): Triple<BrightnessPipelineController, CoroutineScope, CompletableDeferred<Unit>> {
        val hold = CompletableDeferred<Unit>()
        var holding = false
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime },
            settingsProvider = { if (holding) hold.await(); settings }, debugSink = trace,
        )
        controller.start()
        sensor.flow.emit(sample(10.0))
        advanceUntilIdle()
        advanceTimeBy(60_000L)
        holding = true
        controller.postOverrideDetected(0, OverrideSource.OBSERVER)
        runCurrent()
        return Triple(controller, scope, hold)
    }

    @Test
    fun aTickQueuedBehindAScreenOff_runsNoCycleAfterHibernate_DC069() = runTest {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope, hold) = busyConsumer(sensor, trace)
        controller.onScreenOff()
        sensor.flow.emit(sample(5_000.0))
        hold.complete(Unit)
        advanceUntilIdle()

        assertEquals(listOf(10.0), trace.luxes)
        assertTrue(controller.state.value.hibernated)
        assertNull(controller.state.value.lastRawLux)
        scope.cancel()
    }

    @Test
    fun aReadingThatArrivesBehindAQueuedPause_neverRunsAheadOfIt_DC069() = runTest {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope, hold) = busyConsumer(sensor, trace)
        sensor.flow.emit(sample(5_000.0))
        controller.pause()
        sensor.flow.emit(sample(9_000.0))
        hold.complete(Unit)
        advanceUntilIdle()

        assertEquals(listOf(10.0), trace.luxes, "5 000 lx was superseded, and 9 000 lx must wait for the pause")
        val s = controller.state.value
        assertTrue(s.paused)
        assertEquals(SampleRejection.PAUSED, s.sensor.lastRejection?.reason)
        assertEquals(1, s.sensor.replaced)
        scope.cancel()
    }

    /** Always aborts with [trigger] as the read that tripped the band detector. */
    private class OverridingAnimationRunner(
        private val brightness: ScreenBrightnessController,
        private val trigger: Int,
    ) : AnimationRunner(brightness) {
        override suspend fun animate(
            from: Int,
            to: Int,
            steps: Int,
            waitMs: Long,
            detectOverrides: Boolean,
        ): AnimationOutcome {
            val ack = brightness.write(to)
            return AnimationOutcome.Overridden(ack, triggerObserved = trigger)
        }
    }

    private val dark = settings.copy(minBrightness = 0)

    private fun targetFor(lux: Double, s: AabSettings) = BrightnessEngine().evaluate(
        BrightnessPolicyInput(lux = lux, time = TimeContext(secondsOfDay = 0.0), curve = s.toBrightnessCurveConfig()),
    ).targetBrightness

    /** The agreed tolerance: smoothed lux inside the band stored for the reading, and the screen at its target. */
    private fun assertSettled(s: PipelineState, reading: Double, cfg: AabSettings = dark) {
        assertFalse(s.unsettled, "smoothed ${s.smoothedLux} outside ${s.threshAbsLow}–${s.threshAbsHigh}")
        assertEquals(reading, s.lastRawLux!!, 1e-3)
        assertEquals(targetFor(s.smoothedLux!!, cfg), s.targetBrightness, "the target is the settled smoothed lux's")
        assertEquals(0, s.settlingSteps)
        val d = s.sensor
        assertEquals(d.received, d.admitted + d.rejected + d.replaced, "every callback ends admitted, rejected or replaced")
    }

    private suspend fun TestScope.dropThenSilence(
        from: Double,
        to: Double,
        cfg: AabSettings = dark,
        brightness: FakeBrightness = FakeBrightness(),
        dimming: DimmingCoordinator = NoOpDimmingCoordinator,
    ): Triple<BrightnessPipelineController, CoroutineScope, EvalTrace> {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope) = newController(
            sensor, brightness, clock = { 1_000L + testScheduler.currentTime },
            settingsProvider = { cfg }, debugSink = trace, dimming = dimming,
        )
        controller.start()
        sensor.flow.emit(sample(from))
        advanceUntilIdle()
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(to))
        advanceUntilIdle()
        return Triple(controller, scope, trace)
    }

    @Test
    fun unchanged_meansTheStoredBandOrTheReadingItself_notTheStretchedRange_DC070() {
        val s = PipelineState(threshAbsLow = 0.0, threshAbsHigh = 0.1, lastRawLux = 0.15)
        assertTrue(s.unchanged(0.05))
        assertTrue(s.unchanged(0.15))
        assertFalse(s.unchanged(0.12), "a new reading between the band and the old one is not a repeat")
    }

    @Test
    fun oneReadingThenSilence_settlesIntoTheBand_atZero_DC070() = runTest {
        val (controller, scope, trace) = dropThenSilence(160.0, 0.0)
        val s = controller.state.value
        assertSettled(s, 0.0)
        assertEquals(0, s.targetBrightness)
        assertEquals(CycleResult.SETTLED, s.sensor.lastCycle?.result)
        assertTrue(s.sensor.settling > 0, "the continuation ran without a callback")
        assertEquals(listOf(2, 2, 0), listOf(s.sensor.received, s.sensor.admitted, s.sensor.rejected))
        assertTrue(trace.luxes.drop(1).all { it == 0.0 }, "only the final reading is settled toward: ${trace.luxes}")
        assertTrue(trace.evals.size - 2 <= BrightnessEngine.MAX_SETTLING_STEPS, "bounded: ${trace.evals.size}")
        val cycles = trace.evals.size
        advanceTimeBy(600_000L)
        assertEquals(cycles, trace.evals.size, "no timer re-evaluates a settled result")
        scope.cancel()
    }

    @Test
    fun oneReadingThenSilence_settlesIntoTheBand_aboveZero_DC070() = runTest {
        val (controller, scope, _) = dropThenSilence(1_000.0, 100.0)
        val s = controller.state.value
        assertSettled(s, 100.0)
        assertTrue(s.smoothedLux!! > 100.0, "the band's edge, not the reading: ${s.smoothedLux}")
        scope.cancel()
    }

    @Test
    fun repeatedCallbacks_settleIntoTheBand_DC070() = runTest {
        for ((from, to) in listOf(160.0 to 0.0, 1_000.0 to 100.0)) {
            val sensor = FakeSensor()
            val trace = EvalTrace { testScheduler.currentTime }
            val (controller, scope) = newController(
                sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime },
                settingsProvider = { dark }, debugSink = trace,
            )
            controller.start()
            sensor.flow.emit(sample(from))
            advanceUntilIdle()
            advanceTimeBy(60_000L)
            repeat(80) {
                sensor.flow.emit(sample(to))
                advanceTimeBy(250L)
            }
            advanceUntilIdle()
            val s = controller.state.value
            assertSettled(s, to)
            assertTrue(s.sensor.admitted > 2, "unchanged callbacks were admitted while unsettled")
            assertEquals(SampleRejection.DEAD_BAND, s.sensor.lastRejection?.reason, "and refused once settled")
            scope.cancel()
        }
    }

    @Test
    fun aBrighterReadingMidSettle_supersedesTheDarkContinuation_DC070() = runTest {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime },
            settingsProvider = { dark }, debugSink = trace,
        )
        controller.start()
        sensor.flow.emit(sample(160.0))
        advanceUntilIdle()
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(0.0))
        runCurrent()
        assertEquals(CycleStage.ANIMATE, controller.state.value.sensor.cycle?.stage, "the dark transition is under way")
        sensor.flow.emit(sample(5_000.0))
        advanceUntilIdle()

        val s = controller.state.value
        assertSettled(s, 5_000.0)
        val bright = trace.luxes.indexOf(5_000.0)
        assertTrue(bright > 0 && trace.luxes.drop(bright).all { it == 5_000.0 }, "the dark continuation never resumes: ${trace.luxes}")
        scope.cancel()
    }

    @Test
    fun aSettledRepeat_isRefusedAndSchedulesNothing_DC070() = runTest {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime },
            settingsProvider = { dark }, debugSink = trace,
        )
        controller.start()
        sensor.flow.emit(sample(160.0))
        advanceUntilIdle()
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(0.0))
        advanceUntilIdle()
        val cycles = trace.evals.size
        val before = controller.state.value
        sensor.flow.emit(sample(0.0))
        advanceUntilIdle()

        val s = controller.state.value
        assertEquals(cycles, trace.evals.size)
        assertEquals(SampleRejection.DEAD_BAND, s.sensor.lastRejection?.reason)
        assertEquals(before.smoothedLux, s.smoothedLux)
        assertEquals(before.targetBrightness, s.targetBrightness)
        scope.cancel()
    }

    @Test
    fun aRepeatHeldThroughTheFinalCycle_isRefusedAtOnce_armingNoTimer_DC070() = runTest {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val (controller, scope) = newController(
            sensor, brightness, clock = { 1_000L + testScheduler.currentTime }, settingsProvider = { dark },
        )
        controller.start()
        sensor.flow.emit(sample(160.0))
        advanceUntilIdle()
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(0.0))
        var lastClaim = -1
        repeat(5_000) {
            val cycle = controller.state.value.sensor.cycle
            if (cycle?.stage == CycleStage.ANIMATE && cycle.claim != lastClaim) {
                lastClaim = cycle.claim
                sensor.flow.emit(sample(0.0))
            }
            advanceTimeBy(5L)
        }
        val s = controller.state.value
        assertSettled(s, 0.0)
        assertEquals(CycleResult.SETTLED, s.sensor.lastCycle?.result)
        assertEquals(SampleRejection.DEAD_BAND, s.sensor.lastRejection?.reason)
        assertEquals(s.sensor.lastCycle?.endMs, s.sensor.lastRejection?.atMs, "refused as the cycle ended, not after a cooldown")
        scope.cancel()
    }

    private suspend fun TestScope.settlingInterruptedBy(
        control: (BrightnessPipelineController, FakeBrightness) -> Unit,
    ): Pair<List<Double>, BrightnessPipelineController> {
        val sensor = FakeSensor()
        val brightness = FakeBrightness()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope) = newController(
            sensor, brightness, clock = { 1_000L + testScheduler.currentTime },
            animationRunner = HoldingAnimationRunner(brightness), settingsProvider = { dark }, debugSink = trace,
        )
        controller.start()
        sensor.flow.emit(sample(160.0))
        advanceUntilIdle()
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(0.0))
        runCurrent()
        assertEquals(CycleStage.ANIMATE, controller.state.value.sensor.cycle?.stage)
        val evaluated = trace.evals.size
        control(controller, brightness)
        advanceTimeBy(600_000L)
        val luxes = trace.luxes.drop(evaluated)
        scope.cancel()
        return luxes to controller
    }

    @Test
    fun aQueuedPause_stopsTheContinuation_andResumeFinishesIt_DC070() = runTest {
        val (after, controller) = settlingInterruptedBy { c, _ -> c.pause() }
        assertEquals(emptyList(), after, "nothing settles while paused")
        assertTrue(controller.state.value.paused)
    }

    @Test
    fun aQueuedOverride_stopsTheContinuation_DC070() = runTest {
        val (after, controller) = settlingInterruptedBy { c, brightness ->
            c.postOverrideDetected(200, OverrideSource.OBSERVER)
            backgroundScope.launch { kotlinx.coroutines.delay(1_500L); brightness.current = 200 }
        }
        assertTrue(controller.state.value.pausedByOverride)
        assertTrue(after.size <= 1, "at most the cycle already claimed runs: $after")
    }

    @Test
    fun aQueuedScreenOffOrStop_stopsTheContinuation_DC070() = runTest {
        for (control in listOf<(BrightnessPipelineController) -> Unit>({ it.onScreenOff() }, { it.stop() })) {
            val (after, controller) = settlingInterruptedBy { c, _ -> control(c) }
            assertTrue(after.size <= 1, "at most the cycle already claimed runs: $after")
            assertFalse(controller.state.value.unsettled && controller.state.value.serviceOn)
        }
    }

    @Test
    fun resumeAfterAPause_finishesTheSettling_DC070() = runTest {
        val sensor = FakeSensor()
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime }, settingsProvider = { dark },
        )
        controller.start()
        sensor.flow.emit(sample(160.0))
        advanceUntilIdle()
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(0.0))
        runCurrent()
        controller.pause()
        advanceUntilIdle()
        assertTrue(controller.state.value.unsettled)
        controller.resume()
        advanceUntilIdle()
        assertSettled(controller.state.value, 0.0)
        scope.cancel()
    }

    @Test
    fun aNewSensorSession_doesNotContinueTheOldOne_DC070() = runTest {
        val sensor = FakeSensor()
        val trace = EvalTrace { testScheduler.currentTime }
        val (controller, scope) = newController(
            sensor, FakeBrightness(), clock = { 1_000L + testScheduler.currentTime },
            settingsProvider = { dark }, debugSink = trace,
        )
        controller.start()
        sensor.flow.emit(sample(160.0))
        advanceUntilIdle()
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(0.0))
        while (!controller.state.value.unsettled) advanceTimeBy(5L)
        controller.stop()
        advanceUntilIdle()
        val evaluated = trace.evals.size
        controller.start()
        advanceUntilIdle()
        controller.reapply()
        advanceTimeBy(600_000L)
        assertEquals(evaluated, trace.evals.size, "a restart waits for its own first reading")
        scope.cancel()
    }

    @Test
    fun underThePwmFloorAndSuperDimming_settlingIsJudgedOnSmoothedLux_DC070() = runTest {
        val pwm = dark.copy(pwmSensitive = true, dimmingThreshold = 15)
        val brightness = FakeBrightness()
        val dimming = FakeDimming()
        val (controller, scope, _) = dropThenSilence(160.0, 0.0, pwm, brightness, dimming)
        val s = controller.state.value
        assertSettled(s, 0.0, pwm)
        assertEquals(0, s.targetBrightness, "perceived target (D-109)")
        assertEquals(15, brightness.current, "the hardware holds the PWM floor (D-050)")
        assertEquals(0, dimming.applied.last(), "super dimming got the settled perceived target")
        scope.cancel()
    }

    private val noonUtcMs = 12 * 3_600_000L

    @Test
    fun reapply_publishesTheScaleItApplied_DD062() = runTest {
        val sensor = FakeSensor()
        var current = settings
        val (controller, scope) = newController(
            sensor, clock = { noonUtcMs + testScheduler.currentTime }, settingsProvider = { current },
        )
        controller.start()
        sensor.flow.emit(sample(100.0))
        advanceUntilIdle()
        assertEquals(1.0, controller.state.value.scaleDynamic)

        current = settings.copy(scalingEnabled = true)
        controller.reapply()
        advanceUntilIdle()
        val s = controller.state.value
        assertEquals(1.15, s.scaleDynamic, "the card showed the last cycle's 1.000 (owner, 2026-10-09)")
        assertTrue(s.scalingUse)
        assertTrue(s.scaleDynamicCompress != 1.0, "the compressed scale the reapply wrote with")
        scope.cancel()
    }

    @Test
    fun deadBandStop_publishesTheCurrentScale_DD062() = runTest {
        val sensor = FakeSensor()
        var current = settings
        val (controller, scope) = newController(
            sensor, clock = { noonUtcMs + testScheduler.currentTime }, settingsProvider = { current },
        )
        controller.start()
        sensor.flow.emit(sample(100.0))
        advanceUntilIdle()
        val compress = controller.state.value.scaleDynamicCompress

        current = settings.copy(scalingEnabled = true)
        advanceTimeBy(60_000L)
        sensor.flow.emit(sample(100.5))
        advanceUntilIdle()
        val s = controller.state.value
        assertEquals(CycleResult.DEAD_BAND_STOP, s.sensor.lastCycle?.result)
        assertEquals(1.15, s.scaleDynamic)
        assertEquals(compress, s.scaleDynamicCompress, "task661 does not run on a dead-band stop")
        scope.cancel()
    }

    private val placeholderWindows = CircadianWindows(
        morningStart = 6 * 3600.0, morningEnd = 8 * 3600.0, eveningStart = 18 * 3600.0, eveningEnd = 20 * 3600.0,
        sunlightDurationMinutes = 720.0, isPolar = false,
    )

    private fun scaleTickTest(
        startMs: Long,
        settingsProvider: suspend () -> AabSettings,
        brightness: FakeBrightness = FakeBrightness(),
        body: suspend TestScope.(BrightnessPipelineController, FakeSensor) -> Unit,
    ) = runTest {
        val sensor = FakeSensor()
        val scope = CoroutineScope(UnconfinedTestDispatcher(testScheduler))
        val controller = BrightnessPipelineController(
            lightSensor = sensor, brightness = brightness, brightnessObserver = FakeObserver(),
            settingsProvider = settingsProvider, scope = scope, clock = { startMs + testScheduler.currentTime },
            circadianWindowsProvider = { placeholderWindows },
            scaleRefreshPeriodMs = CircadianScaleRefresh.PERIOD_MS,
        )
        try {
            body(controller, sensor)
        } finally {
            scope.cancel()
        }
    }

    private val scaling = settings.copy(scalingEnabled = true)
    private val at1828Utc = 18 * 3_600_000L + 28 * 60_000L
    private val firstCycleMs = 60_000L

    @Test
    fun scaleTick_refreshesTheScaleInsideAnEveningRamp_writesNothing_DD063() {
        val brightness = FakeBrightness()
        scaleTickTest(at1828Utc, { scaling }, brightness) { controller, sensor ->
            controller.start()
            sensor.flow.emit(sample(100.0))
            advanceTimeBy(firstCycleMs)
            val cycleScale = assertNotNull(controller.state.value.scaleDynamic)
            val writes = brightness.writes.toList()

            advanceTimeBy(CircadianScaleRefresh.PERIOD_MS * 2 - firstCycleMs + 1)
            val scale = assertNotNull(controller.state.value.scaleDynamic)
            assertTrue(scale < cycleScale, "the evening ramp moved on from $cycleScale by 18:32 UTC: $scale")
            val lastTickMs = at1828Utc + CircadianScaleRefresh.PERIOD_MS * 2
            assertEquals(liveDynamicScale(lastTickMs, placeholderWindows, scaling).scaleDynamic, scale)
            assertEquals(writes, brightness.writes, "act82's task544 call dead-band-stops: no brightness write")
        }
    }

    @Test
    fun scaleTick_outsideTheRamps_leavesTheScale_DD063() {
        var current = settings
        scaleTickTest(12 * 3_600_000L, { current }) { controller, sensor ->
            controller.start()
            sensor.flow.emit(sample(100.0))
            advanceTimeBy(firstCycleMs)
            assertEquals(1.0, controller.state.value.scaleDynamic)
            current = scaling
            advanceTimeBy(CircadianScaleRefresh.PERIOD_MS * 3 + 1)
            runCurrent()
            assertEquals(1.0, controller.state.value.scaleDynamic, "prof758's gate holds only inside a ramp")
        }
    }

    @Test
    fun scaleTick_stopsWithTheService_DD063() = scaleTickTest(at1828Utc, { scaling }) { controller, sensor ->
        controller.start()
        sensor.flow.emit(sample(100.0))
        advanceTimeBy(firstCycleMs)
        val cycleScale = assertNotNull(controller.state.value.scaleDynamic)
        controller.stop()
        advanceTimeBy(CircadianScaleRefresh.PERIOD_MS * 2 + 1)
        runCurrent()
        assertEquals(cycleScale, controller.state.value.scaleDynamic)
    }
}
