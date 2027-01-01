package com.tideo.autobrightness.app.ui.screens

import androidx.compose.ui.res.stringArrayResource
import androidx.compose.ui.res.stringResource
import com.tideo.autobrightness.R
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import kotlin.math.roundToInt
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.NavHostController
import com.tideo.autobrightness.app.runtime.FlashVisibility
import com.tideo.autobrightness.app.runtime.PipelineState
import com.tideo.autobrightness.app.runtime.SensorCallback
import com.tideo.autobrightness.app.runtime.SensorCallbacks
import com.tideo.autobrightness.app.runtime.SensorDiagnostics
import com.tideo.autobrightness.app.state.ExperimentalIssueForm
import com.tideo.autobrightness.app.state.GlobalFlashStatus
import com.tideo.autobrightness.app.state.LiveDebugUiState
import com.tideo.autobrightness.app.state.LiveDebugViewModel
import com.tideo.autobrightness.app.state.NightLightDebug
import com.tideo.autobrightness.app.ui.components.AabTopBar
import com.tideo.autobrightness.app.ui.components.DiagnosticCard
import com.tideo.autobrightness.app.ui.components.DiagnosticLine
import com.tideo.autobrightness.app.ui.components.HelperText
import com.tideo.autobrightness.app.ui.components.SwitchSettingRow
import com.tideo.autobrightness.app.ui.components.fmt
import com.tideo.autobrightness.app.ui.components.fmtAlpha
import com.tideo.autobrightness.app.ui.components.fmtInt
import com.tideo.autobrightness.app.ui.components.fmtLevel
import com.tideo.autobrightness.app.ui.components.fmtLux
import com.tideo.autobrightness.app.ui.components.fmtPercent
import com.tideo.autobrightness.app.ui.components.goldValue
import com.tideo.autobrightness.app.ui.components.readableWidth
import com.tideo.autobrightness.app.ui.components.relativeAgeLabel
import com.tideo.autobrightness.app.ui.components.rememberToaster
import com.tideo.autobrightness.app.ui.theme.Dimens
import com.tideo.autobrightness.platform.brightness.BrightnessWriteResult
import com.tideo.autobrightness.platform.brightness.FinerBrightnessChoice
import com.tideo.autobrightness.platform.brightness.FinerBrightnessStatus
import com.tideo.autobrightness.platform.experimental.ExperimentalPaths
import com.tideo.autobrightness.platform.privilege.ShizukuHelperStats
import kotlinx.coroutines.launch

/**
 * Live Debug Info scene (S12.6b, G2R-F6): glass-box readout of runtime vars, grouped as in Tasker original.
 * Global debug-category selector (moved off Misc, G2R-F9). Reached from Menu hub.
 */
