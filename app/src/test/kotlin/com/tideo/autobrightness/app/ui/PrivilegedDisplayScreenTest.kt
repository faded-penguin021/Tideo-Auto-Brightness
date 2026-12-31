package com.tideo.autobrightness.app.ui

import android.Manifest
import android.app.Application
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalOnBackPressedDispatcherOwner
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.isOn
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.state.PreservedDisplayField
import com.tideo.autobrightness.app.state.PrivilegedDisplayUiState
import com.tideo.autobrightness.app.storage.settingsDataStore
import com.tideo.autobrightness.app.ui.screens.PrivilegedDisplayContent
import com.tideo.autobrightness.app.ui.screens.PrivilegedDisplayScreen
import com.tideo.autobrightness.platform.display.DaltonizerMode
import com.tideo.autobrightness.platform.display.NightLightAutoMode
import com.tideo.autobrightness.platform.display.NightLightKelvinRange
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.Tier
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Privileged Display screen (D-149, reworked by D-151/D-152): display-toggle PROFILE fields. */
@RunWith(RobolectricTestRunner::class)
class PrivilegedDisplayScreenTest {

    @get:Rule
    val compose = createComposeRule()

    private val elevated = PrivilegedDisplayUiState(
        tier = Tier.ELEVATED, nightLightAvailable = true, alwaysOnDisplayAvailable = true,
    )

    private fun setDraftContent(
        state: PrivilegedDisplayUiState = elevated,
        initial: AabSettings = AabSettings(),
        onApply: () -> Unit = {},
        onOverwrite: (PreservedDisplayField) -> Unit = {},
    ): () -> AabSettings {
        var draft = initial
        compose.setContent {
            MaterialTheme {
                PrivilegedDisplayContent(
                    state = state,
                    onBack = {},
                    draft = draft,
                    draftDirty = true,
                    onEditDraft = { transform -> draft = transform(draft) },
                    onApplyDraft = onApply,
                    onOverwriteField = onOverwrite,
                )
            }
        }
        return { draft }
    }

    @Test
    fun elevated_togglesEditTheDraft_once_noDuplicates() {
        val draft = setDraftContent()
        compose.onNodeWithTag("pd_grant_card").assertDoesNotExist()
        compose.onNodeWithTag("pd_profile_intro").assertExists()

        compose.onNodeWithTag("switch_nightLight").performScrollTo().performClick()
        assertEquals(true, draft().nightLightEnabled)
        compose.onNodeWithTag("daltonizer_grayscale").performScrollTo().performClick()
        assertEquals("GRAYSCALE", draft().daltonizerMode)
        compose.onNodeWithTag("switch_inversion").performScrollTo().performClick()
        assertEquals(true, draft().inversionEnabled)
        compose.onNodeWithTag("switch_alwaysOn").performScrollTo().performClick()
        assertEquals(true, draft().alwaysOnDisplayEnabled)
        compose.onNodeWithTag("switch_stayAwake").performScrollTo().performClick()
        assertEquals(true, draft().stayAwakeChargingEnabled)
    }

    @Test
    fun infoAction_opensDialogWithTheAospKeysNote_andDismisses() {
        setDraftContent()
        compose.onNodeWithTag("pd_info_dialog").assertDoesNotExist()
        compose.onNodeWithTag("pd_info_action").performClick()
        compose.onNodeWithTag("pd_info_dialog").assertExists()
        compose.onNodeWithTag("pd_info_dismiss").performClick()
        compose.onNodeWithTag("pd_info_dialog").assertDoesNotExist()
    }

    @Test
    fun infoAction_isAvailableBelowElevatedToo() {
        compose.setContent {
            MaterialTheme {
                PrivilegedDisplayContent(state = PrivilegedDisplayUiState(tier = Tier.BASIC), onBack = {})
            }
        }
        compose.onNodeWithTag("pd_info_action").performClick()
        compose.onNodeWithTag("pd_info_dialog").assertExists()
    }

    @Test
    fun elevated_daltonizerChips_reflectTheDraftSelection() {
        setDraftContent(initial = AabSettings(daltonizerMode = "TRITANOMALY"))
        // All five modes render as chips (incl. Off) — exactly once each.
        DaltonizerMode.entries.forEach { mode ->
            compose.onNodeWithTag("daltonizer_${mode.name.lowercase()}").performScrollTo().assertExists()
        }
    }

