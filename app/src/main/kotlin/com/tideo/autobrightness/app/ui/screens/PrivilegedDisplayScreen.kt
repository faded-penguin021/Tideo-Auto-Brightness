package com.tideo.autobrightness.app.ui.screens

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Info
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.NavHostController
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.settings.validate
import com.tideo.autobrightness.app.state.DisplayTogglesViewModel
import com.tideo.autobrightness.app.state.DraftSettingsViewModel
import com.tideo.autobrightness.app.state.GrantMessage
import com.tideo.autobrightness.app.state.PreservedDisplayField
import com.tideo.autobrightness.app.state.PrivilegedDisplayUiState
import com.tideo.autobrightness.app.state.withDeviceSnapshot
import com.tideo.autobrightness.app.ui.components.AabCard
import com.tideo.autobrightness.app.ui.components.DraftSettingsScaffold
import com.tideo.autobrightness.app.ui.components.GrantMessageText
import com.tideo.autobrightness.app.ui.components.SectionHeader
import com.tideo.autobrightness.app.ui.components.SelectableChip
import com.tideo.autobrightness.app.ui.components.SettingsColumn
import com.tideo.autobrightness.app.ui.components.SwitchSettingRow
import com.tideo.autobrightness.app.ui.components.rememberToaster
import com.tideo.autobrightness.app.ui.theme.Dimens
import com.tideo.autobrightness.platform.display.DaltonizerMode
import com.tideo.autobrightness.platform.display.NightLightAutoMode
import com.tideo.autobrightness.platform.display.NightLightKelvinRange
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.Tier
import kotlin.math.roundToInt

/**
 * Privileged Display (D-149/D-151/D-152): AOSP display settings via draft→Apply.
 * Self-guards below ELEVATED tier with grant card. One set of controls, no "device now" duplicates.
 */
@Composable
fun PrivilegedDisplayScreen(
    navController: NavHostController,
    vm: DisplayTogglesViewModel = viewModel(),
    draftVm: DraftSettingsViewModel = viewModel(),
) {
    val state by vm.state.collectAsStateWithLifecycle()
    val draft by draftVm.draft.collectAsStateWithLifecycle()
    val dirty by draftVm.dirty.collectAsStateWithLifecycle()
    val edited by draftVm.displayEdited.collectAsStateWithLifecycle()
    val committed by draftVm.committed.collectAsStateWithLifecycle()
    val deviceSnapshot by vm.deviceSnapshot.collectAsStateWithLifecycle()
    val clipboard = LocalClipboardManager.current
    val toast = rememberToaster()

    // DB-034: show what the device actually reads, never over uncommitted edits. DB-040: keyed on
    // everything the decision reads — the snapshot alone missed the gate RE-OPENING (Discard, or the
    // post-seed epoch), which left the screen stale exactly as the original `dirty` gate did.
    val epoch by draftVm.epoch.collectAsStateWithLifecycle()
    LaunchedEffect(deviceSnapshot, draft, epoch) {
        deviceSnapshot?.let { draftVm.mergeDeviceReadBack(it) }
    }

    // Re-probe on foreground return to catch external changes (adb grant, Shizuku, Night Light schedule).
    val lifecycleOwner = LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) vm.refresh()
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    PrivilegedDisplayContent(
        state = state,
        onBack = { navController.popBackStack() },
        onCopyAdb = {
            clipboard.setText(AnnotatedString(state.adbCommand))
            toast(R.string.pd_adb_copied)
        },
        onRequestShizuku = vm::requestShizukuGrant,
        onAuthorizeShizuku = vm::requestShizukuAuthorization,
        onTryRoot = vm::tryRootGrant,
        draft = draft,
        draftDirty = dirty,
        draftEdited = edited,
        // DF-024: the read-back follows a Discard, so it changes nothing while only the device differs.
        draftDiscardable = edited || draft != (deviceSnapshot?.let(committed::withDeviceSnapshot) ?: committed),
        onEditDraft = draftVm::edit,
        onApplyDraft = {
            // D-152: service off → write directly; service on → reapply via coordinator. DB-048:
            // both halves must invalidate the read-back before `apply` advances the epoch.
            vm.applyDraft(draft.validate(), committed)
            draftVm.apply()
        },
        onDiscardDraft = draftVm::discard,
        // DB-078: direct, not a draft edit — via Apply it would be as inert as the control.
        onOverwriteField = { field -> vm.overwriteDeviceField(field, draft.validate()) },
    )
}

