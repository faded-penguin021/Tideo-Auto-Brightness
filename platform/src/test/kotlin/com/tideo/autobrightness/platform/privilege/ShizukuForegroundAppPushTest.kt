package com.tideo.autobrightness.platform.privilege

import android.content.Context
import android.content.ServiceConnection
import android.os.IBinder
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.platform.context.ForegroundAppSource
import com.tideo.autobrightness.platform.context.ForegroundPushMonitor
import com.tideo.autobrightness.platform.context.ForegroundPushStats
import com.tideo.autobrightness.platform.context.ForegroundPushVerdict
import com.tideo.autobrightness.platform.context.ShizukuForegroundAppPush
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class ShizukuForegroundAppPushTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val original = ShizukuShell.binding
    private val service = Service()
    private val push = ShizukuForegroundAppPush(context)
    private var unbinds = 0

    @Before
    fun setUp() {
        ShizukuShell.binding = object : ShizukuShell.UserServiceBinding {
            override fun isUsable() = true
            override fun bind(context: Context, connection: ServiceConnection) = connection.onServiceConnected(null, service)
            override fun unbind(context: Context, connection: ServiceConnection) {
                unbinds++
            }
        }
        dropBindingLeftByEarlierTest()
        ForegroundPushMonitor.record { ForegroundPushStats(fallbacks = it.fallbacks) }
    }

    private fun dropBindingLeftByEarlierTest() {
        runBlocking { ShizukuShell.readNightDisplayTemperature(context) }
        unbinds = 0
    }

    @After
    fun tearDown() {
        service.alive = false // the next test's first call releases this one's binding
        ShizukuShell.binding = original
    }

    @Test
    fun aPushedApp_isDelivered_andLeavingUnwatches() = runBlocking {
        withTimeout(TIMEOUT_MS) {
            val front = async { push.packages().first() }
            while (!ForegroundPushVerdict(context).works()) delay(5)
            service.watched.single().onForegroundPackage("com.example.reader")
            assertEquals("com.example.reader", front.await())
        }
        assertEquals(service.watched, service.unwatched)
        assertTrue(service.deaths.isEmpty(), "the death link goes with the subscription")
        assertTrue(ForegroundPushVerdict(context).works())
    }

    @Test
    fun aDyingHelper_endsTheFlow_andCountsOneFallback() = runBlocking {
        val before = ForegroundPushMonitor.stats.value.fallbacks
        withTimeout(TIMEOUT_MS) {
            val packages = async { push.packages().toList() }
            while (ForegroundPushMonitor.stats.value.source != ForegroundAppSource.PUSHED) delay(5)
            service.deaths.single().binderDied()
            packages.await()
        }
        assertEquals(before + 1, ForegroundPushMonitor.stats.value.fallbacks)
        assertTrue(push.isUsable(), "a death is no verdict on the build")
    }

    @Test
    fun cancellingMidSubscribe_keepsTheSharedHelper_andStillUnwatches() = runBlocking {
        val entered = CountDownLatch(1)
        val answer = CountDownLatch(1)
        service.onWatch = { entered.countDown(); answer.await(TIMEOUT_MS, TimeUnit.MILLISECONDS); "" }
        val job = launch { push.packages().toList() }
        while (entered.count > 0) delay(5)
        job.cancel()
        delay(50)
        answer.countDown()
        job.join()
        assertEquals(0, unbinds, "a screen-off must not end the helper other features share")
        assertEquals(service.watched, service.unwatched)
    }

    @Test
    fun aMissingInterface_isRememberedForThisBuild_butAPassingFailureIsNot() = runBlocking {
        service.onWatch = { "DeadSystemException" }
        assertTrue(withTimeout(TIMEOUT_MS) { push.packages().toList() }.isEmpty())
        assertTrue(push.isUsable())
        assertNull(ForegroundPushVerdict(context).unsupported())
        service.onWatch = { "NoSuchMethodException" }
        assertTrue(withTimeout(TIMEOUT_MS) { push.packages().toList() }.isEmpty())
        assertFalse(push.isUsable())
        assertEquals("NoSuchMethodException", ForegroundPushMonitor.stats.value.lastFailure)
    }

    private class Service : IShizukuUserService.Stub() {
        var alive = true
        var onWatch: (IForegroundAppCallback) -> String = { "" }
        val watched = mutableListOf<IForegroundAppCallback>()
        val unwatched = mutableListOf<IForegroundAppCallback>()
        val deaths = mutableListOf<IBinder.DeathRecipient>()

        override fun isBinderAlive() = alive
        override fun linkToDeath(recipient: IBinder.DeathRecipient, flags: Int) {
            deaths += recipient
        }
        override fun unlinkToDeath(recipient: IBinder.DeathRecipient, flags: Int) = deaths.remove(recipient)

        override fun watchForegroundApp(callback: IForegroundAppCallback): String {
            watched += callback
            return onWatch(callback)
        }
        override fun unwatchForegroundApp(callback: IForegroundAppCallback) {
            unwatched += callback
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
        override fun setHdrDisabled(disabled: Boolean) = ""
        override fun displayBrightnessLines(): String? = null
    }

    private companion object {
        const val TIMEOUT_MS = 5_000L
    }
}
