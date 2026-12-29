package com.tideo.autobrightness.platform.display

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Build
import android.view.Display
import com.tideo.autobrightness.platform.experimental.ExperimentalPathsPrefs
import com.tideo.autobrightness.platform.experimental.ExperimentalVerdict
import com.tideo.autobrightness.platform.privilege.HdrFormatsCli
import com.tideo.autobrightness.platform.privilege.RootShell
import com.tideo.autobrightness.platform.privilege.ShizukuShell
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

interface HdrLivePath {
    fun isUsable(): Boolean

    fun request(disabled: Boolean, storeAgain: () -> Unit)
}

class ShizukuHdrLivePath(context: Context) : HdrLivePath {
    private val appContext = context.applicationContext
    private val verdict by lazy { HdrLiveVerdict(appContext) }

    override fun isUsable(): Boolean =
        isAllowed() && (ShizukuShell.isUsable() || RootShell.granted.value == true)

    private fun isAllowed() = ExperimentalPathsPrefs(appContext).read().enabled && verdict.unsupported() == null

    override fun request(disabled: Boolean, storeAgain: () -> Unit) {
        val mine = latest.incrementAndGet()
        scope.launch {
            serial.withLock {
                if (mine != latest.get()) return@withLock
                apply(disabled)
                if (overtaken) runCatching(storeAgain) // DF-029: that call wrote the old value over ours
                overtaken = mine != latest.get()
            }
        }
    }

    private suspend fun apply(disabled: Boolean) {
        if (!isAllowed()) return HdrLiveMonitor.record { it.copy(appliedBy = HdrAppliedBy.SETTINGS) }
        val route = if (ShizukuShell.isUsable()) HdrAppliedBy.HELPER else HdrAppliedBy.ROOT
        val failure = if (route == HdrAppliedBy.HELPER) ShizukuShell.setHdrDisabled(appContext, disabled) else askRoot(disabled)
        if (failure == "") {
            verdict.markWorks()
            return HdrLiveMonitor.record { it.copy(appliedBy = route) }
        }
        if (failure == null && route == HdrAppliedBy.ROOT && RootShell.granted.value != true) {
            return HdrLiveMonitor.record { it.copy(appliedBy = HdrAppliedBy.SETTINGS) }
        }
        if (failure in ExperimentalVerdict.PERMANENT) verdict.markUnsupported(failure.orEmpty())
        HdrLiveMonitor.record { it.onFallback(failure ?: "NoAnswer") }
    }

    private suspend fun askRoot(disabled: Boolean): String? = withContext(Dispatchers.IO) {
        if (RootShell.granted.value == false) null else HdrFormatsCli.setDisabledAsRoot(appContext, disabled)
    }

    private companion object {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val serial = Mutex()
        val latest = AtomicInteger()
        var overtaken = false
    }
}

class HdrLiveVerdict(context: Context) : ExperimentalVerdict(context, "hdr_live")

enum class HdrAppliedBy { HELPER, ROOT, SETTINGS }

data class HdrLiveStats(
    val appliedBy: HdrAppliedBy? = null,
    val fallbacks: Int = 0,
    val lastFailure: String? = null,
) {
    fun onFallback(exception: String) =
        copy(appliedBy = HdrAppliedBy.SETTINGS, fallbacks = fallbacks + 1, lastFailure = exception)
}

object HdrLiveMonitor {
    private val flow = MutableStateFlow(HdrLiveStats())
    val stats: StateFlow<HdrLiveStats> = flow.asStateFlow()

    internal fun record(event: (HdrLiveStats) -> HdrLiveStats) = flow.update(event)
}

fun displayReportsHdrOff(context: Context): Boolean? {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return null
    val display = context.getSystemService(DisplayManager::class.java)?.getDisplay(Display.DEFAULT_DISPLAY) ?: return null
    @Suppress("DEPRECATION")
    return hdrOff(panel = display.mode.supportedHdrTypes, shown = display.hdrCapabilities?.supportedHdrTypes)
}

internal fun hdrOff(panel: IntArray, shown: IntArray?): Boolean? = if (panel.isEmpty()) null else shown?.isEmpty()
