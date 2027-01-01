package com.tideo.autobrightness.platform.brightness

import android.content.ContentResolver
import android.content.Context
import android.os.SystemClock
import android.provider.Settings

// DC-002: WRITTEN_UNACKNOWLEDGED is not a failure, and DENIED is not REFUSED.
enum class WriteStatus { ACKNOWLEDGED, WRITTEN_UNACKNOWLEDGED, REFUSED, DENIED }

/** One write and what the provider stored; `acknowledged*` non-null only when ACKNOWLEDGED (DC-002). */
data class BrightnessWriteResult(
    val requestedDomain: Int,
    val requestedSettingValue: Int,
    val readBackSettingValue: Int?,
    val acknowledgedDomain: Int?,
    val settingsApiMax: Int,
    val status: WriteStatus,
    val exactLevel: Double? = null,
)

// Tasker: task696/698 write Settings.System.SCREEN_BRIGHTNESS; task554 reads it back.
// Domain 0–255 (Tasker parity); the setting is 0–255 unless the user picks the device's config scale (DE-023, DE-065).
interface ScreenBrightnessController {
    fun read(): Int
    fun write(level: Int): BrightnessWriteResult
    fun beginCycle() = Unit
    fun readExact(): Double = read().toDouble()
    fun writeExact(level: Double): BrightnessWriteResult = write(Math.round(level).toInt())
    fun writeWhole(level: Int): BrightnessWriteResult = write(level)
    fun writeForPanic(level: Int): BrightnessWriteResult = write(level)
    val writesFractions: Boolean get() = false
    val rewriteDue: Boolean get() = false
    fun isOwnChange(settledLevel: Int): Boolean = false
    fun forceManualMode(): Boolean
    fun handOffToSystem(): Boolean
    fun reclaimFromSystem(): Boolean
    fun reconcileHandoff(): Boolean
    fun restoreMode()
    fun isManualMode(): Boolean
    /** True if the raw value is the last write's (task567) or, after a fraction, too close to be the user's (DF-065). */
    fun isSelfWrite(rawDeviceValue: Int): Boolean
    fun clearSelfWriteMarker()

    companion object {
        const val LATE_SYNC_MS = 250L
    }
}

