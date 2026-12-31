package com.tideo.autobrightness.platform.privilege

import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class ShizukuHelperStatsTest {

    @Test
    fun empty_hasNoCallTimes() {
        val stats = ShizukuHelperStats()
        assertEquals(0, stats.calls)
        assertNull(stats.lastMs)
        assertNull(stats.meanMs)
        assertNull(stats.maxMs)
    }

    @Test
    fun answers_trackLastMeanAndMax() {
        val stats = ShizukuHelperStats().onAnswer(30).onAnswer(10).onAnswer(14)
        assertEquals(3, stats.answered)
        assertEquals(14L, stats.lastMs)
        assertEquals(18L, stats.meanMs)
        assertEquals(30L, stats.maxMs)
    }

    @Test
    fun failuresAndTimeouts_countAsCallsButLeaveCallTimesAlone() {
        val stats = ShizukuHelperStats().onAnswer(12).onFailure().onTimeout().onTimeout()
        assertEquals(4, stats.calls)
        assertEquals(1, stats.failures)
        assertEquals(2, stats.timeouts)
        assertEquals(12L, stats.lastMs)
        assertEquals(12L, stats.meanMs)
    }

    @Test
    fun bindsAndStarts_countApart() {
        val stats = ShizukuHelperStats().onBind().onBind().onStart()
        assertEquals(2, stats.binds)
        assertEquals(1, stats.starts)
        assertEquals(0, stats.calls)
    }
}
