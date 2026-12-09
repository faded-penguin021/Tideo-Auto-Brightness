package com.tideo.autobrightness.app

import android.content.Context
import android.os.Build
import android.os.PowerManager
import com.tideo.autobrightness.app.control.ControlPrefsStore
import com.tideo.autobrightness.app.runtime.AndroidContextSignalSource
import com.tideo.autobrightness.app.runtime.AppProfileCatalog
import com.tideo.autobrightness.app.runtime.BrightnessPipelineController
import com.tideo.autobrightness.app.runtime.ContextEngine
import com.tideo.autobrightness.app.runtime.ControllerHookHolder
import com.tideo.autobrightness.app.runtime.LiveRuntimeState
import com.tideo.autobrightness.app.runtime.DebugSink
import com.tideo.autobrightness.app.runtime.DisplayTogglesCoordinator
import com.tideo.autobrightness.app.runtime.HighBrightnessUpdates
import com.tideo.autobrightness.app.runtime.StoredDisplayCalibrationSink
import com.tideo.autobrightness.app.runtime.NightLightTemperatureRoute
import com.tideo.autobrightness.app.runtime.OverridePointSink
import com.tideo.autobrightness.app.runtime.SuperDimmingCoordinator
import com.tideo.autobrightness.app.runtime.SwitchedProximitySource
import com.tideo.autobrightness.app.runtime.ToastContextLoadSink
import com.tideo.autobrightness.app.runtime.ToastDebugSink
import com.tideo.autobrightness.app.runtime.ToastHandoffSink
import com.tideo.autobrightness.app.runtime.CircadianScaleRefresh
import com.tideo.autobrightness.app.runtime.CircadianWindowProvider
import com.tideo.autobrightness.app.runtime.liveDynamicScale
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.settings.ContextRuleStore
import com.tideo.autobrightness.app.settings.DataStoreContextBaselineStore
import com.tideo.autobrightness.app.settings.DisplayCalibrationStore
import com.tideo.autobrightness.app.settings.ExperimentPrefsStore
import com.tideo.autobrightness.app.settings.NightLightAnchorStore
import com.tideo.autobrightness.app.settings.NightLightVerdictStore
import com.tideo.autobrightness.app.settings.OverridePointStore
import com.tideo.autobrightness.app.settings.UserProfileStore
import com.tideo.autobrightness.app.storage.contextBaselineDataStore
import com.tideo.autobrightness.app.storage.controlPrefsDataStore
import com.tideo.autobrightness.app.storage.contextRulesDataStore
import com.tideo.autobrightness.app.storage.displayPrefsDataStore
import com.tideo.autobrightness.app.storage.experimentPrefsDataStore
import com.tideo.autobrightness.app.storage.overridePointsDataStore
import com.tideo.autobrightness.app.storage.settingsDataStore
import com.tideo.autobrightness.app.storage.userProfilesDataStore
import com.tideo.autobrightness.domain.circadian.NightLightTemperatureRamp
import com.tideo.autobrightness.domain.wizard.OverridePoint
import com.tideo.autobrightness.platform.brightness.AndroidScreenBrightnessController
import com.tideo.autobrightness.platform.brightness.AndroidSecureDimmingController
import com.tideo.autobrightness.platform.brightness.BrightnessScalePrefs
import com.tideo.autobrightness.platform.brightness.DumpsysDisplayBrightnessReader
import com.tideo.autobrightness.platform.context.AndroidLocationReader
import com.tideo.autobrightness.platform.context.GeoIpLocationClient
import com.tideo.autobrightness.platform.display.AndroidNightDisplayServiceBridge
import com.tideo.autobrightness.platform.display.AndroidSecureDisplayController
import com.tideo.autobrightness.platform.display.SecureDisplayController
import com.tideo.autobrightness.platform.observe.AndroidBrightnessObserver
import com.tideo.autobrightness.platform.privilege.AndroidPrivilegeManager
import com.tideo.autobrightness.platform.privilege.PrivilegeManager
import com.tideo.autobrightness.platform.sensor.AndroidLightSensorSource
import com.tideo.autobrightness.platform.sensor.AndroidPanicSensorSource
import com.tideo.autobrightness.platform.sensor.AndroidProximitySensorSource
import com.tideo.autobrightness.platform.sensor.PanicSensorSource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first