@Composable
fun LiveDebugScreen(navController: NavHostController, vm: LiveDebugViewModel = viewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    val toast = rememberToaster()
    val scope = rememberCoroutineScope()

    // Re-poll AccessibilityService enablement on resume (toggled in system Settings, G2R-F50).
    val lifecycleOwner = LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                vm.refreshGlobalToastStatus()
                vm.refreshTier()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    LiveDebugContent(
        state = state,
        onSelectDebug = vm::setDebugLevel,
        onSetPanicSensitivity = vm::setPanicSensitivity,
        onSetPanicRequiresPlugged = vm::setPanicRequiresPlugged,
        onEnableGlobalToasts = {
            runCatching {
                context.startActivity(
                    Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
            }
        },
        onSetFlashVisibility = vm::setFlashVisibility,
        onSetUseDeviceScale = vm::setUseDeviceScale,
        onSetFinerBrightness = vm::setFinerBrightness,
        onSetProximityEnabled = vm::setProximityEnabled,
        onSetExperimentalPaths = vm::setExperimentalPaths,
        onCopyExperimentalReport = {
            scope.launch {
                clipboard.setText(AnnotatedString(vm.experimentalReport()))
                toast(R.string.toast_experimental_report_copied)
            }
        },
        onReportOnGitHub = { form ->
            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(form.url))) }
        },
        onBack = { navController.popBackStack() },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LiveDebugContent(
    state: LiveDebugUiState,
    onSelectDebug: (Int) -> Unit,
    onBack: () -> Unit,
    onSetPanicSensitivity: (Int) -> Unit = {},
    onSetPanicRequiresPlugged: (Boolean) -> Unit = {},
    onEnableGlobalToasts: () -> Unit = {},
    onSetFlashVisibility: (FlashVisibility) -> Unit = {},
    onSetUseDeviceScale: (Boolean) -> Unit = {},
    onSetFinerBrightness: (Boolean) -> Unit = {},
    onSetProximityEnabled: (Boolean) -> Unit = {},
    onSetExperimentalPaths: (Boolean) -> Unit = {},
    onCopyExperimentalReport: () -> Unit = {},
    onReportOnGitHub: (ExperimentalIssueForm) -> Unit = {},
) {
    val p = state.pipeline
    Scaffold(topBar = { AabTopBar(title = stringResource(R.string.title_live_debug), onBack = onBack) }) { padding ->
        Column(
            modifier = Modifier
                .padding(padding)
                .padding(horizontal = 16.dp)
                .verticalScroll(rememberScrollState())
                .testTag("live_debug_screen")
                .readableWidth(),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            DiagnosticCard(stringResource(R.string.debug_core_metrics_title), "debug_core_metrics") {
                Metric(stringResource(R.string.debug_smoothed_lux), fmtLux(p.smoothedLux), "debug_smoothed_lux")
                Metric(stringResource(R.string.debug_raw_lux), fmtLux(p.lastRawLux), "debug_raw_lux")
                Metric(stringResource(R.string.debug_dynamic_threshold), fmtPercent(p.threshDynamic), "debug_dynamic_threshold")
                Metric(stringResource(R.string.debug_dead_zone), "${fmtLux(p.threshAbsLow)} – ${fmtLux(p.threshAbsHigh)}", "debug_dead_zone")
                Metric(stringResource(R.string.debug_current_bright), fmtInt(p.currentBrightness), "debug_current_bright")
                Metric(stringResource(R.string.debug_target_bright), fmtInt(p.shownBrightness), "debug_target_bright")
            }

            DiagnosticCard(stringResource(R.string.debug_scale_title), "debug_scale") {
                Metric(stringResource(R.string.debug_scale_dynamic), fmt(p.scaleDynamic, 3), "debug_scale_dynamic")
                Metric(stringResource(R.string.debug_scale_compress), fmt(p.scaleDynamicCompress, 3), "debug_scale_compress")
            }

            DiagnosticCard(stringResource(R.string.debug_system_status_title), "debug_system_status") {
                Metric(
                    stringResource(R.string.debug_service),
                    stringResource(if (state.serviceRunning) R.string.debug_service_running else R.string.debug_service_stopped),
                    "debug_service",
                )
                Metric(
                    stringResource(R.string.debug_override),
                    stringResource(if (p.paused) R.string.dashboard_status_paused else R.string.debug_override_no),
                    "debug_override",
                )
                Metric(
                    stringResource(R.string.debug_handoff),
                    stringResource(if (p.handedOff) R.string.debug_handoff_android else R.string.debug_override_no),
                    "debug_handoff",
                )
                Metric(stringResource(R.string.debug_active_rule), state.activeContext ?: stringResource(R.string.debug_active_rule_none), "debug_active_rule")
            }

            NightLightCard(state.nightLight, state.serviceRunning)

            // DC-007: requested vs acknowledged vs settingsApiMax, readable without an override firing.
            BrightnessWriteCard(p)

            state.scaleOfferedMaximum?.let {
                BrightnessScaleCard(it, state.useDeviceScale, !state.calibrating, onSetUseDeviceScale)
            }

            state.finerBrightness?.let { FinerBrightnessCard(it, !state.calibrating, onSetFinerBrightness) }

            // Performance & Timings — full Tasker parity (G2R-F29).
            DiagnosticCard(stringResource(R.string.debug_performance_title), "debug_performance") {
                Metric(stringResource(R.string.debug_lux_alpha), fmtAlpha(p.luxAlpha), "debug_lux_alpha")
                Metric(stringResource(R.string.debug_cycle_time), fmt(p.cycleTimeMs, 0), "debug_cycle_time")
                Metric(stringResource(R.string.debug_throttle), p.throttleMs?.toString() ?: "—", "debug_throttle")
                Metric(stringResource(R.string.debug_last_animation), animationLabel(p.animationSteps, p.animationWaitMs), "debug_last_animation")
                Metric(stringResource(R.string.debug_last_update), relativeAgeLabel(p.lastUpdateMs), "debug_last_update")
                Metric(stringResource(R.string.debug_last_sample), relativeAgeLabel(p.lastSampleMs), "debug_last_sample")
            }

            ShizukuHelperCard(state.shizukuHelper, state.experimental)

            ExperimentalPathsCard(
                state.experimental.enabled,
                onSetExperimentalPaths,
                onCopyExperimentalReport,
                onReportOnGitHub,
            )

            LightSensorCard(p.sensor, state.sensorCallbacks)

            if (state.hasProximitySensor) {
                ProximityCard(p.proximityNear, state.proximityEnabled, onSetProximityEnabled)
            }

            DebugLevelSelector(state.debugLevel, onSelectDebug)
            if (state.flashVisibility == FlashVisibility.OFF && state.debugLevel != 0) {
                HelperText(
                    stringResource(R.string.flash_visibility_debug_muted),
                    Modifier.testTag("flash_visibility_debug_muted"),
                )
            }

            FlashesCard(state.flashVisibility, onSetFlashVisibility, state.globalFlash, onEnableGlobalToasts)

            // %AAB_PanicSensitivity slider (D-116) — mirrors Tasker Debug scene placement.
            PanicSensitivityCard(
                state.panicSensitivity,
                onSetPanicSensitivity,
                state.panicRequiresPlugged,
                onSetPanicRequiresPlugged,
            )
        }
    }
}