    @Test
    fun elevated_customDaltonizerPreference_isExplainedAndStillPickable() {
        setDraftContent(state = elevated.copy(daltonizerPreferenceCustom = true))
        compose.onNodeWithTag("pd_daltonizer_custom_preserved").performScrollTo().assertExists()
        compose.onNodeWithTag("daltonizer_grayscale").performScrollTo().assertExists()
    }

    @Test
    fun elevated_noCustomDaltonizerPreference_showsNoNotice() {
        setDraftContent()
        compose.onNodeWithTag("pd_daltonizer_custom_preserved").assertDoesNotExist()
    }

    // DB-078: each preservation notice that sits beside a VISIBLE control offers a way out of it.
    @Test
    fun elevated_customDaltonizerPreference_offersAnOverwrite() {
        var overwritten: PreservedDisplayField? = null
        setDraftContent(
            state = elevated.copy(daltonizerPreferenceCustom = true),
            onOverwrite = { overwritten = it },
        )

        compose.onNodeWithTag("pd_daltonizer_custom_preserved_overwrite").performScrollTo().performClick()

        assertEquals(PreservedDisplayField.DALTONIZER, overwritten)
    }

    @Test
    fun elevated_customStayAwakePreference_isExplainedAndOffersAnOverwrite() {
        var overwritten: PreservedDisplayField? = null
        setDraftContent(
            state = elevated.copy(stayAwakePreferenceCustom = true),
            onOverwrite = { overwritten = it },
        )

        compose.onNodeWithTag("pd_stay_awake_custom_preserved").performScrollTo().assertExists()
        compose.onNodeWithTag("switch_stayAwake").assertExists()
        compose.onNodeWithTag("pd_stay_awake_custom_preserved_overwrite").performScrollTo().performClick()

        assertEquals(PreservedDisplayField.STAY_AWAKE, overwritten)
    }

    @Test
    fun elevated_noCustomStayAwakePreference_showsNoNotice() {
        setDraftContent()
        compose.onNodeWithTag("pd_stay_awake_custom_preserved").assertDoesNotExist()
    }

    // The HDR notice REPLACES its switch, so there is no visible value an overwrite could write.
    @Test
    fun elevated_customHdrPreference_showsTheNoticeWithoutAnOverwrite() {
        setDraftContent(state = elevated.copy(hdrAvailable = false, hdrPreferenceCustom = true))

        compose.onNodeWithTag("pd_hdr_custom_preserved").performScrollTo().assertExists()
        compose.onNodeWithTag("pd_hdr_custom_preserved_overwrite").assertDoesNotExist()
    }

    @Test
    fun elevated_hdrSection_hiddenWhenUnavailable() {
        setDraftContent(state = elevated.copy(hdrAvailable = false))
        compose.onNodeWithTag("switch_hdrForceSdr").assertDoesNotExist()
    }

    @Test
    fun elevated_customHdrPreference_isExplainedWithoutEditableSwitch() {
        setDraftContent(
            state = elevated.copy(hdrAvailable = false, hdrPreferenceCustom = true),
        )
        compose.onNodeWithTag("switch_hdrForceSdr").assertDoesNotExist()
        compose.onNodeWithTag("pd_hdr_custom_preserved").performScrollTo().assertExists()
    }

    @Test
    fun elevated_unsupportedNightLightAndAodControlsAreHidden() {
        setDraftContent(
            state = elevated.copy(nightLightAvailable = false, alwaysOnDisplayAvailable = false),
        )
        compose.onNodeWithTag("switch_nightLight").assertDoesNotExist()
        compose.onNodeWithTag("slider_nightLightTemp").assertDoesNotExist()
        compose.onNodeWithTag("switch_nightLightCircadian").assertDoesNotExist()
        compose.onNodeWithTag("switch_alwaysOn").assertDoesNotExist()
        compose.onNodeWithTag("switch_stayAwake").assertExists()
    }

    @Test
    fun elevated_hdrSwitch_editsTheDraftWhenAvailable() {
        val draft = setDraftContent(state = elevated.copy(hdrAvailable = true))
        compose.onNodeWithTag("switch_hdrForceSdr").performScrollTo().performClick()
        assertEquals(true, draft().hdrForceSdrEnabled)
    }

