package com.tideo.autobrightness.app.widget

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.tideo.autobrightness.app.runtime.AutoBrightnessRuntime
import com.tideo.autobrightness.app.runtime.goAsync
import com.tideo.autobrightness.app.storage.settingsDataStore
import kotlinx.coroutines.flow.first

/** Widget buttons' broadcast target (NOT-exported; D-147, D-140). */
class WidgetActionReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_TOGGLE -> goAsync { toggle(context.applicationContext) }
            ACTION_RESET -> goAsync { reset(context.applicationContext) }
        }
    }

    companion object {
        const val ACTION_TOGGLE = "com.tideo.autobrightness.widget.action.TOGGLE"
        const val ACTION_RESET = "com.tideo.autobrightness.widget.action.RESET"

        // DF-057: RESUME, since REAPPLY leaves a pause in place; gated because RESUME starts a stopped service (D-140).
        internal suspend fun reset(appContext: Context) {
            val enabled = appContext.settingsDataStore.data.first().serviceEnabled
            if (enabled) AutoBrightnessRuntime.resume(appContext)
            DashboardWidgetProvider.pushUpdate(appContext, DashboardWidgetProvider.buildModel(enabled))
        }

        internal suspend fun toggle(appContext: Context) {
            val newEnabled = appContext.settingsDataStore.updateData {
                it.copy(serviceEnabled = !it.serviceEnabled)
            }.serviceEnabled
            AutoBrightnessRuntime.onSettingChanged(appContext, newEnabled)
            DashboardWidgetProvider.pushUpdate(appContext, DashboardWidgetProvider.buildModel(newEnabled))
        }
    }
}
