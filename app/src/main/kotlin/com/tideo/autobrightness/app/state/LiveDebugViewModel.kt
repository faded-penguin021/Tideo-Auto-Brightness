package com.tideo.autobrightness.app.state

import android.app.Application
import android.content.ComponentName
import android.provider.Settings
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.tideo.autobrightness.app.AppModule
import com.tideo.autobrightness.app.runtime.AabFlash
import com.tideo.autobrightness.app.runtime.AabToastAccessibilityService
import com.tideo.autobrightness.app.runtime.AutoBrightnessRuntime
import com.tideo.autobrightness.app.runtime.FlashPrefsStore
import com.tideo.autobrightness.app.runtime.FlashVisibility
import com.tideo.autobrightness.app.runtime.LiveRuntimeState
import com.tideo.autobrightness.app.runtime.PipelineState
import com.tideo.autobrightness.app.runtime.SensorCallbacks
import com.tideo.autobrightness.app.control.ControlPrefsStore
import com.tideo.autobrightness.app.storage.controlPrefsDataStore
import com.tideo.autobrightness.app.storage.flashPrefsDataStore
import com.tideo.autobrightness.app.storage.settingsDataStore
import com.tideo.autobrightness.platform.brightness.AndroidBrightnessSlider
import com.tideo.autobrightness.platform.brightness.BrightnessScalePrefs
import com.tideo.autobrightness.platform.brightness.FinerBrightnessChoice
import com.tideo.autobrightness.platform.brightness.FinerBrightnessPrefs
import com.tideo.autobrightness.platform.experimental.ExperimentalPaths
import com.tideo.autobrightness.platform.experimental.ExperimentalPathsPrefs
import com.tideo.autobrightness.platform.privilege.PrivilegeManager
import com.tideo.autobrightness.platform.privilege.ShizukuHelperStats
import com.tideo.autobrightness.platform.privilege.ShizukuHelperMonitor
import com.tideo.autobrightness.platform.privilege.Tier
import com.tideo.autobrightness.platform.sensor.hasProximitySensor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

data class LiveDebugUiState(
    val pipeline: PipelineState = PipelineState(),
    val sensorCallbacks: SensorCallbacks = SensorCallbacks(),
    val serviceRunning: Boolean = false,
    val activeContext: String? = null,
    val minBrightness: Int = 0,
    val maxBrightness: Int = 255,
    // G2R-F9: global %AAB_Debug category
    val debugLevel: Int = 0,
    // D-116: global %AAB_PanicSensitivity (0..10)
    val panicSensitivity: Int = 8,
    val panicRequiresPlugged: Boolean = false,
    // G2R-F50: the global-flash AccessibilityService's status
    val globalFlash: GlobalFlashStatus = GlobalFlashStatus.OFF,
    val flashVisibility: FlashVisibility = FlashVisibility.EVERYWHERE,
    val nightLight: NightLightDebug = NightLightDebug(),
    val scaleOfferedMaximum: Int? = null,
    val useDeviceScale: Boolean = false,
    val finerBrightness: FinerBrightnessChoice? = null,
    val calibrating: Boolean = false,
    val hasProximitySensor: Boolean = false,
    val proximityEnabled: Boolean = true,
    val shizukuHelper: ShizukuHelperStats = ShizukuHelperStats(),
    val experimental: ExperimentalPaths = ExperimentalPaths(),
)

private data class LocalSwitches(
    val deviceScale: Boolean,
    val calibrating: Boolean,
    val proximity: Boolean,
    val experimental: ExperimentalPaths,
    val finerBrightness: FinerBrightnessChoice,
)

data class NightLightDebug(
    val enabled: Boolean = false,
    val circadian: Boolean = false,
    val temperatureK: Int? = null,
    val rampKelvin: Int? = null,
    val elevated: Boolean = true,
)

private data class LiveDebugSettings(
    val minBrightness: Int,
    val maxBrightness: Int,
    val debugLevel: Int,
    val panicSensitivity: Int,
    val panicRequiresPlugged: Boolean,
    val nightLightEnabled: Boolean,
    val nightLightCircadian: Boolean,
    val nightLightTemperatureK: Int?,
)

/** S12.6b, G2R-F6/F9: drives LiveDebugScreen. Live %AAB_* from LiveRuntimeState; settings from DataStore. */
class LiveDebugViewModel(application: Application) : AndroidViewModel(application) {
    private val app = application

    private val settingsFlow = app.settingsDataStore.data
        .map {
            LiveDebugSettings(
                it.minBrightness, it.maxBrightness, it.debugLevel, it.panicSensitivity, it.panicRequiresPlugged,
                it.nightLightEnabled, it.nightLightCircadianEnabled, it.nightLightTemperature,
            )
        }

    private val privilegeManager: PrivilegeManager = AppModule(application).privilegeManager

    // G2R-F50: the setting is re-read on demand (outside DataStore); the binding is pushed (#161).
    private val a11ySetting = MutableStateFlow(readA11ySetting())
    private val service = ComponentName(app, AabToastAccessibilityService::class.java)
    private val globalToasts = combine(a11ySetting, AabFlash.bound) { setting, bound ->
        globalFlashStatus(setting, service, bound)
    }
    private val flashStore = FlashPrefsStore(app.flashPrefsDataStore)
    private val scalePrefs = BrightnessScalePrefs(app)
    private val useDeviceScale = MutableStateFlow(scalePrefs.useDeviceMaximum)
    private val finerPrefs = FinerBrightnessPrefs(app)
    private val experimentalPrefs = ExperimentalPathsPrefs(app)
    private val experimental = MutableStateFlow(experimentalPrefs.read())
    private val controlPrefs = ControlPrefsStore(app.controlPrefsDataStore)
    private val hasProximity = hasProximitySensor(app)

