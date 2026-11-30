package com.tideo.autobrightness.app.state

import android.content.ComponentName
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import kotlin.test.Test
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
class GlobalFlashStatusTest {

    private val cls = "com.tideo.autobrightness.app.runtime.AabToastAccessibilityService"
    private val release = ComponentName("com.tideo.autobrightness", cls)
    private val debug = ComponentName("com.tideo.autobrightness.debug", cls)

    @Test fun `the long form is listed`() {
        assertEquals(GlobalFlashStatus.ON,
            globalFlashStatus("com.other/.Svc:com.tideo.autobrightness/$cls", release, bound = true))
    }

    @Test fun `the short form is listed too`() {
        assertEquals(GlobalFlashStatus.ON,
            globalFlashStatus("com.tideo.autobrightness/.app.runtime.AabToastAccessibilityService",
                release, bound = true))
    }

    @Test fun `listed but not bound reads as not running`() {
        assertEquals(GlobalFlashStatus.LISTED_NOT_RUNNING,
            globalFlashStatus("com.tideo.autobrightness/$cls", release, bound = false))
    }

    @Test fun `another package's service is not Tideo's`() {
        assertEquals(GlobalFlashStatus.OFF,
            globalFlashStatus("com.other/$cls", release, bound = false))
    }

    @Test fun `a service no longer listed reads Off while it is still bound`() {
        assertEquals(GlobalFlashStatus.OFF, globalFlashStatus(" : ", release, bound = true))
    }

    @Test fun `an empty or missing setting reads Off`() {
        assertEquals(GlobalFlashStatus.OFF, globalFlashStatus("", release, bound = false))
        assertEquals(GlobalFlashStatus.OFF, globalFlashStatus(null, release, bound = false))
    }

    @Test fun `the debug application ID matches only its own entry`() {
        assertEquals(GlobalFlashStatus.ON,
            globalFlashStatus("com.tideo.autobrightness.debug/$cls", debug, bound = true))
        assertEquals(GlobalFlashStatus.OFF,
            globalFlashStatus("com.tideo.autobrightness/$cls", debug, bound = false))
    }
}