@Composable
fun PrivilegedDisplayContent(
    state: PrivilegedDisplayUiState,
    onBack: () -> Unit,
    onCopyAdb: () -> Unit = {},
    onRequestShizuku: () -> Unit = {},
    onAuthorizeShizuku: () -> Unit = {},
    onTryRoot: () -> Unit = {},
    draft: AabSettings = AabSettings(),
    draftDirty: Boolean = false,
    draftEdited: Boolean = false,
    draftDiscardable: Boolean = draftEdited,
    onEditDraft: ((AabSettings) -> AabSettings) -> Unit = {},
    onApplyDraft: () -> Unit = {},
    onDiscardDraft: () -> Unit = {},
    onOverwriteField: (PreservedDisplayField) -> Unit = {},
) {
    // AOSP-keys / OEM-variance note behind ⓘ in top bar (always reachable).
    var showInfo by remember { mutableStateOf(false) }
    val elevated = state.tier == Tier.ELEVATED
    DraftSettingsScaffold(
        title = stringResource(R.string.title_privileged_display),
        dirty = draftDirty || draftEdited,
        onApply = onApplyDraft,
        onDiscard = onDiscardDraft,
        onNavigateBack = onBack,
        edited = elevated && draftEdited,
        discardable = draftDiscardable,
        showApplyBar = elevated,
        actions = {
            IconButton(
                onClick = { showInfo = true },
                modifier = Modifier.testTag("pd_info_action"),
            ) {
                Icon(Icons.Filled.Info, contentDescription = stringResource(R.string.pd_info_title))
            }
        },
    ) { padding ->
        SettingsColumn(padding) {
            if (!elevated) {
                GrantChannelsCard(state, onCopyAdb, onRequestShizuku, onTryRoot)
            } else {
                if (state.offersShizukuAuthorization) AuthorizeShizukuCard(state.authorizationMessage,onAuthorizeShizuku)
                if (state.writeFailed) {
                    Text(
                        stringResource(R.string.pd_write_error),
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.testTag("pd_write_error"),
                    )
                }
                Text(
                    stringResource(R.string.pd_profile_intro),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.testTag("pd_profile_intro"),
                )

                if (state.nightLightAvailable) {
                    SectionHeader(stringResource(R.string.pd_section_night_light), divider = true)
                    AabCard {
                        SwitchSettingRow(
                            stringResource(R.string.pd_night_light_switch), draft.nightLightEnabled,
                            { on -> onEditDraft { it.copy(nightLightEnabled = on) } },
                            testTag = "switch_nightLight",
                        )
                        if (state.nightLightAutoMode != NightLightAutoMode.MANUAL) {
                            Text(
                                stringResource(R.string.pd_night_light_schedule_caveat),
                                color = MaterialTheme.colorScheme.secondary,
                                style = MaterialTheme.typography.bodySmall,
                                modifier = Modifier.testTag("pd_schedule_caveat"),
                            )
                        }
                        val extended = draft.extendedNightLightEnabled
                        if (state.nightLightNeedsShizuku || (extended && !state.extendedRouteAvailable)) {
                            Text(
                                stringResource(R.string.pd_night_light_needs_shizuku),
                                color = MaterialTheme.colorScheme.error,
                                style = MaterialTheme.typography.bodySmall,
                                modifier = Modifier.testTag("pd_night_light_needs_shizuku"),
                            )
                        }
                        val activeRange = state.nightLightRange.withExtended(extended)
                        NightLightTemperatureSlider(
                            kelvin = draft.nightLightTemperature,
                            range = activeRange,
                            extended = extended,
                            onCommit = { k -> onEditDraft { it.copy(nightLightTemperature = k) } },
                        )
                        if (draft.nightLightTemperature != null) {
                            TextButton(
                                onClick = { onEditDraft { it.copy(nightLightTemperature = null) } },
                                modifier = Modifier.testTag("pd_temp_clear"),
                            ) { Text(stringResource(R.string.pd_profile_temp_clear)) }
                        }
                        SwitchSettingRow(
                            stringResource(R.string.pd_night_light_circadian), draft.nightLightCircadianEnabled,
                            { on -> onEditDraft { it.copy(nightLightCircadianEnabled = on) } },
                            help = R.string.pd_night_light_circadian_help,
                            helpArgs = arrayOf(activeRange.max, activeRange.default),
                            testTag = "switch_nightLightCircadian",
                        )
                        if (state.extendedRouteAvailable || extended) {
                            val band = state.nightLightRange.withExtended(true)
                            SwitchSettingRow(
                                stringResource(R.string.pd_night_light_extended), extended,
                                { on -> onEditDraft { it.copy(extendedNightLightEnabled = on) } },
                                help = R.string.pd_night_light_extended_help,
                                helpArgs = arrayOf(band.min, band.max),
                                testTag = "switch_nightLightExtended",
                            )
                        }
                    }
                }

                SectionHeader(stringResource(R.string.pd_section_color), divider = true)
                AabCard {
                    DaltonizerPicker(
                        selected = DaltonizerMode.entries.firstOrNull { it.name == draft.daltonizerMode }
                            ?: DaltonizerMode.OFF,
                        onSelect = { mode -> onEditDraft { it.copy(daltonizerMode = mode.name) } },
                        devicePreferenceCustom = state.daltonizerPreferenceCustom,
                        onUseTideoSetting = { onOverwriteField(PreservedDisplayField.DALTONIZER) },
                    )
                    SwitchSettingRow(
                        stringResource(R.string.pd_inversion), draft.inversionEnabled,
                        { on -> onEditDraft { it.copy(inversionEnabled = on) } },
                        testTag = "switch_inversion",
                    )
                }

                SectionHeader(stringResource(R.string.pd_section_screen), divider = true)
                AabCard {
                    if (state.alwaysOnDisplayAvailable) {
                        SwitchSettingRow(
                            stringResource(R.string.pd_always_on), draft.alwaysOnDisplayEnabled,
                            { on -> onEditDraft { it.copy(alwaysOnDisplayEnabled = on) } },
                            testTag = "switch_alwaysOn",
                        )
                    }
                    SwitchSettingRow(
                        stringResource(R.string.pd_stay_awake), draft.stayAwakeChargingEnabled,
                        { on -> onEditDraft { it.copy(stayAwakeChargingEnabled = on) } },
                        help = R.string.pd_stay_awake_help, testTag = "switch_stayAwake",
                    )
                    if (state.stayAwakePreferenceCustom) {
                        PreservedNotice(
                            R.string.pd_stay_awake_custom_preserved,
                            testTag = "pd_stay_awake_custom_preserved",
                            onUseTideoSetting = { onOverwriteField(PreservedDisplayField.STAY_AWAKE) },
                        )
                    }
                }

                if (state.hdrAvailable) {
                    SectionHeader(stringResource(R.string.pd_section_experimental), divider = true)
                    AabCard {
                        SwitchSettingRow(
                            stringResource(R.string.pd_hdr_force_sdr), draft.hdrForceSdrEnabled,
                            { on -> onEditDraft { it.copy(hdrForceSdrEnabled = on) } },
                            help = if (state.hdrAppliesLive) R.string.pd_hdr_help_live else R.string.pd_hdr_help,
                            testTag = "switch_hdrForceSdr",
                        )
                    }
                } else if (state.hdrPreferenceCustom) {
                    SectionHeader(stringResource(R.string.pd_section_experimental), divider = true)
                    AabCard {
                        // No button: this notice REPLACES the switch, so no value is visible.
                        PreservedNotice(
                            R.string.pd_hdr_custom_preserved,
                            testTag = "pd_hdr_custom_preserved",
                        )
                    }
                }
            }
            Spacer(Modifier.height(Dimens.sectionSpacing))
        }
    }

    // Info dialog: what toggles write + OEM-variance caveat (D-048, documented for user).
    if (showInfo) {
        AlertDialog(
            onDismissRequest = { showInfo = false },
            title = { Text(stringResource(R.string.pd_info_title)) },
            text = {
                Text(
                    stringResource(R.string.pd_info_body),
                    style = MaterialTheme.typography.bodyMedium,
                )
            },
            confirmButton = {
                TextButton(
                    onClick = { showInfo = false },
                    modifier = Modifier.testTag("pd_info_dismiss"),
                ) { Text(stringResource(R.string.action_ok)) }
            },
            modifier = Modifier.testTag("pd_info_dialog"),
        )
    }
}

