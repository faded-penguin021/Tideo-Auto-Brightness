package com.tideo.autobrightness.app.runtime

import android.os.Looper
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.After
import org.junit.Before
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadows.ShadowToast
import kotlin.test.Test
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
class FlashVisibilityTest {

    private class Recorder : AabFlash.Presenter {
        val shown = mutableListOf<String>()
        var hidden = 0
        override fun show(text: String) { shown += text }
        override fun hide() { hidden++ }
    }

    private val app get() = RuntimeEnvironment.getApplication()

    @Before fun setUp() {
        AabFlash.stopFollowingVisibility()
        ShadowToast.reset()
    }

    @After fun tearDown() {
        AabFlash.stopFollowingVisibility()
        AabFlash.setVisibility(FlashVisibility.EVERYWHERE)
        AabFlash.registerForeground(null)
        AabFlash.register(null)
    }

    private fun surfaceFor(state: FlashVisibility, onScreen: Boolean, overlayBound: Boolean): String {
        val overlay = Recorder()
        val pill = Recorder()
        AabFlash.register(if (overlayBound) overlay else null)
        AabFlash.registerForeground(if (onScreen) pill else null)
        AabFlash.setVisibility(state)
        ShadowToast.reset()
        AabFlash.show(app, "flash")
        shadowOf(Looper.getMainLooper()).idle()
        val hits = buildList {
            if (overlay.shown.isNotEmpty()) add("overlay")
            if (pill.shown.isNotEmpty()) add("pill")
            if (ShadowToast.getLatestToast() != null) add("toast")
        }
        return hits.singleOrNull() ?: if (hits.isEmpty()) "none" else hits.joinToString("+")
    }

    @Test fun `D1's table holds for every state, screen and overlay combination`() {
        val expected = mapOf(
            Triple(FlashVisibility.EVERYWHERE, true, true) to "overlay",
            Triple(FlashVisibility.EVERYWHERE, true, false) to "pill",
            Triple(FlashVisibility.EVERYWHERE, false, true) to "overlay",
            Triple(FlashVisibility.EVERYWHERE, false, false) to "toast",
            Triple(FlashVisibility.INSIDE_TIDEO, true, true) to "overlay",
            Triple(FlashVisibility.INSIDE_TIDEO, true, false) to "pill",
            Triple(FlashVisibility.INSIDE_TIDEO, false, true) to "none",
            Triple(FlashVisibility.INSIDE_TIDEO, false, false) to "none",
            Triple(FlashVisibility.OFF, true, true) to "none",
            Triple(FlashVisibility.OFF, true, false) to "none",
            Triple(FlashVisibility.OFF, false, true) to "none",
            Triple(FlashVisibility.OFF, false, false) to "none",
        )
        val actual = expected.keys.associateWith { (state, onScreen, bound) -> surfaceFor(state, onScreen, bound) }
        assertEquals(expected, actual)
    }

    @Test fun `a stricter state hides a flash already showing`() {
        val overlay = Recorder()
        AabFlash.register(overlay)
        AabFlash.setVisibility(FlashVisibility.EVERYWHERE)
        AabFlash.show(app, "showing")
        val before = overlay.hidden
        AabFlash.setVisibility(FlashVisibility.INSIDE_TIDEO)
        assertEquals(before + 1, overlay.hidden, "On -> Off (outside Tideo) must hide the overlay flash")
        AabFlash.setVisibility(FlashVisibility.OFF)
        assertEquals(before + 2, overlay.hidden, "Off (outside Tideo) -> Off (everywhere) must hide it too")
    }

    @Test fun `a looser state leaves a flash alone`() {
        val pill = Recorder()
        AabFlash.registerForeground(pill)
        AabFlash.setVisibility(FlashVisibility.INSIDE_TIDEO)
        AabFlash.show(app, "showing")
        val before = pill.hidden
        AabFlash.setVisibility(FlashVisibility.EVERYWHERE)
        assertEquals(before, pill.hidden)
    }

    @Test fun `following the store applies each value it emits`() {
        val source = MutableStateFlow(FlashVisibility.OFF)
        AabFlash.followVisibility(source)
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals("none", surfaceAfterFollow())
        source.value = FlashVisibility.EVERYWHERE
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals("toast", surfaceAfterFollow())
    }

    private fun surfaceAfterFollow(): String {
        ShadowToast.reset()
        AabFlash.show(app, "flash")
        shadowOf(Looper.getMainLooper()).idle()
        return if (ShadowToast.getLatestToast() != null) "toast" else "none"
    }
}
