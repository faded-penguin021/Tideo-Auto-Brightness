package com.tideo.autobrightness.platform.brightness

import android.content.Context
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
class FinerBrightnessPrefsTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun changes_followsTheSwitch_andTheOutcomeTheServiceStores() {
        val screen = FinerBrightnessPrefs(context)
        val service = FinerBrightnessPrefs(context)
        val seen = mutableListOf<FinerBrightnessChoice>()
        val scope = CoroutineScope(Dispatchers.Main)
        scope.launch { screen.changes().collect { seen += it } }
        fun latest(): FinerBrightnessChoice {
            shadowOf(Looper.getMainLooper()).idle()
            return seen.last()
        }
        assertEquals(FinerBrightnessChoice(), latest())
        screen.enabled = true
        assertEquals(FinerBrightnessChoice(enabled = true), latest())
        service.status = FinerBrightnessStatus.REFUSED
        assertEquals(FinerBrightnessChoice(true, FinerBrightnessStatus.REFUSED), latest())
        screen.enabled = false
        screen.enabled = true
        assertEquals(FinerBrightnessChoice(enabled = true), latest())
        scope.cancel()
    }
}
