package com.tideo.autobrightness.platform.privilege

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

object ShizukuHelperMonitor {
    private val flow = MutableStateFlow(ShizukuHelperStats())
    val stats: StateFlow<ShizukuHelperStats> = flow.asStateFlow()

    internal fun record(event: (ShizukuHelperStats) -> ShizukuHelperStats) = flow.update(event)
}

data class ShizukuHelperStats(
    val binds: Int = 0,
    val starts: Int = 0,
    val answered: Int = 0,
    val failures: Int = 0,
    val timeouts: Int = 0,
    val lastMs: Long? = null,
    val maxMs: Long? = null,
    val totalMs: Long = 0L,
) {
    val calls: Int get() = answered + failures + timeouts
    val meanMs: Long? get() = if (answered == 0) null else totalMs / answered

    fun onBind() = copy(binds = binds + 1)
    fun onStart() = copy(starts = starts + 1)
    fun onFailure() = copy(failures = failures + 1)
    fun onTimeout() = copy(timeouts = timeouts + 1)
    fun onAnswer(ms: Long) = copy(
        answered = answered + 1,
        lastMs = ms,
        maxMs = maxOf(maxMs ?: ms, ms),
        totalMs = totalMs + ms,
    )
}
