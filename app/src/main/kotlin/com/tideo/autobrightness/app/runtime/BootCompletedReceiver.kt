package com.tideo.autobrightness.app.runtime

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.tideo.autobrightness.app.settings.SettingsStore
import com.tideo.autobrightness.app.storage.settingsDataStore

class BootCompletedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        // DE-089: an app update restarts the service as a boot does.
        val reason = when (intent?.action) {
            Intent.ACTION_BOOT_COMPLETED -> "boot_completed"
            Intent.ACTION_MY_PACKAGE_REPLACED -> "package_replaced"
            else -> return
        }
        // S12.9e: goAsync() keeps the broadcast alive through the DataStore read and start, on AppProcessScope.
        goAsync {
            val enabled = SettingsStore(context.settingsDataStore).readRawSettings().serviceEnabled
            AutoBrightnessRuntime.scheduleMaintenance(context)
            if (enabled) {
                AutoBrightnessRuntime.startMonitoring(context, reason)
            }
        }
    }
}
