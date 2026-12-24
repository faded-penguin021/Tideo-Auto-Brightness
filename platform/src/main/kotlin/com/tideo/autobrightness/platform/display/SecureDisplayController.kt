package com.tideo.autobrightness.platform.display

import android.content.ContentResolver
import android.content.Context
import android.os.BatteryManager
import android.os.Build
import android.provider.Settings
import com.tideo.autobrightness.platform.privilege.PrivilegeManager
import com.tideo.autobrightness.platform.privilege.Tier

/** Privileged Display Control (D-149, reworked into profile fields by D-151/D-152): read/write AOSP
 *  display toggles via WRITE_SECURE_SETTINGS. Extra Dim keys (D-048, D-144) owned elsewhere. Writes
 *  ELEVATED-gated; a write that throws or is refused fails (DE-054). */
interface SecureDisplayController {
    val nightLightAvailable: Boolean
    fun readNightLight(): Boolean
    fun setNightLight(on: Boolean): Result<Unit>

    /** Night Light intensity Kelvin; null = device default. Lower = warmer. */
    fun readNightLightTemperature(): Int?
    fun setNightLightTemperature(kelvin: Int): Result<Unit>

    fun readNightLightAutoMode(): NightLightAutoMode

    fun readDaltonizer(): DaltonizerMode?
    fun setDaltonizer(mode: DaltonizerMode): Result<Unit>

    fun readInversion(): Boolean
    fun setInversion(on: Boolean): Result<Unit>

    val alwaysOnDisplayAvailable: Boolean
    fun readAlwaysOnDisplay(): Boolean
    fun setAlwaysOnDisplay(on: Boolean): Result<Unit>

    /** null when the device holds a charger set this app did not write (DB-077). */
    fun readStayAwakePlugged(): Boolean?
    fun setStayAwakePlugged(on: Boolean): Result<Unit>

    /** Experimental direct HDR-format Settings control on Android 14+. */
    val hdrForceSdrAvailable: Boolean
    /** DB-045: null when unavailable or the stored HDR preference is not Boolean-representable. */
    fun readHdrForceSdr(): Boolean?
    fun setHdrForceSdr(on: Boolean): Result<Unit>
    val hdrAppliesLive: Boolean get() = false

    val nightLightRange: NightLightKelvinRange get() = NightLightKelvinRange.AOSP

    fun nightLightRange(extended: Boolean): NightLightKelvinRange = nightLightRange.withExtended(extended)

    companion object {
        /** AOSP's example config (D-149), the device's fallback (DD-045); AAB's extended band is the rail (DD-046). */
        const val NIGHT_LIGHT_MIN_K = 2596
        const val NIGHT_LIGHT_MAX_K = 4082
        const val NIGHT_LIGHT_DEFAULT_K = 2850
        const val NIGHT_LIGHT_EXTENDED_MIN_K = 686
        const val NIGHT_LIGHT_EXTENDED_MAX_K = 7308
        val NIGHT_LIGHT_RAIL_K = NIGHT_LIGHT_EXTENDED_MIN_K..NIGHT_LIGHT_EXTENDED_MAX_K
    }
}

data class NightLightKelvinRange(val min: Int, val max: Int, val default: Int) {
    fun clamp(kelvin: Int): Int = kelvin.coerceIn(min, max)

    fun withExtended(extended: Boolean): NightLightKelvinRange = if (extended) {
        NightLightKelvinRange(
            SecureDisplayController.NIGHT_LIGHT_EXTENDED_MIN_K,
            SecureDisplayController.NIGHT_LIGHT_EXTENDED_MAX_K,
            default,
        )
    } else {
        this
    }

    companion object {
        val AOSP = NightLightKelvinRange(
            SecureDisplayController.NIGHT_LIGHT_MIN_K,
            SecureDisplayController.NIGHT_LIGHT_MAX_K,
            SecureDisplayController.NIGHT_LIGHT_DEFAULT_K,
        )
    }
}

enum class NightLightAutoMode(val value: Int) {
    MANUAL(0), CUSTOM_SCHEDULE(1), TWILIGHT(2);

    companion object {
        fun fromValue(value: Int): NightLightAutoMode =
            entries.firstOrNull { it.value == value } ?: MANUAL
    }
}