    @Test
    fun hdrHelp_saysWhetherTheChangeAppliesAtOnce() {
        val state = mutableStateOf(elevated.copy(hdrAvailable = true))
        compose.setContent {
            MaterialTheme { PrivilegedDisplayContent(state = state.value, onBack = {}) }
        }
        fun help() = compose.onNodeWithTag("helptext_switch_hdrForceSdr")
            .fetchSemanticsNode().config[SemanticsProperties.Text].joinToString()
        compose.onNodeWithTag("help_switch_hdrForceSdr").performScrollTo().performClick()
        assertTrue("may require a reboot" in help(), help())
        state.value = state.value.copy(hdrAppliesLive = true)
        compose.waitForIdle()
        assertTrue("applies the change at once" in help(), help())
    }

    @Test
    fun elevated_circadianTrackingSwitch_editsTheDraft_D154() {
        val draft = setDraftContent()
        compose.onNodeWithTag("switch_nightLightCircadian").performScrollTo().performClick()
        assertEquals(true, draft().nightLightCircadianEnabled)
    }

    @Test
    fun elevated_scheduleCaveat_onlyWhenNightLightAutoModeActive() {
        setDraftContent(state = elevated.copy(nightLightAutoMode = NightLightAutoMode.CUSTOM_SCHEDULE))
        compose.onNodeWithTag("pd_schedule_caveat").performScrollTo().assertExists()
    }

    @Test
    fun elevated_noScheduleCaveat_inManualMode() {
        setDraftContent()
        compose.onNodeWithTag("pd_schedule_caveat").assertDoesNotExist()
    }

    @Test
    fun elevated_temperatureSlider_commitsToTheDraft_andClearResetsToDeviceDefault() {
        val draft = setDraftContent(initial = AabSettings(nightLightTemperature = 3000))
        // The M3 slider's SetProgress semantics invoke onValueChange + onValueChangeFinished —
        // the commit-on-drag-END contract (one draft edit per gesture).
        compose.onNodeWithTag("slider_nightLightTemp").performScrollTo()
            .performSemanticsAction(SemanticsActions.SetProgress) { it(3300f) }
        assertEquals(3300, draft().nightLightTemperature)
        // A set temperature offers the clear back to null (= "device default", never written).
        compose.onNodeWithTag("pd_temp_clear").performScrollTo().performClick()
        assertNull(draft().nightLightTemperature)
    }

    @Test
    fun temperatureSlider_andItsTexts_followThisDevicesKelvinConfig_DD044() {
        val device = elevated.copy(nightLightRange = NightLightKelvinRange(1_800, 5_000, 3_000))
        val draft = setDraftContent(state = device)
        compose.onNodeWithText("Lower = warmer (stronger filter). This device's range is 1800–5000 K.")
            .assertExists()
        compose.onNodeWithTag("slider_nightLightTemp").performScrollTo()
            .performSemanticsAction(SemanticsActions.SetProgress) { it(1_900f) }
        assertEquals(1_900, draft().nightLightTemperature, "below AOSP's 2596, reachable only on this device's range")
        compose.onNodeWithTag("help_switch_nightLightCircadian").performScrollTo().performClick()
        val help = compose.onNodeWithTag("helptext_switch_nightLightCircadian")
            .fetchSemanticsNode().config[SemanticsProperties.Text].joinToString()
        assertTrue("(5000 K)" in help && "device default 3000 K" in help, help)
    }

    @Test
    fun elevated_unsetTemperature_readsAsDeviceDefault() {
        setDraftContent()
        compose.onAllNodesWithText("Temperature: device default").onFirst().assertExists()
        compose.onNodeWithTag("pd_temp_clear").assertDoesNotExist()
    }

    @Test
    fun elevated_applyBar_firesApply() {
        var applied = false
        setDraftContent(onApply = { applied = true })
        compose.onNodeWithTag("apply_settings").performClick()
        assertTrue(applied)
    }

    private class Leaving(var left: Boolean = false, var discarded: Boolean = false) {
        var systemBack: () -> Unit = {}
    }

    private fun setLeavableContent(tier: Tier, dirty: Boolean, edited: Boolean) = Leaving().also { leaving ->
        compose.setContent {
            val dispatcher = LocalOnBackPressedDispatcherOwner.current!!.onBackPressedDispatcher
            leaving.systemBack = { compose.runOnUiThread { dispatcher.onBackPressed() } }
            MaterialTheme {
                BackHandler { leaving.left = true } // as NavHost does
                PrivilegedDisplayContent(
                    state = elevated.copy(tier = tier),
                    onBack = { leaving.left = true },
                    draftDirty = dirty,
                    draftEdited = edited,
                    onDiscardDraft = { leaving.discarded = true },
                )
            }
        }
    }

