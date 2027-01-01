package com.tideo.autobrightness.app.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import com.tideo.autobrightness.app.runtime.OverrideDiagnostic
import com.tideo.autobrightness.app.runtime.OverrideDisposition
import com.tideo.autobrightness.app.runtime.OverrideSource
import com.tideo.autobrightness.app.runtime.PipelineState
import com.tideo.autobrightness.app.state.LiveDebugUiState
import com.tideo.autobrightness.app.state.offersFinerBrightness
import com.tideo.autobrightness.app.ui.screens.LiveDebugContent
import com.tideo.autobrightness.platform.brightness.BrightnessWriteResult
import com.tideo.autobrightness.platform.brightness.FinerBrightnessChoice
import com.tideo.autobrightness.platform.brightness.FinerBrightnessStatus
import com.tideo.autobrightness.platform.brightness.WriteStatus
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.util.Locale
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class FinerBrightnessCardTest {

    @get:Rule
    val compose = createComposeRule()

    private val saved = Locale.getDefault()

    @Before
    fun pinLocale() = Locale.setDefault(Locale.US)

    @After
    fun restoreLocale() = Locale.setDefault(saved)

    private var state by mutableStateOf(LiveDebugUiState(finerBrightness = FinerBrightnessChoice()))
    private val chosen = mutableListOf<Boolean>()

    private fun show() = compose.setContent {
        MaterialTheme {
            LiveDebugContent(
                state = state, onSelectDebug = {}, onBack = {},
                onSetFinerBrightness = {
                    chosen += it
                    state = state.copy(finerBrightness = state.finerBrightness!!.copy(enabled = it))
                },
            )
        }
    }

    @Test
    fun theSwitch_startsOff_andTheStatusShowsOnlyWhileItIsOn() {
        show()
        compose.onNodeWithTag("switch_finerBrightness").performScrollTo().assertIsOff()
        compose.onNodeWithTag("finer_brightness_status").assertDoesNotExist()
        compose.onNodeWithTag("switch_finerBrightness").performClick().assertIsOn()
        compose.onNodeWithTag("finer_brightness_status").performScrollTo().assertTextEquals("Status: Not tried yet")
        compose.onNodeWithTag("switch_finerBrightness").performScrollTo().performClick().assertIsOff()
        compose.onNodeWithTag("finer_brightness_status").assertDoesNotExist()
        assertEquals(listOf(true, false), chosen)
    }

    @Test
    fun everyOutcome_isSaidInWords() {
        show()
        for ((status, words) in listOf(
            FinerBrightnessStatus.UNTRIED to "Not tried yet",
            FinerBrightnessStatus.WORKING to "Working",
            FinerBrightnessStatus.REFUSED to "This phone refused, using whole steps",
            FinerBrightnessStatus.FAILED_FOR_NOW to "Didn't work this time, using whole steps until Tideo restarts",
        )) {
            state = state.copy(finerBrightness = FinerBrightnessChoice(enabled = true, status = status))
            compose.onNodeWithTag("finer_brightness_status").performScrollTo().assertTextEquals("Status: $words")
        }
    }

    @Test
    fun theSwitch_cannotBeChangedWhileDisplayCalibrationRuns() {
        state = state.copy(calibrating = true)
        show()
        compose.onNodeWithTag("switch_finerBrightness").performScrollTo().assertIsNotEnabled().performClick()
        assertEquals(emptyList(), chosen)
        state = state.copy(calibrating = false)
        compose.onNodeWithTag("switch_finerBrightness").assertIsEnabled()
    }

    @Test
    fun theCard_isAbsentWithoutTheCall_orOnThePhonesOwnScale() {
        state = state.copy(finerBrightness = null)
        show()
        compose.onNodeWithTag("finer_brightness_card").assertDoesNotExist()
        assertFalse(offersFinerBrightness(hasCall = false, offeredMaximum = null, useDeviceScale = false))
        assertFalse(offersFinerBrightness(hasCall = true, offeredMaximum = 4095, useDeviceScale = true))
        assertTrue(offersFinerBrightness(hasCall = true, offeredMaximum = 4095, useDeviceScale = false))
        assertTrue(offersFinerBrightness(hasCall = true, offeredMaximum = null, useDeviceScale = true))
        assertTrue(offersFinerBrightness(hasCall = true, offeredMaximum = null, useDeviceScale = false))
    }

    private fun fraction(level: Double, whole: Int) =
        BrightnessWriteResult(whole, whole, null, whole, 255, WriteStatus.ACKNOWLEDGED, exactLevel = level)

    @Test
    fun brightnessWrites_showTheDecimal_andWholeLevelsStayWhole() {
        val diagnostic = OverrideDiagnostic(
            source = OverrideSource.OBSERVER, disposition = OverrideDisposition.PAUSED, observed = 4, settled = 4,
            expected = 1, manualMode = true, modeRecovered = null, write = fraction(1.4, 1), timestampMs = 0L,
            settledExact = 4.3,
        )
        state = LiveDebugUiState(pipeline = PipelineState(lastBrightnessWrite = fraction(1.4, 1), overrideDiagnostic = diagnostic))
        show()
        fun reads(tag: String, text: String) = compose.onNodeWithTag(tag).performScrollTo().assertTextEquals(text)
        reads("debug_write_roundtrip", "Requested → acknowledged: 1.4 → 1")
        reads("debug_override_values", "Observed / settled / expected: 4 / 4.3 / 1")
        reads("debug_override_write", "Write at override: 1.4 → 1 (ACKNOWLEDGED)")
        state = LiveDebugUiState(
            pipeline = PipelineState(
                lastBrightnessWrite = fraction(96.0, 96),
                overrideDiagnostic = diagnostic.copy(settledExact = 4.0),
            ),
        )
        reads("debug_write_roundtrip", "Requested → acknowledged: 96 → 96")
        reads("debug_override_values", "Observed / settled / expected: 4 / 4 / 1")
    }
}
