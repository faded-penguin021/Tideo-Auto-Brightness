package com.tideo.autobrightness.platform.privilege

import android.content.Context
import android.content.ServiceConnection
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.platform.display.ForceDarkController
import com.tideo.autobrightness.platform.display.HdrAppliedBy
import com.tideo.autobrightness.platform.display.HdrLiveMonitor
import com.tideo.autobrightness.platform.display.HdrLiveStats
import com.tideo.autobrightness.platform.display.HdrLiveVerdict
import com.tideo.autobrightness.platform.display.ShizukuHdrLivePath
import com.tideo.autobrightness.platform.experimental.ExperimentalPathsPrefs
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class RootHdrLivePathTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val originalExec = RootShell.exec
    private val originalAnswer = RootShell.answer.value
    private val originalBinding = ShizukuShell.binding
    private val scripts = CopyOnWriteArrayList<String>()
    private val path = ShizukuHdrLivePath(context)
    @Volatile private var root: (String) -> String? = { "applied\n" }

    @Before
    fun setUp() {
        ShizukuShell.binding = object : ShizukuShell.UserServiceBinding {
            override fun isUsable() = false
            override fun bind(context: Context, connection: ServiceConnection) = error("Shizuku is not usable")
            override fun unbind(context: Context, connection: ServiceConnection) = Unit
        }
        RootShell.exec = { script, _ -> scripts += script; root(script) }
        RootShell.answer.value = null
        HdrLiveMonitor.record { HdrLiveStats() }
        ExperimentalPathsPrefs(context).choose(true)
    }

    @After
    fun tearDown() {
        RootShell.exec = originalExec
        RootShell.answer.value = originalAnswer
        ShizukuShell.binding = originalBinding
    }

    private fun request(disabled: Boolean, until: (HdrLiveStats) -> Boolean = { it.appliedBy != null }): HdrLiveStats {
        path.request(disabled) {}
        return runBlocking { withTimeout(TIMEOUT_MS) { HdrLiveMonitor.stats.first(until) } }
    }

    @Test
    fun withoutShizuku_rootAppliesIt_andTheBuildIsRemembered() {
        assertFalse(path.isUsable(), "nothing has asked root yet")
        assertEquals(HdrLiveStats(HdrAppliedBy.ROOT), request(true))
        assertTrue(scripts.single().endsWith("app_process /system/bin ${HdrFormatsCli::class.java.name} true"), scripts.single())
        assertTrue(HdrLiveVerdict(context).works())
        assertTrue(path.isUsable())
    }

    @Test
    fun withoutRootEither_theSettingAloneIsNoFallback() {
        root = { null }
        assertEquals(HdrLiveStats(HdrAppliedBy.SETTINGS), request(true))
        assertFalse(path.isUsable())
        assertNull(HdrLiveVerdict(context).unsupported())
        HdrLiveMonitor.record { HdrLiveStats() }
        assertEquals(HdrLiveStats(HdrAppliedBy.SETTINGS), request(false))
        assertEquals(1, scripts.size, "a refusal must not prompt again at every change")
        root = { "applied\n" }
        assertTrue(RootShell.probe())
        assertEquals(HdrAppliedBy.ROOT, request(true) { it.appliedBy == HdrAppliedBy.ROOT }.appliedBy)
    }

    @Test
    fun rootThatRefusedTheProbe_isNotAskedAgain() {
        root = { null }
        assertFalse(RootShell.probe())
        assertEquals(HdrLiveStats(HdrAppliedBy.SETTINGS), request(false))
        assertEquals(listOf("id"), scripts.toList())
    }

    @Test
    fun withTheSwitchOff_rootIsNeverAsked() {
        ExperimentalPathsPrefs(context).choose(false)
        RootShell.answer.value = true
        assertFalse(path.isUsable())
        assertEquals(HdrLiveStats(HdrAppliedBy.SETTINGS), request(true))
        assertTrue(scripts.isEmpty())
    }

    @Test
    fun aMissingInterface_isRemembered_butNoAnswerFromKnownRootIsOnlyAFallback() {
        RootShell.answer.value = true
        root = { null }
        assertEquals("NoAnswer", request(true) { it.fallbacks == 1 }.lastFailure)
        root = { "WARNING: linker\nnot an answer" }
        assertEquals("NoAnswer", request(true) { it.fallbacks == 2 }.lastFailure)
        assertTrue(path.isUsable())
        root = { "NoSuchMethodException\n" }
        request(true) { it.fallbacks == 3 }
        assertFalse(path.isUsable())
        assertEquals("NoSuchMethodException", HdrLiveVerdict(context).unsupported())
    }

    @Test
    fun forceDark_writesThroughRoot_andThatSettlesWhetherRootAnswers() = runBlocking {
        root = { "true\n" }
        assertEquals(true, ForceDarkController.apply(context, enabled = true))
        assertEquals("setprop debug.hwui.force_dark true && getprop debug.hwui.force_dark", scripts.single())
        assertEquals(true, RootShell.granted.value)
    }

    private companion object {
        const val TIMEOUT_MS = 5_000L
    }
}