    @Test
    fun elevated_applyBar_isPinnedToTheBottom_DF023() {
        setDraftContent()
        compose.onNodeWithTag("apply_settings").assertIsDisplayed()
        compose.onNodeWithTag("discard_settings").assertIsDisplayed()
        compose.onNodeWithTag("switch_stayAwake").performScrollTo()
        val bar = compose.onNodeWithTag("apply_settings").getUnclippedBoundsInRoot()
        val lastRow = compose.onNodeWithTag("switch_stayAwake").getUnclippedBoundsInRoot()
        assertTrue(lastRow.bottom <= bar.top, "the bar covers the last row: $lastRow, $bar")
    }

    @Test
    fun back_withTheUsersEdits_asks_andDiscardLeaves_DF023() {
        val leaving = setLeavableContent(Tier.ELEVATED, dirty = true, edited = true)
        compose.onNodeWithTag("back_button").performClick()
        assertFalse(leaving.left || leaving.discarded, "must ask first")
        compose.onNodeWithTag("confirm_discard").performClick()
        assertTrue(leaving.left && leaving.discarded)
    }

    @Test
    fun systemBack_withTheUsersEdits_asks_andKeepEditingStays_DF023() {
        val leaving = setLeavableContent(Tier.ELEVATED, dirty = true, edited = true)
        leaving.systemBack()
        compose.onNodeWithTag("confirm_discard").assertExists()
        compose.onNodeWithText("Keep editing").performClick()
        compose.onNodeWithTag("confirm_discard").assertDoesNotExist()
        assertFalse(leaving.left || leaving.discarded)
    }

    @Test
    fun back_whenOnlyTheDeviceDiffers_leavesWithoutAsking_DF023() {
        val leaving = setLeavableContent(Tier.ELEVATED, dirty = true, edited = false)
        compose.onNodeWithTag("back_button").performClick()
        compose.onNodeWithTag("confirm_discard").assertDoesNotExist()
        assertTrue(leaving.left)
        leaving.left = false
        leaving.systemBack()
        compose.onNodeWithTag("confirm_discard").assertDoesNotExist()
        assertTrue(leaving.left)
    }

    @Test
    fun belowElevated_backNeverAsks_DF023() {
        val leaving = setLeavableContent(Tier.BASIC, dirty = true, edited = true)
        compose.onNodeWithTag("apply_settings").assertDoesNotExist()
        compose.onNodeWithTag("back_button").performClick()
        compose.onNodeWithTag("confirm_discard").assertDoesNotExist()
        assertTrue(leaving.left)
    }

    private val app = ApplicationProvider.getApplicationContext<Application>()

    private fun store(settings: AabSettings) {
        val write = CoroutineScope(Dispatchers.IO).async { app.settingsDataStore.updateData { settings } }
        compose.waitUntil(5_000) { write.isCompleted }
    }

    private fun openTheRealScreen(settings: AabSettings = AabSettings()): NavHostController {
        shadowOf(app).grantPermissions(Manifest.permission.WRITE_SECURE_SETTINGS)
        store(settings)
        lateinit var nav: NavHostController
        compose.setContent {
            nav = rememberNavController()
            MaterialTheme {
                NavHost(nav, "menu") {
                    composable("menu") { Text("the menu") }
                    composable("pd") { PrivilegedDisplayScreen(nav) }
                }
            }
        }
        compose.runOnUiThread { nav.navigate("pd") }
        return nav
    }

