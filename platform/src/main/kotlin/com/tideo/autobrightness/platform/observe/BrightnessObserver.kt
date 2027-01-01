package com.tideo.autobrightness.platform.observe

import android.content.Context
import android.database.ContentObserver
import android.net.Uri
import android.provider.Settings
import com.tideo.autobrightness.platform.brightness.ScreenBrightnessController
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.launch

// Tasker: prof755 Allow Override / task567 Manual Override detect — ContentObserver fires
// on any external write to SCREEN_BRIGHTNESS; self-writes are filtered via suppress-echo hook, and one only the slider excuses is read again (DF-069).
interface BrightnessObserver {
    /** Emits domain-scale (0–255) brightness values for externally-written changes only. */
    fun externalChanges(): Flow<Int>
}

class AndroidBrightnessObserver(
    private val context: Context,
    private val controller: ScreenBrightnessController,
) : BrightnessObserver {
    private val uri: Uri = Settings.System.getUriFor(Settings.System.SCREEN_BRIGHTNESS)

    override fun externalChanges(): Flow<Int> = callbackFlow {
        fun emitIfExternal(): Boolean {
            val raw = Settings.System.getInt(
                context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, -1
            )
            if (raw >= 0 && !controller.isSelfWrite(raw)) {
                trySend(controller.read())
                return true
            }
            return !controller.isOwnChange(raw)
        }
        val observer = object : ContentObserver(null) {
            private var recheck: Job? = null

            @Synchronized
            override fun onChange(selfChange: Boolean) {
                recheck?.cancel()
                if (emitIfExternal()) return
                recheck = launch {
                    delay(ScreenBrightnessController.LATE_SYNC_MS)
                    emitIfExternal()
                }
            }
        }
        context.contentResolver.registerContentObserver(uri, false, observer)
        awaitClose { context.contentResolver.unregisterContentObserver(observer) }
    }
}
