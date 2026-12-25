package com.tideo.autobrightness.app.probe

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.test.runTest
import kotlin.math.roundToInt
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class BrightnessProbeTest {
    private class FakeDisplay(
        var level: Float,
        val base: Float = 0f,
        val gap: Float = 14f,
        val keepsFraction: Boolean = true,
        val refuse: Boolean = false,
        val unreadable: Boolean = false,
    ) : ProbeDisplay {
        override fun setting() = 1 + ((level - base) / gap).roundToInt()
        override fun putSetting(value: Int) { level = base + (value - 1) * gap }
        override fun percent() = if (unreadable) Float.NaN else level
        override fun setPercent(value: Float) {
            if (refuse) throw SecurityException("Package android does not belong to 10484")
            level = if (keepsFraction) value else base + ((value - base) / gap).roundToInt() * gap
        }
    }

    private suspend fun probe(display: FakeDisplay) = BrightnessProbe(display) {}.run()

    @Test
    fun `reports success and restores the exact level`() = runTest {
        val display = FakeDisplay(level = 45f)
        val report = probe(display)
        assertTrue(report.startsWith("RESULT: works, all 5"), report)
        assertEquals(45f, display.level)
    }

    @Test
    fun `a phone whose lowest setting is not zero percent still succeeds`() = runTest {
        val report = probe(FakeDisplay(level = 82.5f, base = 8.6f, gap = 5.2f))
        assertTrue(report.startsWith("RESULT: works, all 5"), report)
    }

    @Test
    fun `a system that rounds to whole settings is not success`() = runTest {
        val report = probe(FakeDisplay(level = 42f, keepsFraction = false))
        assertTrue(report.startsWith("RESULT: does not work"), report)
    }

    @Test
    fun `a refused call is reported and the whole setting is restored`() = runTest {
        val display = FakeDisplay(level = 42f, refuse = true)
        val report = probe(display)
        assertTrue(report.startsWith("RESULT: does not work"), report)
        assertContains(report, "SecurityException: Package android does not belong to 10484")
        assertEquals(42f, display.level)
    }

    @Test
    fun `an invalid reading is unclear and the whole setting is restored`() = runTest {
        val display = FakeDisplay(level = 42f, unreadable = true)
        val report = probe(display)
        assertTrue(report.startsWith("RESULT: unclear"), report)
        assertEquals(42f, display.level)
    }

    @Test
    fun `a level that lands late is not reported as a failure`() = runTest {
        val slow = object : ProbeDisplay {
            var level = 42f
            var pending: Float? = null
            override fun setting() = 1
            override fun putSetting(value: Int) { level = (value - 1) * 14f; pending = null }
            override fun percent() = level
            override fun setPercent(value: Float) { pending = value }
        }
        val report = BrightnessProbe(slow) { if (it == BrightnessProbe.HOLD_MS) slow.level = slow.pending!! }.run()
        assertTrue(report.startsWith("RESULT: partly, 0 of 5"), report)
    }

    @Test
    fun `leaving mid-test still restores`() = runTest {
        for (refuse in listOf(false, true)) {
            val display = FakeDisplay(level = 42f, refuse = refuse)
            var pauses = 0
            assertFailsWith<CancellationException> {
                BrightnessProbe(display) { if (++pauses == 2) throw CancellationException("left") }.run()
            }
            assertEquals(42f, display.level)
        }
    }
}
