package com.tideo.autobrightness.app.runtime

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.content.pm.ServiceInfo
import android.os.Handler
import android.os.Build
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.service.quicksettings.TileService
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.appcompat.app.AppCompatDelegate
import androidx.core.app.ServiceCompat
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.AppModule
import com.tideo.autobrightness.app.control.ControlPrefsStore
import com.tideo.autobrightness.app.storage.controlPrefsDataStore
import com.tideo.autobrightness.app.storage.settingsDataStore
import com.tideo.autobrightness.app.widget.DashboardWidgetProvider
import com.tideo.autobrightness.platform.display.ForceDarkController
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/**
 * Foreground service hosting the real [BrightnessPipelineController] (S9a runtime core).
 *
 * Replaces the toy poll loop: composes the live platform adapters, runs as a `specialUse`
 * foreground service (continuous ambient-light monitoring), surfaces a live lux/target
 * notification with Pause/Resume/Disable/Panic actions, and routes display ON/OFF to the
 * pipeline's reinit/hibernate paths (prof761/task618 and prof753/task585).
 */
class AmbientMonitoringService : Service() {
    // Legitimately-owned scope for the service lifetime, cancelled in onDestroy(); internal for tests (DF-034).
    internal val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
    internal lateinit var controller: BrightnessPipelineController
        private set
    private lateinit var contextEngine: ContextEngine
    private lateinit var displayToggles: DisplayTogglesCoordinator
    private lateinit var panicSensor: com.tideo.autobrightness.platform.sensor.PanicSensorSource
    // Tier cache, refreshed at resume points to avoid per-cycle permission checks (G1-F5).
    private lateinit var privilegeManager: com.tideo.autobrightness.platform.privilege.PrivilegeManager
    private var notificationJob: Job? = null
    private lateinit var highBrightness: HighBrightnessUpdates
    private var highBrightnessJob: Job? = null
    // DC-065: a start command posts the live model; the lock orders it against the updater's posts.
    private val notificationLock = Any()
    private var panicJob: Job? = null
    // DB-009: watches %AAB_PanicPlugged so a toggle change re-evaluates the sensor gate at once.
    private var panicGateJob: Job? = null

    // DB-037: panic runs at most once per instance; never reset — the service is stopping.
    private val panicInFlight = java.util.concurrent.atomic.AtomicBoolean(false)
    // D-157: outbound STATE_CHANGED publisher + cached opt-in flag for onDestroy's final event.
    private var stateEventJob: Job? = null
    // D-157: internal for testing; visible to onDestroy for the final off-state decision.
    @Volatile internal var externalControlEnabled = false
    // D-172: one-shot per instance; kept non-null to prevent re-bind on re-entries.
    private var forceDarkJob: Job? = null
    // DA-030: null-intent START_STICKY gate; generation counter prevents stale reads from starting.
    private var stickyRestartGateJob: Job? = null
    private var stickyRestartGeneration = 0L
    private var destroyed = false
    // DA-030: test seam for sticky-restart read. Production reads the persisted setting.
    internal var stickyRestartEnabledReader: suspend () -> Boolean = {
        applicationContext.settingsDataStore.data.first().serviceEnabled
    }
    internal var runtimeStartCount = 0
        private set
    private var runtimeStarted = false
    private val mainHandler = Handler(Looper.getMainLooper())

