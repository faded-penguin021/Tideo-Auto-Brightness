package com.tideo.autobrightness.app.widget

import android.app.Application
import android.content.Intent
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.app.runtime.AmbientMonitoringService
import com.tideo.autobrightness.app.runtime.AppProcessScope
import com.tideo.autobrightness.app.storage.settingsDataStore
import kotlinx.coroutines.job
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

// D-147: exported provider block custom actions (toggle/reset) on co-installed apps.
@RunWith(RobolectricTestRunner::class)
class WidgetActionReceiverTest {
    private val application: Application = ApplicationProvider.getApplicationContext()

    @Test
    fun exportedProvider_ignoresForeignResetAction_D147() {
        DashboardWidgetProvider().onReceive(
            application,
            Intent("com.tideo.autobrightness.widget.action.RESET"),
        )
        assertNull(
            shadowOf(application).nextStartedService,
            "a foreign RESET on the exported provider must not reach the service",
        )
    }

    @Test
    fun reset_whileServiceEnabled_resumes_DF057() {
        val intent = resetWith(serviceEnabled = true)
        assertEquals(AmbientMonitoringService::class.java.name, intent?.component?.className)
        assertEquals(AmbientMonitoringService.ACTION_RESUME, intent?.action)
    }

    @Test
    fun reset_whileServiceDisabled_startsNothing_D140() {
        assertNull(resetWith(serviceEnabled = false), "RESUME starts a stopped service, so Reset must not send it")
    }

    private fun resetWith(serviceEnabled: Boolean): Intent? {
        runBlocking { application.settingsDataStore.updateData { it.copy(serviceEnabled = serviceEnabled) } }
        val running = AppProcessScope.coroutineContext.job.children.toSet()
        WidgetActionReceiver().onReceive(application, Intent(WidgetActionReceiver.ACTION_RESET))
        runBlocking { withTimeout(10_000) { (AppProcessScope.coroutineContext.job.children.toSet() - running).joinAll() } }
        return shadowOf(application).nextStartedService
    }
}