/** Manual DI composition root for the runtime graph. */
class AppModule(context: Context) {
    private val appContext = context.applicationContext

    val privilegeManager: PrivilegeManager = AndroidPrivilegeManager(appContext)

    val contextRuleStore: ContextRuleStore = ContextRuleStore(appContext.contextRulesDataStore)
    // Recorded override points (G2R-F13/F14).
    val overridePointStore: OverridePointStore = OverridePointStore(appContext.overridePointsDataStore)
    val userProfileStore: UserProfileStore = UserProfileStore(appContext.userProfilesDataStore)
    val nightLightAnchorStore: NightLightAnchorStore = NightLightAnchorStore(appContext.displayPrefsDataStore)
    val nightLightVerdictStore: NightLightVerdictStore =
        NightLightVerdictStore(appContext.displayPrefsDataStore, Build.FINGERPRINT)
    val displayCalibrationStore: DisplayCalibrationStore =
        DisplayCalibrationStore(appContext.displayPrefsDataStore, Build.FINGERPRINT)

    fun nightLightTemperatureRoute(display: SecureDisplayController) = NightLightTemperatureRoute(
        display = display,
        bridge = AndroidNightDisplayServiceBridge(appContext),
        isNotHonoured = nightLightVerdictStore::isNotHonoured,
        markNotHonoured = nightLightVerdictStore::markNotHonoured,
    )