/** Daltonizer modes (0=grayscale, 11/12/13=protanomaly/deuteranomaly/tritanomaly). OFF = disabled. */
enum class DaltonizerMode(val value: Int) {
    OFF(-1), GRAYSCALE(0), PROTANOMALY(11), DEUTERANOMALY(12), TRITANOMALY(13);

    companion object {
        /** null for OEM extras; callers decide fallback. */
        fun fromValue(value: Int): DaltonizerMode? = entries.firstOrNull { it.value == value }
    }
}

class AndroidSecureDisplayController(
    private val context: Context,
    private val privilegeManager: PrivilegeManager,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
    override val nightLightAvailable: Boolean = context.frameworkDisplayCapabilities().nightLightAvailable,
    override val alwaysOnDisplayAvailable: Boolean = context.frameworkDisplayCapabilities().alwaysOnDisplayAvailable,
    override val nightLightRange: NightLightKelvinRange = context.frameworkDisplayCapabilities().nightLightRange,
    private val settingsWrite: ((key: String, value: String) -> Boolean)? = null,
    private val hdrLive: HdrLivePath = ShizukuHdrLivePath(context),
) : SecureDisplayController {
    // DB-041: backing rows do not establish display-feature support or a live service update path.
    private val resolver: ContentResolver get() = context.contentResolver

    private inline fun elevatedWrite(crossinline write: () -> Unit): Result<Unit> {
        if (privilegeManager.currentTier() < Tier.ELEVATED) {
            return Result.failure(SecurityException("WRITE_SECURE_SETTINGS not granted"))
        }
        return runCatching { write() }
    }

    private fun written(key: String, landed: Boolean) = check(landed) { "$key not written" }

    private fun putSecure(key: String, value: Int) =
        written(key, settingsWrite?.invoke(key, value.toString()) ?: Settings.Secure.putInt(resolver, key, value))

    private fun putGlobal(key: String, value: Int) =
        written(key, settingsWrite?.invoke(key, value.toString()) ?: Settings.Global.putInt(resolver, key, value))

    private fun putGlobal(key: String, value: String) =
        written(key, settingsWrite?.invoke(key, value) ?: Settings.Global.putString(resolver, key, value))

    override fun readNightLight(): Boolean = nightLightAvailable &&
        Settings.Secure.getInt(resolver, KEY_NIGHT_DISPLAY_ACTIVATED, 0) == 1

    override fun setNightLight(on: Boolean): Result<Unit> = capabilityWrite(nightLightAvailable) {
        putSecure(KEY_NIGHT_DISPLAY_ACTIVATED, if (on) 1 else 0)
    }

    override fun readNightLightTemperature(): Int? {
        if (!nightLightAvailable) return null
        val kelvin = Settings.Secure.getInt(resolver, KEY_NIGHT_DISPLAY_TEMPERATURE, Int.MIN_VALUE)
        return if (kelvin == Int.MIN_VALUE) null else kelvin
    }

    override fun setNightLightTemperature(kelvin: Int): Result<Unit> = capabilityWrite(nightLightAvailable) {
        putSecure(KEY_NIGHT_DISPLAY_TEMPERATURE, kelvin.coerceIn(SecureDisplayController.NIGHT_LIGHT_RAIL_K))
    }

    override fun readNightLightAutoMode(): NightLightAutoMode = if (nightLightAvailable) {
        NightLightAutoMode.fromValue(Settings.Secure.getInt(resolver, KEY_NIGHT_DISPLAY_AUTO_MODE, 0))
    } else {
        NightLightAutoMode.MANUAL
    }

    override fun readDaltonizer(): DaltonizerMode? {
        val enabled = Settings.Secure.getInt(resolver, KEY_DALTONIZER_ENABLED, 0) == 1
        if (!enabled) return DaltonizerMode.OFF
        val value = Settings.Secure.getInt(resolver, KEY_DALTONIZER_VALUE, DaltonizerMode.GRAYSCALE.value)
        // DB-066: only an UNRECOGNIZED matrix is unrepresentable; -1 is the recognized OFF.
        return DaltonizerMode.fromValue(value)
    }

    override fun setDaltonizer(mode: DaltonizerMode): Result<Unit> = elevatedWrite {
        if (mode == DaltonizerMode.OFF) {
            putSecure(KEY_DALTONIZER_ENABLED, 0)
        } else {
            // Value before enabled to avoid frame flash of previous matrix.
            putSecure(KEY_DALTONIZER_VALUE, mode.value)
            putSecure(KEY_DALTONIZER_ENABLED, 1)
        }
    }

    override fun readInversion(): Boolean =
        Settings.Secure.getInt(resolver, KEY_INVERSION_ENABLED, 0) == 1

    override fun setInversion(on: Boolean): Result<Unit> = elevatedWrite {
        putSecure(KEY_INVERSION_ENABLED, if (on) 1 else 0)
    }

    override fun readAlwaysOnDisplay(): Boolean = alwaysOnDisplayAvailable &&
        Settings.Secure.getInt(resolver, KEY_DOZE_ALWAYS_ON, 0) == 1

    override fun setAlwaysOnDisplay(on: Boolean): Result<Unit> = capabilityWrite(alwaysOnDisplayAvailable) {
        putSecure(KEY_DOZE_ALWAYS_ON, if (on) 1 else 0)
    }

    // DB-077: `!= 0` here is what made the DB-068 diff skip a device holding v1.9.0's own mask.
    override fun readStayAwakePlugged(): Boolean? =
        when (Settings.Global.getInt(resolver, Settings.Global.STAY_ON_WHILE_PLUGGED_IN, 0)) {
            0 -> false
            STAY_ON_ANY_CHARGER -> true
            else -> null
        }

    override fun setStayAwakePlugged(on: Boolean): Result<Unit> = elevatedWrite {
        putGlobal(Settings.Global.STAY_ON_WHILE_PLUGGED_IN, if (on) STAY_ON_ANY_CHARGER else 0)
    }

    override val hdrForceSdrAvailable: Boolean
        get() = sdkInt >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE

    override fun readHdrForceSdr(): Boolean? {
        if (!hdrForceSdrAvailable) return null
        // DB-049: absent is the AOSP default (1 = user-disabled formats allowed), not a custom row.
        val allowed = Settings.Global.getInt(resolver, KEY_HDR_FORMATS_ALLOWED, HDR_FORMATS_ALLOWED_DEFAULT)
        val formats = Settings.Global.getString(resolver, KEY_HDR_DISABLED_FORMATS).orEmpty()
        if (allowed == 1 && formats.isBlank()) return false
        val parsed = formats.split(',').map { it.trim() }
        if (parsed.any { it.toIntOrNull() == null }) return null
        return if (allowed == 0 && parsed.toSet() == ALL_HDR_FORMAT_SET) true else null
    }

    override fun setHdrForceSdr(on: Boolean): Result<Unit> {
        return elevatedWrite {
            if (!hdrForceSdrAvailable) {
                throw UnsupportedOperationException("HDR format control needs Android 14+")
            }
            // DB-044: always stored directly; the live path only adds to it.
            synchronized(HDR_WRITES) {
                storeHdr(on)
                hdrLive.request(on) { storeHdr(on) }
            }
        }
    }

    private fun storeHdr(on: Boolean) = synchronized(HDR_WRITES) {
        if (on) {
            putGlobal(KEY_HDR_DISABLED_FORMATS, ALL_HDR_FORMATS)
            putGlobal(KEY_HDR_FORMATS_ALLOWED, 0)
        } else {
            putGlobal(KEY_HDR_FORMATS_ALLOWED, 1)
            putGlobal(KEY_HDR_DISABLED_FORMATS, "")
        }
    }

    override val hdrAppliesLive: Boolean get() = hdrForceSdrAvailable && hdrLive.isUsable()

    private companion object {
        const val KEY_NIGHT_DISPLAY_ACTIVATED = "night_display_activated"
        const val KEY_NIGHT_DISPLAY_TEMPERATURE = "night_display_color_temperature"
        const val KEY_NIGHT_DISPLAY_AUTO_MODE = "night_display_auto_mode"

        const val KEY_DALTONIZER_ENABLED = "accessibility_display_daltonizer_enabled"
        const val KEY_DALTONIZER_VALUE = "accessibility_display_daltonizer"
        const val KEY_INVERSION_ENABLED = "accessibility_display_inversion_enabled"

        const val KEY_DOZE_ALWAYS_ON = "doze_always_on"

        // DB-065: every bit AOSP's own Stay-awake switch sets, dock included.
        const val STAY_ON_ANY_CHARGER = BatteryManager.BATTERY_PLUGGED_AC or
            BatteryManager.BATTERY_PLUGGED_USB or BatteryManager.BATTERY_PLUGGED_WIRELESS or
            BatteryManager.BATTERY_PLUGGED_DOCK

        const val KEY_HDR_DISABLED_FORMATS = "user_disabled_hdr_formats"
        const val KEY_HDR_FORMATS_ALLOWED = "are_user_disabled_hdr_formats_allowed"
        const val HDR_FORMATS_ALLOWED_DEFAULT = 1
        const val ALL_HDR_FORMATS = "1,2,3,4"
        val ALL_HDR_FORMAT_SET = ALL_HDR_FORMATS.split(',').toSet()
        val HDR_WRITES = Any()
    }

    private inline fun capabilityWrite(available: Boolean, crossinline write: () -> Unit): Result<Unit> =
        elevatedWrite { if (available) write() }
}