/** Below-ELEVATED guard card: all three grant channels, mirroring Onboarding's ElevatedStepCard. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun GrantChannelsCard(
    state: PrivilegedDisplayUiState,
    onCopyAdb: () -> Unit,
    onRequestShizuku: () -> Unit,
    onTryRoot: () -> Unit,
) {
    AabCard(modifier = Modifier.testTag("pd_grant_card")) {
        Text(stringResource(R.string.pd_grant_title), style = MaterialTheme.typography.titleMedium)
        Text(stringResource(R.string.pd_grant_body), style = MaterialTheme.typography.bodyMedium)
        Text(stringResource(R.string.onboarding_adb_label), style = MaterialTheme.typography.labelMedium)
        Text(state.adbCommand, style = MaterialTheme.typography.bodySmall)
        if (state.shizukuAvailability == ShizukuAvailability.INSTALLED_NOT_RUNNING) {
            Text(
                stringResource(R.string.onboarding_shizuku_prompt),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.secondary,
                modifier = Modifier.testTag("pd_shizuku_start_prompt"),
            )
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(Dimens.rowGap)) {
            OutlinedButton(onClick = onCopyAdb, modifier = Modifier.testTag("pd_copy_adb")) {
                Text(stringResource(R.string.onboarding_copy_command))
            }
            if (state.shizukuAvailability == ShizukuAvailability.RUNNING) {
                OutlinedButton(
                    onClick = onRequestShizuku,
                    enabled = state.grantMessage?.isPending != true,
                    modifier = Modifier.testTag("pd_grant_shizuku"),
                ) {
                    Text(stringResource(R.string.onboarding_use_shizuku))
                }
            }
            TextButton(onClick = onTryRoot, modifier = Modifier.testTag("pd_grant_root")) {
                Text(stringResource(R.string.onboarding_try_root))
            }
        }
        GrantMessageText(state.grantMessage)
    }
}

@Composable
private fun AuthorizeShizukuCard(message: GrantMessage?, onAuthorize: () -> Unit) {
    AabCard(modifier = Modifier.testTag("pd_authorize_card")) {
        Text(stringResource(R.string.pd_authorize_title), style = MaterialTheme.typography.titleMedium)
        Text(stringResource(R.string.pd_authorize_body), style = MaterialTheme.typography.bodyMedium)
        OutlinedButton(
            onClick = onAuthorize,
            enabled = message?.isPending != true,
            modifier = Modifier.testTag("pd_authorize_shizuku"),
        ) {
            Text(stringResource(R.string.onboarding_use_shizuku))
        }
        GrantMessageText(message)
    }
}

/**
 * Kelvin slider for `night_display_color_temperature`. Commits on drag END; null = device default.
 * [range] is the device's framework config (DD-045), or AAB's band while [extended] (DD-050).
 */