/**
 * Global %AAB_PanicSensitivity slider (D-116): 0=pass-through, higher=longer/harder shake required.
 */
@Composable
private fun PanicSensitivityCard(
    current: Int,
    onSet: (Int) -> Unit,
    requiresPlugged: Boolean,
    onSetRequiresPlugged: (Boolean) -> Unit,
) {
    DiagnosticCard(
        title = stringResource(R.string.title_panic_sensitivity),
        testTag = "panic_sensitivity_card",
        help = stringResource(R.string.panic_sensitivity_help),
    ) {
        var position by remember(current) { mutableFloatStateOf(current.toFloat()) }
        val level = position.roundToInt()
        val valueLabel = if (level == 0) {
            stringResource(R.string.panic_sensitivity_passthrough)
        } else {
            stringResource(R.string.panic_sensitivity_value, level)
        }
        DiagnosticLine("panic_sensitivity_value") { append(valueLabel) }
        // D-156: the value line above is a sibling, so the slider needs its own contentDescription.
        val sliderLabel = stringResource(R.string.a11y_panic_sensitivity)
        Slider(
            value = position,
            onValueChange = { position = it },
            onValueChangeFinished = { onSet(position.roundToInt()) },
            valueRange = 0f..10f,
            steps = 9, // 9 interior stops → 11 discrete positions (0..10)
            // The default track colour is this card's own colour.
            colors = SliderDefaults.colors(inactiveTrackColor = MaterialTheme.colorScheme.surface),
            modifier = Modifier.fillMaxWidth().testTag("panic_sensitivity_slider")
                .semantics { contentDescription = sliderLabel },
        )
        // DB-009: opt-in external power restriction (issue #110). Off by default for usability.
        SwitchSettingRow(
            label = stringResource(R.string.panic_plugged_label),
            checked = requiresPlugged,
            onCheckedChange = onSetRequiresPlugged,
            help = R.string.panic_plugged_help,
            testTag = "switch_panicRequiresPlugged",
        )
    }
}

/**
 * Opt-in system-wide flash overlay (G2R-F50), an optional AccessibilityService.
 */
