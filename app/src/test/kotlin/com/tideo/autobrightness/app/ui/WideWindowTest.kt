package com.tideo.autobrightness.app.ui

import androidx.compose.runtime.Composable
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.settings.ContextRule
import com.tideo.autobrightness.app.settings.ContextTriggers
import com.tideo.autobrightness.app.state.DashboardUiState
import com.tideo.autobrightness.app.state.LiveDebugUiState
import com.tideo.autobrightness.app.ui.graph.AxisScale
import com.tideo.autobrightness.app.ui.graph.ChartCanvas
import com.tideo.autobrightness.app.ui.graph.ChartSeries
import com.tideo.autobrightness.app.ui.onboarding.OnboardingContent
import com.tideo.autobrightness.app.ui.onboarding.OnboardingUiState
import com.tideo.autobrightness.app.ui.screens.ContextRulesSection
import com.tideo.autobrightness.app.ui.screens.ContextsModal
import com.tideo.autobrightness.app.ui.screens.CurveBrightnessContent
import com.tideo.autobrightness.app.ui.screens.DashboardContent
import com.tideo.autobrightness.app.ui.screens.LicenseGroup
import com.tideo.autobrightness.app.ui.screens.LiveDebugContent
import com.tideo.autobrightness.app.ui.screens.MenuContent
import com.tideo.autobrightness.app.ui.screens.MiscContent
import com.tideo.autobrightness.app.ui.screens.OpenSourceLicensesContent
import com.tideo.autobrightness.app.ui.screens.ProfilesActionBar
import com.tideo.autobrightness.app.ui.screens.RuleEditor
import com.tideo.autobrightness.app.ui.screens.UserGuideContent
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import com.tideo.autobrightness.platform.privilege.Tier
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
class WideWindowTest {

    @get:Rule
    val compose = createComposeRule()

