package com.tideo.autobrightness.app.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.TextUnit
import com.tideo.autobrightness.app.runtime.FlashVisibility
import com.tideo.autobrightness.app.state.LiveDebugUiState
import com.tideo.autobrightness.app.ui.screens.LiveDebugContent
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
class LiveDebugHelpTest {

    @get:Rule
    val compose = createComposeRule()

    private var small: TextUnit = TextUnit.Unspecified
    private var muted: Color = Color.Unspecified

    private fun liveDebug(state: LiveDebugUiState) {
        compose.setContent {
            MaterialTheme {
                small = MaterialTheme.typography.bodySmall.fontSize
                muted = MaterialTheme.colorScheme.onSurfaceVariant
                LiveDebugContent(state = state, onSelectDebug = {}, onBack = {})
            }
        }
    }

    private val everyCard = LiveDebugUiState(
        serviceRunning = true,
        scaleOfferedMaximum = 4095,
        hasProximitySensor = true,
    )

    private val helps = listOf(
        Triple("panic_sensitivity_card", "help_panic_sensitivity_card", "Emergency UI Reset"),
        Triple("switch_panicRequiresPlugged", "help_switch_panicRequiresPlugged", "plugged in via USB cable"),
        Triple("flash_visibility_card", "help_flash_visibility_card", "it never reads screen content"),
        Triple("brightness_scale_card", "help_brightness_scale_card", "This phone says it uses 0–4095"),
        Triple("switch_proximityEnabled", "help_switch_proximityEnabled", "'Hey Google'"),
        Triple("switch_experimentalPaths", "help_switch_experimentalPaths", "turn this off first"),
    )

    private fun styleOf(text: String): TextStyle {
        val node = compose.onNodeWithText(text, substring = true, useUnmergedTree = true).fetchSemanticsNode()
        val layouts = mutableListOf<TextLayoutResult>()
        node.config[SemanticsActions.GetTextLayoutResult].action!!.invoke(layouts)
        return layouts.single().layoutInput.style
    }

    private fun assertHelperStyle(text: String) {
        val style = styleOf(text)
        assertEquals(small, style.fontSize, text)
        assertEquals(muted, style.color, text)
    }

    @Test
    fun liveDebug_longHelpStaysBehindItsInfoButton_untilTapped() {
        liveDebug(everyCard)
        for ((owner, button, text) in helps) {
            compose.onAllNodesWithText(text, substring = true, useUnmergedTree = true).assertCountEquals(0)
            compose.onNodeWithTag(button).performScrollTo().performClick()
            compose.onNodeWithTag("helptext_$owner", useUnmergedTree = true).assertTextContains(text, substring = true)
            compose.onNodeWithTag(button).performClick()
            compose.onAllNodesWithText(text, substring = true, useUnmergedTree = true).assertCountEquals(0)
        }
    }

    @Test
    fun liveDebug_everyHelpAndNoteLine_usesTheSmallHelperStyle() {
        liveDebug(everyCard.copy(flashVisibility = FlashVisibility.OFF, debugLevel = 3))
        for (note in listOf(
            "No flashes, including confirmations inside Tideo.",
            "Most phones should leave this on 0–255.",
            "Flashes are off, so debug messages will not show.",
        )) {
            assertHelperStyle(note)
        }
        for ((_, button, text) in helps) {
            compose.onNodeWithTag(button).performScrollTo().performClick()
            assertHelperStyle(text)
        }
    }

    @Test
    fun liveDebug_everyCardShown_everyInteractiveNodeIsLabeled() {
        liveDebug(everyCard)
        compose.assertAllInteractiveNodesAreLabeled()
    }
}