@Composable
private fun FlashesCard(
    visibility: FlashVisibility,
    onSelect: (FlashVisibility) -> Unit,
    status: GlobalFlashStatus,
    onEnable: () -> Unit,
) {
    DiagnosticCard(
        title = stringResource(R.string.title_global_flash),
        testTag = "flash_visibility_card",
        help = stringResource(R.string.livedebug_flash_desc),
    ) {
        Column(Modifier.selectableGroup()) {
            FLASH_OPTIONS.forEach { (state, label, tag) ->
                RadioOptionRow(stringResource(label), selected = visibility == state, testTag = tag) { onSelect(state) }
            }
        }
        HelperText(
            stringResource(
                when (visibility) {
                    FlashVisibility.EVERYWHERE -> R.string.flash_visibility_everywhere_help
                    FlashVisibility.INSIDE_TIDEO -> R.string.flash_visibility_inside_help
                    FlashVisibility.OFF -> R.string.flash_visibility_off_help
                },
            ),
            Modifier.padding(top = 4.dp, bottom = 8.dp).testTag("flash_visibility_help"),
        )
        val statusLabel = stringResource(R.string.livedebug_flash_status)
        val statusValue = stringResource(
            when (status) {
                GlobalFlashStatus.ON -> R.string.livedebug_flash_enabled
                GlobalFlashStatus.LISTED_NOT_RUNNING -> R.string.livedebug_flash_listed_not_running
                GlobalFlashStatus.OFF -> R.string.livedebug_flash_off
            },
        )
        val gold = MaterialTheme.colorScheme.secondary
        DiagnosticLine("global_flash_status") {
            append("$statusLabel: ")
            goldValue(statusValue, gold)
        }
        OutlinedButton(
            onClick = onEnable,
            enabled = visibility == FlashVisibility.EVERYWHERE,
            modifier = Modifier.fillMaxWidth().padding(top = 4.dp).testTag("global_flash_enable"),
        ) {
            Text(stringResource(if (status != GlobalFlashStatus.OFF) R.string.livedebug_flash_open_settings else R.string.livedebug_flash_enable_settings))
        }
    }
}

@Composable
private fun RadioOptionRow(
    label: String,
    selected: Boolean,
    testTag: String,
    enabled: Boolean = true,
    onSelect: () -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = Dimens.touchTarget)
            .selectable(selected = selected, enabled = enabled, role = Role.RadioButton, onClick = onSelect)
            .testTag(testTag),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RadioButton(selected = selected, onClick = null, enabled = enabled)
        Text(label, modifier = Modifier.padding(start = 8.dp))
    }
}

private val FLASH_OPTIONS = listOf(
    Triple(FlashVisibility.EVERYWHERE, R.string.flash_visibility_everywhere, "flash_visibility_everywhere"),
    Triple(FlashVisibility.INSIDE_TIDEO, R.string.flash_visibility_inside, "flash_visibility_inside"),
    Triple(FlashVisibility.OFF, R.string.flash_visibility_off, "flash_visibility_off"),
)

// Tasker: Debug scene %AAB_Proximity readout + _ToggleProx switch (owner's AAB v3.4.12, not in this XML, DE-072).
@Composable
private fun ProximityCard(near: Boolean, enabled: Boolean, onSet: (Boolean) -> Unit) {
    DiagnosticCard(stringResource(R.string.proximity_title), "proximity_card") {
        Metric(
            stringResource(R.string.debug_proximity),
            stringResource(if (near) R.string.debug_proximity_near else R.string.debug_proximity_far),
            "debug_proximity",
        )
        SwitchSettingRow(
            label = stringResource(R.string.proximity_switch),
            checked = enabled,
            onCheckedChange = onSet,
            help = R.string.proximity_help,
            testTag = "switch_proximityEnabled",
        )
    }
}

@Composable
private fun BrightnessScaleCard(
    deviceMaximum: Int,
    useDevice: Boolean,
    enabled: Boolean,
    onSelect: (Boolean) -> Unit,
) {
    DiagnosticCard(
        stringResource(R.string.brightness_scale_title),
        "brightness_scale_card",
        help = stringResource(R.string.brightness_scale_help, deviceMaximum),
    ) {
        HelperText(
            stringResource(R.string.brightness_scale_info),
            Modifier.padding(bottom = 4.dp).testTag("brightness_scale_info"),
        )
        Column(Modifier.selectableGroup()) {
            listOf(
                Triple(false, stringResource(R.string.brightness_scale_standard), "brightness_scale_standard"),
                Triple(true, stringResource(R.string.brightness_scale_device, deviceMaximum), "brightness_scale_device"),
            ).forEach { (device, label, tag) ->
                RadioOptionRow(label, selected = useDevice == device, testTag = tag, enabled = enabled) { onSelect(device) }
            }
        }
    }
}

