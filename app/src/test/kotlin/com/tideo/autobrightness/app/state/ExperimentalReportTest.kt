package com.tideo.autobrightness.app.state

import android.Manifest
import android.app.Application
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.pm.PackageInfo
import android.net.wifi.WifiManager
import android.os.Build
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.app.runtime.LiveRuntimeState
import com.tideo.autobrightness.app.runtime.PipelineState
import com.tideo.autobrightness.app.settings.ContextOverrideConfig
import com.tideo.autobrightness.app.settings.ContextRule
import com.tideo.autobrightness.app.settings.ContextTriggers
import com.tideo.autobrightness.app.storage.contextRulesDataStore
import com.tideo.autobrightness.platform.context.ForegroundPushStats
import com.tideo.autobrightness.platform.context.ForegroundPushVerdict
import com.tideo.autobrightness.platform.display.HdrAppliedBy
import com.tideo.autobrightness.platform.display.HdrLiveStats
import com.tideo.autobrightness.platform.experimental.ExperimentalPaths
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.ShizukuGrantGateway
import com.tideo.autobrightness.platform.privilege.ShizukuHelperStats
import com.tideo.autobrightness.platform.privilege.Tier
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadows.ShadowUsageStatsManager
import java.io.File
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class ExperimentalReportTest {
    private val app: Application = ApplicationProvider.getApplicationContext()

    private val sample = ExperimentalReport(
        versionName = "1.17.1",
        versionCode = 36,
        manufacturer = "OnePlus",
        model = "CPH2653",
        display = "CPH2653_17.0.1.202(EX01)",
        fingerprint = "OnePlus/CPH2653/OP5D55L1:17/X/1:user/release-keys",
        sdk = 37,
        sdkFull = "37.0",
        tier = Tier.ELEVATED,
        shizuku = ShizukuAvailability.RUNNING,
        shizukuVersion = "13.6.0",
        shizukuAuthorised = true,
        paths = ExperimentalPaths(choice = true),
        helper = ShizukuHelperStats().onBind().onStart().onAnswer(40).onAnswer(8).onFailure().onTimeout(),
    )

    @After
    fun tearDown() = LiveRuntimeState.reset()

    @Test
    fun report_carriesTheDeviceFacts_theTier_andTheHelperStats() {
        val lines = sample.render().lines()
        assertContains(lines, "Tideo: 1.17.1 (36)")
        assertContains(lines, "Device: OnePlus CPH2653")
        assertContains(lines, "Build: CPH2653_17.0.1.202(EX01)")
        assertContains(lines, "Fingerprint: OnePlus/CPH2653/OP5D55L1:17/X/1:user/release-keys")
        assertContains(lines, "Android SDK: 37 (full: 37.0)")
        assertContains(lines, "Tier: ELEVATED")
        assertContains(lines, "Shizuku: 13.6.0, running, authorised")
        assertContains(lines, "Experimental switch: on")
        assertContains(lines, "Helper binds / starts: 1 / 1")
        assertContains(lines, "Helper answered / failed / timed out: 2 / 1 / 1")
        assertContains(lines, "Helper call time last / mean / max: 8 / 24 / 40 ms")
    }

    @Test
    fun theFrontAppSection_namesThePath_theFallbacks_andAgreement_neverThePackage() {
        val untried = sample.render().lines()
        assertContains(untried, "Front app, on this build: not tried")
        assertContains(untried, "Front app, answering now: nothing (no app rule, or the service is off)")
        assertContains(untried, "Front app, fallbacks: 0 (last: none)")
        assertContains(untried, "Front app, helper against UsageStats: not compared")
        val pushed = ForegroundPushStats().onFallback("SecurityException").onPushed("org.example.reader")
        val report = sample.copy(frontApp = FrontAppReport("works", pushed, agrees = false)).render()
        assertContains(report, "Front app, on this build: works")
        assertContains(report, "Front app, answering now: the helper")
        assertContains(report, "Front app, fallbacks: 1 (last: SecurityException)")
        assertContains(report, "Front app, helper against UsageStats: disagree")
        assertFalse("org.example.reader" in report, report)
    }

    @Test
    fun theHdrSection_namesThePath_theFallbacks_andAgreement() {
        val untried = sample.render().lines()
        assertContains(untried, "Disable HDR, on this build: not tried")
        assertContains(untried, "Disable HDR, last change applied by: nothing (no change since Tideo started)")
        assertContains(untried, "Disable HDR, fallbacks: 0 (last: none)")
        assertContains(untried, "Disable HDR, stored setting against the display: not compared")
        val failed = HdrLiveStats().onFallback("SecurityException")
        val report = sample.copy(hdr = HdrReport("unsupported (SecurityException)", failed, agrees = false)).render().lines()
        assertContains(report, "Disable HDR, on this build: unsupported (SecurityException)")
        assertContains(report, "Disable HDR, last change applied by: the stored setting alone")
        assertContains(report, "Disable HDR, fallbacks: 1 (last: SecurityException)")
        assertContains(report, "Disable HDR, stored setting against the display: disagree")
        val live = sample.copy(hdr = HdrReport("works", HdrLiveStats(HdrAppliedBy.HELPER), agrees = true)).render().lines()
        assertContains(live, "Disable HDR, last change applied by: the helper")
        assertContains(live, "Disable HDR, stored setting against the display: agree")
    }

    @Test
    fun theHdrSection_tellsRootFromTheHelper() {
        val report = sample.copy(hdr = HdrReport("works", HdrLiveStats(HdrAppliedBy.ROOT))).render().lines()
        assertContains(report, "Disable HDR, last change applied by: root")
    }

    @Test
    fun theSwitch_readsUnsetOnOrOff() {
        fun switchIn(choice: Boolean?) =
            sample.copy(paths = ExperimentalPaths(choice)).render().lines().single { it.startsWith("Experimental switch: ") }
        assertEquals("Experimental switch: unset (off by default)", switchIn(null))
        assertEquals("Experimental switch: on", switchIn(true))
        assertEquals("Experimental switch: off", switchIn(false))
    }

    @Test
    fun unprobedFacts_renderAsWords_neverAsNull() {
        val report = sample.copy(
            versionName = null, versionCode = null, sdkFull = null, shizukuVersion = null,
            shizukuAuthorised = false, helper = ShizukuHelperStats(),
        ).render()
        assertFalse("null" in report, report)
        assertContains(report, "Shizuku: unknown, running, not authorised")
        assertContains(report, "Helper call time last / mean / max: no answered call")
        assertContains(sample.copy(shizuku = ShizukuAvailability.NOT_INSTALLED).render(), "Shizuku: not installed")
        assertContains(
            sample.copy(shizuku = ShizukuAvailability.INSTALLED_NOT_RUNNING).render(), "Shizuku: 13.6.0, not running",
        )
    }

    @Test
    fun report_staysWithinTheBound() {
        assertEquals(ExperimentalReport.MAX_CHARS, sample.copy(display = "x".repeat(10_000)).render().length)
        assertTrue(sample.render().length < ExperimentalReport.MAX_CHARS)
    }

    @Test
    fun collectedReport_readsThisPhone_theShizukuVersion_andTheTierAsItIsNow() = runBlocking {
        val vm = LiveDebugViewModel(app)
        shadowOf(app.packageManager).installPackage(
            PackageInfo().apply {
                packageName = ShizukuGrantGateway.SHIZUKU_PACKAGE
                versionName = "13.6.0"
            },
        )
        shadowOf(app).grantPermissions(Manifest.permission.WRITE_SECURE_SETTINGS)

        val lines = vm.experimentalReport().lines()

        val own = app.packageManager.getPackageInfo(app.packageName, 0)
        assertContains(lines, "Tideo: ${own.versionName} (${own.longVersionCode})")
        assertContains(lines, "Device: ${Build.MANUFACTURER} ${Build.MODEL}")
        assertContains(lines, "Build: ${Build.DISPLAY}")
        assertContains(lines, "Fingerprint: ${Build.FINGERPRINT}")
        assertTrue(lines.any { it.startsWith("Android SDK: ${Build.VERSION.SDK_INT} ") })
        assertContains(lines, "Tier: ELEVATED")
        assertContains(lines, "Shizuku: 13.6.0, not running")
    }

    @Test
    fun collectedReport_carriesTheFrontAppVerdictOfThisBuild() = runBlocking {
        ForegroundPushVerdict(app).markUnsupported("NoSuchMethodException")
        val report = LiveDebugViewModel(app).experimentalReport()
        assertContains(report, "Front app, on this build: unsupported (NoSuchMethodException)")
    }

    @Test
    fun collectedReport_holdsNoSsidPackageRuleOrProfileName() = runBlocking {
        val secrets = listOf("HomeWifi-7F", "org.example.reader", "Night reading", "MyProfile")
        val wifi = app.getSystemService(Context.WIFI_SERVICE) as WifiManager
        @Suppress("DEPRECATION")
        shadowOf(wifi.connectionInfo).setSSID(secrets[0])
        val rule = ContextRule(
            id = "r1", name = secrets[2], profile = secrets[3],
            triggers = ContextTriggers(apps = listOf(secrets[1]), wifi = listOf(secrets[0])),
        )
        app.contextRulesDataStore.updateData { ContextOverrideConfig(listOf(rule)) }
        LiveRuntimeState.setActiveProfile(secrets[3])
        LiveRuntimeState.claim(this@ExperimentalReportTest)
        LiveRuntimeState.publish(this@ExperimentalReportTest, PipelineState(), activeContext = secrets[2])
        val usage = app.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        shadowOf(usage).addEvent(
            ShadowUsageStatsManager.EventBuilder.buildEvent()
                .setPackage(secrets[1])
                .setTimeStamp(System.currentTimeMillis())
                .setEventType(UsageEvents.Event.ACTIVITY_RESUMED)
                .build(),
        )

        val report = LiveDebugViewModel(app).experimentalReport()

        assertContains(report, "Experimental switch: unset (off by default)")
        for (secret in secrets + app.packageName) assertFalse(secret in report, "$secret is in:\n$report")
    }

    @Test
    fun issueLinks_openTheFormsThisRepositoryHolds() {
        val base = "https://github.com/faded-penguin021/Tideo-Auto-Brightness/issues/new?template="
        for (form in ExperimentalIssueForm.entries) {
            assertTrue(form.url.startsWith(base), form.url)
            val file = File("../.github/ISSUE_TEMPLATE/${form.url.removePrefix(base)}")
            assertTrue(file.isFile, file.path)
        }
    }
}
