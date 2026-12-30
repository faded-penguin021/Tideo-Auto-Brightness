package com.tideo.autobrightness.app.ui

import android.content.Context
import android.content.ContextWrapper
import android.content.res.Configuration
import android.content.res.Resources
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.dp
import androidx.core.view.children
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.settings.BatteryTrigger
import com.tideo.autobrightness.app.settings.ContextRule
import com.tideo.autobrightness.app.settings.ContextTriggers
import com.tideo.autobrightness.app.settings.LocationTrigger
import com.tideo.autobrightness.app.state.DashboardUiState
import com.tideo.autobrightness.app.state.ServiceHealthUiState
import com.tideo.autobrightness.app.ui.components.DayPicker
import com.tideo.autobrightness.app.ui.components.SettingsDiffList
import com.tideo.autobrightness.app.ui.components.TimeField
import com.tideo.autobrightness.app.ui.components.TimeTokenRow
import com.tideo.autobrightness.app.ui.screens.ContextRulesSection
import com.tideo.autobrightness.app.ui.screens.DashboardContent
import com.tideo.autobrightness.app.ui.screens.UserGuideContent
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.util.Locale
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h3400dp-xhdpi")
class TranslatedValuesTest {

    @get:Rule
    val compose = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun ruleEditor_namesTheSunEventsAndDays() = inEveryLanguage(
        content = {
            Column {
                TimeField("T", "SUNRISE", "start") {}
                TimeField("T", "06:15", "end") {}
                TimeTokenRow("start", 24_120L to 66_600L) {}
                DayPicker(setOf(2)) {}
            }
        },
    ) { context, words ->
        fun picked(value: String) = context.getString(R.string.contexts_picker_value, "T", value)
        compose.onNodeWithTag("rule_start").assertTextEquals(picked(words.sunrise))
        compose.onNodeWithTag("rule_end").assertTextEquals(picked("06:15"))
        compose.onNodeWithTag("start_sunrise").assertTextEquals("${words.sunrise} (06:42)")
        compose.onNodeWithTag("start_sunset").assertTextEquals("${words.sunset} (18:30)")
        words.days.forEachIndexed { index, day -> compose.onNodeWithTag("day_${index + 1}").assertTextEquals(day.take(2)) }
    }

    @Suppress("DEPRECATION")
    @Test
    fun ruleEditor_followsALanguageChangeWithoutARestart() {
        val resources = compose.activity.resources
        var configuration by mutableStateOf(Configuration(resources.configuration))
        compose.setContent {
            CompositionLocalProvider(LocalConfiguration provides configuration) {
                Column {
                    TimeField("T", "SUNRISE", "start") {}
                    TimeTokenRow("start", null) {}
                    DayPicker(emptySet()) {}
                }
            }
        }
        compose.onNodeWithTag("day_2").assertTextEquals("Mo")
        compose.runOnUiThread {
            val chinese = Configuration(resources.configuration).apply { setLocale(Locale.forLanguageTag("zh-Hant")) }
            resources.updateConfiguration(chinese, resources.displayMetrics)
            configuration = chinese
        }
        compose.onNodeWithTag("start_sunrise").assertTextEquals("日出")
        compose.onNodeWithTag("rule_start").assertTextEquals("T：日出")
        compose.onNodeWithTag("day_2").assertTextEquals("週一")
    }

    @Test
    fun ruleCards_nameEveryTrigger() = inEveryLanguage(
        content = {
            ContextRulesSection(
                TRIGGERS.mapIndexed { i, triggers -> ContextRule("r$i", "Rule $i", "Default", triggers = triggers) },
                listOf("Default"), emptyList(), onSave = {}, onDelete = {},
            )
        },
    ) { context, words ->
        fun apps(count: Int) = context.resources.getQuantityString(R.plurals.contexts_summary_apps, count, count)
        listOf(
            "${apps(1)} · ${words.sunrise}+30–${words.sunset}-15 · ${words.days[0]}, ${words.days[1]}, ${words.days[6]}",
            "${apps(2)} · Wi-Fi A, B · ${words.sunset}–06:00",
            context.getString(R.string.contexts_summary_plugged_in),
            context.getString(R.string.contexts_summary_on_battery),
            "${context.getString(R.string.contexts_trigger_battery)} 20-80%",
            context.getString(R.string.contexts_summary_near, "52.00000", "5.00000", 200),
            context.getString(R.string.contexts_summary_always),
        ).forEach { compose.onNodeWithText(it).assertExists() }
    }

    @Test
    fun ruleCards_nameTheBatteryRangeBesideThePowerState() = inEveryLanguage(
        content = {
            ContextRulesSection(
                listOf(BatteryTrigger(min = 20, onPower = true), BatteryTrigger(max = 30, onPower = false)).mapIndexed { i, battery ->
                    ContextRule("r$i", "Rule $i", "Default", triggers = ContextTriggers(battery = battery))
                },
                listOf("Default"), emptyList(), onSave = {}, onDelete = {},
            )
        },
    ) { context, _ ->
        val battery = context.getString(R.string.contexts_trigger_battery)
        listOf(
            "${context.getString(R.string.contexts_summary_plugged_in)} · $battery 20-100%",
            "${context.getString(R.string.contexts_summary_on_battery)} · $battery 0-30%",
        ).forEach { compose.onNodeWithText(it).assertExists() }
    }