private fun Context.frameworkBoolean(name: String): Boolean = frameworkBoolean(
    name = name,
    identifier = resources::getIdentifier,
    read = resources::getBoolean,
)

private fun Context.frameworkString(name: String): String = frameworkString(
    name = name,
    identifier = resources::getIdentifier,
    read = resources::getString,
)

private fun Context.frameworkInteger(name: String): Int? = frameworkInteger(
    name = name,
    identifier = resources::getIdentifier,
    read = resources::getInteger,
)

internal fun frameworkBoolean(
    name: String,
    identifier: (String, String, String) -> Int,
    read: (Int) -> Boolean,
): Boolean = runCatching {
    val id = identifier(name, "bool", "android")
    id != 0 && read(id)
}.getOrDefault(false)

internal fun frameworkString(
    name: String,
    identifier: (String, String, String) -> Int,
    read: (Int) -> String,
): String = runCatching {
    val id = identifier(name, "string", "android")
    if (id == 0) "" else read(id)
}.getOrDefault("")

internal fun frameworkInteger(
    name: String,
    identifier: (String, String, String) -> Int,
    read: (Int) -> Int,
): Int? = runCatching {
    val id = identifier(name, "integer", "android")
    if (id == 0) null else read(id)
}.getOrNull()

internal data class FrameworkDisplayCapabilities(
    val nightLightAvailable: Boolean,
    val alwaysOnDisplayAvailable: Boolean,
    val nightLightRange: NightLightKelvinRange,
)

