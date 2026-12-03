package com.tideo.autobrightness.app.runtime

import android.os.Looper
import com.tideo.autobrightness.R
import org.junit.After
import org.junit.Before
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import kotlin.test.Test
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
class ToastContextLoadSinkTest {

    private class Recorder : AabFlash.Presenter {
        val shown = mutableListOf<String>()
        override fun show(text: String) { shown += text }
        override fun hide() {}
    }

    @Before fun setUp() = AabFlash.stopFollowingVisibility()

    @After fun tearDown() = AabFlash.register(null)

    @Test fun `the flash text is the resource with the context and profile names`() {
        val app = RuntimeEnvironment.getApplication()
        val overlay = Recorder()
        AabFlash.register(overlay)
        AabFlash.setVisibility(FlashVisibility.EVERYWHERE)
        ToastContextLoadSink(app).onContextLoaded("Car", "Outdoors")
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(listOf(app.getString(R.string.flash_context_loaded, "Car", "Outdoors")), overlay.shown)
        assertEquals("Context \"Car\" → profile \"Outdoors\"", overlay.shown.single())
    }
}
