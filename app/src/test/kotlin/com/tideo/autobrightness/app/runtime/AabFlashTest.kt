package com.tideo.autobrightness.app.runtime

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.tideo.autobrightness.app.ui.components.AabFlashHost
import org.junit.After
import org.junit.Rule
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.shadows.ShadowToast
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

@RunWith(RobolectricTestRunner::class)
class AabFlashTest {

    @get:Rule
    val compose = createComposeRule()

    private class Recorder : AabFlash.Presenter {
        val shown = mutableListOf<String>()
        var hidden = 0
        override fun show(text: String) { shown += text }
        override fun hide() { hidden++ }
    }

    private class Owner : LifecycleOwner {
        val registry = LifecycleRegistry.createUnsafe(this)
        override val lifecycle: Lifecycle get() = registry
    }

    @After fun tearDown() {
        AabFlash.registerForeground(null)
        AabFlash.register(null)
    }

    @Test fun `the bound flow follows the overlay's registration`() {
        assertEquals(false, AabFlash.bound.value)
        AabFlash.register(Recorder())
        assertEquals(true, AabFlash.bound.value)
        AabFlash.register(null)
        assertEquals(false, AabFlash.bound.value)
    }

    @Test fun `the old host's disposal leaves the new host registered`() {
        val old = Recorder()
        val new = Recorder()
        AabFlash.registerForeground(old)
        AabFlash.registerForeground(new)
        AabFlash.unregisterForeground(old)
        AabFlash.show(RuntimeEnvironment.getApplication(), "Applied")
        assertEquals(listOf("Applied"), new.shown)
        assertEquals(emptyList(), old.shown)
    }

    @Test fun `the current host's disposal clears and hides it`() {
        val host = Recorder()
        AabFlash.registerForeground(host)
        AabFlash.unregisterForeground(host)
        assertEquals(1, host.hidden)
        AabFlash.show(RuntimeEnvironment.getApplication(), "Applied")
        assertEquals(emptyList(), host.shown)
    }

    @Test fun `a stopped host lets the flash out as a toast, and a started one takes it again`() {
        val owner = Owner().apply { registry.currentState = Lifecycle.State.RESUMED }
        compose.setContent {
            CompositionLocalProvider(LocalLifecycleOwner provides owner) { AabFlashHost {} }
        }
        val app = RuntimeEnvironment.getApplication()
        compose.runOnIdle { AabFlash.show(app, "Showing") }
        compose.onNodeWithTag("aab_flash", useUnmergedTree = true).assertExists()

        compose.runOnIdle { owner.registry.handleLifecycleEvent(Lifecycle.Event.ON_STOP) }
        compose.onNodeWithTag("aab_flash", useUnmergedTree = true).assertDoesNotExist()
        compose.runOnIdle { AabFlash.show(app, "Context loaded") }
        compose.waitForIdle()
        assertEquals("Context loaded", ShadowToast.getTextOfLatestToast())
        compose.onNodeWithTag("aab_flash", useUnmergedTree = true).assertDoesNotExist()

        ShadowToast.reset()
        compose.runOnIdle { owner.registry.handleLifecycleEvent(Lifecycle.Event.ON_START) }
        compose.runOnIdle { AabFlash.show(app, "Applied") }
        compose.waitForIdle()
        assertNull(ShadowToast.getLatestToast())
        compose.onNodeWithTag("aab_flash", useUnmergedTree = true).assertExists()
    }
}
