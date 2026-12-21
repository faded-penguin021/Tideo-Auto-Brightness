package com.tideo.autobrightness.platform.experimental

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class ExperimentalPathsPrefsTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun untouched_isUnset_andFollowsTheDefaultOff() {
        val paths = ExperimentalPathsPrefs(context).read()
        assertNull(paths.choice)
        assertFalse(paths.enabled)
    }

    @Test
    fun anExplicitOff_isStoredAsOff_notAsUnset() {
        assertEquals(ExperimentalPaths(choice = false), ExperimentalPathsPrefs(context).choose(false))
        assertEquals(ExperimentalPaths(choice = false), ExperimentalPathsPrefs(context).read())
    }

    @Test
    fun on_survivesARestart_andTurnsOffAgain() {
        ExperimentalPathsPrefs(context).choose(true)
        val afterRestart = ExperimentalPathsPrefs(context)
        assertTrue(afterRestart.read().enabled)
        assertFalse(afterRestart.choose(false).enabled)
    }
}
