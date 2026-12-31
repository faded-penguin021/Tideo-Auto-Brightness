package com.tideo.autobrightness.platform.context

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.os.Process
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.platform.experimental.ExperimentalPathsPrefs
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.consumeAsFlow
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadows.ShadowUsageStatsManager
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
class ForegroundAppPushTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val prefs = ExperimentalPathsPrefs(context)
    private val push = FakePush()
    private val seen = mutableListOf<String?>()

    private class FakePush : ForegroundAppPush {
        var usable = true
        var subscriptions = 0
        var open = 0
        lateinit var channel: Channel<String>

        override fun isUsable() = usable

        override fun packages(): Flow<String> {
            subscriptions++
            open++
            channel = Channel(Channel.UNLIMITED)
            return channel.consumeAsFlow().onCompletion { open-- }
        }
    }

    @Before
    fun setUp() = allowUsageAccess(true)

    private fun allowUsageAccess(allowed: Boolean) {
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        shadowOf(appOps).setMode(
            AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName,
            if (allowed) AppOpsManager.MODE_ALLOWED else AppOpsManager.MODE_IGNORED,
        )
    }

    private fun resumed(packageName: String, atMs: Long) = shadowOf(
        context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager,
    ).addEvent(
        ShadowUsageStatsManager.EventBuilder.buildEvent()
            .setPackage(packageName)
            .setTimeStamp(atMs)
            .setEventType(UsageEvents.Event.ACTIVITY_RESUMED)
            .build(),
    )

    private fun TestScope.monitor() =
        AndroidForegroundAppMonitor(context, clock = { START_MS + testScheduler.currentTime }, push = push)

    private fun TestScope.collect() = backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
        monitor().foregroundPackage(INTERVAL_MS).collect { seen += it }
    }

    @Test
    fun switchOff_polls_andNeverTouchesTheHelper() = runTest {
        collect()
        advanceTimeBy(INTERVAL_MS * 3 + 1)
        assertEquals(0, push.subscriptions)
        assertEquals(4, seen.size)
        assertEquals(ForegroundAppSource.POLLED, ForegroundPushMonitor.stats.value.source)
    }

    @Test
    fun switchOn_deliversAtOnce_andStopsPolling() = runTest {
        prefs.choose(true)
        collect()
        push.channel.send("com.example.reader")
        runCurrent()
        advanceTimeBy(INTERVAL_MS * 10)
        push.channel.send("com.example.video")
        runCurrent()
        assertEquals(listOf<String?>("com.example.reader", "com.example.video"), seen)
        assertEquals(ForegroundAppSource.PUSHED, ForegroundPushMonitor.stats.value.source)
    }

    @Test
    fun switchedOffAndOnWhileRunning_movesBetweenThePathsWithNoScreenCycle() = runTest {
        prefs.choose(true)
        collect()
        assertEquals(1, push.open)
        prefs.choose(false)
        runCurrent()
        assertEquals(0, push.open, "switching off must drop the helper's listener")
        val polled = seen.size
        advanceTimeBy(INTERVAL_MS + 1)
        assertTrue(seen.size > polled, "polling resumes within one tick")
        prefs.choose(true)
        runCurrent()
        assertEquals(1, push.open)
    }

    @Test
    fun aDyingHelper_fallsBackToPollingAtOnce_keepsTheApp_andIsRetriedLater() = runTest {
        prefs.choose(true)
        collect()
        push.channel.send("com.example.reader")
        push.channel.close()
        runCurrent()
        assertEquals(listOf<String?>("com.example.reader", "com.example.reader"), seen)
        resumed("com.example.video", START_MS + testScheduler.currentTime + 1)
        advanceTimeBy(INTERVAL_MS + 1)
        assertEquals("com.example.video", seen.last())
        assertEquals(1, push.subscriptions)
        advanceTimeBy(AndroidForegroundAppMonitor.PUSH_RETRY_MS)
        assertEquals(2, push.subscriptions)
    }

    @Test
    fun shizukuComingUp_isPickedUpOnTheNextTick() = runTest {
        push.usable = false
        prefs.choose(true)
        collect()
        assertEquals(0, push.subscriptions)
        push.usable = true
        advanceTimeBy(INTERVAL_MS + 1)
        assertEquals(1, push.subscriptions)
    }

    @Test
    fun withoutUsageAccess_theHelperIsNoOtherSourceOfAppNames() = runTest {
        allowUsageAccess(false)
        prefs.choose(true)
        collect()
        advanceTimeBy(AndroidForegroundAppMonitor.PUSH_RETRY_MS * 2)
        assertEquals(0, push.subscriptions)
    }

    @Test
    fun usageAccessRevokedWhilePushing_dropsTheNextApp_andTheListener() = runTest {
        prefs.choose(true)
        collect()
        push.channel.send("com.example.reader")
        allowUsageAccess(false)
        push.channel.send("com.example.secret")
        runCurrent()
        assertFalse("com.example.secret" in seen)
        assertEquals(0, push.open)
    }

    @Test
    fun authorisationRevokedWhilePushing_goesBackToPolling() = runTest {
        prefs.choose(true)
        collect()
        push.usable = false
        push.channel.send("com.example.reader")
        runCurrent()
        assertEquals(0, push.open)
        assertEquals(ForegroundAppSource.POLLED, ForegroundPushMonitor.stats.value.source)
    }

    @Test
    fun aLateStopOfAnEarlierCollector_leavesTheNewOnesStateAlone() {
        val old = Any()
        val new = Any()
        val running = ForegroundPushStats(collector = new).onPushed("com.example.reader")
        assertEquals(running, running.onStopped(old))
        assertNull(running.onStopped(new).source)
    }

    @Test
    fun cancelling_closesTheSubscription_andReportsNothingAnswering() = runTest {
        prefs.choose(true)
        val job = collect()
        job.cancelAndJoin()
        assertEquals(0, push.open)
        assertNull(ForegroundPushMonitor.stats.value.source)
    }

    @Test
    fun comparison_agreesOrDisagrees_ignoringSystemUi() = runTest {
        prefs.choose(true)
        val monitor = monitor()
        assertNull(monitor.pushAgreesWithUsageStats())
        collect()
        push.channel.send("com.example.reader")
        runCurrent()
        assertNull(monitor.pushAgreesWithUsageStats(), "nothing to compare with yet")
        resumed("com.example.reader", START_MS - 60_000L)
        resumed("com.android.systemui", START_MS - 30_000L)
        assertEquals(true, monitor.pushAgreesWithUsageStats())
        resumed("com.example.video", START_MS - 10_000L)
        assertEquals(false, monitor.pushAgreesWithUsageStats())
    }

    @Test
    fun verdict_isKeptPerBuild() {
        val here = ForegroundPushVerdict(context, "build-a")
        assertNull(here.unsupported())
        assertFalse(here.works())
        here.markUnsupported("SecurityException")
        assertEquals("SecurityException", ForegroundPushVerdict(context, "build-a").unsupported())
        assertNull(ForegroundPushVerdict(context, "build-b").unsupported(), "an OS update probes again")
        here.markWorks()
        assertTrue(here.works())
        assertNull(here.unsupported())
    }

    private companion object {
        const val START_MS = 10_000_000L
        const val INTERVAL_MS = 2_500L
    }
}
