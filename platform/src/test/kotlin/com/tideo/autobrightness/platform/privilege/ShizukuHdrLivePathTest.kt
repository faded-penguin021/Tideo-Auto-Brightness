package com.tideo.autobrightness.platform.privilege

import android.content.Context
import android.content.ServiceConnection
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.platform.display.HdrAppliedBy
import com.tideo.autobrightness.platform.display.HdrLiveMonitor
import com.tideo.autobrightness.platform.display.HdrLiveStats
import com.tideo.autobrightness.platform.display.HdrLiveVerdict
import com.tideo.autobrightness.platform.display.ShizukuHdrLivePath
import com.tideo.autobrightness.platform.display.hdrOff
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
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class ShizukuHdrLivePathTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val original = ShizukuShell.binding
    private val service = Service()
    private val path = ShizukuHdrLivePath(context)
    private val stored = CopyOnWriteArrayList<Boolean>()
    @Volatile private var shizuku = true

    @Before
    fun setUp() {
        ShizukuShell.binding = object : ShizukuShell.UserServiceBinding {
            override fun isUsable() = shizuku
            override fun bind(context: Context, connection: ServiceConnection) = connection.onServiceConnected(null, service)
            override fun unbind(context: Context, connection: ServiceConnection) = Unit
        }
        runBlocking { ShizukuShell.readNightDisplayTemperature(context) } // drops an earlier test's binding
        HdrLiveMonitor.record { HdrLiveStats() }
        ExperimentalPathsPrefs(context).choose(true)
    }

    @After
    fun tearDown() {
        service.alive = false
        ShizukuShell.binding = original
    }

    private fun settled(until: (HdrLiveStats) -> Boolean = { it.appliedBy != null }): HdrLiveStats =
        runBlocking { withTimeout(TIMEOUT_MS) { HdrLiveMonitor.stats.first(until) } }

    @Test
    fun withTheSwitchOn_theHelperAppliesIt_andTheBuildIsRemembered() {
        assertTrue(path.isUsable())
        path.request(true) { stored += true }
        assertEquals(HdrAppliedBy.HELPER, settled().appliedBy)
        assertEquals(listOf(true), service.asked.toList())
        assertTrue(HdrLiveVerdict(context).works())
    }

    @Test
    fun withTheSwitchOff_orWithoutShizuku_theHelperIsNeverAsked() {
        ExperimentalPathsPrefs(context).choose(false)
        assertFalse(path.isUsable())
        path.request(true) { stored += true }
        assertEquals(HdrLiveStats(HdrAppliedBy.SETTINGS), settled())
        ExperimentalPathsPrefs(context).choose(true)
        shizuku = false
        HdrLiveMonitor.record { HdrLiveStats() }
        path.request(false) { stored += false }
        assertEquals(HdrLiveStats(HdrAppliedBy.SETTINGS), settled())
        assertTrue(service.asked.isEmpty())
    }

    @Test
    fun aRequestNeverWaits_andOfThoseQueuedOnlyTheLastRuns() {
        val entered = CountDownLatch(1)
        val answer = CountDownLatch(1)
        service.onSet = { entered.countDown(); answer.await(TIMEOUT_MS, TimeUnit.MILLISECONDS); "" }
        path.request(true) { stored += true }
        assertTrue(entered.await(TIMEOUT_MS, TimeUnit.MILLISECONDS))
        path.request(false) { stored += false }
        path.request(true) { stored += true }
        ShizukuHdrLivePath(context).request(false) { stored += false } // the service and the screen each hold their own
        assertNull(HdrLiveMonitor.stats.value.appliedBy, "four requests returned while the helper was still busy")
        answer.countDown()
        awaitStored()
        assertEquals(listOf(true, false), service.asked.toList())
        assertEquals(listOf(false), stored.toList())
    }

    @Test
    fun anOvertakenCall_isWrittenOver_evenOnceShizukuIsGone() {
        val entered = CountDownLatch(1)
        val answer = CountDownLatch(1)
        service.onSet = { entered.countDown(); answer.await(TIMEOUT_MS, TimeUnit.MILLISECONDS); stored += it; "" }
        path.request(true) { stored += true }
        assertTrue(entered.await(TIMEOUT_MS, TimeUnit.MILLISECONDS))
        shizuku = false
        path.request(false) { stored += false }
        answer.countDown()
        awaitStored(2)
        assertEquals(listOf(true, false), stored.toList(), "the panic reset's own value lands last")
        assertEquals(listOf(true), service.asked.toList())
    }

    private fun awaitStored(count: Int = 1) =
        runBlocking { withTimeout(TIMEOUT_MS) { while (stored.size < count) kotlinx.coroutines.delay(5) } }

    @Test
    fun theDisplay_countsAsHdrOff_onlyWhenThePanelHasHdrAndShowsNone() {
        assertEquals(true, hdrOff(panel = intArrayOf(1, 2), shown = intArrayOf()))
        assertEquals(false, hdrOff(panel = intArrayOf(1, 2), shown = intArrayOf(2)))
        assertNull(hdrOff(panel = intArrayOf(), shown = intArrayOf()))
        assertNull(hdrOff(panel = intArrayOf(1), shown = null))
    }

    @Test
    fun aMissingInterface_isRememberedForThisBuild_butAPassingFailureIsNot() {
        service.onSet = { "DeadSystemException" }
        path.request(true) { stored += true }
        assertEquals(HdrLiveStats(HdrAppliedBy.SETTINGS, 1, "DeadSystemException"), settled { it.fallbacks == 1 })
        assertTrue(path.isUsable())
        service.onSet = { "NoSuchMethodException" }
        path.request(true) { stored += true }
        settled { it.fallbacks == 2 }
        assertFalse(path.isUsable())
        assertEquals("NoSuchMethodException", HdrLiveVerdict(context).unsupported())
    }

    @Test
    fun aHelperThatThrows_countsAsAFallback_withoutAVerdict() {
        service.onSet = { error("helper threw") }
        path.request(true) { stored += true }
        assertEquals("NoAnswer", settled { it.fallbacks == 1 }.lastFailure)
        assertNull(HdrLiveVerdict(context).unsupported())
    }

    private class Service : IShizukuUserService.Stub() {
        @Volatile var alive = true
        @Volatile var onSet: (Boolean) -> String = { "" }
        val asked = CopyOnWriteArrayList<Boolean>()

        override fun isBinderAlive() = alive
        override fun setHdrDisabled(disabled: Boolean): String {
            asked += disabled
            return onSet(disabled)
        }

        override fun destroy() = Unit
        override fun grantWriteSecureSettings() = false
        override fun grantDump() = false
        override fun allowUsageAccess() = false
        override fun setBatteryExemption(exempt: Boolean) = false
        override fun wifiStatus(): String? = null
        override fun readForceDark(): String? = null
        override fun setForceDark(enabled: Boolean): String? = null
        override fun readNightDisplayTemperature() = -1
        override fun setNightDisplayTemperature(kelvin: Int) = -1
        override fun displayBrightnessLines(): String? = null
        override fun watchForegroundApp(callback: IForegroundAppCallback) = ""
        override fun unwatchForegroundApp(callback: IForegroundAppCallback) = Unit
    }

    private companion object {
        const val TIMEOUT_MS = 5_000L
    }
}
