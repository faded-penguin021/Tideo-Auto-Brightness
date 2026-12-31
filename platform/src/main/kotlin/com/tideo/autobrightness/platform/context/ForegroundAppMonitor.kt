package com.tideo.autobrightness.platform.context

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.os.Process
import android.provider.Settings
import com.tideo.autobrightness.platform.experimental.ExperimentalPathsPrefs
import com.tideo.autobrightness.platform.privilege.SYSTEM_UI_PACKAGE
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.takeWhile

// Tasker: prof762 Context: App Changed → task43 reads %APP_FOREGROUND for per-app context rules.
interface ForegroundAppMonitor {
    fun hasUsageAccessPermission(): Boolean
    fun usageAccessSettingsIntent(): Intent
    fun foregroundPackage(intervalMs: Long = 2000L): Flow<String?>
}

class AndroidForegroundAppMonitor(
    private val context: Context,
    // D-034 (b): clock seam for test time control (shadow clock can't move wall-clock).
    private val clock: () -> Long = System::currentTimeMillis,
    private val push: ForegroundAppPush = ShizukuForegroundAppPush(context),
) : ForegroundAppMonitor {
    override fun hasUsageAccessPermission(): Boolean = hasUsageStatsAccess(context)

    override fun usageAccessSettingsIntent(): Intent =
        Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)

    @OptIn(ExperimentalCoroutinesApi::class)
    override fun foregroundPackage(intervalMs: Long): Flow<String?> = flow {
        val collector = Any()
        ForegroundPushMonitor.record { it.copy(collector = collector) }
        val packages = ExperimentalPathsPrefs(context).changes()
            .map { it.enabled }
            .distinctUntilChanged()
            .flatMapLatest { experimental -> packages(intervalMs, experimental) }
            .buffer(Channel.RENDEZVOUS)
        try {
            emitAll(packages)
        } finally {
            ForegroundPushMonitor.record { it.onStopped(collector) }
        }
    }

    private fun packages(intervalMs: Long, experimental: Boolean): Flow<String?> = flow {
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        // Retain lastKnown to cover apps sitting in foreground longer than poll window (D-034 f).
        var lastKnown: String? = null
        var sinceAttemptMs = PUSH_RETRY_MS
        while (true) {
            if (experimental && sinceAttemptMs >= PUSH_RETRY_MS && hasUsageAccessPermission() && push.isUsable()) {
                sinceAttemptMs = 0L
                push.packages().takeWhile { hasUsageAccessPermission() && push.isUsable() }.collect { pushed ->
                    ForegroundPushMonitor.record { it.onPushed(pushed) }
                    lastKnown = pushed
                    emit(pushed)
                }
            }
            ForegroundPushMonitor.record { it.onSource(ForegroundAppSource.POLLED) }
            latestResumed(usm, POLL_WINDOW_MS)?.let { lastKnown = it }
            emit(lastKnown)
            delay(intervalMs)
            sinceAttemptMs += intervalMs
        }
    }

    fun pushAgreesWithUsageStats(): Boolean? {
        val pushed = ForegroundPushMonitor.stats.value.pushedPackage ?: return null
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        return latestResumed(usm, COMPARE_WINDOW_MS) { it != SYSTEM_UI_PACKAGE }?.let { it == pushed }
    }

    private fun latestResumed(usm: UsageStatsManager, windowMs: Long, counts: (String) -> Boolean = { true }): String? {
        val now = clock()
        val events = usm.queryEvents(now - windowMs, now)
        val event = UsageEvents.Event()
        var last: String? = null
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            if (event.eventType == UsageEvents.Event.ACTIVITY_RESUMED && counts(event.packageName)) {
                last = event.packageName
            }
        }
        return last
    }

    internal companion object {
        const val PUSH_RETRY_MS = 30_000L
        private const val POLL_WINDOW_MS = 3_000L
        private const val COMPARE_WINDOW_MS = 3_600_000L
    }
}

// DB-075: un-deprecated at compileSdk 36 and older than minSdk — no branch, no suppression.
fun hasUsageStatsAccess(context: Context): Boolean {
    val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
    val mode = appOps.checkOpNoThrow(
        AppOpsManager.OPSTR_GET_USAGE_STATS,
        Process.myUid(),
        context.packageName,
    )
    return mode == AppOpsManager.MODE_ALLOWED
}
