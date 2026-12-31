package com.tideo.autobrightness.app.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.settings.ContextRule
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.state.AppEntry
import com.tideo.autobrightness.app.state.DashboardUiState
import com.tideo.autobrightness.app.state.LiveDebugUiState
import com.tideo.autobrightness.app.state.PrivilegedDisplayUiState
import com.tideo.autobrightness.app.ui.components.DayPicker
import com.tideo.autobrightness.app.ui.components.DraftSettingsScaffold
import com.tideo.autobrightness.app.ui.components.SectionHeader
import com.tideo.autobrightness.app.ui.components.SettingsColumn
import com.tideo.autobrightness.app.ui.onboarding.OnboardingContent
import com.tideo.autobrightness.app.ui.onboarding.OnboardingUiState
import com.tideo.autobrightness.app.ui.screens.ContextsModal
import com.tideo.autobrightness.app.ui.screens.DashboardContent
import com.tideo.autobrightness.app.ui.screens.LiveDebugContent
import com.tideo.autobrightness.app.ui.screens.OpenSourceLicensesContent
import com.tideo.autobrightness.app.ui.screens.PrivilegedDisplayContent
import com.tideo.autobrightness.app.ui.screens.RuleEditor
import com.tideo.autobrightness.app.ui.theme.Dimens
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.Tier
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class ScreenLayoutTest {

    @get:Rule
    val compose = createComposeRule()

    private fun bounds(tag: String): DpRect = compose.onNodeWithTag(tag, useUnmergedTree = true).getUnclippedBoundsInRoot()

    private fun assertButtonsInside(cardTag: String, vararg buttonTags: String) {
        val card = bounds(cardTag)
        buttonTags.forEach { tag ->
            val button = bounds(tag)
            assertTrue(button.width >= Dimens.touchTarget, "$tag is ${button.width} wide")
            assertTrue(button.height <= Dimens.touchTarget, "$tag wraps its text: ${button.height} high")
            assertTrue(button.left >= card.left && button.right <= card.right, "$tag $button leaves the card $card")
            assertTrue(button.top >= card.top && button.bottom <= card.bottom, "$tag $button leaves the card $card")
        }
    }

    @Test
    @Config(qualifiers = NARROW)
    fun privilegedDisplay_everyGrantButtonFitsTheCard() {
        compose.setContent {
            TideoTheme {
                PrivilegedDisplayContent(
                    PrivilegedDisplayUiState(tier = Tier.BASIC, shizukuAvailability = ShizukuAvailability.RUNNING, adbCommand = "adb"),
                    onBack = {},
                )
            }
        }
        assertButtonsInside("pd_grant_card", "pd_copy_adb", "pd_grant_shizuku", "pd_grant_root")
    }

    @Test
    @Config(qualifiers = NARROW)
    fun onboarding_everyGrantButtonFitsTheCard() {
        compose.setContent {
            TideoTheme {
                OnboardingContent(
                    OnboardingUiState(shizukuAvailability = ShizukuAvailability.RUNNING, adbCommand = "adb"),
                    onRequestNotifications = {}, onRequestWriteSettings = {}, onRequestLocation = {}, onOpenAppInfo = {},
                    onCopyAdb = {}, onRequestShizuku = {}, onTryRoot = {}, onRequestUsageAccess = {}, onDone = {},
                )
            }
        }
        assertButtonsInside("step_elevated", "copy_adb", "grant_shizuku", "grant_root")
    }

    private fun assertGapAbove(tag: String, containerTop: Dp = 0.dp) =
        assertEquals(Dimens.screenPaddingVertical.value, (bounds(tag).top - containerTop).value, 0.6f)

    @Test
    fun settingsColumn_firstRowClearsTheTopBar() {
        compose.setContent { TideoTheme { SettingsColumn(PaddingValues(0.dp)) { Text("x", Modifier.testTag("first")) } } }
        assertGapAbove("first")
    }

    @Test
    fun licenses_firstCardClearsTheTopBar() {
        compose.setContent { TideoTheme { OpenSourceLicensesContent(groups = emptyList(), onBack = {}) } }
        val intro = compose.onNodeWithText("Tideo", substring = true).getUnclippedBoundsInRoot()
        val cardTop = intro.top - Dimens.cardPadding
        assertEquals(Dimens.screenPaddingVertical.value, (cardTop - bounds("oss_list").top).value, 0.6f)
    }

    @Test
    fun contextsModal_firstRowClearsTheTopBar() {
        compose.setContent { TideoTheme { ContextsModal(onClose = {}) { Text("x", Modifier.testTag("first")) } } }
        assertGapAbove("first", containerTop = 64.dp)
    }

    @Test
    @Config(qualifiers = NARROW)
    fun ruleEditor_pluggedInSwitchSitsRightOfItsLabel() {
        compose.setContent {
            TideoTheme {
                RuleEditor(
                    ContextRule("r", "Rule", "Default"), listOf("Default"), emptyList(), solarTimes = null, onCancel = {}, onSave = {},
                    onUseCurrentSsid = {}, onUseCurrentLocation = {}, hasUsageAccess = { true }, onRequestUsageAccess = {},
                )
            }
        }
        compose.onNodeWithTag("trigger_toggle_battery").performClick()
        val label = compose.onNodeWithText("Only while plugged in").getUnclippedBoundsInRoot()
        assertTrue(bounds("rule_charging").left >= label.right)
        assertEquals(bounds("trigger_toggle_battery").right.value, bounds("rule_charging").right.value, 0.6f)
    }

    @Test
    @Config(qualifiers = NARROW)
    fun ruleEditor_everyTriggerHasItsOwnCard() {
        compose.setContent {
            TideoTheme {
                RuleEditor(
                    ContextRule("r", "Rule", "Default"), listOf("Default"), listOf(AppEntry("a", "App")), solarTimes = null,
                    onCancel = {}, onSave = {}, onUseCurrentSsid = {}, onUseCurrentLocation = {}, hasUsageAccess = { true },
                    onRequestUsageAccess = {},
                )
            }
        }
        val page = bounds("rule_name")
        val toggles = listOf("wifi", "time", "location", "battery", "apps").map { bounds("trigger_toggle_$it") }
        toggles.forEach { assertEquals(Dimens.cardPadding.value, (page.right - it.right).value, 0.6f) }
        val rowAndTwoCardEdges = Dimens.touchTarget + Dimens.space3 * 2 + 10.dp
        toggles.zipWithNext { a, b -> assertEquals(rowAndTwoCardEdges.value, (b.top - a.top).value, 0.6f) }
        compose.onNodeWithTag("trigger_toggle_wifi").performClick()
        assertEquals((page.width - Dimens.cardPadding * 2).value, bounds("rule_wifi").width.value, 0.6f)
    }

    @Test
    @Config(qualifiers = NARROW, fontScale = 1.3f)
    fun ruleEditor_sunTimesAreWholeInTheirCard() {
        compose.setContent {
            TideoTheme {
                RuleEditor(
                    ContextRule("r", "Rule", "Default"), listOf("Default"), emptyList(), solarTimes = 27_000L to 58_200L,
                    onCancel = {}, onSave = {}, onUseCurrentSsid = {}, onUseCurrentLocation = {}, hasUsageAccess = { true },
                    onRequestUsageAccess = {},
                )
            }
        }
        compose.onNodeWithTag("trigger_toggle_time").performClick()
        listOf("start_sunrise", "start_sunset", "end_sunrise", "end_sunset").forEach { tag ->
            val layouts = mutableListOf<TextLayoutResult>()
            compose.onNodeWithTag(tag).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
            assertFalse(layouts.single().hasVisualOverflow, "$tag is cut off")
        }
    }

    @Test
    fun sectionHeader_ruleKeepsToItsTitle() {
        compose.setContent {
            TideoTheme {
                Column(verticalArrangement = Arrangement.spacedBy(GAP)) {
                    SectionHeader("Title", divider = true)
                    Text("x", Modifier.testTag("first"))
                }
            }
        }
        val title = compose.onNodeWithText("Title").getUnclippedBoundsInRoot()
        val titleToContent = bounds("first").top - title.bottom
        assertEquals((4.dp + Dimens.dividerThickness + GAP).value, titleToContent.value, 0.6f)
    }

    private fun assertTitleStartsAt(title: Int, start: Dp, content: @Composable () -> Unit) {
        lateinit var text: String
        compose.setContent {
            text = stringResource(title)
            TideoTheme(content = content)
        }
        assertEquals(start.value, compose.onNodeWithText(text).getUnclippedBoundsInRoot().left.value, 0.6f)
    }

    @Test
    @Config(qualifiers = PHONE)
    fun dashboard_titleStartsAfterTheBackArrow() = assertTitleStartsAt(R.string.title_dashboard, AFTER_BACK_ARROW) {
        DashboardContent(DashboardUiState(), onToggleService = {}, onResume = {}, onOpenOnboarding = {}, onBack = {})
    }

    @Test
    @Config(qualifiers = PHONE)
    fun liveDebug_titleStartsAfterTheBackArrow() = assertTitleStartsAt(R.string.title_live_debug, AFTER_BACK_ARROW) {
        LiveDebugContent(LiveDebugUiState(), onSelectDebug = {}, onBack = {})
    }

    @Test
    @Config(qualifiers = PHONE)
    fun settingsScreen_titleStartsAfterTheBackArrow() = assertTitleStartsAt(R.string.app_name, AFTER_BACK_ARROW) {
        DraftSettingsScaffold(stringResource(R.string.app_name), dirty = false, onApply = {}, onDiscard = {}, onNavigateBack = {}) {}
    }

    @Test
    @Config(qualifiers = PHONE)
    fun setup_titleStartsAtThePageEdge() = assertTitleStartsAt(R.string.onboarding_title, 16.dp) {
        OnboardingContent(
            OnboardingUiState(), onRequestNotifications = {}, onRequestWriteSettings = {}, onRequestLocation = {},
            onOpenAppInfo = {}, onCopyAdb = {}, onRequestShizuku = {}, onTryRoot = {}, onRequestUsageAccess = {}, onDone = {},
        )
    }

    private fun assertOnlySelectedIsFilled(selectedTag: String, otherTag: String, content: @Composable () -> Unit) {
        lateinit var view: View
        var primary = Color.Unspecified
        compose.setContent {
            TideoTheme {
                view = LocalView.current
                primary = MaterialTheme.colorScheme.primary
                Column { content() }
            }
        }
        compose.waitForIdle()
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        compose.runOnUiThread { view.draw(Canvas(bitmap)) }
        fun fill(tag: String): Int = bounds(tag).let { b ->
            with(compose.density) { bitmap.getPixel((b.left + 8.dp).roundToPx(), ((b.top + b.bottom) / 2).roundToPx()) }
        }
        assertEquals(primary.toArgb(), fill(selectedTag), "$selectedTag does not stand out as selected")
        assertTrue(fill(otherTag) != primary.toArgb(), "$otherTag looks selected")
    }

    @Test
    @Config(qualifiers = "night")
    fun dayChips_selectedIsFilled_dark() = assertOnlySelectedIsFilled("day_2", "day_1") { DayPicker(setOf(2)) {} }

    @Test
    fun dayChips_selectedIsFilled_light() = assertOnlySelectedIsFilled("day_2", "day_1") { DayPicker(setOf(2)) {} }

    @Test
    @Config(qualifiers = "w411dp-h2400dp-night")
    fun colourCorrectionChips_selectedIsFilled() = assertOnlySelectedIsFilled("daltonizer_grayscale", "daltonizer_off") {
        PrivilegedDisplayContent(
            PrivilegedDisplayUiState(tier = Tier.ELEVATED), onBack = {},
            draft = AabSettings(daltonizerMode = "GRAYSCALE"),
        )
    }

    private companion object {
        const val NARROW = "w360dp-h2400dp-xhdpi"
        const val PHONE = "w411dp-h891dp-xhdpi"
        val GAP = 12.dp
        val AFTER_BACK_ARROW = 56.dp
    }
}