@Composable
internal fun FinerBrightnessCard(choice: FinerBrightnessChoice, enabled: Boolean, onSet: (Boolean) -> Unit) {
    DiagnosticCard(stringResource(R.string.finer_brightness_title), "finer_brightness_card") {
        HelperText(stringResource(R.string.finer_brightness_info), Modifier.testTag("finer_brightness_info"))
        SwitchSettingRow(
            label = stringResource(R.string.finer_brightness_switch),
            checked = choice.enabled,
            onCheckedChange = onSet,
            enabled = enabled,
            testTag = "switch_finerBrightness",
        )
        if (choice.enabled) {
            Metric(
                stringResource(R.string.finer_brightness_status),
                stringResource(
                    when (choice.status) {
                        FinerBrightnessStatus.UNTRIED -> R.string.finer_brightness_untried
                        FinerBrightnessStatus.WORKING -> R.string.finer_brightness_working
                        FinerBrightnessStatus.REFUSED -> R.string.finer_brightness_refused
                        FinerBrightnessStatus.FAILED_FOR_NOW -> R.string.finer_brightness_failed
                    },
                ),
                "finer_brightness_status",
            )
        }
    }
}

private fun roundTrip(write: BrightnessWriteResult, dash: String): String =
    "${fmtLevel(write.exactLevel ?: write.requestedDomain.toDouble())} → ${write.acknowledgedDomain ?: dash}"

/** DC-007: identifies a mechanism CLASS — clamp, refusal, mode conflict — never the writer. */
@Composable
private fun BrightnessWriteCard(p: PipelineState) {
    val write = p.lastBrightnessWrite
    val diagnostic = p.overrideDiagnostic
    // DC-008: either half stands alone; gating on the write record hid the diagnostic.
    if (write == null && diagnostic == null) return
    val dash = stringResource(R.string.debug_write_absent)
    DiagnosticCard(stringResource(R.string.debug_write_title), "debug_write_card") {
        write?.let {
            Metric(
                stringResource(R.string.debug_write_roundtrip),
                roundTrip(it, dash),
                "debug_write_roundtrip",
            )
            Metric(stringResource(R.string.debug_write_status), it.status.name, "debug_write_status")
            Metric(stringResource(R.string.debug_write_requested_value), it.requestedSettingValue.toString(), "debug_write_requested_value")
            // The value Tideo converts with — one domain step is round(settingsApiMax / 255) (DC-048).
            Metric(stringResource(R.string.debug_write_settings_api_max), it.settingsApiMax.toString(), "debug_write_settings_api_max")
        }
        diagnostic?.let { d ->
            Metric(
                stringResource(R.string.debug_override_disposition),
                "${d.disposition.name} (${d.source.name})",
                "debug_override_disposition",
            )
            Metric(
                stringResource(R.string.debug_override_values),
                "${d.observed} / ${fmtLevel(d.settledExact)} / ${d.expected ?: dash}",
                "debug_override_values",
            )
            Metric(
                stringResource(R.string.debug_override_write),
                d.write?.let { w -> "${roundTrip(w, dash)} (${w.status.name})" }
                    ?: dash,
                "debug_override_write",
            )
            Metric(
                stringResource(R.string.debug_override_mode),
                stringResource(if (d.manualMode) R.string.debug_mode_manual else R.string.debug_mode_not_manual),
                "debug_override_mode",
            )
            d.modeRecovered?.let { ok ->
                Metric(
                    stringResource(R.string.debug_override_reclaim),
                    stringResource(if (ok) R.string.debug_reclaim_ok else R.string.debug_reclaim_failed),
                    "debug_override_reclaim",
                )
            }
            Metric(stringResource(R.string.debug_override_age), relativeAgeLabel(d.timestampMs), "debug_override_age")
        }
    }
}

/** DE-038: the AAB debug page's Night Light card; the temperature follows the active mode. */
@Composable
private fun NightLightCard(n: NightLightDebug, serviceRunning: Boolean) {
    @Composable
    fun onOff(on: Boolean) = stringResource(if (on) R.string.debug_night_light_on else R.string.debug_night_light_off)
    @Composable
    fun kelvin(k: Int) = stringResource(R.string.debug_night_light_kelvin, k)

    DiagnosticCard(stringResource(R.string.debug_night_light_title), "debug_night_light") {
        Metric(stringResource(R.string.debug_night_light_status), onOff(n.enabled), "debug_night_light_status")
        Metric(stringResource(R.string.debug_night_light_circadian), onOff(n.circadian), "debug_night_light_circadian")
        Metric(
            stringResource(R.string.debug_night_light_temperature),
            when {
                !n.enabled -> stringResource(R.string.debug_write_absent)
                n.circadian -> n.rampKelvin?.let { kelvin(it) }
                    ?: stringResource(R.string.debug_night_light_ramp_pending)
                else -> n.temperatureK?.let { kelvin(it) }
                    ?: stringResource(R.string.debug_night_light_device_default)
            },
            "debug_night_light_temperature",
        )
        val notApplied = when {
            !(n.enabled || n.circadian) -> null
            !serviceRunning -> R.string.debug_night_light_service_stopped
            !n.elevated -> R.string.debug_night_light_not_applied
            else -> null
        }?.let { stringResource(it) }
        if (notApplied != null) DiagnosticLine("debug_night_light_not_applied") { append(notApplied) }
    }
}

