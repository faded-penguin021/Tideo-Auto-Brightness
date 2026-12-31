package com.tideo.autobrightness.platform.context

import android.content.Context
import android.os.Build
import android.os.IBinder
import com.tideo.autobrightness.platform.experimental.ExperimentalVerdict
import com.tideo.autobrightness.platform.privilege.IForegroundAppCallback
import com.tideo.autobrightness.platform.privilege.ShizukuShell
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext

interface ForegroundAppPush {
    fun isUsable(): Boolean
    fun packages(): Flow<String>
}

class ShizukuForegroundAppPush(context: Context) : ForegroundAppPush {
    private val appContext = context.applicationContext
    private val verdict by lazy { ForegroundPushVerdict(appContext) }

    override fun isUsable(): Boolean = verdict.unsupported() == null && ShizukuShell.isUsable()

    override fun packages(): Flow<String> = callbackFlow {
        val callback = object : IForegroundAppCallback.Stub() {
            override fun onForegroundPackage(packageName: String) {
                trySend(packageName)
            }
        }
        val death = IBinder.DeathRecipient {
            if (close()) ForegroundPushMonitor.record { it.onFallback("DeadObjectException") }
        }
        try {
            // DF-027: a cancelled call would end the shared helper, so a subscription always completes first.
            val failure = withContext(NonCancellable) { ShizukuShell.watchForegroundApp(appContext, callback, death) }
            if (failure == "") {
                verdict.markWorks()
                ForegroundPushMonitor.record { it.copy(source = ForegroundAppSource.PUSHED) }
                awaitClose()
            } else {
                if (failure in ExperimentalVerdict.PERMANENT) verdict.markUnsupported(failure.orEmpty())
                if (close()) ForegroundPushMonitor.record { it.onFallback(failure ?: "NoAnswer") }
            }
        } finally {
            ShizukuShell.unwatchForegroundApp(callback, death)
        }
    }.conflate()
}

class ForegroundPushVerdict(context: Context, build: String = Build.FINGERPRINT) :
    ExperimentalVerdict(context, "foreground_push", build)

enum class ForegroundAppSource { PUSHED, POLLED }

data class ForegroundPushStats(
    val source: ForegroundAppSource? = null,
    val fallbacks: Int = 0,
    val lastFailure: String? = null,
    internal val pushedPackage: String? = null,
    internal val collector: Any? = null,
) {
    fun onStopped(by: Any) = if (collector === by) copy(source = null, pushedPackage = null, collector = null) else this
    fun onSource(now: ForegroundAppSource?) = copy(source = now, pushedPackage = null)
    fun onPushed(packageName: String) = copy(source = ForegroundAppSource.PUSHED, pushedPackage = packageName)
    fun onFallback(exception: String) = copy(fallbacks = fallbacks + 1, lastFailure = exception)
}

object ForegroundPushMonitor {
    private val flow = MutableStateFlow(ForegroundPushStats())
    val stats: StateFlow<ForegroundPushStats> = flow.asStateFlow()

    internal fun record(event: (ForegroundPushStats) -> ForegroundPushStats) = flow.update(event)
}
