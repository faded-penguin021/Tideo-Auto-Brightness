// DF-005: the one report builder. No Wi-Fi name, package, location, rule name or raw dumpsys, ever.
package com.tideo.autobrightness.app.state

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import com.tideo.autobrightness.platform.context.AndroidForegroundAppMonitor
import com.tideo.autobrightness.platform.context.ForegroundAppSource
import com.tideo.autobrightness.platform.context.ForegroundPushMonitor
import com.tideo.autobrightness.platform.context.ForegroundPushStats
import com.tideo.autobrightness.platform.context.ForegroundPushVerdict
import com.tideo.autobrightness.platform.experimental.ExperimentalPaths
import com.tideo.autobrightness.platform.privilege.PrivilegeManager
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.ShizukuGrantGateway
import com.tideo.autobrightness.platform.privilege.ShizukuHelperMonitor
import com.tideo.autobrightness.platform.privilege.ShizukuHelperStats
import com.tideo.autobrightness.platform.privilege.Tier

data class ExperimentalReport(
    val versionName: String?,
    val versionCode: Long?,
    val manufacturer: String,
    val model: String,
    val display: String,
    val fingerprint: String,
    val sdk: Int,
    val sdkFull: String?,
    val tier: Tier,
    val shizuku: ShizukuAvailability,
    val shizukuVersion: String?,
    val shizukuAuthorised: Boolean,
    val paths: ExperimentalPaths,
    val helper: ShizukuHelperStats,
    val frontApp: FrontAppReport = FrontAppReport(),
) {
    fun render(): String = listOf(
        "Tideo experimental paths report",
        "Tideo: ${versionName ?: UNKNOWN} (${versionCode ?: UNKNOWN})",
        "Device: $manufacturer $model",
        "Build: $display",
        "Fingerprint: $fingerprint",
        "Android SDK: $sdk (full: ${sdkFull ?: UNKNOWN})",
        "Tier: $tier",
        "Shizuku: ${shizukuLine()}",
        "Experimental switch: ${switchLine()}",
        "Helper binds / starts: ${helper.binds} / ${helper.starts}",
        "Helper answered / failed / timed out: ${helper.answered} / ${helper.failures} / ${helper.timeouts}",
        "Helper call time last / mean / max: ${timesLine()}",
        "Front app, on this build: ${frontApp.verdict}",
        "Front app, answering now: ${frontApp.answering()}",
        "Front app, fallbacks: ${frontApp.stats.fallbacks} (last: ${frontApp.stats.lastFailure ?: "none"})",
        "Front app, helper against UsageStats: ${frontApp.comparison()}",
    ).joinToString("\n").take(MAX_CHARS)

    private fun shizukuLine(): String = when (shizuku) {
        ShizukuAvailability.NOT_INSTALLED -> "not installed"
        ShizukuAvailability.INSTALLED_NOT_RUNNING -> "${shizukuVersion ?: UNKNOWN}, not running"
        ShizukuAvailability.RUNNING ->
            "${shizukuVersion ?: UNKNOWN}, running, ${if (shizukuAuthorised) "authorised" else "not authorised"}"
    }

    private fun switchLine(): String = when (paths.choice) {
        null -> "unset (${if (paths.enabled) "on" else "off"} by default)"
        true -> "on"
        false -> "off"
    }

    private fun timesLine(): String =
        if (helper.answered == 0) "no answered call" else "${helper.lastMs} / ${helper.meanMs} / ${helper.maxMs} ms"

    companion object {
        const val MAX_CHARS = 4_000
        private const val UNKNOWN = "unknown"

        fun collect(context: Context, privilege: PrivilegeManager, paths: ExperimentalPaths): ExperimentalReport {
            val own = runCatching { context.packageManager.getPackageInfo(context.packageName, 0) }.getOrNull()
            return ExperimentalReport(
                versionName = own?.versionName,
                versionCode = own?.longVersionCode,
                manufacturer = Build.MANUFACTURER,
                model = Build.MODEL,
                display = Build.DISPLAY,
                fingerprint = Build.FINGERPRINT,
                sdk = Build.VERSION.SDK_INT,
                sdkFull = sdkFull(),
                tier = privilege.currentTier(),
                shizuku = privilege.shizukuAvailability(),
                shizukuVersion = ShizukuGrantGateway.installedVersion(context),
                shizukuAuthorised = privilege.shizukuUsable(),
                paths = paths,
                helper = ShizukuHelperMonitor.stats.value,
                frontApp = FrontAppReport.collect(context),
            )
        }

        @SuppressLint("WrongConstant")
        private fun sdkFull(): String? {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA) return null
            val major = Build.getMajorSdkVersion(Build.VERSION.SDK_INT_FULL)
            return "$major.${Build.getMinorSdkVersion(Build.VERSION.SDK_INT_FULL)}"
        }
    }
}

data class FrontAppReport(
    val verdict: String = "not tried",
    val stats: ForegroundPushStats = ForegroundPushStats(),
    val agrees: Boolean? = null,
) {
    fun answering(): String = when (stats.source) {
        ForegroundAppSource.PUSHED -> "the helper"
        ForegroundAppSource.POLLED -> "UsageStats polling"
        null -> "nothing (no app rule, or the service is off)"
    }

    fun comparison(): String = when (agrees) {
        true -> "agree"
        false -> "disagree"
        null -> "not compared"
    }

    companion object {
        fun collect(context: Context): FrontAppReport {
            val verdict = ForegroundPushVerdict(context)
            return FrontAppReport(
                verdict = verdict.unsupported()?.let { "unsupported ($it)" } ?: if (verdict.works()) "works" else "not tried",
                stats = ForegroundPushMonitor.stats.value,
                agrees = AndroidForegroundAppMonitor(context).pushAgreesWithUsageStats(),
            )
        }
    }
}

enum class ExperimentalIssueForm(val url: String) {
    WORKS("https://github.com/faded-penguin021/Tideo-Auto-Brightness/issues/new?template=experimental-works.yml"),
    BROKE("https://github.com/faded-penguin021/Tideo-Auto-Brightness/issues/new?template=experimental-broke.yml"),
}