@Composable
private fun ExperimentalPathsCard(
    enabled: Boolean,
    onSet: (Boolean) -> Unit,
    onCopyReport: () -> Unit,
    onReport: (ExperimentalIssueForm) -> Unit,
) {
    var choosing by remember { mutableStateOf(false) }
    fun report(form: ExperimentalIssueForm) {
        choosing = false
        onReport(form)
    }
    DiagnosticCard(stringResource(R.string.experimental_title), "experimental_paths_card") {
        SwitchSettingRow(
            label = stringResource(R.string.experimental_switch),
            checked = enabled,
            onCheckedChange = onSet,
            help = R.string.experimental_help,
            testTag = "switch_experimentalPaths",
        )
        OutlinedButton(
            onClick = onCopyReport,
            modifier = Modifier.fillMaxWidth().testTag("experimental_copy_report"),
        ) { Text(stringResource(R.string.experimental_copy_report)) }
        Box {
            OutlinedButton(
                onClick = { choosing = true },
                modifier = Modifier.fillMaxWidth().testTag("experimental_report_github"),
            ) { Text(stringResource(R.string.experimental_report_github)) }
            DropdownMenu(expanded = choosing, onDismissRequest = { choosing = false }) {
                DropdownMenuItem(
                    text = { Text(stringResource(R.string.experimental_report_works)) },
                    onClick = { report(ExperimentalIssueForm.WORKS) },
                    modifier = Modifier.testTag("experimental_report_works"),
                )
                DropdownMenuItem(
                    text = { Text(stringResource(R.string.experimental_report_broke)) },
                    onClick = { report(ExperimentalIssueForm.BROKE) },
                    modifier = Modifier.testTag("experimental_report_broke"),
                )
            }
        }
    }
}

@Composable
private fun ShizukuHelperCard(s: ShizukuHelperStats, experimental: ExperimentalPaths) {
    DiagnosticCard(
        stringResource(R.string.debug_shizuku_helper_title),
        "shizuku_helper_card",
        help = stringResource(R.string.debug_shizuku_helper_help),
    ) {
        Metric(stringResource(R.string.debug_shizuku_helper_starts), "${s.binds} / ${s.starts}", "debug_shizuku_helper_starts")
        Metric(
            stringResource(R.string.debug_shizuku_helper_calls),
            "${s.answered} / ${s.failures} / ${s.timeouts}",
            "debug_shizuku_helper_calls",
        )
        val last = s.lastMs
        val mean = s.meanMs
        val max = s.maxMs
        Metric(
            stringResource(R.string.debug_shizuku_helper_times),
            if (last != null && mean != null && max != null) {
                stringResource(R.string.debug_shizuku_helper_ms, last, mean, max)
            } else {
                stringResource(R.string.debug_write_absent)
            },
            "debug_shizuku_helper_times",
        )
        val onOff = stringResource(if (experimental.enabled) R.string.debug_night_light_on else R.string.debug_night_light_off)
        Metric(
            stringResource(R.string.experimental_title),
            if (experimental.choice == null) stringResource(R.string.experimental_state_default, onOff) else onOff,
            "debug_experimental_paths",
        )
    }
}

