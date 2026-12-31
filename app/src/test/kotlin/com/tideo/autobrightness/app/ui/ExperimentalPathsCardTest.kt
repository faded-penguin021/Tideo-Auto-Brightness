package com.tideo.autobrightness.app.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import com.tideo.autobrightness.app.state.ExperimentalIssueForm
import com.tideo.autobrightness.app.state.LiveDebugUiState
import com.tideo.autobrightness.app.ui.screens.LiveDebugContent
import com.tideo.autobrightness.platform.experimental.ExperimentalPaths
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
class ExperimentalPathsCardTest {

    @get:Rule
    val compose = createComposeRule()

    private val chosen = mutableListOf<Boolean>()
    private var copies = 0
    private val forms = mutableListOf<ExperimentalIssueForm>()

    private fun liveDebug(paths: ExperimentalPaths) {
        compose.setContent {
            MaterialTheme {
                LiveDebugContent(
                    state = LiveDebugUiState(experimental = paths),
                    onSelectDebug = {},
                    onBack = {},
                    onSetExperimentalPaths = { chosen += it },
                    onCopyExperimentalReport = { copies++ },
                    onReportOnGitHub = { forms += it },
                )
            }
        }
    }

    @Test
    fun unset_isOff_andTheHelperCardSaysItIsTheDefault() {
        liveDebug(ExperimentalPaths())
        compose.onNodeWithTag("debug_experimental_paths").performScrollTo().assertTextContains("Off (default)", substring = true)
        compose.onNodeWithTag("switch_experimentalPaths").performScrollTo().assertIsOff().performClick()
        assertEquals(listOf(true), chosen)
    }

    @Test
    fun anExplicitOn_isShownWithoutTheDefaultMark() {
        liveDebug(ExperimentalPaths(choice = true))
        compose.onNodeWithTag("switch_experimentalPaths").performScrollTo().assertIsOn()
        compose.onNodeWithTag("debug_experimental_paths").performScrollTo()
            .assertTextEquals("Experimental fast paths: On")
    }

    @Test
    fun anExplicitOff_isShownWithoutTheDefaultMark() {
        liveDebug(ExperimentalPaths(choice = false))
        compose.onNodeWithTag("switch_experimentalPaths").performScrollTo().assertIsOff()
        compose.onNodeWithTag("debug_experimental_paths").performScrollTo()
            .assertTextEquals("Experimental fast paths: Off")
    }

    @Test
    fun reportButtons_copy_andOpenTheChosenForm() {
        liveDebug(ExperimentalPaths())
        compose.onNodeWithTag("experimental_copy_report").performScrollTo().performClick()
        assertEquals(1, copies)
        for ((tag, form) in listOf(
            "experimental_report_works" to ExperimentalIssueForm.WORKS,
            "experimental_report_broke" to ExperimentalIssueForm.BROKE,
        )) {
            compose.onNodeWithTag("experimental_report_github").performScrollTo().performClick()
            compose.onNodeWithTag(tag).performClick()
            assertEquals(form, forms.last())
        }
    }
}
