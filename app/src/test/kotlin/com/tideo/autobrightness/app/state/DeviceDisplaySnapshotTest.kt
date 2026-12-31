package com.tideo.autobrightness.app.state

import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.platform.display.DaltonizerMode
import com.tideo.autobrightness.platform.display.NightLightKelvinRange
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** DB-034: draft merge rules for the Privileged Display device read-back. */
class DeviceDisplaySnapshotTest {

    private fun snapshot(
        nightLight: Boolean? = false,
        temperatureK: Int? = null,
        daltonizer: DaltonizerMode? = DaltonizerMode.OFF,
        inversion: Boolean = false,
        alwaysOn: Boolean? = false,
        stayAwake: Boolean? = false,
        hdrForceSdr: Boolean? = false,
    ) = DeviceDisplaySnapshot(nightLight, temperatureK, daltonizer, inversion, alwaysOn, stayAwake, hdrForceSdr)

    @Test
    fun `device values replace the stored profile fields`() {
        val merged = AabSettings().withDeviceSnapshot(
            snapshot(
                nightLight = true,
                daltonizer = DaltonizerMode.DEUTERANOMALY,
                inversion = true,
                alwaysOn = true,
                stayAwake = true,
                hdrForceSdr = true,
            ),
        )

        assertTrue(merged.nightLightEnabled)
        assertEquals("DEUTERANOMALY", merged.daltonizerMode)
        assertTrue(merged.inversionEnabled)
        assertTrue(merged.alwaysOnDisplayEnabled)
        assertTrue(merged.stayAwakeChargingEnabled)
        assertTrue(merged.hdrForceSdrEnabled)
    }

    @Test
    fun `temperature is taken from the device when circadian is off`() {
        val merged = AabSettings(nightLightTemperature = 3000)
            .withDeviceSnapshot(snapshot(temperatureK = 2700))

        assertEquals(2700, merged.nightLightTemperature)
    }

    @Test
    fun `temperature is left alone while circadian owns the key`() {
        // The coordinator's ticker writes the ramp; reading it back would freeze one sample.
        val merged = AabSettings(nightLightCircadianEnabled = true, nightLightTemperature = 3000)
            .withDeviceSnapshot(snapshot(temperatureK = 2700))

        assertEquals(3000, merged.nightLightTemperature)
        assertTrue(merged.nightLightCircadianEnabled)
    }

    @Test
    fun `device default survives a read-back once the ramp has let go`() {
        val merged = AabSettings(nightLightTemperature = null, nightLightCircadianEnabled = false)
            .withDeviceSnapshot(snapshot(temperatureK = 4000))

        assertNull(merged.nightLightTemperature, "a null setpoint must never adopt a device value")
    }

    @Test
    fun `disabling circadian does not freeze the last ramp sample into the profile`() {
        val profile = AabSettings(nightLightEnabled = false, nightLightCircadianEnabled = true)
        val off = profile.copy(nightLightCircadianEnabled = false)

        val merged = assertNotNull(
            readBackDraft(off, null, snapshot(nightLight = true, temperatureK = 4000)),
            "the ramp wrote 4000 K and the enable flag changed, so a draft must still be produced",
        )

        assertTrue(merged.nightLightEnabled)
        assertNull(
            merged.nightLightTemperature,
            "the anchor snowballs on every off/on cycle if the ramp sample lands in the profile",
        )
    }

    @Test
    fun `an unset device temperature clears the draft to device default`() {
        val merged = AabSettings(nightLightTemperature = 3000)
            .withDeviceSnapshot(snapshot(temperatureK = null))

        assertNull(merged.nightLightTemperature)
    }

    @Test
    fun `circadian flag is never device-sourced`() {
        val merged = AabSettings(nightLightCircadianEnabled = true).withDeviceSnapshot(snapshot())

        assertTrue(merged.nightLightCircadianEnabled)
    }

    @Test
    fun `extended flag is never device-sourced, and a draft edit of it blocks a re-merge`() {
        val committed = AabSettings()
        val edited = committed.copy(extendedNightLightEnabled = true)

        assertTrue(edited.withDeviceSnapshot(snapshot()).extendedNightLightEnabled)
        assertNull(
            readBackDraft(edited, committed, snapshot(nightLight = true)),
            "toggling only the extended flag is a user edit of a display field",
        )
    }

    @Test
    fun `a device holding the setpoint's own clamp keeps the stored out-of-range setpoint`() {
        val stored = AabSettings(nightLightTemperature = 1_000)
        fun readBack(deviceK: Int, range: NightLightKelvinRange?) = stored.withDeviceSnapshot(
            snapshot(temperatureK = deviceK).copy(nightLightRange = range),
        ).nightLightTemperature

        assertEquals(1_000, readBack(2_596, NightLightKelvinRange.AOSP), "2596 is what applying 1000 wrote")
        assertEquals(3_000, readBack(3_000, NightLightKelvinRange.AOSP), "anything else is a real device change")
        assertEquals(2_596, readBack(2_596, null), "no known range: the read-back wins as before")
    }

