package com.tideo.autobrightness.app.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.state.DashboardUiState
import com.tideo.autobrightness.app.ui.components.BrightnessInstrument
import com.tideo.autobrightness.app.ui.theme.AabSans
import com.tideo.autobrightness.app.ui.theme.Dimens
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class DashboardStatusTest {

    @get:Rule
    val compose = createComposeRule()

    private class Case(val state: DashboardUiState, @StringRes val word: Int, val dot: ColorScheme.() -> Color)

    private var shown by mutableStateOf(OFF.state)
    private lateinit var view: View
    private lateinit var scheme: ColorScheme

    private fun string(@StringRes id: Int): String = RuntimeEnvironment.getApplication().getString(id)

    private fun eachState(check: (Case) -> Unit) {
        compose.setContent {
            TideoTheme {
                view = LocalView.current
                scheme = MaterialTheme.colorScheme
                BrightnessInstrument(shown, onToggleService = {}, Modifier.padding(horizontal = Dimens.screenPaddingHorizontal))
            }
        }
        CASES.forEach { case ->
            shown = case.state
            compose.waitForIdle()
            check(case)
        }
    }

    private fun SemanticsNodeInteraction.textLayout(): TextLayoutResult = mutableListOf<TextLayoutResult>()
        .also { results -> performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(results) } }.single()

    private fun dotBounds() = compose.onNodeWithTag("dashboard_status_dot", useUnmergedTree = true).getUnclippedBoundsInRoot()

    private fun assertWordAndDot() = eachState { case ->
        val word = string(case.word)
        val status = compose.onNodeWithTag("dashboard_status")
        status.assertTextEquals(word)
        val style = status.textLayout().layoutInput.style
        assertEquals(scheme.onSurfaceVariant, style.color, "the word \"$word\"")
        assertEquals(AabSans, style.fontFamily, "the word \"$word\"")
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        compose.runOnUiThread { view.draw(Canvas(bitmap)) }
        val dot = dotBounds()
        assertEquals(6f, dot.width.value, 0.1f)
        assertEquals(6f, dot.height.value, 0.1f)
        val centre = with(compose.density) {
            bitmap.getPixel(((dot.left + dot.right) / 2).roundToPx(), ((dot.top + dot.bottom) / 2).roundToPx())
        }
        assertEquals(case.dot(scheme).toArgb(), centre, "the dot beside \"$word\"")
    }

    @Test @Config(qualifiers = "xhdpi") fun wordIsNeutralAndDotIsColoured_light() = assertWordAndDot()
    @Test @Config(qualifiers = "night-xhdpi") fun wordIsNeutralAndDotIsColoured_dark() = assertWordAndDot()

    private fun assertNothingClips() = eachState { case ->
        val word = string(case.word)
        val status = compose.onNodeWithTag("dashboard_status")
        val label = compose.onNodeWithText(string(R.string.dashboard_perceived_brightness))
        status.assertTextEquals(word)
        // Widths, not hasVisualOverflow: that is also true for a line lower than its glyphs.
        val statusText = status.textLayout()
        assertTrue(statusText.size.width + 1 >= statusText.multiParagraph.maxIntrinsicWidth, "\"$word\" is cut off")
        val labelText = label.textLayout()
        assertTrue(labelText.size.width + 1 >= labelText.multiParagraph.minIntrinsicWidth, "the label breaks inside a word")
        assertTrue(label.getUnclippedBoundsInRoot().right < dotBounds().left, "the label touches the dot of \"$word\"")
        val switch = compose.onNodeWithTag("service_switch").getUnclippedBoundsInRoot()
        assertEquals(switch.right.value, status.getUnclippedBoundsInRoot().right.value, 0.6f, "\"$word\" leaves the card")
    }

    @Test @Config(qualifiers = NARROW, fontScale = 2f) fun largeText_en() = assertNothingClips()
    @Test @Config(qualifiers = "b+zh+Hans-$NARROW", fontScale = 2f) fun largeText_zhHans() = assertNothingClips()
    @Test @Config(qualifiers = "b+zh+Hant-$NARROW", fontScale = 2f) fun largeText_zhHant() = assertNothingClips()

    private companion object {
        const val NARROW = "w360dp-h900dp-xhdpi"
        val RUNNING = DashboardUiState(serviceEnabled = true, serviceRunning = true, shownBrightness = 96)
        val OFF = Case(DashboardUiState(serviceEnabled = false), R.string.dashboard_pill_off) { error }
        val CASES = listOf(
            OFF,
            Case(RUNNING.copy(serviceRunning = false), R.string.dashboard_pill_starting) { secondary },
            Case(RUNNING.copy(paused = true, pausedByOverride = true), R.string.dashboard_pill_override) { secondary },
            Case(RUNNING.copy(paused = true), R.string.dashboard_pill_paused) { secondary },
            Case(RUNNING.copy(handedOff = true), R.string.dashboard_pill_android) { primary },
            Case(RUNNING, R.string.dashboard_pill_active) { tertiary },
        )
    }
}