    val state: StateFlow<LiveDebugUiState> = combine(
        combine(LiveRuntimeState.pipeline, LiveRuntimeState.sensorCallbacks.state, ::Pair),
        combine(LiveRuntimeState.activeContext, LiveRuntimeState.serviceRunning, ::Pair),
        combine(LiveRuntimeState.nightLightRampKelvin, privilegeManager.tierFlow(), ShizukuHelperMonitor.stats, ::Triple),
        settingsFlow,
        combine(
            globalToasts,
            flashStore.visibility,
            combine(
                useDeviceScale, LiveRuntimeState.calibrating, controlPrefs.proximityEnabled, experimental,
                finerPrefs.changes(), ::LocalSwitches,
            ),
            ::Triple,
        ),
    ) { (pipeline, callbacks), (context, running), (rampKelvin, tier, helper), settings,
        (global, visibility, local) ->
        LiveDebugUiState(
            pipeline = pipeline,
            sensorCallbacks = callbacks,
            serviceRunning = running,
            activeContext = context,
            minBrightness = settings.minBrightness,
            maxBrightness = settings.maxBrightness,
            debugLevel = settings.debugLevel,
            panicSensitivity = settings.panicSensitivity,
            panicRequiresPlugged = settings.panicRequiresPlugged,
            globalFlash = global,
            flashVisibility = visibility,
            nightLight = NightLightDebug(
                enabled = settings.nightLightEnabled,
                circadian = settings.nightLightCircadian,
                temperatureK = settings.nightLightTemperatureK,
                rampKelvin = rampKelvin,
                elevated = tier >= Tier.ELEVATED,
            ),
            scaleOfferedMaximum = scalePrefs.offeredMaximum,
            useDeviceScale = local.deviceScale,
            finerBrightness = local.finerBrightness.takeIf {
                offersFinerBrightness(AndroidBrightnessSlider.isAvailable, scalePrefs.offeredMaximum, local.deviceScale)
            },
            calibrating = local.calibrating,
            hasProximitySensor = hasProximity,
            proximityEnabled = local.proximity,
            shizukuHelper = helper,
            experimental = local.experimental,
        )
    }.stateIn(
        viewModelScope,
        SharingStarted.WhileSubscribed(5_000),
        LiveDebugUiState(shizukuHelper = ShizukuHelperMonitor.stats.value, experimental = experimental.value),
    )

    fun setDebugLevel(level: Int) {
        viewModelScope.launch {
            app.settingsDataStore.updateData { it.copy(debugLevel = level) }
            // G2R-F52: instant debug-off/switch; reapply for pipeline pickup
            if (level == 0) AabFlash.cancel()
            if (app.settingsDataStore.data.first().serviceEnabled) AutoBrightnessRuntime.reapply(app)
        }
    }

    /** D-116: persist global %AAB_PanicSensitivity (0..10). Global, never per-profile. */
    fun setPanicSensitivity(value: Int) {
        viewModelScope.launch {
            app.settingsDataStore.updateData { it.copy(panicSensitivity = value.coerceIn(0, 10)) }
        }
    }

    /** DB-009: %AAB_PanicPlugged (#110). Global pref (safety hatch must not vary by context). */
    fun setPanicRequiresPlugged(value: Boolean) {
        viewModelScope.launch {
            app.settingsDataStore.updateData { it.copy(panicRequiresPlugged = value) }
        }
    }

    fun setFlashVisibility(value: FlashVisibility) {
        viewModelScope.launch { flashStore.setVisibility(value) }
    }

    fun setUseDeviceScale(value: Boolean) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { scalePrefs.useDeviceMaximum = value }
            useDeviceScale.value = value
            if (app.settingsDataStore.data.first().serviceEnabled) AutoBrightnessRuntime.reapply(app)
        }
    }

    fun setFinerBrightness(enabled: Boolean) {
        finerPrefs.enabled = enabled
    }

    fun setProximityEnabled(value: Boolean) {
        viewModelScope.launch { controlPrefs.setProximityEnabled(value) }
    }

    fun setExperimentalPaths(enabled: Boolean) {
        experimental.value = experimentalPrefs.choose(enabled)
    }

    suspend fun experimentalReport(): String = withContext(Dispatchers.IO) {
        privilegeManager.refresh()
        ExperimentalReport.collect(app, privilegeManager, experimentalPrefs.read()).render()
    }

    fun refreshGlobalToastStatus() {
        a11ySetting.value = readA11ySetting()
    }

    fun refreshTier() = privilegeManager.refresh()

    private fun readA11ySetting(): String? =
        Settings.Secure.getString(app.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
}

internal fun offersFinerBrightness(hasCall: Boolean, offeredMaximum: Int?, useDeviceScale: Boolean): Boolean =
    hasCall && (offeredMaximum == null || !useDeviceScale)

enum class GlobalFlashStatus { ON, LISTED_NOT_RUNNING, OFF }

// #161: Settings may list the service in short or long form, so compare components, not strings.
internal fun globalFlashStatus(setting: String?, service: ComponentName, bound: Boolean): GlobalFlashStatus {
    val listed = setting.orEmpty().split(':').any { ComponentName.unflattenFromString(it.trim()) == service }
    return when {
        !listed -> GlobalFlashStatus.OFF
        bound -> GlobalFlashStatus.ON
        else -> GlobalFlashStatus.LISTED_NOT_RUNNING
    }
}
