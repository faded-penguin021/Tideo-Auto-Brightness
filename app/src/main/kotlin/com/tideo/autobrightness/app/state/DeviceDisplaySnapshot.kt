package com.tideo.autobrightness.app.state

import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.platform.display.DaltonizerMode
import com.tideo.autobrightness.platform.display.NightLightKelvinRange

/**
 * DB-034: what the seven Privileged Display keys actually read as on the device, so the screen can
 * show the device instead of asserting the stored profile. A null is "no value this app can state":
 * feature unavailable ([nightLight], [alwaysOn]), device holds something unrepresentable
 * ([daltonizer] DB-066, [hdrForceSdr] DB-049, [stayAwake] DB-077), or no explicit
 * value ([temperatureK]).
 */
data class DeviceDisplaySnapshot(
    val nightLight: Boolean?,
    val temperatureK: Int?,
    val daltonizer: DaltonizerMode?,
    val inversion: Boolean,
    val alwaysOn: Boolean?,
    val stayAwake: Boolean?,
    val hdrForceSdr: Boolean?,
    val nightLightRange: NightLightKelvinRange? = null,
)

/**
 * DB-034: merge a device read-back into a draft. Never device-sourced: the extended and circadian
 * flags; the temperature while circadian owns the key, while unset (DC-055), or while the device
 * holds the setpoint's own apply-time clamp (DD-048).
 */
fun AabSettings.withDeviceSnapshot(snapshot: DeviceDisplaySnapshot): AabSettings = copy(
    // DB-042: hidden, unsupported fields must not be erased by read-back.
    nightLightEnabled = snapshot.nightLight ?: nightLightEnabled,
    nightLightTemperature = if (
        nightLightTemperature == null || snapshot.nightLight == null || nightLightCircadianEnabled ||
        (snapshot.nightLightRange != null && snapshot.temperatureK == snapshot.nightLightRange.clamp(nightLightTemperature))
    ) {
        nightLightTemperature
    } else {
        snapshot.temperatureK
    },
    daltonizerMode = snapshot.daltonizer?.name ?: daltonizerMode,
    inversionEnabled = snapshot.inversion,
    alwaysOnDisplayEnabled = snapshot.alwaysOn ?: alwaysOnDisplayEnabled,
    stayAwakeChargingEnabled = snapshot.stayAwake ?: stayAwakeChargingEnabled,
    hdrForceSdrEnabled = snapshot.hdrForceSdr ?: hdrForceSdrEnabled,
)

/**
 * DB-040: the nine display fields of a draft. Comparisons must be scoped to these — the draft also
 * carries global fields (`serviceEnabled`, `contextOverride`, `debugLevel`, `panicSensitivity`, …)
 * that `DraftSettingsViewModel`'s collector rewrites from DataStore whenever the service, a context
 * rule or the QS tile moves them. Whole-object equality reads those writes as a user edit.
 */
private fun AabSettings.displayFieldsEqual(other: AabSettings): Boolean =
    nightLightEnabled == other.nightLightEnabled &&
        nightLightTemperature == other.nightLightTemperature &&
        nightLightCircadianEnabled == other.nightLightCircadianEnabled &&
        extendedNightLightEnabled == other.extendedNightLightEnabled &&
        daltonizerMode == other.daltonizerMode &&
        inversionEnabled == other.inversionEnabled &&
        alwaysOnDisplayEnabled == other.alwaysOnDisplayEnabled &&
        stayAwakeChargingEnabled == other.stayAwakeChargingEnabled &&
        hdrForceSdrEnabled == other.hdrForceSdrEnabled

/** DF-023: whether the user holds an unapplied display edit; [from] is the draft before the first one. */
internal fun AabSettings.displayEditedSince(from: AabSettings?): Boolean =
    from != null && !displayFieldsEqual(from)

/**
 * DB-039/DF-024: the draft to show for [snapshot], or null to leave it alone. Only a USER edit of a
 * display field blocks it: a draft can equal the profile, or an earlier read-back, and be an edit.
 */
fun readBackDraft(draft: AabSettings, editedFrom: AabSettings?, snapshot: DeviceDisplaySnapshot): AabSettings? =
    if (draft.displayEditedSince(editedFrom)) null else draft.withDeviceSnapshot(snapshot).takeIf { it != draft }

/** DF-024: this read-back with every field the profile moves on taken as written: the coordinator's to write. */
internal fun DeviceDisplaySnapshot.withProfileMoves(settings: AabSettings, committed: AabSettings) = copy(
    nightLight = if (settings.nightLightEnabled != committed.nightLightEnabled) settings.nightLightEnabled else nightLight,
    daltonizer = if (settings.daltonizerMode != committed.daltonizerMode) settings.daltonizerPick() else daltonizer,
    inversion = if (settings.inversionEnabled != committed.inversionEnabled) settings.inversionEnabled else inversion,
    alwaysOn = if (settings.alwaysOnDisplayEnabled != committed.alwaysOnDisplayEnabled) {
        settings.alwaysOnDisplayEnabled
    } else {
        alwaysOn
    },
    stayAwake = if (settings.stayAwakeChargingEnabled != committed.stayAwakeChargingEnabled) {
        settings.stayAwakeChargingEnabled
    } else {
        stayAwake
    },
    hdrForceSdr = if (settings.hdrForceSdrEnabled != committed.hdrForceSdrEnabled) {
        settings.hdrForceSdrEnabled
    } else {
        hdrForceSdr
    },
)

/** Fallback for un-validated input, as `DisplayToggleState.of` does on the coordinator side. */
internal fun AabSettings.daltonizerPick(): DaltonizerMode =
    DaltonizerMode.entries.firstOrNull { it.name == daltonizerMode } ?: DaltonizerMode.OFF