    // Rising-edge latch for override alert (G2R-F35).
    private var alertedOverride = false

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_OFF -> onScreenOff()
                Intent.ACTION_SCREEN_ON -> onScreenOn()
            }
        }
    }

    private fun onScreenOff() {
        controller.onScreenOff(); contextEngine.onScreenOff()
    }

    /**
     * Display ON (prof761 reinit): clear context lock, rescan privileges, reinit pipeline.
     */
    private fun onScreenOn() {
        // Re-detect privilege tier on wake so out-of-band grants (ADB/Shizuku) are picked up (G1-F5).
        privilegeManager.refresh()
        controller.onScreenOn()
        scope.launch {
            if (applicationContext.settingsDataStore.data.first().contextOverride) {
                applicationContext.settingsDataStore.updateData { it.copy(contextOverride = false) }
                contextEngine.reevaluate()
                controller.reapply()
            }
            contextEngine.onScreenOn()
        }
    }

    override fun onCreate() {
        super.onCreate()
        refreshNotificationChannels(notificationLanguageContext(this))
        // F75: clear stale override notification from older builds.
        getSystemService(NotificationManager::class.java).cancel(OVERRIDE_NOTIFICATION_ID)

        // AppModule composes the runtime graph; shared instance for suppress-echo (D-034).
        val runtime = AppModule(applicationContext).createRuntime(scope)
        controller = runtime.controller
        contextEngine = runtime.contextEngine
        displayToggles = runtime.displayToggles
        panicSensor = runtime.panicSensor
        privilegeManager = runtime.privilegeManager
        highBrightness = runtime.highBrightness

        registerReceiver(
            screenReceiver,
            IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
            },
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        synchronized(notificationLock) {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                foregroundNotification(controller.state.value, contextEngine.activeContext.value),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        }

        // A real command supersedes a pending OS restart; explicit starters pre-persist serviceEnabled.
        if (intent != null) {
            stickyRestartGeneration++
            stickyRestartGateJob?.cancel()
            stickyRestartGateJob = null
        }

        when (intent?.action) {
            ACTION_PAUSE -> {
                // D-140: PAUSE on fresh instance with no running pipeline → stop instead.
                if (!controller.state.value.serviceOn) return stopNotRunning(startId)
                controller.pause()
            }
            ACTION_RESUME -> {
                // F74: ensureRunning() first so fresh instance can consume the Resume event.
                // Deliberately NOT D-140-gated: Resume's contract is to resurrect.
                ensureRunning()
                controller.resume()
            }
            ACTION_DISCARD_OVERRIDE -> {
                ensureRunning()
                controller.discardOverride()
            }
            ACTION_REAPPLY -> {
                // D-140: REAPPLY on not-running instance must not birth the pipeline.
                if (!controller.state.value.serviceOn) return stopNotRunning(startId)
                // G2-F16: re-run the pipeline; ensure safe delivery if service is up.
                ensureRunning()
                // Refresh effective settings before re-applying (G2R-F11/F12).
                scope.launch {
                    contextEngine.reevaluate()
                    controller.reapply()
                }
            }
            ACTION_RESUME_CONTEXT -> {
                // DA-018: resume context automation; same D-140 not-running gate as REAPPLY.
                if (!controller.state.value.serviceOn) return stopNotRunning(startId)
                ensureRunning()
                // Tasker _ContextResume → evaluate contexts → Set Initial Brightness: a GENUINE
                // evaluate(RESUME), not REAPPLY's republish-only path, so the resolver re-runs and
                // the store stops diverging from the active-profile label.
                scope.launch {
                    contextEngine.resumeContextAutomation()
                    controller.reapply()
                }
            }
            ACTION_CALIBRATE_DISPLAY -> {
                // DD-077: the sweep runs in the pipeline, so a stopped service is not started for it.
                if (!controller.state.value.serviceOn) return stopNotRunning(startId)
                controller.calibrateDisplay()
            }
            ACTION_PANIC -> {
                // task528: full stop (not pausable), restore brightness, tear down service.
                scope.launch { panicAndStop() }
                return START_NOT_STICKY
            }
            ACTION_DISABLE -> {
                scope.launch { disableAndStop() }
                return START_NOT_STICKY
            }
            else -> {
                if (intent != null) {
                    // DB-005: unrecognized action must not start the runtime.
                    if (intent.action != null && intent.action != ACTION_START) {
                        return stopNotRunning(startId)
                    }
                    // DA-030: explicit start keeps synchronous path; every starter pre-persists serviceEnabled.
                    ensureRunning()
                } else {
                    // DA-030: null intent gate; OS restart defers ensureRunning() behind a DataStore read.
                    stickyRestartGateJob?.cancel()
                    val generation = ++stickyRestartGeneration
                    stickyRestartGateJob = scope.launch {
                        val enabled = try {
                            stickyRestartEnabledReader()
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (_: Exception) {
                            // Corrupt store fails closed to avoid stranding an FGS indefinitely.
                            false
                        }
                        // Serialize decision on main thread; generation check authorizes supersession/destruction.
                        mainHandler.post {
                            if (destroyed || stickyRestartGeneration != generation) return@post
                            stickyRestartGateJob = null
                            if (enabled) {
                                ensureRunning()
                            } else {
                                // NOT D-140's disableAndStop(): its serviceEnabled = false would turn a transient
                                // read failure into a write; its reset and widget repaint are moot unstarted.
                                stopNotRunning(startId)
                            }
                        }
                    }
                }
            }
        }
        return START_STICKY
    }

    /**
     * D-140: control intent on not-running service; drop notification and stop NOT_STICKY.
     */
    private fun stopNotRunning(startId: Int): Int {
        // controller.stop() is recovery-safe; clears residues without starting a sensor.
        controller.stop()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf(startId)
        return START_NOT_STICKY
    }

    private fun ensureRunning() {
        // DA-030: runtimeStarted latches; runtimeStartCount must NOT (tests distinguish activations).
        val startAsleep = !runtimeStarted && !getSystemService(PowerManager::class.java).isInteractive
        runtimeStarted = true
        runtimeStartCount++
        LiveRuntimeState.claim(this)
        // Refresh tier cache at resume points so out-of-band grants are reflected (G1-F5).
        privilegeManager.refresh()
        // DE-089: Tasker's prof753 (XML L3) is an event; a screen-off start queues hibernate before any tick.
        if (startAsleep) onScreenOff()
        controller.start()
        contextEngine.start(scope)
        displayToggles.start(scope)
        startPanicDetector()
        startStateEventPublisher()
        startForceDarkReapply()
        if (highBrightnessJob?.isActive != true) highBrightnessJob = highBrightness.start(scope, controller.state)
        if (notificationJob?.isActive == true) return
        val manualOverrideFlow = applicationContext.settingsDataStore.data
            .map { it.contextOverride }
            .distinctUntilChanged()
        notificationJob = scope.launch {
            combine(
                controller.state, highBrightness.readout, contextEngine.activeContext, manualOverrideFlow,
            ) { pipeline, system, ctx, manualOverride ->
                val state = pipeline.copy(systemBrightness = system)
                // Republish for Dashboard/Menu; separate override lock from active context rule (F46).
                LiveRuntimeState.publish(this@AmbientMonitoringService, state, ctx, manualOverride)
                notificationModel(state, ctx)
            }
                .distinctUntilChanged()
                .collect { model ->
                    if (!model.serviceOn) return@collect
                    // F75: override alert reuses NOTIFICATION_ID; pops once then settles back.
                    val rising = model.pausedByOverride && !alertedOverride
                    synchronized(notificationLock) {
                        if (rising) {
                            notifyManualOverride()
                        } else {
                            getSystemService(NotificationManager::class.java)
                                .notify(NOTIFICATION_ID, buildNotification(model))
                        }
                    }
                    // G2R-F63: QS tile live refresh; renders state changes without panel close+reopen.
                    requestTileRefresh()
                    DashboardWidgetProvider.refresh(applicationContext)
                    alertedOverride = model.pausedByOverride
                }
        }
    }

    /**
     * D-172: assert debug.hwui.force_dark once per instance; fire-and-forget, retries on next start.
     */
    private fun startForceDarkReapply() {
        if (forceDarkJob != null) return
        forceDarkJob = scope.launch {
            if (ControlPrefsStore(applicationContext.controlPrefsDataStore).forceDarkEnabled.first()) {
                ForceDarkController.apply(applicationContext, enabled = true)
            }
        }
    }

    /**
     * prof769/task528: collect upside-down + shake gesture and fire panic (G2R-F77).
     */
    private fun startPanicDetector() {
        if (panicJob?.isActive == true) return
        panicJob = scope.launch {
            // DB-011: wait for effective settings; %AAB_PanicPlugged is null until first context eval.
            contextEngine.effectiveFlow.filterNotNull().first()
            panicSensor.events().collect { panicAndStop() }
        }
        startPanicGateWatcher()
    }

    /**
     * DB-009: restart panic collector when %AAB_PanicPlugged changes; re-evaluates gate immediately.
     */
    private fun startPanicGateWatcher() {
        if (panicGateJob?.isActive == true) return
        panicGateJob = scope.launch {
            contextEngine.effectiveFlow
                .map { it?.panicRequiresPlugged ?: false }
                .distinctUntilChanged()
                .drop(1) // the first emission is the state the collector already started under
                .collect {
                    panicJob?.cancelAndJoin()
                    panicJob = scope.launch {
                        panicSensor.events().collect { panicAndStop() }
                    }
                }
        }
    }

    /**
     * D-157 (U5): outbound event.STATE_CHANGED broadcasts; opt-in gated by externalControlEnabled.
     * Running snapshots only (distinct-until-changed); onDestroy emits the authoritative OFF event.
     */
    private fun startStateEventPublisher() {
        if (stateEventJob?.isActive == true) return
        val controlEnabledFlow = ControlPrefsStore(applicationContext.controlPrefsDataStore).externalControlEnabled
        stateEventJob = scope.launch {
            // LiveRuntimeState.activeProfile: profile name (manual or by context rule); shared with Dashboard.
            combine(
                controlEnabledFlow,
                controller.state,
                LiveRuntimeState.activeProfile,
            ) { enabled, state, profile ->
                // Cache opt-in for onDestroy's final off-state.
                externalControlEnabled = enabled
                outboundSnapshot(enabled, state, profile)
            }
                .distinctUntilChanged()
                .collect { snap ->
                    snap?.let { broadcastStateChanged(it.enabled, it.running, it.paused, it.profile) }
                }
        }
    }

    /**
     * D-157 U5: send public ACTION_STATE_CHANGED broadcast; global so third-party receivers pick it up.
     */
    private fun broadcastStateChanged(enabled: Boolean, running: Boolean, paused: Boolean, profile: String?) {
        sendBroadcast(buildStateChangedIntent(enabled, running, paused, profile))
    }

    /**
     * D-157: running snapshot or null if opt-in off or pipeline down; extracted for deterministic testing.
     */
    internal fun outboundSnapshot(enabled: Boolean, state: PipelineState, profile: String?): OutboundState? =
        if (!enabled || !state.serviceOn) {
            null
        } else {
            OutboundState(
                enabled = true,
                running = !state.paused, // actively adjusting = on AND not paused
                paused = state.paused,
                profile = profile,
            )
        }

    /** Extracted for deterministic contract testing. */
    internal fun buildStateChangedIntent(enabled: Boolean, running: Boolean, paused: Boolean, profile: String?): Intent =
        Intent(ACTION_STATE_CHANGED).apply {
            putExtra(EXTRA_ENABLED, enabled)
            putExtra(EXTRA_RUNNING, running)
            putExtra(EXTRA_PAUSED, paused)
            putExtra(EXTRA_PROFILE, profile)
        }

    /** D-157 U5: distinct-until-changed outbound snapshot. */
    internal data class OutboundState(
        val enabled: Boolean,
        val running: Boolean,
        val paused: Boolean,
        val profile: String?,
    )

    /** DB-037 test seam: Robolectric's vibrator shadow records no waveform. Counts BUZZES, not
     *  attempts — incremented only where the vibrator actually accepted the pattern. */
    @Volatile internal var sosCount: Int = 0
        private set

    /** task528 act0: S.O.S. morse pattern (code62 Vibrate Pattern). */
    internal fun vibrateSos() {
        val vibrator = getSystemService(android.os.Vibrator::class.java) ?: return
        runCatching {
            vibrator.vibrate(android.os.VibrationEffect.createWaveform(SOS_MORSE_PATTERN, -1))
            sosCount++
        }
    }

    private suspend fun disableAndStop() {
        controller.stop()
        tearDownDisabled()
    }

    private suspend fun panicAndStop() {
        // DB-037: one panic per instance. Double-tapping notification Reset used to run this twice
        // concurrently — silently before, an audible double buzz once every path confirms.
        if (!panicInFlight.compareAndSet(false, true)) return
        controller.emergencyStop() // restore 255 + drop dimming (task528)
        // DB-037: confirm AFTER the restore, so the buzz cannot outlive a cancelled recovery — every
        // later suspension point is cancellable by a sibling DISABLE. Still far ahead of stopSelf().
        vibrateSos()
        // D-155: return display toggles to DEFAULTS; run before displayToggles.stop().
        displayToggles.panicReset()
        tearDownDisabled()
    }

    private suspend fun tearDownDisabled() {
        applicationContext.settingsDataStore.updateData { it.copy(serviceEnabled = false) }
        LiveRuntimeState.reset()
        DashboardWidgetProvider.refresh(applicationContext)
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        refreshNotificationChannels(notificationLanguageContext(this))
    }

    /**
     * G2R-F35/F75: raise ongoing notification to override channel; pops as heads-up and buzzes once.
     */
    internal fun notifyManualOverride() {
        val languageContext = notificationLanguageContext(this)
        val alert = NotificationCompat.Builder(this, OVERRIDE_CHANNEL_ID)
            .setContentTitle(languageContext.getString(R.string.notif_override_title))
            .setContentText(languageContext.getString(R.string.notif_override_text))
            .setSmallIcon(R.drawable.ic_stat_brightness)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVibrate(longArrayOf(0, 200, 100, 200))
            .addOverrideActions(languageContext)
            .build()
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, alert)
        // G2R-F91: route through shared AabFlash surface (overlay → pill → Toast fallback).
        mainHandler.post {
            AabFlash.show(this, languageContext.getString(R.string.flash_manual_override))
        }
    }

    /** G2R-F63: request QS tile refresh; no-op if not added. */
    private fun requestTileRefresh() {
        runCatching {
            TileService.requestListeningState(
                applicationContext,
                ComponentName(applicationContext, BrightnessTileService::class.java),
            )
        }
    }

    private data class NotificationModel(
        val smoothedLux: Double? = null,
        val shownBrightness: Int? = null,
        val paused: Boolean = false,
        val serviceOn: Boolean = true,
        val activeContext: String? = null,
        val pausedByOverride: Boolean = false,
        val canDiscard: Boolean = false,
        val handedOff: Boolean = false,
        // DD-077: not shown here, but the widget refresh is deduplicated on this model.
        val systemBrightness: Int? = null,
    )

    internal fun foregroundNotification(state: PipelineState, activeContext: String?): Notification =
        buildNotification(if (state.serviceOn) notificationModel(state, activeContext) else NotificationModel())

    private fun notificationModel(state: PipelineState, activeContext: String?) = NotificationModel(
        state.smoothedLux,
        state.shownBrightness,
        state.paused,
        state.serviceOn,
        activeContext,
        state.pausedByOverride,
        state.paused && state.discardableOverride != null,
        state.handedOff,
        state.systemBrightness,
    )

    private fun buildNotification(model: NotificationModel): Notification {
        val languageContext = notificationLanguageContext(this)
        // G1-F1: surface permission issue instead of looking silently broken.
        val canWrite = android.provider.Settings.System.canWrite(this)
        val title = when {
            !canWrite -> languageContext.getString(R.string.notif_title_permission_needed)
            model.paused -> languageContext.getString(R.string.notif_title_paused)
            else -> languageContext.getString(R.string.notif_title_active)
        }
        val text = when {
            !canWrite -> languageContext.getString(R.string.notif_text_grant_write)
            model.paused -> languageContext.getString(R.string.notif_text_paused)
            model.handedOff && model.smoothedLux != null ->
                languageContext.getString(R.string.notif_text_handed_off_lux, model.smoothedLux.toInt())
            model.handedOff -> languageContext.getString(R.string.notif_text_handed_off)
            model.smoothedLux != null && model.shownBrightness != null ->
                languageContext.getString(R.string.notif_text_lux_brightness, model.smoothedLux.toInt(), model.shownBrightness)
            else -> languageContext.getString(R.string.notif_text_monitoring)
        }
        val contextLine = model.activeContext?.let { languageContext.getString(R.string.notif_subtext_context, it) }

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_stat_brightness)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        contextLine?.let { builder.setSubText(it) }

        // F76: NO Pause action (confused users). DD-011: Discard displaces Reset (three actions max).
        if (model.canDiscard) return builder.addOverrideActions(languageContext).build()
        if (model.paused) {
            builder.addAction(0, languageContext.getString(R.string.action_resume), actionIntent(ACTION_RESUME))
        }
        builder.addAction(0, languageContext.getString(R.string.action_reset), actionIntent(ACTION_PANIC))
        builder.addAction(0, languageContext.getString(R.string.action_disable), actionIntent(ACTION_DISABLE))
        return builder.build()
    }

    private fun NotificationCompat.Builder.addOverrideActions(languageContext: Context) = this
        .addAction(0, languageContext.getString(R.string.action_discard), actionIntent(ACTION_DISCARD_OVERRIDE))
        .addAction(0, languageContext.getString(R.string.action_resume), actionIntent(ACTION_RESUME))
        .addAction(0, languageContext.getString(R.string.action_disable), actionIntent(ACTION_DISABLE))

    private fun actionIntent(action: String): PendingIntent {
        // CWE-927: explicit Intent; component + package on separate statements for CodeQL.
        val intent = Intent(this, AmbientMonitoringService::class.java)
        intent.setPackage(packageName)
        intent.action = action
        return PendingIntent.getService(
            this,
            action.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    override fun onDestroy() {
        // D-157 (U5): single authoritative OFF event emitted before scope.cancel() (covers all stop paths).
        if (externalControlEnabled) broadcastStateChanged(enabled = false, running = false, paused = false, profile = null)
        runCatching { unregisterReceiver(screenReceiver) }
        destroyed = true
        stickyRestartGeneration++
        stickyRestartGateJob?.cancel(); stickyRestartGateJob = null
        panicJob?.cancel(); panicJob = null
        panicGateJob?.cancel(); panicGateJob = null
        stateEventJob?.cancel(); stateEventJob = null
        if (runtimeStarted) {
            contextEngine.stop()
            controller.stop()
            // D-151: return toggles to baseline (override must not outlive the runtime).
            displayToggles.stop()
        }
        // S12.9d: watchdog instead of immediate reset (survives FGS recreation within grace window).
        armStalenessWatchdog(LiveRuntimeState.release(this))
        scope.cancel()
        super.onDestroy()
    }

    /**
     * Reset LiveRuntimeState after WATCHDOG_GRACE_MS unless a newer instance claimed it.
     */
    private fun armStalenessWatchdog(generation: Long) {
        mainHandler.postDelayed({
            if (LiveRuntimeState.resetIfUnowned(generation)) DashboardWidgetProvider.refresh(applicationContext)
        }, WATCHDOG_GRACE_MS)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        @Volatile internal var activityLocalesInitialized = false

        internal fun refreshNotificationChannelsForActivity(context: Context) {
            activityLocalesInitialized = true
            refreshNotificationChannels(context)
        }

        internal fun notificationLanguageContext(context: Context): Context {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU || !activityLocalesInitialized) {
                return ContextCompat.getContextForLanguage(context)
            }
            val locales = AppCompatDelegate.getApplicationLocales()
            if (locales.isEmpty) return context
            val configuration = Configuration(context.resources.configuration).apply {
                setLocales(android.os.LocaleList.forLanguageTags(locales.toLanguageTags()))
            }
            return context.createConfigurationContext(configuration)
        }

        private fun refreshNotificationChannels(context: Context) {
            val manager = context.getSystemService(NotificationManager::class.java)
            val ambientName = context.getString(R.string.notif_channel_ambient)
            val ambient = manager.getNotificationChannel(CHANNEL_ID) ?: NotificationChannel(
                CHANNEL_ID, ambientName, NotificationManager.IMPORTANCE_LOW,
            )
            ambient.name = ambientName
            manager.createNotificationChannel(ambient)
            // G2R-F35: separate HIGH-importance vibrating channel for manual-override alert.
            val overrideName = context.getString(R.string.notif_channel_override)
            val alert = manager.getNotificationChannel(OVERRIDE_CHANNEL_ID) ?: NotificationChannel(
                OVERRIDE_CHANNEL_ID, overrideName, NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 200, 100, 200)
            }
            alert.name = overrideName
            manager.createNotificationChannel(alert)
        }

        const val ACTION_START = "com.tideo.autobrightness.runtime.action.START"
        const val ACTION_PAUSE = "com.tideo.autobrightness.runtime.action.PAUSE"
        const val ACTION_RESUME = "com.tideo.autobrightness.runtime.action.RESUME"
        const val ACTION_DISCARD_OVERRIDE = "com.tideo.autobrightness.runtime.action.DISCARD_OVERRIDE"
        const val ACTION_DISABLE = "com.tideo.autobrightness.runtime.action.DISABLE"
        const val ACTION_PANIC = "com.tideo.autobrightness.runtime.action.PANIC"
        const val ACTION_CALIBRATE_DISPLAY = "com.tideo.autobrightness.runtime.action.CALIBRATE_DISPLAY"
        const val ACTION_REAPPLY = "com.tideo.autobrightness.runtime.action.REAPPLY"
        // DA-018: resume context automation (genuine eval, not republish-only).
        const val ACTION_RESUME_CONTEXT = "com.tideo.autobrightness.runtime.action.RESUME_CONTEXT"
        const val EXTRA_REASON = "reason"

        // D-157 (U5): public event.STATE_CHANGED for automation frameworks; event.* namespace.
        const val ACTION_STATE_CHANGED = "com.tideo.autobrightness.event.STATE_CHANGED"
        const val EXTRA_ENABLED = "enabled" // Boolean: the service/pipeline is on
        const val EXTRA_RUNNING = "running" // Boolean: actively adjusting (on AND not paused)
        const val EXTRA_PAUSED = "paused" // Boolean: paused
        const val EXTRA_PROFILE = "profile" // String?: the profile name in force, or absent/null
        private const val CHANNEL_ID = "ambient_monitoring"
        private const val OVERRIDE_CHANNEL_ID = "manual_override"
        private const val NOTIFICATION_ID = 1001
        private const val OVERRIDE_NOTIFICATION_ID = 1002
        // S12.9d: grace for staleness watchdog on system teardown.
        private const val WATCHDOG_GRACE_MS = 5_000L

        // task528 act0 (code62): S.O.S. morse (Tasker arg0 on/off durations in ms, index 0 = delay).
        private val SOS_MORSE_PATTERN = longArrayOf(
            0, 100, 100, 100, 100, 100, // S: dot dot dot
            300, 300, 100, 300, 100, 300, // O: dash dash dash
            300, 100, 100, 10, // S: dot dot dot (trailing)
        )
    }
}