    @Test
    fun settingsList_showsNoStoredValue() = inEveryLanguage(
        content = { SettingsDiffList(AabSettings(scalingEnabled = true, daltonizerMode = "GRAYSCALE"), maxHeight = 3000) },
    ) { context, _ ->
        mapOf(
            "%AAB_ScalingUse" to R.string.debug_night_light_on,
            "%AAB_DimmingEnabled" to R.string.debug_night_light_off,
            "%AAB_Daltonizer" to R.string.pd_daltonizer_grayscale,
            "%AAB_NightLightTemp" to R.string.debug_night_light_device_default,
        ).forEach { (variable, text) ->
            compose.onNodeWithTag("diffval_$variable").assertTextEquals(context.getString(text))
        }
        compose.onNodeWithTag("diffval_%AAB_MinBright").assertTextEquals(AabSettings().minBrightness.toString())
        listOf("true", "false").forEach { compose.onNodeWithText(it).assertDoesNotExist() }
    }

    @Test
    fun guideCalloutsAndTheUnknownReason_areResources() {
        val context = Replaced(
            compose.activity,
            mapOf(R.string.guide_tip to "TIP", R.string.guide_warning to "WARN", R.string.dashboard_degraded_unknown to "NONE"),
        )
        compose.setContent {
            Localized(context) {
                Column {
                    Column(Modifier.height(1500.dp)) {
                        DashboardContent(
                            DashboardUiState(health = ServiceHealthUiState(degradedMode = true)),
                            onToggleService = {}, onResume = {}, onOpenOnboarding = {}, onBack = {},
                        )
                    }
                    UserGuideContent(onBack = {})
                }
            }
        }
        compose.onNodeWithTag("dashboard_degraded")
            .assertTextEquals(context.getString(R.string.dashboard_degraded, "NONE"))
        compose.runOnIdle {
            val view = checkNotNull(compose.activity.findViewById<View>(android.R.id.content).findWebView())
            val html = checkNotNull(shadowOf(view).lastLoadDataWithBaseURL).data
            assertTrue("<span class=\"lead\">TIP</span>" in html, "tip")
            assertTrue("<span class=\"lead\">WARN</span>" in html, "warning")
        }
    }

    private class Replaced(base: Context, private val texts: Map<Int, String>) : ContextWrapper(base) {
        @Suppress("DEPRECATION")
        private val replaced = object : Resources(base.assets, base.resources.displayMetrics, base.resources.configuration) {
            override fun getText(id: Int): CharSequence = texts[id] ?: super.getText(id)
        }

        override fun getResources(): Resources = replaced
    }

    private fun View.findWebView(): WebView? =
        if (this is WebView) this else (this as? ViewGroup)?.children?.firstNotNullOfOrNull { it.findWebView() }

    private fun inEveryLanguage(content: @Composable () -> Unit, check: (Context, Words) -> Unit) {
        val contexts = LANGUAGES.mapValues { (tag, _) ->
            compose.activity.createConfigurationContext(
                Configuration(compose.activity.resources.configuration).apply { setLocale(Locale.forLanguageTag(tag)) },
            )
        }
        var current by mutableStateOf("en")
        compose.setContent { key(current) { Localized(contexts.getValue(current), content) } }
        LANGUAGES.forEach { (tag, words) ->
            current = tag
            compose.waitForIdle()
            check(contexts.getValue(tag), words)
        }
    }

    @Composable
    private fun Localized(context: Context, content: @Composable () -> Unit) = CompositionLocalProvider(
        LocalContext provides context,
        LocalConfiguration provides context.resources.configuration,
    ) { TideoTheme(content = content) }

    private class Words(val sunrise: String, val sunset: String, val days: List<String>)

    private companion object {
        val ENGLISH = Words("Sunrise", "Sunset", listOf("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"))
        val LANGUAGES = mapOf(
            "en" to ENGLISH,
            "zh-Hans" to Words("日出", "日落", listOf("周日", "周一", "周二", "周三", "周四", "周五", "周六")),
            "zh-Hant" to Words("日出", "日落", listOf("週日", "週一", "週二", "週三", "週四", "週五", "週六")),
            "de" to ENGLISH, // Not shipped (DF-049).
        )
        val TRIGGERS = listOf(
            ContextTriggers(apps = listOf("a"), timeRange = listOf("SUNRISE+30", " SUNSET - 15 "), days = listOf(7, 1, 2)),
            ContextTriggers(apps = listOf("a", "b"), wifi = listOf("A", "B"), timeRange = listOf("SUNSET", "06:00")),
            ContextTriggers(battery = BatteryTrigger(onPower = true)),
            ContextTriggers(battery = BatteryTrigger(onPower = false)),
            ContextTriggers(battery = BatteryTrigger(min = 20, max = 80)),
            ContextTriggers(location = LocationTrigger(52.0, 5.0, 200.0)),
            ContextTriggers(),
        )
    }
}