    fun createRuntime(scope: CoroutineScope): RuntimeGraph {
        val brightness = AndroidScreenBrightnessController(appContext, BrightnessScalePrefs(appContext)::settingsApiMax)
        val debugSink: DebugSink = ToastDebugSink(appContext)
        val handoffFlash = ToastHandoffSink(appContext)
        val displayReader = DumpsysDisplayBrightnessReader(appContext)
        // Late-bound hook (engine constructed before controller).
        val controllerHook = ControllerHookHolder()
        val contextEngine = ContextEngine(
            rulesProvider = { contextRuleStore.rules() },
            rulesFlow = contextRuleStore.rulesFlow(),
            settingsProvider = { appContext.settingsDataStore.data.first() },
            // D-170: context load writes through to live settings store; baseline snapshotted and restored.
            settingsWriter = { transform -> appContext.settingsDataStore.updateData(transform) },
            baselineStore = DataStoreContextBaselineStore(appContext.contextBaselineDataStore),
            profileCatalog = AppProfileCatalog(userProfileStore),
            signalSource = AndroidContextSignalSource(appContext),
            onProfileChanged = { controllerHook.fire() },
            debugSink = debugSink,
            contextLoadSink = ToastContextLoadSink(appContext),
        )

        val experimentPrefs = ExperimentPrefsStore(appContext.experimentPrefsDataStore)
        val geoIpClient = GeoIpLocationClient()
        // F73: real solar ramp windows. D-103: cache location for cold-start reuse. D-121: geo-IP fallback.
        val circadianWindows = CircadianWindowProvider(
            scope = scope,
            overrideFlow = experimentPrefs.dateLocation,
            location = AndroidLocationReader(appContext),
            geoIpFallback = { if (experimentPrefs.geoIpEnabled.first()) geoIpClient.resolve() else null },
            storedLocation = experimentPrefs.cachedSunLocation,
            persistLocation = { lat, lon, day -> experimentPrefs.writeCachedSunLocation(lat, lon, day) },
            storedAttemptDay = experimentPrefs.geoIpAttemptDay,
            persistGeoIpAttemptDay = { day -> experimentPrefs.writeGeoIpAttemptDay(day) },
        )

        // DE-044: the coordinator publishes into the controller that owns the state, built after it.
        lateinit var controller: BrightnessPipelineController
        controller = BrightnessPipelineController(
            lightSensor = AndroidLightSensorSource(appContext),
            brightness = brightness,
            brightnessObserver = AndroidBrightnessObserver(appContext, brightness),
            settingsProvider = { contextEngine.effectiveSettings() },
            scope = scope,
            circadianWindowsProvider = circadianWindows::current,
            dimming = SuperDimmingCoordinator(
                secureDimming = AndroidSecureDimmingController(appContext, privilegeManager),
                // DB-012: coordinator re-detects tier when dimming and caches expired (rate-limited).
                tierProvider = { privilegeManager.currentTier() },
                refreshTier = { privilegeManager.refresh() },
                debugSink = debugSink,
                readout = { controller.publishDimming(it) },
            ),
            debugSink = debugSink,
            // G2R-F13: persist captured override points.
            overrideSink = object : OverridePointSink {
                override suspend fun record(lux: Double, brightness: Double) = overridePointStore.record(lux, brightness)
                override suspend fun discard(lux: Double, brightness: Double) =
                    overridePointStore.delete(OverridePoint(lux = lux, brightness = brightness))
            },
            // prof759/task545: ×0.1 smoothing damp; DE-072: device-local switch; DE-076: a flip reapplies.
            proximitySource = SwitchedProximitySource(
                AndroidProximitySensorSource(appContext),
                ControlPrefsStore(appContext.controlPrefsDataStore).proximityEnabled,
            ) { controller.reapply() },
            callbackLog = LiveRuntimeState.sensorCallbacks,
            scaleRefreshPeriodMs = CircadianScaleRefresh.PERIOD_MS,
            handoffSink = handoffFlash,
            displayReader = displayReader,
            calibrationSink = StoredDisplayCalibrationSink(displayCalibrationStore::write, handoffFlash),
            batterySaver = { appContext.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true },
        )
        controllerHook.hook = controller
        // D-110: recompute when circadian location resolves late.
        circadianWindows.onWindowsRefreshed = { controller.reapply() }

        // D-116: prof769/task528 panic (D-116); DB-009/DB-011: plugged detection.
        val panicSensor = AndroidPanicSensorSource(
            context = appContext,
            sensitivity = { (contextEngine.effectiveSnapshot ?: AabSettings()).panicSensitivity },
            isNear = { controller.state.value.proximityNear },
            requiresPlugged = { contextEngine.effectiveSnapshot?.panicRequiresPlugged },
        )

        // D-151: display-toggle profile fields applied on profile change.
        val secureDisplay = AndroidSecureDisplayController(appContext, privilegeManager)
        val displayToggles = DisplayTogglesCoordinator(
            effectiveFlow = contextEngine.effectiveFlow,
            baselineFlow = appContext.settingsDataStore.data,
            display = secureDisplay,
            tierProvider = { privilegeManager.currentTier() },
            // D-154: circadian-ramp Kelvin with real solar windows or TimeContext defaults (F73).
            circadianTemperature = { s, nightKelvin ->
                val w = circadianWindows.current(s.scaleTransitionFactor.toDouble())
                NightLightTemperatureRamp.temperature(
                    modifier = liveDynamicScale(System.currentTimeMillis(), w, s).modifier,
                    nightKelvin = nightKelvin,
                    dayKelvin = secureDisplay.nightLightRange(s.extendedNightLightEnabled).max,
                )
            },
            readAnchor = nightLightAnchorStore::read,
            writeAnchor = { kelvin ->
                if (kelvin != null) nightLightAnchorStore.write(kelvin) else nightLightAnchorStore.clear()
            },
            readPrior = nightLightAnchorStore::readPrior,
            writePrior = nightLightAnchorStore::writePrior,
            publishRampKelvin = LiveRuntimeState::setNightLightRampKelvin,
            temperatureRoute = nightLightTemperatureRoute(secureDisplay),
        )

        val highBrightness = HighBrightnessUpdates(
            reader = displayReader,
            calibration = displayCalibrationStore::current,
            settingBrightness = { runCatching { brightness.read() }.getOrNull() },
            sink = handoffFlash,
        )

        return RuntimeGraph(controller, contextEngine, panicSensor, privilegeManager, displayToggles, highBrightness)
    }
}

/** Composed runtime: pipeline + context engine + panic source. */
class RuntimeGraph(
    val controller: BrightnessPipelineController,
    val contextEngine: ContextEngine,
    val panicSensor: PanicSensorSource,
    val privilegeManager: PrivilegeManager,
    // D-151: display-toggle profile fields.
    val displayToggles: DisplayTogglesCoordinator,
    val highBrightness: HighBrightnessUpdates,
) {
    val activeContext: StateFlow<String?> = contextEngine.activeContext
}