@Composable
private fun LightSensorCard(d: SensorDiagnostics, callbacks: SensorCallbacks) {
    val dash = stringResource(R.string.debug_write_absent)
    @Composable
    fun reading(c: SensorCallback?): String = c?.let {
        stringResource(R.string.debug_sensor_reading_value, fmt(it.lux), it.accuracy, it.seq, relativeAgeLabel(it.atMs))
    } ?: stringResource(R.string.debug_sensor_none_yet)
    @Composable
    fun pair(first: String, ms: Long) = stringResource(R.string.debug_sensor_pair_value, first, relativeAgeLabel(ms))

    DiagnosticCard(stringResource(R.string.debug_sensor_title), "debug_sensor_card") {
        val last = callbacks.last
        Metric(stringResource(R.string.debug_sensor_last_callback), reading(last), "debug_sensor_last_callback")
        Metric(
            stringResource(R.string.debug_sensor_callback_lag),
            last?.takeIf { it.callbackElapsedNanos > 0L }
                ?.let { ((it.callbackElapsedNanos - it.sensorTimestampNanos) / 1_000_000L).toString() } ?: dash,
            "debug_sensor_callback_lag",
        )
        Metric(
            stringResource(R.string.debug_sensor_timestamp),
            last?.let { (it.sensorTimestampNanos / 1_000_000L).toString() } ?: dash,
            "debug_sensor_timestamp",
        )
        val listener = stringResource(
            when (callbacks.listenerRegistered) {
                true -> R.string.debug_sensor_listener_ok
                false -> R.string.debug_sensor_listener_failed
                null -> R.string.debug_sensor_listener_pending
            },
        )
        Metric(
            stringResource(R.string.debug_sensor_registration),
            callbacks.cause?.let { cause -> callbacks.registeredAtMs?.let { "${pair(cause.name, it)} · $listener" } }
                ?: dash,
            "debug_sensor_registration",
        )
        Metric(stringResource(R.string.debug_sensor_first_event), reading(callbacks.first), "debug_sensor_first_event")
        Metric(
            stringResource(R.string.debug_sensor_counts),
            "${d.received} / ${d.admitted} / ${d.rejected} / ${d.deferred} / ${d.replaced} / ${d.settling}",
            "debug_sensor_counts",
        )
        Metric(
            stringResource(R.string.debug_sensor_last_rejection),
            d.lastRejection?.let {
                val trust = stringResource(
                    when (it.trustUnreliable) {
                        true -> R.string.debug_sensor_trust_on
                        false -> R.string.debug_sensor_trust_off
                        null -> R.string.debug_sensor_trust_unknown
                    },
                )
                "${pair(it.reason.name, it.atMs)} · $trust"
            } ?: dash,
            "debug_sensor_last_rejection",
        )
        Metric(
            stringResource(R.string.debug_sensor_cycle),
            d.cycle?.let {
                stringResource(R.string.debug_sensor_cycle_value, it.stage.name, relativeAgeLabel(it.startMs))
            } ?: stringResource(R.string.debug_sensor_idle),
            "debug_sensor_cycle",
        )
        Metric(
            stringResource(R.string.debug_sensor_last_cycle),
            d.lastCycle?.let {
                stringResource(
                    R.string.debug_sensor_last_cycle_value,
                    it.result.name,
                    (it.endMs - it.startMs).toInt(),
                    relativeAgeLabel(it.endMs),
                )
            } ?: dash,
            "debug_sensor_last_cycle",
        )
    }
}

@Composable
private fun Metric(label: String, value: String, testTag: String) {
    val gold = MaterialTheme.colorScheme.secondary
    DiagnosticLine(testTag) {
        append("$label: ")
        goldValue(value, gold)
    }
}

private fun animationLabel(steps: Int?, waitMs: Long?): String =
    if (steps != null && waitMs != null) "${steps}×${waitMs}ms" else "—"

/**
 * %AAB_Debug 10-category selector (D-023): global control on Live Debug scene (G2R-F9).
 * Writes directly to DataStore, not via profile/draft.
 */
@Composable
fun DebugLevelSelector(current: Int, onSelect: (Int) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    val debugLabels = stringArrayResource(R.array.debug_labels)
    // Anchor the menu to the button (Box wrapper) — a bare DropdownMenu sibling has no anchor and
    // floats away from its trigger (D-114(b), same fix as the rule-editor profile selector).
    Box {
        OutlinedButton(
            onClick = { expanded = true },
            modifier = Modifier.fillMaxWidth().testTag("debug_selector"),
        ) {
            Text(stringResource(R.string.livedebug_current, debugLabels.getOrElse(current) { debugLabels[0] }))
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            debugLabels.forEachIndexed { level, label ->
                DropdownMenuItem(
                    text = { Text(label) },
                    onClick = { onSelect(level); expanded = false },
                )
            }
        }
    }
}
