package com.tideo.autobrightness.app.runtime

import com.tideo.autobrightness.platform.sensor.ProximitySensorSource
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Test
import kotlin.test.assertEquals

@OptIn(ExperimentalCoroutinesApi::class)
class SwitchedProximitySourceTest {

    private class CountingProximity : ProximitySensorSource {
        val flow = MutableSharedFlow<Boolean>(extraBufferCapacity = 8)
        var active = 0
        var registrations = 0
        override fun near(): Flow<Boolean> =
            flow.onStart { active++; registrations++ }.onCompletion { active-- }
    }

    @Test
    fun on_registersAndPassesReadingsThrough() = runTest(UnconfinedTestDispatcher()) {
        val sensor = CountingProximity()
        var flips = 0
        val seen = mutableListOf<Boolean>()
        val job = launch { SwitchedProximitySource(sensor, MutableStateFlow(true)) { flips++ }.near().collect { seen += it } }
        sensor.flow.emit(true)
        sensor.flow.emit(false)
        assertEquals(1, sensor.active, "on must register the sensor")
        assertEquals(listOf(true, false), seen)
        assertEquals(0, flips, "the first value is no flip")
        job.cancel()
    }

    @Test
    fun off_registersNothingAndReadsFar() = runTest(UnconfinedTestDispatcher()) {
        val sensor = CountingProximity()
        var flips = 0
        val seen = mutableListOf<Boolean>()
        val job = launch { SwitchedProximitySource(sensor, MutableStateFlow(false)) { flips++ }.near().collect { seen += it } }
        sensor.flow.emit(true)
        assertEquals(0, sensor.registrations, "off must never register the sensor")
        assertEquals(listOf(false), seen, "off reads far, once")
        assertEquals(0, flips, "the first value is no flip")
        job.cancel()
    }

    @Test
    fun repeatedValue_fromAnotherKeysWrite_isNoFlip() = runTest(UnconfinedTestDispatcher()) {
        val sensor = CountingProximity()
        val enabled = MutableSharedFlow<Boolean>(replay = 1).apply { tryEmit(true) }
        var flips = 0
        val job = launch { SwitchedProximitySource(sensor, enabled) { flips++ }.near().collect {} }
        enabled.emit(true)
        assertEquals(1, sensor.registrations, "a re-emitted value must not re-register")
        assertEquals(0, flips, "nor re-run the initial brightness")
        job.cancel()
    }

    @Test
    fun flips_unregisterAndRegisterAgain_eachReportedOnce() = runTest(UnconfinedTestDispatcher()) {
        val sensor = CountingProximity()
        val enabled = MutableStateFlow(true)
        var flips = 0
        val seen = mutableListOf<Boolean>()
        val job = launch { SwitchedProximitySource(sensor, enabled) { flips++ }.near().collect { seen += it } }
        sensor.flow.emit(true)

        enabled.value = false
        assertEquals(0, sensor.active, "switching off must unregister at once")
        assertEquals(listOf(true, false), seen, "switching off while near must read far")
        assertEquals(1, flips)

        enabled.value = true
        assertEquals(1, sensor.active, "switching on again must register again")
        assertEquals(2, sensor.registrations)
        assertEquals(2, flips)
        job.cancel()
        assertEquals(0, sensor.active)
    }
}