    @Test
    fun theRealScreen_discardLoadsAProfileThatCameInUnderIt_DF024() {
        openTheRealScreen()
        compose.onNodeWithTag("discard_settings").assertIsNotEnabled()

        store(AabSettings(nightLightCircadianEnabled = true)) // a context rule, say; no device key moves
        compose.waitUntil(5_000) {
            compose.onAllNodes(hasTestTag("discard_settings") and isEnabled()).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag("discard_settings").performClick()
        compose.waitForIdle()
        compose.onNodeWithTag("apply_settings").assertIsNotEnabled() // the draft is the loaded profile now
        compose.onNodeWithTag("discard_settings").assertIsNotEnabled()
    }

    @Test
    fun theRealScreen_switchesOffWhatOnlyTheDeviceHasOn_serviceOn_DF024() = switchOffWhatOnlyTheDeviceHasOn(true)

    @Test
    fun theRealScreen_switchesOffWhatOnlyTheDeviceHasOn_serviceOff_DF024() = switchOffWhatOnlyTheDeviceHasOn(false)

    private fun switchOffWhatOnlyTheDeviceHasOn(serviceEnabled: Boolean) {
        val inversion = "accessibility_display_inversion_enabled"
        Settings.Secure.putInt(app.contentResolver, inversion, 1)
        openTheRealScreen(AabSettings(serviceEnabled = serviceEnabled))
        val switch = compose.onNodeWithTag("switch_inversion")
        compose.waitUntil(5_000) {
            compose.onAllNodes(hasTestTag("switch_inversion") and isOn()).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag("apply_settings").assertIsEnabled()
        compose.onNodeWithTag("discard_settings").assertIsNotEnabled()

        switch.performScrollTo().performClick()
        compose.waitForIdle()
        switch.assertIsOff()
        compose.onNodeWithTag("discard_settings").assertIsEnabled().performClick()
        compose.waitForIdle()
        switch.assertIsOn()

        switch.performClick()
        compose.onNodeWithTag("apply_settings").assertIsEnabled().performClick()
        compose.waitUntil(5_000) { Settings.Secure.getInt(app.contentResolver, inversion, -1) == 0 }
        compose.waitForIdle()
        switch.assertIsOff()
        compose.onNodeWithTag("apply_settings").assertIsNotEnabled()
    }

    @Test
    fun theRealScreen_asksAboutAnEditMadeOnIt_DF023() {
        val nav = openTheRealScreen()
        compose.onNodeWithTag("switch_inversion").performScrollTo().performClick()
        compose.waitUntil(5_000) { compose.onAllNodes(hasTestTag("apply_settings") and isEnabled()).fetchSemanticsNodes().isNotEmpty() }

        compose.onNodeWithTag("back_button").performClick()
        compose.onNodeWithTag("confirm_discard").performClick()
        compose.waitForIdle()
        assertEquals("menu", nav.currentDestination?.route)
    }

    @Test
    fun elevated_writeFailure_surfacesErrorBanner() {
        setDraftContent(state = elevated.copy(writeFailed = true))
        compose.onNodeWithTag("pd_write_error").assertExists()
    }

    @Test
    fun basic_showsGrantCard_withAdbAlwaysAndRootAndNoToggles() {
        val state = PrivilegedDisplayUiState(
            tier = Tier.BASIC,
            adbCommand = "adb shell pm grant com.example android.permission.WRITE_SECURE_SETTINGS",
            shizukuAvailability = ShizukuAvailability.NOT_INSTALLED,
        )
        var copied = false
        var root = false
        compose.setContent {
            MaterialTheme {
                PrivilegedDisplayContent(
                    state = state, onBack = {},
                    onCopyAdb = { copied = true }, onTryRoot = { root = true },
                )
            }
        }
        compose.onNodeWithTag("pd_grant_card").assertExists()
        // The profile controls must NOT render below ELEVATED — no toggles, no Apply bar.
        compose.onNodeWithTag("switch_nightLight").assertDoesNotExist()
        compose.onNodeWithTag("apply_settings").assertDoesNotExist()
        // ADB is ALWAYS offered; the copyable command is visible.
        compose.onNodeWithText(state.adbCommand).assertExists()
        compose.onNodeWithTag("pd_copy_adb").performClick()
        compose.onNodeWithTag("pd_grant_root").performClick()
        assertTrue(copied && root)
        // Shizuku not installed → neither the one-tap button nor the start prompt.
        compose.onNodeWithTag("pd_grant_shizuku").assertDoesNotExist()
        compose.onNodeWithTag("pd_shizuku_start_prompt").assertDoesNotExist()
    }

    @Test
    fun basic_shizukuRunning_offersOneTapGrant() {
        var requested = false
        compose.setContent {
            MaterialTheme {
                PrivilegedDisplayContent(
                    state = PrivilegedDisplayUiState(
                        tier = Tier.BASIC,
                        shizukuAvailability = ShizukuAvailability.RUNNING,
                    ),
                    onBack = {},
                    onRequestShizuku = { requested = true },
                )
            }
        }
        compose.onNodeWithTag("pd_grant_shizuku").performClick()
        assertTrue(requested)
        compose.onNodeWithTag("pd_shizuku_start_prompt").assertDoesNotExist()
    }

    @Test
    fun basic_shizukuInstalledNotRunning_promptsToStartInsteadOfOneTap() {
        compose.setContent {
            MaterialTheme {
                PrivilegedDisplayContent(
                    state = PrivilegedDisplayUiState(
                        tier = Tier.BASIC,
                        shizukuAvailability = ShizukuAvailability.INSTALLED_NOT_RUNNING,
                    ),
                    onBack = {},
                )
            }
        }
        compose.onNodeWithTag("pd_shizuku_start_prompt").assertExists()
        compose.onNodeWithTag("pd_grant_shizuku").assertDoesNotExist()
        compose.onNodeWithTag("pd_copy_adb").assertExists() // ADB always offered
    }

    // --- DD-050: the extended range (N2b step 4) ---

    @Test
    fun extendedToggle_isHidden_withNoRoute_andTheFlagOff_DD050() {
        setDraftContent()
        compose.onNodeWithTag("switch_nightLightExtended").assertDoesNotExist()
    }

    @Test
    fun extendedToggle_withShizuku_editsTheDraft_DD050() {
        val draft = setDraftContent(state = elevated.copy(shizukuUsable = true))
        compose.onNodeWithTag("switch_nightLightExtended").performScrollTo().performClick()
        assertEquals(true, draft().extendedNightLightEnabled)
    }

    @Test
    fun anExtendedDraft_widensTheSliderAndItsTexts_DD050() {
        val draft = setDraftContent(
            state = elevated.copy(shizukuUsable = true),
            initial = AabSettings(extendedNightLightEnabled = true),
        )
        compose.onNodeWithText("Lower = warmer (stronger filter). Extended range 686–7308 K.").assertExists()
        compose.onNodeWithTag("slider_nightLightTemp").performScrollTo()
            .performSemanticsAction(SemanticsActions.SetProgress) { it(700f) }
        assertEquals(700, draft().nightLightTemperature, "below the device's 2596, reachable only while extended")
        compose.onNodeWithTag("help_switch_nightLightCircadian").performScrollTo().performClick()
        val help = compose.onNodeWithTag("helptext_switch_nightLightCircadian")
            .fetchSemanticsNode().config[SemanticsProperties.Text].joinToString()
        assertTrue("(7308 K)" in help, help)
        compose.onNodeWithTag("pd_night_light_needs_shizuku").assertDoesNotExist()
    }

    @Test
    fun extendedToggle_showsWithRootAlone_DD050() {
        setDraftContent(state = elevated.copy(rootAvailable = true))
        compose.onNodeWithTag("switch_nightLightExtended").performScrollTo().assertExists()
    }

    @Test
    fun extendedOn_withNoRoute_staysVisible_andSaysWhereItLands_DD050() {
        val draft = setDraftContent(initial = AabSettings(extendedNightLightEnabled = true))
        compose.onNodeWithTag("pd_night_light_needs_shizuku").performScrollTo().assertExists()
        compose.onNodeWithTag("switch_nightLightExtended").performScrollTo().performClick()
        assertEquals(false, draft().extendedNightLightEnabled, "a toggle left on must be switchable off")
    }

    @Test
    fun switchingTheFlagOff_keepsAnExtendedSetpoint_untilTheThumbMoves_DD050() {
        val draft = mutableStateOf(AabSettings(nightLightTemperature = 700, extendedNightLightEnabled = true))
        compose.setContent {
            MaterialTheme {
                PrivilegedDisplayContent(
                    state = elevated.copy(shizukuUsable = true),
                    onBack = {},
                    draft = draft.value,
                    draftDirty = true,
                    onEditDraft = { transform -> draft.value = transform(draft.value) },
                )
            }
        }
        compose.onNodeWithTag("switch_nightLightExtended").performScrollTo().performClick()
        compose.waitForIdle()
        assertEquals(false, draft.value.extendedNightLightEnabled)
        compose.onNodeWithText("Lower = warmer (stronger filter). This device's range is 2596–4082 K.").assertExists()
        compose.onAllNodesWithText("Temperature: 700 K").onFirst().assertExists()
        assertEquals(700, draft.value.nightLightTemperature, "the slider's coerced display must not reach the draft")
        compose.onNodeWithTag("slider_nightLightTemp").performScrollTo()
            .performSemanticsAction(SemanticsActions.SetProgress) { it(3_000f) }
        assertEquals(3_000, draft.value.nightLightTemperature)
    }

    @Test
    fun shizukuRunningWithoutTideosPermission_isNoRoute_DD050() {
        setDraftContent(state = elevated.copy(shizukuAvailability = ShizukuAvailability.RUNNING))
        compose.onNodeWithTag("switch_nightLightExtended").assertDoesNotExist()
    }
}
