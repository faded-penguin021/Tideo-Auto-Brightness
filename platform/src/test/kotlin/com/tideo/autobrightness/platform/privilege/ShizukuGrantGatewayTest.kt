package com.tideo.autobrightness.platform.privilege

import android.Manifest
import android.app.Application
import android.content.Context
import android.content.ServiceConnection
import android.os.Looper
import android.os.PowerManager
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.platform.privilege.ShizukuGrantGateway.Result
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import rikka.shizuku.Shizuku
import java.time.Duration
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class ShizukuGrantGatewayTest {
    private val context: Application = ApplicationProvider.getApplicationContext()
    private val original = ShizukuGrantGateway.access
    private val fake = FakeAccess()
    private val results = mutableListOf<Result>()

    @Before
    fun setUp() {
        ShizukuGrantGateway.access = fake
    }

    @After
    fun tearDown() {
        // A request left open would hold the single flight for the next test.
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(ShizukuGrantGateway.PROMPT_TIMEOUT_MS))
        ShizukuGrantGateway.access = original
    }

    @Test
    fun authorization_asksOnce_andNeverStartsAHelper() {
        ShizukuGrantGateway.requestAuthorization(results::add)
        fake.answer(true)
        assertEquals(listOf<Result>(Result.Success), results)
        assertEquals(0, fake.helpers.size)
    }

    @Test
    fun authorization_alreadyGiven_showsNoPrompt() {
        fake.permitted = true
        ShizukuGrantGateway.requestAuthorization(results::add)
        assertEquals(listOf<Result>(Result.Success), results)
        assertEquals(0, fake.prompts)
    }

    @Test
    fun notRunning_isUnavailable_andTheNextRequestStillRuns() {
        fake.running = false
        ShizukuGrantGateway.requestAuthorization(results::add)
        fake.running = true
        fake.permitted = true
        ShizukuGrantGateway.requestAuthorization(results::add)
        assertEquals(listOf(Result.Unavailable, Result.Success), results)
    }

    @Test
    fun everyGrant_authorizesFirst_thenRunsItsOwnOperation_andReleasesTheHelper() {
        val expected = mapOf(
            ShizukuGrant.WRITE_SECURE_SETTINGS to "secure",
            ShizukuGrant.DUMP to "dump",
            ShizukuGrant.USAGE_ACCESS to "usage",
            ShizukuGrant.BATTERY_EXEMPTION to "battery=true",
            ShizukuGrant.BATTERY_EXEMPTION_OFF to "battery=false",
        )
        assertEquals(ShizukuGrant.entries.toSet(), expected.keys)
        expected.forEach { (grant, operation) ->
            fake.permitted = false
            results.clear()
            fake.service.calls.clear()
            ShizukuGrantGateway.requestGrant(context, grant, results::add)
            assertTrue(fake.service.calls.isEmpty(), "nothing runs before the user answers")
            fake.answer(true)
            awaitResult()
            assertEquals(listOf(operation), fake.service.calls)
            assertEquals(listOf<Result>(Result.Success), results)
            assertEquals(1, fake.helpers.last().unbinds)
        }
    }

    @Test
    fun deniedPrompt_endsTheRequest_withoutAHelper() {
        ShizukuGrantGateway.requestGrant(context, ShizukuGrant.DUMP, results::add)
        fake.answer(false)
        assertEquals(listOf<Result>(Result.PermissionDenied), results)
        assertEquals(0, fake.helpers.size)
    }

    @Test
    fun aSecondRequest_isRefusedWhileTheFirstIsOpen() {
        ShizukuGrantGateway.requestAuthorization(results::add)
        ShizukuGrantGateway.requestGrant(context, ShizukuGrant.DUMP, results::add)
        assertIs<Result.Failed>(results.single())
        fake.answer(true)
        assertEquals(Result.Success, results.last())
        assertEquals(1, fake.prompts)
    }

    @Test
    fun dismissedPrompt_timesOut_stopsListening_andIgnoresALateAnswer() {
        ShizukuGrantGateway.requestAuthorization(results::add)
        idleFor(ShizukuGrantGateway.PROMPT_TIMEOUT_MS)
        assertIs<Result.Failed>(results.single())
        assertEquals(1, fake.stopped)
        fake.answer(true)
        assertEquals(1, results.size)
    }

    @Test
    fun aHelperThatNeverConnects_timesOut_andIsReleased() {
        fake.permitted = true
        fake.connects = false
        ShizukuGrantGateway.requestGrant(context, ShizukuGrant.DUMP, results::add)
        idleFor(ShizukuGrantGateway.BIND_TIMEOUT_MS)
        assertIs<Result.Failed>(results.single())
        assertEquals(1, fake.helpers.single().unbinds)
    }

    @Test
    fun aConnectionAfterTheTimeout_runsNothing() {
        fake.permitted = true
        fake.connects = false
        ShizukuGrantGateway.requestGrant(context, ShizukuGrant.BATTERY_EXEMPTION, results::add)
        idleFor(ShizukuGrantGateway.BIND_TIMEOUT_MS)
        fake.helpers.single().connection.onServiceConnected(null, fake.service)
        Thread.sleep(200)
        assertTrue(fake.service.calls.isEmpty(), "the user was already told it failed")
        assertEquals(1, results.size)
    }

    @Test
    fun aRefusedCommand_isAFailure() {
        fake.permitted = true
        fake.service.succeeds = false
        ShizukuGrantGateway.requestGrant(context, ShizukuGrant.USAGE_ACCESS, results::add)
        awaitResult()
        assertIs<Result.Failed>(results.single())
    }

    @Test
    fun helperArgs_neverShareAConnectionKey_DF017() {
        val tag = Shizuku.UserServiceArgs::class.java.getDeclaredField("tag").apply { isAccessible = true }
        val tags = List(2) { tag.get(ShizukuGrantGateway.helperArgs(context)) as String? }
        assertTrue(tags.none { it == null }, "untagged falls back to the class name ShizukuShell uses")
        assertNotEquals(tags[0], tags[1])
    }

    @Test
    fun manager_reportsSuccessOnlyOnceAndroidAgrees() {
        fake.permitted = true
        val manager = AndroidPrivilegeManager(context)
        manager.requestShizukuGrant(ShizukuGrant.DUMP, results::add)
        awaitResult()
        assertIs<Result.Failed>(results.single())

        results.clear()
        shadowOf(context).grantPermissions(Manifest.permission.DUMP)
        manager.requestShizukuGrant(ShizukuGrant.DUMP, results::add)
        awaitResult()
        assertEquals(listOf<Result>(Result.Success), results)
    }

    @Test
    fun manager_readsTheBatteryExemptionAndItsUndoAsOpposites() {
        val manager = AndroidPrivilegeManager(context)
        val power = shadowOf(context.getSystemService(PowerManager::class.java))
        for (exempt in listOf(true, false)) {
            power.setIgnoringBatteryOptimizations(context.packageName, exempt)
            assertEquals(exempt, manager.isInEffect(ShizukuGrant.BATTERY_EXEMPTION))
            assertEquals(!exempt, manager.isInEffect(ShizukuGrant.BATTERY_EXEMPTION_OFF))
        }
    }

    @Test
    fun grantArgv_isFixedAndNamesOnlyTheGivenPackage() {
        fun argv(grant: ShizukuGrant) = ShizukuUserService.grantArgv(grant, "own.pkg")
        assertContentEquals(
            arrayOf("pm", "grant", "own.pkg", "android.permission.WRITE_SECURE_SETTINGS"),
            argv(ShizukuGrant.WRITE_SECURE_SETTINGS),
        )
        assertContentEquals(arrayOf("pm", "grant", "own.pkg", "android.permission.DUMP"), argv(ShizukuGrant.DUMP))
        assertContentEquals(
            arrayOf("appops", "set", "own.pkg", "GET_USAGE_STATS", "allow"), argv(ShizukuGrant.USAGE_ACCESS),
        )
        assertContentEquals(
            arrayOf("cmd", "deviceidle", "whitelist", "+own.pkg"), argv(ShizukuGrant.BATTERY_EXEMPTION),
        )
        assertContentEquals(
            arrayOf("cmd", "deviceidle", "whitelist", "-own.pkg"), argv(ShizukuGrant.BATTERY_EXEMPTION_OFF),
        )
    }

    private fun idleFor(ms: Long) = shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(ms))

    /** The command runs on a worker thread, which posts its result to the main looper. */
    private fun awaitResult() {
        val deadline = System.nanoTime() + 5_000_000_000L
        while (results.isEmpty() && System.nanoTime() < deadline) {
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    private class FakeAccess : ShizukuGrantGateway.Access {
        var running = true
        var permitted = false
        var connects = true
        var prompts = 0
        var stopped = 0
        val service = FakeService()
        val helpers = mutableListOf<FakeHelper>()
        private var onAnswer: (Boolean) -> Unit = {}

        fun answer(granted: Boolean) {
            permitted = granted
            onAnswer(granted)
        }

        override fun isRunning() = running
        override fun hasPermission() = permitted
        override fun askPermission(onAnswer: (Boolean) -> Unit): () -> Unit {
            prompts++
            this.onAnswer = onAnswer
            return { stopped++ }
        }

        override fun helper(context: Context) = FakeHelper().also { helpers += it }

        inner class FakeHelper : ShizukuGrantGateway.Helper {
            var unbinds = 0
            lateinit var connection: ServiceConnection
            override fun bind(connection: ServiceConnection) {
                this.connection = connection
                if (connects) connection.onServiceConnected(null, service)
            }

            override fun unbind(connection: ServiceConnection) {
                unbinds++
            }
        }
    }

    private class FakeService : IShizukuUserService.Stub() {
        val calls = mutableListOf<String>()
        var succeeds = true

        private fun record(call: String) = succeeds.also { calls += call }

        override fun destroy() = Unit
        override fun grantWriteSecureSettings() = record("secure")
        override fun grantDump() = record("dump")
        override fun allowUsageAccess() = record("usage")
        override fun setBatteryExemption(exempt: Boolean) = record("battery=$exempt")
        override fun wifiStatus(): String? = null
        override fun readForceDark(): String? = null
        override fun setForceDark(enabled: Boolean): String? = null
        override fun readNightDisplayTemperature() = -1
        override fun setNightDisplayTemperature(kelvin: Int) = -1
        override fun setHdrDisabled(disabled: Boolean) = ""
        override fun displayBrightnessLines(): String? = null
        override fun watchForegroundApp(callback: IForegroundAppCallback) = ""
        override fun unwatchForegroundApp(callback: IForegroundAppCallback) = Unit
    }
}
