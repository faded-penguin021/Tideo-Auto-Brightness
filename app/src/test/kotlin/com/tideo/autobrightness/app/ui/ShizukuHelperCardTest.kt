package com.tideo.autobrightness.app.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import com.tideo.autobrightness.app.state.LiveDebugUiState
import com.tideo.autobrightness.app.ui.screens.LiveDebugContent
import com.tideo.autobrightness.platform.privilege.ShizukuHelperStats
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ShizukuHelperCardTest {

    @get:Rule
    val compose = createComposeRule()

    private fun liveDebug(stats: ShizukuHelperStats) {
        compose.setContent {
            MaterialTheme {
                LiveDebugContent(state = LiveDebugUiState(shizukuHelper = stats), onSelectDebug = {}, onBack = {})
            }
        }
    }

    @Test
    fun card_showsCountsAndCallTimes() {
        liveDebug(ShizukuHelperStats().onBind().onBind().onStart().onAnswer(40).onAnswer(8).onFailure().onTimeout())
        compose.onNodeWithTag("debug_shizuku_helper_starts").performScrollTo().assertTextContains("2 / 1", substring = true)
        compose.onNodeWithTag("debug_shizuku_helper_calls").assertTextContains("2 / 1 / 1", substring = true)
        compose.onNodeWithTag("debug_shizuku_helper_times").assertTextContains("8 / 24 / 40 ms", substring = true)
    }

    @Test
    fun card_withoutAnAnsweredCall_showsADashForCallTimes() {
        liveDebug(ShizukuHelperStats().onBind().onTimeout())
        compose.onNodeWithTag("debug_shizuku_helper_times").performScrollTo().assertTextContains("—", substring = true)
    }

    @Test
    fun card_helpStaysBehindItsInfoButton() {
        liveDebug(ShizukuHelperStats())
        compose.onNodeWithTag("help_shizuku_helper_card").performScrollTo().performClick()
        compose.onNodeWithTag("helptext_shizuku_helper_card", useUnmergedTree = true)
            .assertTextContains("Counts since Tideo last started", substring = true)
    }
}