    private val control = hasClickAction() or hasSetTextAction() or
        SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo)

    private fun assertControlsKeepReadableWidth(widest: Dp = READABLE, content: @Composable () -> Unit) {
        compose.setContent { TideoTheme(content = content) }
        val nodes = compose.onAllNodes(control, useUnmergedTree = true)
        val controls = nodes.fetchSemanticsNodes().indices.map { nodes[it].getUnclippedBoundsInRoot() }
        controls.forEach { assertTrue(it.width <= READABLE + 0.6.dp, "a control is ${it.width} wide: $it") }
        val widestControl = controls.maxBy { it.width }
        assertEquals(widest.value, widestControl.width.value, 0.6f)
        assertTrue(abs((widestControl.left + widestControl.right).value / 2 - WINDOW / 2) < 0.6f, "not centred: $widestControl")
    }

    @Test
    @Config(qualifiers = TABLET)
    fun dashboard() = assertControlsKeepReadableWidth(widest = READABLE - CARD_PADDING * 2) {
        DashboardContent(
            DashboardUiState(serviceEnabled = true, serviceRunning = true), onToggleService = {}, onResume = {},
            onOpenOnboarding = {}, onBack = {}, canAddTile = true, canAddWidget = true,
        )
    }

    @Test
    @Config(qualifiers = TABLET)
    fun menu() = assertControlsKeepReadableWidth {
        MenuContent(activeContext = null, tier = Tier.ELEVATED, onNavigate = {}, onRecheckPermissions = {})
    }

    @Test
    @Config(qualifiers = TABLET)
    fun draftScreen_fieldsAndSliders() = assertControlsKeepReadableWidth(widest = READABLE - CARD_PADDING * 2 + SLIDER_THUMB) {
        MiscContent(
            AabSettings(), AabSettings(), emptyList(), epoch = 0, dirty = false, onEdit = {}, onApply = {}, onDiscard = {},
            onBack = {}, onReset = {},
        )
    }

    @Test
    @Config(qualifiers = TABLET)
    fun draftScreen_pinnedButtonsLineUpWithTheContent() {
        compose.setContent {
            TideoTheme {
                CurveBrightnessContent(
                    AabSettings(), AabSettings(), emptyList(), epoch = 0, dirty = true, onEdit = {}, onApply = {}, onDiscard = {},
                    onBack = {}, criticalError = true, previewContext = EmptyCoroutineContext,
                )
            }
        }
        val left = ((WINDOW - READABLE.value) / 2)
        assertEquals(left, compose.onNodeWithTag("discard_settings").getUnclippedBoundsInRoot().left.value, 0.6f)
        assertEquals(left, compose.onNodeWithTag("apply_blocked_hint").getUnclippedBoundsInRoot().left.value, 0.6f)
        assertEquals(WINDOW - left, compose.onNodeWithTag("apply_settings").getUnclippedBoundsInRoot().right.value, 0.6f)
    }

    @Test
    @Config(qualifiers = TABLET)
    fun setup() {
        compose.setContent {
            TideoTheme {
                OnboardingContent(
                    OnboardingUiState(adbCommand = "adb"), onRequestNotifications = {}, onRequestWriteSettings = {},
                    onRequestLocation = {}, onOpenAppInfo = {}, onCopyAdb = {}, onRequestShizuku = {}, onTryRoot = {},
                    onRequestUsageAccess = {}, onDone = {},
                )
            }
        }
        assertFillsReadableColumn("step_elevated")
    }

    private fun assertFillsReadableColumn(tag: String) {
        val bounds = compose.onNodeWithTag(tag).getUnclippedBoundsInRoot()
        assertEquals((WINDOW - READABLE.value) / 2, bounds.left.value, 0.6f)
        assertEquals((WINDOW + READABLE.value) / 2, bounds.right.value, 0.6f)
    }

    @Test
    @Config(qualifiers = TABLET)
    fun liveDebug() = assertControlsKeepReadableWidth {
        LiveDebugContent(LiveDebugUiState(), onSelectDebug = {}, onBack = {})
    }

    @Test
    @Config(qualifiers = TABLET)
    fun contextRules() = assertControlsKeepReadableWidth {
        ContextsModal(onClose = {}) {
            ContextRulesSection(listOf(RULE), listOf("Default"), emptyList(), onSave = {}, onDelete = {})
        }
    }

    @Test
    @Config(qualifiers = TABLET)
    fun ruleEditor() = assertControlsKeepReadableWidth {
        RuleEditor(
            RULE, listOf("Default"), emptyList(), solarTimes = null, onCancel = {}, onSave = {}, onUseCurrentSsid = {},
            onUseCurrentLocation = {}, hasUsageAccess = { true }, onRequestUsageAccess = {},
        )
    }

    @Test
    @Config(qualifiers = TABLET)
    fun profileButtons() {
        compose.setContent { TideoTheme { ProfilesActionBar(onLoad = {}, onSave = {}, onContexts = {}) } }
        val left = ((WINDOW - READABLE.value) / 2)
        assertEquals(left, compose.onNodeWithTag("action_load").getUnclippedBoundsInRoot().left.value, 0.6f)
        assertEquals(WINDOW - left, compose.onNodeWithTag("action_contexts").getUnclippedBoundsInRoot().right.value, 0.6f)
    }

    @Test
    @Config(qualifiers = TABLET)
    fun userGuide() = assertControlsKeepReadableWidth { UserGuideContent(onBack = {}) }

    @Test
    @Config(qualifiers = TABLET)
    fun licenses_cardsAreCappedAndTheListIsNot() {
        compose.setContent {
            TideoTheme { OpenSourceLicensesContent(listOf(LicenseGroup("Licence", "Text", emptyList())), onBack = {}) }
        }
        assertFillsReadableColumn("oss_group_0")
        assertEquals(WINDOW - 32f, compose.onNodeWithTag("oss_list").getUnclippedBoundsInRoot().width.value, 0.6f)
    }

    private fun chartHeight(): Dp {
        compose.setContent {
            TideoTheme {
                ChartCanvas(
                    listOf(ChartSeries("s", listOf(Offset(0f, 0f), Offset(1f, 1f)), androidx.compose.ui.graphics.Color.Red)),
                    xRange = 0f..1f, yRange = 0f..1f, xScale = AxisScale.Linear, contentDescription = "chart",
                )
            }
        }
        return compose.onNode(hasContentDescription("chart")).getUnclippedBoundsInRoot().height
    }

    @Test
    @Config(qualifiers = TABLET)
    fun chart_keepsItsHeightOnATablet() = assertEquals(240f, chartHeight().value, 0.6f)

    @Test
    @Config(qualifiers = "w891dp-h411dp-land-xhdpi")
    fun chart_isLowOnAPhoneHeldSideways() = assertEquals(160f, chartHeight().value, 0.6f)

    @Test
    @Config(qualifiers = "w411dp-h440dp-port-xhdpi")
    fun chart_isLowInSplitScreen() = assertEquals(160f, chartHeight().value, 0.6f)

    @Test
    @Config(qualifiers = "w411dp-h891dp-port-xhdpi")
    fun chart_keepsItsHeightOnAnUprightPhone() = assertEquals(240f, chartHeight().value, 0.6f)

    private companion object {
        const val TABLET = "w1280dp-h800dp-land-mdpi"
        const val WINDOW = 1280f
        val READABLE = 640.dp
        val CARD_PADDING = 16.dp
        val SLIDER_THUMB = 20.dp
        val RULE = ContextRule("r", "Rule", "Default", triggers = ContextTriggers(wifi = listOf("Home")))
    }
}
