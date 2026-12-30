package com.tideo.autobrightness.app.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.util.SizeF
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.MainActivity
import com.tideo.autobrightness.app.runtime.AppProcessScope
import com.tideo.autobrightness.app.runtime.LiveRuntimeState
import com.tideo.autobrightness.app.settings.SettingsStore
import com.tideo.autobrightness.app.storage.settingsDataStore
import kotlinx.coroutines.launch

/** Dashboard home-screen widget (RemoteViews; battery-efficient: no polling, refresh on pipeline cycles). */
class DashboardWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        refresh(context)
    }

    // NB (D-147): this receiver is exported (the system's APPWIDGET_UPDATE requires it), so it must
    // carry NO custom state-changing actions — any co-installed app can send it explicit intents.
    // The toggle/reset button actions live in the non-exported [WidgetActionReceiver].

    companion object {
        private const val REQ_OPEN = 0
        private const val REQ_TOGGLE = 1
        private const val REQ_RESET = 2

        private fun provider(context: Context) =
            ComponentName(context.applicationContext, DashboardWidgetProvider::class.java)

        fun hasInstances(context: Context): Boolean = runCatching {
            AppWidgetManager.getInstance(context.applicationContext)
                .getAppWidgetIds(provider(context)).isNotEmpty()
        }.getOrDefault(false)

        fun refresh(context: Context) {
            val appContext = context.applicationContext
            if (!hasInstances(appContext)) return // Battery: skip the DataStore read.
            AppProcessScope.launch {
                val enabled = runCatching {
                    SettingsStore(appContext.settingsDataStore).readRawSettings().serviceEnabled
                }.getOrDefault(false)
                pushUpdate(appContext, buildModel(enabled))
            }
        }

        internal fun buildModel(enabled: Boolean): WidgetModel {
            val p = LiveRuntimeState.pipeline.value
            return WidgetModel(
                enabled = enabled,
                running = LiveRuntimeState.serviceRunning.value,
                paused = p.paused,
                handedOff = p.handedOff,
                brightness = p.shownBrightness,
                lux = p.smoothedLux,
                profile = LiveRuntimeState.activeProfile.value,
                context = LiveRuntimeState.activeContext.value,
            )
        }

        internal fun pushUpdate(context: Context, model: WidgetModel) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = runCatching { manager.getAppWidgetIds(provider(context)) }.getOrDefault(IntArray(0))
            if (ids.isEmpty()) return
            val views = renderViews(context, model)
            manager.updateAppWidget(ids, views)
        }

        // The launcher shows the closest entry that fits, so full is listed twice (DF-055); sizes grow with the text (DF-052).
        internal fun renderViews(context: Context, model: WidgetModel): RemoteViews {
            val text = context.resources.configuration.fontScale.coerceAtLeast(1f)
            val (narrow, wide) = 100f + 80f * text to 180f + 100f * text
            val (medium, full) = 96f + 44f * text to 110f + 80f * text
            return RemoteViews(
                mapOf(
                    SizeF(180f, 110f) to renderLayout(context, model, R.layout.widget_dashboard_small),
                    SizeF(narrow, medium) to renderLayout(context, model, R.layout.widget_dashboard_medium),
                    SizeF(wide, medium) to renderLayout(context, model, R.layout.widget_dashboard_wide),
                    SizeF(narrow, full) to renderLayout(context, model, R.layout.widget_dashboard),
                    SizeF(wide, full) to renderLayout(context, model, R.layout.widget_dashboard),
                ),
            )
        }

        private fun renderLayout(context: Context, model: WidgetModel, layout: Int): RemoteViews {
            val languageContext = ContextCompat.getContextForLanguage(context)
            val views = RemoteViews(context.packageName, layout)
            views.setTextViewText(R.id.widget_title, languageContext.getString(R.string.widget_title))
            views.setTextViewText(R.id.widget_caption_brightness, languageContext.getString(R.string.widget_caption_brightness))
            views.setTextViewText(R.id.widget_caption_lux, languageContext.getString(R.string.widget_caption_lux))
            views.setTextViewText(R.id.widget_caption_profile, languageContext.getString(R.string.widget_caption_profile))
            views.setTextViewText(R.id.widget_caption_context, languageContext.getString(R.string.widget_caption_context))
            views.setTextViewText(R.id.widget_reset, languageContext.getString(R.string.widget_reset))
            views.setTextViewText(R.id.widget_status, languageContext.getString(statusLabelRes(model)))
            views.setColor(R.id.widget_status_dot, "setColorFilter", statusDotRes(model))
            views.setTextViewText(R.id.widget_brightness, model.brightness?.toString() ?: DASH)
            views.setTextViewText(R.id.widget_lux, model.lux?.let { "%.0f".format(it) } ?: DASH)
            views.setTextViewText(R.id.widget_profile, model.profile ?: DASH)
            views.setTextViewText(R.id.widget_context, model.context ?: DASH)
            views.setTextViewText(
                R.id.widget_toggle,
                languageContext.getString(if (model.enabled) R.string.widget_turn_off else R.string.widget_turn_on),
            )

            // Body → open the app; buttons → broadcast to the non-exported action receiver (D-147).
            views.setOnClickPendingIntent(R.id.widget_root, openAppIntent(context))
            views.setOnClickPendingIntent(R.id.widget_toggle, broadcast(context, WidgetActionReceiver.ACTION_TOGGLE, REQ_TOGGLE))
            views.setOnClickPendingIntent(R.id.widget_reset, broadcast(context, WidgetActionReceiver.ACTION_RESET, REQ_RESET))
            return views
        }

        private fun openAppIntent(context: Context): PendingIntent {
            // Explicit component + package (avoid implicit intent lint).
            val intent = Intent(context, MainActivity::class.java)
            intent.setPackage(context.packageName)
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            return PendingIntent.getActivity(
                context, REQ_OPEN, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun broadcast(context: Context, action: String, requestCode: Int): PendingIntent {
            // Explicit component: a PendingIntent from this app may target its own NON-exported
            // receiver, which is exactly why the state-changing actions can live there (D-147).
            val intent = Intent(context, WidgetActionReceiver::class.java)
            intent.setPackage(context.packageName)
            intent.action = action
            return PendingIntent.getBroadcast(
                context, requestCode, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        internal fun statusLabelRes(model: WidgetModel): Int = when {
            !model.enabled -> R.string.widget_status_off
            model.running && model.paused -> R.string.widget_status_paused
            model.running && model.handedOff -> R.string.widget_status_android
            model.running -> R.string.widget_status_active
            else -> R.string.widget_status_starting
        }

        internal fun statusDotRes(model: WidgetModel): Int = when (statusLabelRes(model)) {
            R.string.widget_status_off -> R.color.widget_dot_off
            R.string.widget_status_active -> R.color.widget_dot_active
            R.string.widget_status_android -> R.color.widget_teal
            else -> R.color.widget_value
        }

        private const val DASH = "—"
    }
}

data class WidgetModel(
    val enabled: Boolean,
    val running: Boolean,
    val paused: Boolean,
    val brightness: Int?,
    val handedOff: Boolean = false,
    val lux: Double?,
    val profile: String?,
    val context: String?,
)
