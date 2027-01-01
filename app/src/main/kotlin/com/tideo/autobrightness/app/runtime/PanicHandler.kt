package com.tideo.autobrightness.app.runtime

import com.tideo.autobrightness.platform.brightness.ScreenBrightnessController
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext

/** task528 panic EFFECT (S12.9e): restore sane brightness, drop super dimming (device effect, independently testable). */
class PanicHandler(
    private val brightness: ScreenBrightnessController,
    private val dimming: DimmingCoordinator,
) {
    fun execute() {
        writeFullBrightness()
        letGo()
    }

    suspend fun executeAndSettle() = withContext(NonCancellable) {
        writeFullBrightness()
        if (brightness.rewriteDue) runCatching { brightness.settleOnWhole(PANIC_BRIGHTNESS) }
        letGo()
    }

    private fun writeFullBrightness() {
        // Each operation independent, best-effort (DA-038): failure doesn't block later screen-safety ops.
        runCatching { brightness.forceManualMode() }
        runCatching { brightness.writeForPanic(PANIC_BRIGHTNESS) }
    }

    private fun letGo() {
        runCatching { brightness.restoreMode() }
        runCatching { dimming.disengage() }
    }

    companion object {
        const val PANIC_BRIGHTNESS = 255
    }
}
