package com.tideo.autobrightness.platform.brightness

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class BrightnessScalePrefsTest {
    private lateinit var context: Context

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
    }

    @Test
    fun defaultsTo255_evenWhereTheConfigIsWider() {
        val prefs = BrightnessScalePrefs(context, deviceMaximum = { 4095 })
        assertEquals(4095, prefs.offeredMaximum)
        assertFalse(prefs.useDeviceMaximum)
        assertEquals(255, prefs.settingsApiMax())
    }

    @Test
    fun choosingTheDeviceScale_usesTheConfig_andSurvivesARestart() {
        BrightnessScalePrefs(context, deviceMaximum = { 4095 }).useDeviceMaximum = true
        val afterRestart = BrightnessScalePrefs(context, deviceMaximum = { 4095 })
        assertTrue(afterRestart.useDeviceMaximum)
        assertEquals(4095, afterRestart.settingsApiMax())
        afterRestart.useDeviceMaximum = false
        assertEquals(255, afterRestart.settingsApiMax())
    }

    @Test
    fun noChoiceIsOffered_whereTheConfigIs255OrAbsent() {
        for (config in listOf(255, null, 0, -1)) {
            val prefs = BrightnessScalePrefs(context, deviceMaximum = { config })
            assertNull(prefs.offeredMaximum, "config $config")
            prefs.useDeviceMaximum = true
            assertEquals(255, prefs.settingsApiMax(), "a stale choice is ignored where none is offered (config $config)")
            prefs.useDeviceMaximum = false
        }
    }
}
