package com.tideo.autobrightness.app.ui

import androidx.annotation.StringRes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.state.DashboardUiState
import com.tideo.autobrightness.app.ui.screens.CircadianContent
import com.tideo.autobrightness.app.ui.screens.DashboardContent
import com.tideo.autobrightness.app.ui.screens.MenuContent
import com.tideo.autobrightness.app.ui.screens.ReactivityContent
import com.tideo.autobrightness.app.ui.screens.SuperDimmingContent
import com.tideo.autobrightness.app.ui.theme.Dimens
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import com.tideo.autobrightness.platform.privilege.Tier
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
class GroupHeadersTest {

    @get:Rule
    val compose = createComposeRule()

    private class Group(@StringRes val graph: Int, @StringRes vararg val headings: Int)

    private fun string(@StringRes id: Int, vararg args: Any): String = RuntimeEnvironment.getApplication().getString(id, *args)

    private fun SemanticsNodeInteraction.textLayout(): TextLayoutResult = mutableListOf<TextLayoutResult>()
        .also { results -> performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(results) } }.single()

    private fun assertGroupHeaders() {
        var shown by mutableStateOf(SCREENS.first().first)
        lateinit var typography: Typography
        var supporting = Color.Unspecified
        compose.setContent {
            TideoTheme {
                typography = MaterialTheme.typography
                supporting = MaterialTheme.colorScheme.onSurfaceVariant
                shown()
            }
        }
        SCREENS.forEach { (screen, groups) ->
            shown = screen
            compose.waitForIdle()
            groups.forEach { group ->
                val graph = string(group.graph)
                val inGroup = hasAnyAncestor(hasTestTag("group_$graph"))
                val headings = compose.onAllNodes(isHeading() and inGroup).fetchSemanticsNodes()
                    .flatMap { node -> node.config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text } }
                assertEquals(group.headings.map { string(it) }, headings, "the headings in \"$graph\"")

                val card = compose.onNodeWithTag("group_$graph").getUnclippedBoundsInRoot()
                val heading = compose.onNode(hasText(headings.first()) and isHeading() and inGroup)
                val title = heading.getUnclippedBoundsInRoot()
                val affects = compose.onNode(hasText(string(R.string.graph_affects, graph)) and inGroup)
                val caption = affects.getUnclippedBoundsInRoot()
                val gap = (caption.top - title.bottom).value
                assertTrue(gap in 0f..8f, "the title sits directly above \"${string(R.string.graph_affects, graph)}\", gap $gap")
                assertEquals(Dimens.cardPadding.value, (title.left - card.left).value, 0.6f, "the title's indent in \"$graph\"")
                assertEquals(title.left.value, caption.left.value, 0.6f, "the caption's indent in \"$graph\"")
                val style = affects.textLayout().layoutInput.style
                assertEquals(typography.bodySmall.copy(color = supporting), style.copy(color = style.color), "the caption of \"$graph\"")
                listOf(heading, affects).map { it.textLayout() }.forEach { text ->
                    assertTrue(
                        text.size.width + 1 >= text.multiParagraph.minIntrinsicWidth,
                        "\"${text.layoutInput.text}\" breaks inside a word",
                    )
                }
            }
        }
    }

    @Test @Config(qualifiers = TALL) fun groups_en() = assertGroupHeaders()
    @Test @Config(qualifiers = "b+zh+Hans-$TALL") fun groups_zhHans() = assertGroupHeaders()
    @Test @Config(qualifiers = "b+zh+Hant-$TALL") fun groups_zhHant() = assertGroupHeaders()
    @Test @Config(qualifiers = TALL, fontScale = 2f) fun groups_largeText_en() = assertGroupHeaders()
    @Test @Config(qualifiers = "b+zh+Hans-$TALL", fontScale = 2f) fun groups_largeText_zhHans() = assertGroupHeaders()
    @Test @Config(qualifiers = "b+zh+Hant-$TALL", fontScale = 2f) fun groups_largeText_zhHant() = assertGroupHeaders()

    private fun assertMenuNamesProfilesOnce() {
        compose.setContent { TideoTheme { MenuContent(activeContext = null, onNavigate = {}, onRecheckPermissions = {}) } }
        compose.onAllNodesWithText(string(R.string.title_profiles_contexts), useUnmergedTree = true).assertCountEquals(1)
    }

    @Test @Config(qualifiers = TALL) fun menu_en() = assertMenuNamesProfilesOnce()
    @Test @Config(qualifiers = "b+zh+Hans-$TALL") fun menu_zhHans() = assertMenuNamesProfilesOnce()
    @Test @Config(qualifiers = "b+zh+Hant-$TALL") fun menu_zhHant() = assertMenuNamesProfilesOnce()

    private fun assertNoQuickActionsHeading(oldHeading: String) {
        compose.setContent {
            TideoTheme {
                DashboardContent(
                    DashboardUiState(serviceEnabled = true, serviceRunning = true),
                    onToggleService = {}, onResume = {}, onOpenOnboarding = {}, onBack = {},
                )
            }
        }
        compose.onNodeWithTag("dashboard_reset").assertExists()
        compose.onAllNodesWithText(oldHeading, useUnmergedTree = true).assertCountEquals(0)
    }

    @Test @Config(qualifiers = TALL) fun dashboard_en() = assertNoQuickActionsHeading("Quick actions")
    @Test @Config(qualifiers = "b+zh+Hans-$TALL") fun dashboard_zhHans() = assertNoQuickActionsHeading("快捷操作")
    @Test @Config(qualifiers = "b+zh+Hant-$TALL") fun dashboard_zhHant() = assertNoQuickActionsHeading("快速動作")

    private companion object {
        const val TALL = "w360dp-h3400dp-xhdpi"
        val SETTINGS = AabSettings()

        val SCREENS: List<Pair<@Composable () -> Unit, List<Group>>> = listOf(
            @Composable {
                CircadianContent(
                    SETTINGS, SETTINGS, epoch = 0, dirty = false,
                    onEdit = {}, onApply = {}, onDiscard = {}, onBack = {},
                )
            } to listOf(
                Group(R.string.graph_circadian, R.string.circadian_scaling_header),
                Group(R.string.graph_taper, R.string.circadian_taper_header),
            ),
            @Composable {
                ReactivityContent(
                    SETTINGS, SETTINGS, epoch = 0, dirty = false,
                    onEdit = {}, onApply = {}, onDiscard = {}, onBack = {},
                )
            } to listOf(
                Group(R.string.react_graph_curve, R.string.react_thresholds_header),
                Group(R.string.react_graph_alpha, R.string.react_smoothing_header),
            ),
            @Composable {
                SuperDimmingContent(
                    SETTINGS, SETTINGS, epoch = 0, dirty = false, tier = Tier.ELEVATED,
                    onEdit = {}, onApply = {}, onDiscard = {}, onBack = {}, onOpenOnboarding = {},
                )
            } to listOf(
                Group(R.string.sd_graph_dimming, R.string.sd_header_super, R.string.sd_header_pwm),
                Group(R.string.sd_graph_circadian, R.string.sd_header_circadian_spread),
            ),
        )
    }
}
