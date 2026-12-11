package com.tideo.autobrightness.app.runtime

import android.content.Intent
import androidx.work.Configuration
import androidx.work.WorkManager
import com.tideo.autobrightness.app.storage.settingsDataStore
import kotlinx.coroutines.job
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import java.util.concurrent.Executors
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class BootCompletedReceiverTest {

    @Test
    fun startMonitoring_targetsAmbientMonitoringService() {
        val context = RuntimeEnvironment.getApplication()

        AutoBrightnessRuntime.startMonitoring(context, "test")

        val started = shadowOf(context).nextStartedService
        assertNotNull(started, "startMonitoring should start a service")
        assertEquals(
            AmbientMonitoringService::class.java.name,
            started.component?.className,
            "boot start must target the ambient monitoring foreground service",
        )
        assertEquals(AmbientMonitoringService.ACTION_START, started.action)
    }

    @Test
    fun receiver_ignoresNonBootAction() {
        val context = RuntimeEnvironment.getApplication()
        // Drain any pre-existing started-service intents.
        while (shadowOf(context).nextStartedService != null) { /* drain */ }

        BootCompletedReceiver().onReceive(context, Intent("com.example.OTHER"))

        assertNull(
            shadowOf(context).nextStartedService,
            "a non-boot action must not start the service (short-circuits before goAsync)",
        )
    }

    // S12.9e: the boot read now runs via goAsync(); a directly-invoked receiver gets a null
    // PendingResult, which the helper finishes defensively — the dispatch must not throw on the
    // calling thread (the async branch reads serviceEnabled=false by default and starts nothing).
    @Test
    fun receiver_bootAction_dispatchesWithoutThrowing() {
        val context = RuntimeEnvironment.getApplication()
        BootCompletedReceiver().onReceive(context, Intent(Intent.ACTION_BOOT_COMPLETED))
    }

    @Test
    fun packageReplaced_whenEnabled_startsMonitoringWithItsReason() {
        val started = receivePackageReplaced(serviceEnabled = true)

        assertNotNull(started, "an app update must restart an enabled service, with reason package_replaced")
        assertEquals(AmbientMonitoringService.ACTION_START, started.action)
        assertTrue(maintenanceScheduled(), "an update reschedules the maintenance job, as a boot does")
    }

    @Test
    fun packageReplaced_whenDisabled_schedulesMaintenanceButStartsNothing() {
        val started = receivePackageReplaced(serviceEnabled = false)

        assertNull(started, "a disabled service must stay stopped after an update")
        assertTrue(maintenanceScheduled(), "an update reschedules the maintenance job, as a boot does")
    }

    private fun receivePackageReplaced(serviceEnabled: Boolean): Intent? {
        val context = RuntimeEnvironment.getApplication()
        if (!WorkManager.isInitialized()) {
            val worker = Executors.newSingleThreadExecutor()
            WorkManager.initialize(context, Configuration.Builder().setExecutor(worker).setTaskExecutor(worker).build())
        }
        WorkManager.getInstance(context).cancelAllWork().result.get()
        runBlocking { context.settingsDataStore.updateData { it.copy(serviceEnabled = serviceEnabled) } }
        while (shadowOf(context).nextStartedService != null) { /* drain */ }
        try {
            val before = AppProcessScope.coroutineContext.job.children.toSet()
            BootCompletedReceiver().onReceive(context, Intent(Intent.ACTION_MY_PACKAGE_REPLACED))
            val dispatched = AppProcessScope.coroutineContext.job.children.toSet() - before
            runBlocking { withTimeout(10_000) { dispatched.joinAll() } }
            // Match on the reason: an earlier test's unawaited boot dispatch may also start the service.
            return generateSequence { shadowOf(context).nextStartedService }
                .firstOrNull { it.getStringExtra(AmbientMonitoringService.EXTRA_REASON) == "package_replaced" }
        } finally {
            runBlocking { context.settingsDataStore.updateData { it.copy(serviceEnabled = false) } }
        }
    }

    private fun maintenanceScheduled(): Boolean = WorkManager.getInstance(RuntimeEnvironment.getApplication())
        .getWorkInfosByTag(AutoBrightnessRuntime.MAINTENANCE_TAG).get()
        .any { !it.state.isFinished }
}
