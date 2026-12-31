package com.tideo.autobrightness.app.ui

import android.content.Context
import android.content.res.Configuration
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.state.DashboardUiState
import com.tideo.autobrightness.app.ui.components.KeyValueRow
import com.tideo.autobrightness.app.ui.screens.DashboardContent
import com.tideo.autobrightness.app.ui.theme.AabMono
import com.tideo.autobrightness.app.ui.theme.AabSans
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.xmlpull.v1.XmlPullParser
import java.util.Locale
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** The label rules (m3_audit §7.4) on every restyled label, in every language the app ships. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w360dp-h3400dp-xhdpi")
class LabelStyleTest {

    @get:Rule
    val compose = createComposeRule()

    private val app: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun labels_areTheirStringResource() = inEveryLanguage { context ->
        LABELS.forEach { compose.onNodeWithText(context.getString(it), useUnmergedTree = true).assertExists() }
    }

    @Test
    fun labels_areSansWithoutTracking_andUnitMarksAreMono() = inEveryLanguage { context ->
        LABELS.forEach { id ->
            val style = label(context, id).layout().layoutInput.style
            assertEquals(AabSans, style.fontFamily, context.getString(id))
            assertEquals(0.5.sp, style.letterSpacing, context.getString(id))
        }
        listOf("/ 255", context.getString(R.string.unit_ms)).forEach { unit ->
            val style = compose.onNodeWithText(unit, useUnmergedTree = true).layout().layoutInput.style
            assertEquals(AabMono, style.fontFamily, unit)
            assertEquals(0.sp, style.letterSpacing, unit)
        }
    }

    @Test
    fun keyValueRow_isReadAsOneAnnouncement() = inEveryLanguage { context ->
        val row = compose.onNodeWithTag("row").fetchSemanticsNode()
        assertEquals(
            listOf(context.getString(R.string.misc_throttle_derived), "510", context.getString(R.string.unit_ms)),
            row.config.getOrNull(SemanticsProperties.Text)?.map { it.text },
        )
    }

    @Test
    fun labels_neitherClipNorTouchTheirValue_atFontScale2() = inEveryLanguage(fontScale = 2f) { context ->
        LABELS.zip(VALUE_TAGS).forEach { (id, valueTag) ->
            val label = label(context, id)
            val layout = label.layout()
            // Not hasVisualOverflow: this semantics action lays the paragraph out at the full width constraint.
            (0 until layout.lineCount).forEach {
                assertTrue(layout.getLineRight(it) <= layout.size.width, context.getString(id))
            }
            val value = compose.onNodeWithTag(valueTag, useUnmergedTree = true).fetchSemanticsNode()
            assertTrue(label.fetchSemanticsNode().boundsInRoot.bottom <= value.boundsInRoot.top, context.getString(id))
        }
    }

    private fun label(context: Context, id: Int) =
        compose.onNodeWithText(context.getString(id), ignoreCase = true, useUnmergedTree = true)

    private fun SemanticsNodeInteraction.layout(): TextLayoutResult {
        val results = mutableListOf<TextLayoutResult>()
        fetchSemanticsNode().config[SemanticsActions.GetTextLayoutResult].action!!(results)
        return results.single()
    }

    private fun inEveryLanguage(fontScale: Float = 1f, check: (Context) -> Unit) {
        val contexts = shippedLanguages().map { tag ->
            app.createConfigurationContext(
                Configuration(app.resources.configuration).apply {
                    setLocale(Locale.forLanguageTag(tag))
                    this.fontScale = fontScale
                },
            )
        }
        assertEquals(contexts.size, contexts.map { it.getString(R.string.dashboard_ambient_light) }.toSet().size)
        var current by mutableStateOf(contexts.first())
        compose.setContent { key(current) { Localized(current) { Labels() } } }
        contexts.forEach {
            current = it
            compose.waitForIdle()
            check(it)
        }
    }

    @Composable
    private fun Localized(context: Context, content: @Composable () -> Unit) {
        val configuration = context.resources.configuration
        CompositionLocalProvider(
            LocalContext provides context,
            LocalConfiguration provides configuration,
            LocalDensity provides Density(LocalDensity.current.density, configuration.fontScale),
        ) { TideoTheme(content = content) }
    }

    @Composable
    private fun Labels() = Column(Modifier.width(360.dp)) {
        Column(Modifier.padding(horizontal = 32.dp)) { // the screen's padding and its card's
            KeyValueRow(stringResource(R.string.misc_throttle_derived), "510", unit = stringResource(R.string.unit_ms), testTag = "row")
            KeyValueRow(stringResource(R.string.misc_scale_auto), "1.050", testTag = "scale")
            KeyValueRow(stringResource(R.string.curve_form2a), "31.623", testTag = "form2A")
            KeyValueRow(stringResource(R.string.curve_form3a), "2511.1", testTag = "form3A")
        }
        DashboardContent(
            DashboardUiState(
                serviceEnabled = true, serviceRunning = true, smoothedLux = 120.0, shownBrightness = 96,
                circadianScale = 1.05, activeProfile = "Default",
            ),
            onToggleService = {}, onResume = {}, onOpenOnboarding = {}, onBack = {},
        )
    }

    private fun shippedLanguages(): List<String> {
        val parser = app.resources.getXml(R.xml.locales_config)
        val tags = mutableListOf<String>()
        while (parser.next() != XmlPullParser.END_DOCUMENT) {
            if (parser.eventType == XmlPullParser.START_TAG && parser.name == "locale") {
                tags += parser.getAttributeValue("http://schemas.android.com/apk/res/android", "name")
            }
        }
        return tags
    }

    private companion object {
        val LABELS = listOf(
            R.string.misc_throttle_derived, R.string.misc_scale_auto, R.string.curve_form2a, R.string.curve_form3a,
            R.string.dashboard_perceived_brightness, R.string.dashboard_ambient_light,
            R.string.dashboard_circadian, R.string.dashboard_active_profile, R.string.dashboard_active_context,
        )
        val VALUE_TAGS = listOf(
            "value_row", "value_scale", "value_form2A", "value_form3A", "dashboard_brightness", "dashboard_lux", "dashboard_scale", "dashboard_profile",
            "dashboard_context",
        )
    }
}