internal fun Context.frameworkDisplayCapabilities(): FrameworkDisplayCapabilities =
    frameworkDisplayCapabilities(::frameworkBoolean, ::frameworkString, ::frameworkInteger)

internal fun frameworkDisplayCapabilities(
    booleanResource: (String) -> Boolean,
    stringResource: (String) -> String,
    integerResource: (String) -> Int?,
): FrameworkDisplayCapabilities = FrameworkDisplayCapabilities(
    nightLightAvailable = booleanResource("config_nightDisplayAvailable"),
    // DB-043: AOD requires both its feature flag and the ambient-display service.
    alwaysOnDisplayAvailable = booleanResource("config_dozeAlwaysOnDisplayAvailable") &&
        stringResource("config_dozeComponent").isNotEmpty(),
    nightLightRange = nightLightKelvinRange(
        integerResource("config_nightDisplayColorTemperatureMin"),
        integerResource("config_nightDisplayColorTemperatureMax"),
        integerResource("config_nightDisplayColorTemperatureDefault"),
    ),
)

internal fun nightLightKelvinRange(min: Int?, max: Int?, default: Int?): NightLightKelvinRange {
    val rail = SecureDisplayController.NIGHT_LIGHT_RAIL_K
    val lo = (min ?: SecureDisplayController.NIGHT_LIGHT_MIN_K).coerceIn(rail)
    val hi = (max ?: SecureDisplayController.NIGHT_LIGHT_MAX_K).coerceIn(rail)
    if (lo >= hi) return NightLightKelvinRange.AOSP
    return NightLightKelvinRange(lo, hi, (default ?: SecureDisplayController.NIGHT_LIGHT_DEFAULT_K).coerceIn(lo, hi))
}