    @Test
    fun `unavailable HDR leaves the stored field untouched`() {
        val on = AabSettings(hdrForceSdrEnabled = true).withDeviceSnapshot(snapshot(hdrForceSdr = null))
        val off = AabSettings(hdrForceSdrEnabled = false).withDeviceSnapshot(snapshot(hdrForceSdr = null))

        assertTrue(on.hdrForceSdrEnabled)
        assertFalse(off.hdrForceSdrEnabled)
    }

    @Test
    fun `a charger set the app did not write leaves the stored field untouched`() {
        val merged = AabSettings(stayAwakeChargingEnabled = true)
            .withDeviceSnapshot(snapshot(stayAwake = null))

        assertTrue(merged.stayAwakeChargingEnabled)
    }

    @Test
    fun `an unrepresentable device correction mode leaves the stored field untouched`() {
        val merged = AabSettings(daltonizerMode = "DEUTERANOMALY")
            .withDeviceSnapshot(snapshot(daltonizer = null))

        assertEquals("DEUTERANOMALY", merged.daltonizerMode)
    }

    @Test
    fun `unavailable Night Light and AOD leave hidden profile fields untouched`() {
        val stored = AabSettings(
            nightLightEnabled = true,
            nightLightTemperature = 2_700,
            alwaysOnDisplayEnabled = true,
        )

        val merged = stored.withDeviceSnapshot(
            snapshot(nightLight = null, temperatureK = null, alwaysOn = null),
        )

        assertTrue(merged.nightLightEnabled)
        assertEquals(2_700, merged.nightLightTemperature)
        assertTrue(merged.alwaysOnDisplayEnabled)
    }

    // --- DB-039: the re-merge policy. The bug was gating on "draft differs from profile", which the
    // merge itself causes — it fired once and then refused every later device change.

    @Test
    fun `a second external change still reaches the draft`() {
        // The reported sequence: profile has Night Light off, the device is externally on, then the
        // system tile switches it off again while we are backgrounded.
        val profile = AabSettings(nightLightEnabled = false)

        val first = assertNotNull(
            readBackDraft(profile, null, snapshot(nightLight = true)),
            "the first read-back must show the device",
        )
        assertTrue(first.nightLightEnabled)

        // first != profile now — under the old !dirty gate this is where tracking died.
        val second = assertNotNull(
            readBackDraft(first, null, snapshot(nightLight = false)),
            "a device change after the first read-back must still reach the draft",
        )
        assertFalse(second.nightLightEnabled, "the screen must follow the device, not freeze")
    }

    @Test
    fun `a user edit blocks the merge`() {
        val profile = AabSettings(nightLightEnabled = false)
        val merged = assertNotNull(readBackDraft(profile, null, snapshot(nightLight = true)))
        val edited = merged.copy(inversionEnabled = true) // the user touched something

        assertNull(
            readBackDraft(edited, merged, snapshot(nightLight = false)),
            "uncommitted edits must never be clobbered",
        )
    }

    @Test
    fun `discarding resumes tracking`() {
        val profile = AabSettings(nightLightEnabled = false)
        val merged = assertNotNull(readBackDraft(profile, null, snapshot(nightLight = true)))
        val edited = merged.copy(inversionEnabled = true)
        assertNull(readBackDraft(edited, merged, snapshot(nightLight = true)))

        // Discard sets draft back to the committed profile.
        assertNotNull(
            readBackDraft(profile, null, snapshot(nightLight = true)),
            "after Discard the draft is the profile again, so tracking must resume",
        )
    }

    @Test
    fun `a snapshot the draft already matches changes nothing`() {
        val profile = AabSettings(nightLightEnabled = true)

        assertNull(
            readBackDraft(profile, null, snapshot(nightLight = true)),
            "no edit, no recomposition, when the device already agrees",
        )
    }

    @Test
    fun `only the fields the profile moves on are taken as written`() {
        val none = snapshot()
        val all = AabSettings(
            nightLightEnabled = true,
            daltonizerMode = "GRAYSCALE",
            inversionEnabled = true,
            alwaysOnDisplayEnabled = true,
            stayAwakeChargingEnabled = true,
            hdrForceSdrEnabled = true,
        )

        assertEquals(none, none.withProfileMoves(all, committed = all))
        assertEquals(
            snapshot(
                nightLight = true, daltonizer = DaltonizerMode.GRAYSCALE, inversion = true,
                alwaysOn = true, stayAwake = true, hdrForceSdr = true,
            ),
            none.withProfileMoves(all, committed = AabSettings()),
        )
    }

    @Test
    fun `non-display settings survive the merge`() {
        val merged = AabSettings(panicSensitivity = 3, debugLevel = 8, serviceEnabled = true)
            .withDeviceSnapshot(snapshot(nightLight = true))

        assertEquals(3, merged.panicSensitivity)
        assertEquals(8, merged.debugLevel)
        assertTrue(merged.serviceEnabled)
    }
}