class AndroidScreenBrightnessController(
    private val context: Context,
    private val settingsApiMax: () -> Int = { BrightnessScalePrefs.STANDARD_MAX },
    // Test seam (DC-002): Robolectric stores what it is given; normalization/refusal/read-back failure need one.
    private val rawWrite: ((Int) -> Boolean)? = null,
    private val rawRead: (() -> Int?)? = null,
    private val rawModeWrite: ((Int) -> Boolean)? = null,
    finerPrefs: FinerBrightnessPrefs = FinerBrightnessPrefs(context),
    slider: BrightnessSlider? = AndroidBrightnessSlider.of(context),
    clock: () -> Long = SystemClock::elapsedRealtime,
) : ScreenBrightnessController {
    private val resolver: ContentResolver get() = context.contentResolver
    private val finer = FinerBrightnessWriter(finerPrefs, slider, clock)

    // D-134, DD-073: saved mode and hand-off marker survive process death; commit(), never apply().
    private val prefs by lazy { context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE) }

    private fun savedMode(): Int? =
        prefs.getInt(KEY_SAVED_MODE, -1).takeIf { it >= 0 }

    private fun handedOff(): Boolean = prefs.getBoolean(KEY_HANDED_OFF, false)

    private fun clearHandedOff() = prefs.edit().remove(KEY_HANDED_OFF).commit()

    private fun currentMode(): Int = Settings.System.getInt(
        resolver, Settings.System.SCREEN_BRIGHTNESS_MODE, Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL,
    )

    private fun writeMode(mode: Int): Boolean =
        rawModeWrite?.invoke(mode) ?: Settings.System.putInt(resolver, Settings.System.SCREEN_BRIGHTNESS_MODE, mode)

    @Volatile
    private var lastSelfWriteDevice: Int? = null

    // DC-002: an async provider echoes the REQUESTED raw after the read-back recorded the old one.
    @Volatile
    private var lastRequestedDevice: Int? = null

    @Volatile
    private var selfWriteInProgress: Boolean = false

    private fun toDevice(domainLevel: Int, max: Int): Int {
        val clamped = domainLevel.coerceIn(0, 255)
        return if (max == 255) clamped else Math.round(clamped / 255.0 * max).toInt()
    }

    private fun toDomain(deviceLevel: Int, max: Int): Int {
        val clamped = deviceLevel.coerceIn(0, max)
        return if (max == 255) clamped else Math.round(clamped.toDouble() / max * 255.0).toInt()
    }

    private fun writeRaw(raw: Int): Boolean =
        rawWrite?.invoke(raw) ?: Settings.System.putInt(resolver, Settings.System.SCREEN_BRIGHTNESS, raw)

    // DC-002: never read()'s 128 default — a default must not read as acknowledged. Limits: DC-003.
    private fun readRawOrNull(): Int? = runCatching {
        val seam = rawRead
        if (seam != null) seam()
        else Settings.System.getInt(resolver, Settings.System.SCREEN_BRIGHTNESS, -1).takeIf { it >= 0 }
    }.getOrNull()

    override fun read(): Int {
        val raw = Settings.System.getInt(resolver, Settings.System.SCREEN_BRIGHTNESS, 128)
        return toDomain(raw, settingsApiMax())
    }

    override val rewriteDue: Boolean get() = finer.rewriteDue

    override val writesFractions: Boolean get() = finer.writesFractions

    override fun isOwnChange(settledLevel: Int): Boolean = finer.isOwnChange(settledLevel)

    @Synchronized
    override fun beginCycle() = finer.beginCycle(settingsApiMax(), ::readRawOrNull)

    @Synchronized
    override fun readExact(): Double = finer.level(read(), settingsApiMax())

    override fun write(level: Int): BrightnessWriteResult = writeExact(level.toDouble())

    // DC-002: @Synchronized so the marker pair and the flag cannot interleave. Uncontended today.
    @Synchronized
    override fun writeExact(level: Double): BrightnessWriteResult =
        writeFraction(level.coerceIn(0.0, 255.0)) ?: writeWhole(Math.round(level).toInt())

    private fun writeFraction(level: Double): BrightnessWriteResult? {
        val max = settingsApiMax()
        selfWriteInProgress = true
        try {
            val kept = finer.write(level, max) ?: return null
            val requested = Math.round(level).toInt()
            lastSelfWriteDevice = kept.wholeLevel
            lastRequestedDevice = kept.wholeLevel
            return BrightnessWriteResult(
                requestedDomain = requested,
                requestedSettingValue = requested,
                readBackSettingValue = null,
                acknowledgedDomain = kept.wholeLevel,
                settingsApiMax = max,
                status = WriteStatus.ACKNOWLEDGED,
                exactLevel = level,
            )
        } finally {
            selfWriteInProgress = false
        }
    }

    @Synchronized
    override fun writeWhole(level: Int): BrightnessWriteResult {
        val max = settingsApiMax()
        val before = if (finer.isInUse(max)) readRawOrNull() else null
        return writeSetting(level, max).also { finer.onWholeWrite(it, before) }
    }

    @Synchronized
    override fun writeForPanic(level: Int): BrightnessWriteResult {
        if (finer.fractionIsLast) finer.sendFullBrightness()
        return writeWhole(level)
    }

    private fun writeSetting(level: Int, max: Int): BrightnessWriteResult {
        val requestedDomain = level.coerceIn(0, 255)
        val requestedSettingValue = toDevice(level, max)
        val previous = lastSelfWriteDevice
        val previousRequested = lastRequestedDevice
        // DC-002: arm BEFORE putInt — the echo can be dispatched before the marker would exist.
        selfWriteInProgress = true
        lastSelfWriteDevice = requestedSettingValue
        lastRequestedDevice = requestedSettingValue
        var keepMarker = false
        try {
            if (!writeRaw(requestedSettingValue)) return unlanded(requestedDomain, requestedSettingValue, max, WriteStatus.REFUSED)
            val readBackSettingValue = readRawOrNull() ?: run {
                // DC-002: keep the requested raw — it is the likeliest thing on screen.
                keepMarker = true
                return unlanded(requestedDomain, requestedSettingValue, max, WriteStatus.WRITTEN_UNACKNOWLEDGED)
            }
            lastSelfWriteDevice = readBackSettingValue
            keepMarker = true
            return BrightnessWriteResult(
                requestedDomain = requestedDomain,
                requestedSettingValue = requestedSettingValue,
                readBackSettingValue = readBackSettingValue,
                acknowledgedDomain = toDomain(readBackSettingValue, max),
                settingsApiMax = max,
                status = WriteStatus.ACKNOWLEDGED,
            )
        } catch (_: SecurityException) {
            return unlanded(requestedDomain, requestedSettingValue, max, WriteStatus.DENIED)
        } finally {
            if (!keepMarker) {
                lastSelfWriteDevice = previous
                lastRequestedDevice = previousRequested
            }
            selfWriteInProgress = false
        }
    }

    private fun unlanded(requestedDomain: Int, requestedSettingValue: Int, max: Int, status: WriteStatus) =
        BrightnessWriteResult(requestedDomain, requestedSettingValue, null, null, max, status)

    override fun forceManualMode(): Boolean =
        runCatching {
            val current = currentMode()
            // MANUAL may be our residue; any non-MANUAL mode is the user's unless handed off (DD-073).
            if (!handedOff() && (current != Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL || savedMode() == null)) {
                prefs.edit().putInt(KEY_SAVED_MODE, current).commit()
            }
            writeMode(Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL).also { landed ->
                if (landed && handedOff()) clearHandedOff()
            }
        }.getOrElse { if (it is SecurityException) false else throw it }

    override fun handOffToSystem(): Boolean {
        synchronized(this) { finer.forgetLastWrite() }
        val alreadyHandedOff = handedOff()
        if (!alreadyHandedOff) {
            val current = currentMode()
            val saved = savedMode()
            val original = if (current != Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL || saved == null) current else saved
            // DD-073: one commit before AUTOMATIC exists; a failed commit() has still changed memory.
            val persisted = prefs.edit()
                .putInt(KEY_SAVED_MODE, original)
                .putBoolean(KEY_HANDED_OFF, true)
                .commit()
            if (!persisted) { clearHandedOff(); return false }
        }
        var landed = false
        try {
            landed = runCatching { writeMode(Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC) }
                .getOrElse { if (it is SecurityException) false else throw it }
        } finally {
            if (!landed && !alreadyHandedOff) clearHandedOff()
        }
        return landed
    }

    override fun reclaimFromSystem(): Boolean {
        val landed = runCatching { writeMode(Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL) }
            .getOrElse { if (it is SecurityException) false else throw it }
        if (landed) clearHandedOff()
        return landed
    }

    override fun reconcileHandoff(): Boolean {
        if (!handedOff()) return false
        val mode = runCatching {
            Settings.System.getInt(resolver, Settings.System.SCREEN_BRIGHTNESS_MODE)
        }.getOrNull() ?: return false
        if (mode == Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC) return true
        clearHandedOff()
        return false
    }

    override fun isManualMode(): Boolean = runCatching {
        Settings.System.getInt(
            resolver, Settings.System.SCREEN_BRIGHTNESS_MODE,
            Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL,
        ) == Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL
    }.getOrDefault(true)

    override fun restoreMode() {
        val landed = savedMode()?.let {
            runCatching { writeMode(it) }.getOrElse { e -> if (e is SecurityException) false else throw e }
        } ?: true
        if (!landed && handedOff()) return
        prefs.edit().remove(KEY_SAVED_MODE).remove(KEY_HANDED_OFF).commit()
    }

    override fun isSelfWrite(rawDeviceValue: Int): Boolean = selfWriteInProgress ||
        rawDeviceValue == lastSelfWriteDevice || rawDeviceValue == lastRequestedDevice || finer.isOwnChange(rawDeviceValue)

    @Synchronized
    override fun clearSelfWriteMarker() {
        finer.forgetLastWrite()
        lastSelfWriteDevice = null
        lastRequestedDevice = null
    }

    companion object {
        internal const val PREFS_NAME = "screen_brightness_controller"
        internal const val KEY_SAVED_MODE = "saved_brightness_mode"
        internal const val KEY_HANDED_OFF = "handed_off"
    }
}