@Composable
private fun NightLightTemperatureSlider(
    kelvin: Int?,
    range: NightLightKelvinRange,
    extended: Boolean,
    onCommit: (Int) -> Unit,
) {
    var drag by remember { mutableStateOf<Float?>(null) }
    val shown = drag?.roundToInt() ?: kelvin
    Column {
        Text(
            if (shown != null) stringResource(R.string.pd_night_light_temp_label, shown)
            else stringResource(R.string.pd_night_light_temp_default),
            style = MaterialTheme.typography.bodyLarge,
        )
        // D-156: the Kelvin label above is a sibling Text (does not merge onto the Slider node), so
        // the slider carries its own contentDescription for TalkBack.
        val tempLabel = stringResource(R.string.a11y_night_light_temp)
        Slider(
            value = drag ?: (kelvin ?: range.default).toFloat(),
            onValueChange = { drag = it },
            onValueChangeFinished = {
                drag?.roundToInt()?.let(onCommit)
                drag = null
            },
            valueRange = range.min.toFloat()..range.max.toFloat(),
            modifier = Modifier.fillMaxWidth().testTag("slider_nightLightTemp")
                .semantics { contentDescription = tempLabel },
        )
        Text(
            stringResource(
                if (extended) R.string.pd_night_light_temp_hint_extended else R.string.pd_night_light_temp_hint,
                range.min, range.max,
            ),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

/** DB-078: preserved-state notice. Omit [onUseTideoSetting] only where the control is hidden. */
@Composable
private fun PreservedNotice(
    @StringRes text: Int,
    testTag: String,
    onUseTideoSetting: (() -> Unit)? = null,
) {
    Column(Modifier.testTag(testTag)) {
        Text(
            stringResource(text),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        if (onUseTideoSetting != null) {
            TextButton(
                onClick = onUseTideoSetting,
                modifier = Modifier.testTag("${testTag}_overwrite"),
            ) {
                Text(stringResource(R.string.pd_use_tideo_setting))
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class) // FlowRow wraps on narrow screens
@Composable
private fun DaltonizerPicker(
    selected: DaltonizerMode,
    onSelect: (DaltonizerMode) -> Unit,
    devicePreferenceCustom: Boolean,
    onUseTideoSetting: () -> Unit,
) {
    Column {
        Text(stringResource(R.string.pd_daltonizer_label), style = MaterialTheme.typography.bodyLarge)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(Dimens.space2)) {
            DaltonizerMode.entries.forEach { mode ->
                SelectableChip(
                    selected = selected == mode,
                    onClick = { onSelect(mode) },
                    label = stringResource(mode.labelRes()),
                    modifier = Modifier.testTag("daltonizer_${mode.name.lowercase()}"),
                )
            }
        }
        if (devicePreferenceCustom) {
            PreservedNotice(
                R.string.pd_daltonizer_custom_preserved,
                testTag = "pd_daltonizer_custom_preserved",
                onUseTideoSetting = onUseTideoSetting,
            )
        }
    }
}

private fun DaltonizerMode.labelRes(): Int = when (this) {
    DaltonizerMode.OFF -> R.string.pd_daltonizer_off
    DaltonizerMode.GRAYSCALE -> R.string.pd_daltonizer_grayscale
    DaltonizerMode.PROTANOMALY -> R.string.pd_daltonizer_protan
    DaltonizerMode.DEUTERANOMALY -> R.string.pd_daltonizer_deutan
    DaltonizerMode.TRITANOMALY -> R.string.pd_daltonizer_tritan
}
