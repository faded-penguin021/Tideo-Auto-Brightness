package com.tideo.autobrightness.platform.display

import android.Manifest
import android.content.Context
import android.os.Build
import android.provider.Settings
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.platform.privilege.AndroidPrivilegeManager
import com.tideo.autobrightness.platform.privilege.Tier
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class SecureDisplayControllerTest {
    private lateinit var context: Context
    private lateinit var privilegeManager: AndroidPrivilegeManager
    private lateinit var controller: AndroidSecureDisplayController

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        privilegeManager = AndroidPrivilegeManager(context)
        controller = AndroidSecureDisplayController(
            context, privilegeManager,
            nightLightAvailable = true,
            alwaysOnDisplayAvailable = true,
        )
    }

    private fun grantElevated() {
        val app = ApplicationProvider.getApplicationContext<android.app.Application>()
        Shadows.shadowOf(app).grantPermissions(Manifest.permission.WRITE_SECURE_SETTINGS)
        privilegeManager.refresh()
    }

    private fun secureInt(key: String) = Settings.Secure.getInt(context.contentResolver, key, -999)
    private fun globalInt(key: String) = Settings.Global.getInt(context.contentResolver, key, -999)


    @Test
    fun writes_failWhenNotElevated_andWriteNothing() {
        assertTrue(privilegeManager.currentTier() < Tier.ELEVATED)
        val results = listOf(
            controller.setNightLight(true),
            controller.setNightLightTemperature(3000),
            controller.setDaltonizer(DaltonizerMode.GRAYSCALE),
            controller.setInversion(true),
            controller.setAlwaysOnDisplay(true),
            controller.setStayAwakePlugged(true),
        )
        results.forEach { result ->
            assertTrue(result.isFailure)
            assertTrue(result.exceptionOrNull() is SecurityException)
        }
        assertEquals(-999, secureInt("night_display_activated"))
        assertEquals(-999, secureInt("accessibility_display_daltonizer_enabled"))
        assertEquals(-999, globalInt(Settings.Global.STAY_ON_WHILE_PLUGGED_IN))
    }

    @Test
    fun unsupportedWrites_stillRejectCallersBelowElevated() {
        val unavailable = AndroidSecureDisplayController(
            context, privilegeManager,
            nightLightAvailable = false,
            alwaysOnDisplayAvailable = false,
        )

        listOf(
            unavailable.setNightLight(true),
            unavailable.setNightLightTemperature(2_700),
            unavailable.setAlwaysOnDisplay(true),
        ).forEach { result ->
            assertTrue(result.isFailure)
            assertTrue(result.exceptionOrNull() is SecurityException)
        }
    }

    @Test
    fun refusedSettingsWrites_reportFailure_whenElevated() {
        grantElevated()
        val attempted = mutableListOf<Pair<String, String>>()
        val refusing = AndroidSecureDisplayController(
            context, privilegeManager,
            sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
            nightLightAvailable = true,
            alwaysOnDisplayAvailable = true,
            settingsWrite = { key, value ->
                attempted += key to value
                false
            },
        )

        mapOf(
            "Night Light" to refusing.setNightLight(true),
            "Night Light temperature" to refusing.setNightLightTemperature(3_000),
            "colour correction" to refusing.setDaltonizer(DaltonizerMode.GRAYSCALE),
            "colour correction off" to refusing.setDaltonizer(DaltonizerMode.OFF),
            "inversion" to refusing.setInversion(true),
            "Always-on display" to refusing.setAlwaysOnDisplay(true),
            "stay awake" to refusing.setStayAwakePlugged(true),
            "HDR force SDR" to refusing.setHdrForceSdr(true),
            "HDR allowed" to refusing.setHdrForceSdr(false),
        ).forEach { (name, result) ->
            assertTrue(result.isFailure, "a refused $name write must not read as written")
        }
        assertEquals(
            listOf(
                "night_display_activated" to "1",
                "night_display_color_temperature" to "3000",
                "accessibility_display_daltonizer" to "0",
                "accessibility_display_daltonizer_enabled" to "0",
                "accessibility_display_inversion_enabled" to "1",
                "doze_always_on" to "1",
                Settings.Global.STAY_ON_WHILE_PLUGGED_IN to "15",
                "user_disabled_hdr_formats" to "1,2,3,4",
                "are_user_disabled_hdr_formats_allowed" to "1",
            ),
            attempted,
            "a refused first write stops the writes that depend on it",
        )
    }

    @Test
    fun aRefusedSecondWrite_reportsFailure_whenElevated() {
        grantElevated()
        val attempted = mutableListOf<String>()
        val refusedSecond = setOf("accessibility_display_daltonizer_enabled", "are_user_disabled_hdr_formats_allowed")
        val refusing = AndroidSecureDisplayController(
            context, privilegeManager,
            sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
            settingsWrite = { key, _ -> attempted += key; key !in refusedSecond },
        )

        assertTrue(refusing.setDaltonizer(DaltonizerMode.GRAYSCALE).isFailure, "a refused enable must not read as written")
        assertTrue(refusing.setHdrForceSdr(true).isFailure, "a refused allowed-flag write must not read as written")
        assertEquals(
            listOf("accessibility_display_daltonizer", "accessibility_display_daltonizer_enabled",
                "user_disabled_hdr_formats", "are_user_disabled_hdr_formats_allowed"),
            attempted,
        )

        val refusingClear = AndroidSecureDisplayController(
            context, privilegeManager,
            sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
            settingsWrite = { key, _ -> key != "user_disabled_hdr_formats" },
        )
        assertTrue(refusingClear.setHdrForceSdr(false).isFailure, "a refused format clear must not read as written")
    }

    @Test
    fun reads_workWithoutPrivilege_defaultingToOff() {
        assertFalse(controller.readNightLight())
        assertNull(controller.readNightLightTemperature())
        assertEquals(NightLightAutoMode.MANUAL, controller.readNightLightAutoMode())
        assertEquals(DaltonizerMode.OFF, controller.readDaltonizer())
        assertFalse(controller.readInversion())
        assertFalse(controller.readAlwaysOnDisplay())
        assertEquals(false, controller.readStayAwakePlugged())
    }


    @Test
    fun nightLight_roundTrips() {
        grantElevated()
        assertTrue(controller.setNightLight(true).isSuccess)
        assertEquals(1, secureInt("night_display_activated"))
        assertTrue(controller.readNightLight())

        assertTrue(controller.setNightLight(false).isSuccess)
        assertEquals(0, secureInt("night_display_activated"))
        assertFalse(controller.readNightLight())
    }

    @Test
    fun nightLightTemperature_roundTrips_andClampsToSanityBand() {
        grantElevated()
        assertTrue(controller.setNightLightTemperature(3400).isSuccess)
        assertEquals(3400, controller.readNightLightTemperature())

        assertTrue(controller.setNightLightTemperature(50).isSuccess)
        assertEquals(686, controller.readNightLightTemperature())

        assertTrue(controller.setNightLightTemperature(99_999).isSuccess)
        assertEquals(7_308, controller.readNightLightTemperature())
    }

    @Test
    fun nightLight_unavailable_isSuccessfulNoOp_forActivationAndTemperature() {
        grantElevated()
        val unavailable = AndroidSecureDisplayController(
            context, privilegeManager,
            nightLightAvailable = false,
            alwaysOnDisplayAvailable = true,
        )

        assertTrue(unavailable.setNightLight(true).isSuccess)
        assertTrue(unavailable.setNightLightTemperature(2_700).isSuccess)
        assertFalse(unavailable.readNightLight())
        assertNull(unavailable.readNightLightTemperature())
        assertEquals(-999, secureInt("night_display_activated"))
        assertEquals(-999, secureInt("night_display_color_temperature"))
    }

    @Test
    fun nightLightAutoMode_mapsKnownValues() {
        grantElevated()
        Settings.Secure.putInt(context.contentResolver, "night_display_auto_mode", 1)
        assertEquals(NightLightAutoMode.CUSTOM_SCHEDULE, controller.readNightLightAutoMode())
        Settings.Secure.putInt(context.contentResolver, "night_display_auto_mode", 2)
        assertEquals(NightLightAutoMode.TWILIGHT, controller.readNightLightAutoMode())
        Settings.Secure.putInt(context.contentResolver, "night_display_auto_mode", 77)
        assertEquals(NightLightAutoMode.MANUAL, controller.readNightLightAutoMode())
    }


    @Test
    fun daltonizer_grayscale_writesValueAndEnabled() {
        grantElevated()
        assertTrue(controller.setDaltonizer(DaltonizerMode.GRAYSCALE).isSuccess)
        assertEquals(0, secureInt("accessibility_display_daltonizer"))
        assertEquals(1, secureInt("accessibility_display_daltonizer_enabled"))
        assertEquals(DaltonizerMode.GRAYSCALE, controller.readDaltonizer())
    }

    @Test
    fun daltonizer_correctionModes_roundTrip() {
        grantElevated()
        listOf(
            DaltonizerMode.PROTANOMALY to 11,
            DaltonizerMode.DEUTERANOMALY to 12,
            DaltonizerMode.TRITANOMALY to 13,
        ).forEach { (mode, raw) ->
            assertTrue(controller.setDaltonizer(mode).isSuccess)
            assertEquals(raw, secureInt("accessibility_display_daltonizer"))
            assertEquals(mode, controller.readDaltonizer())
        }
    }

    @Test
    fun daltonizer_off_disablesButPreservesModeValue() {
        grantElevated()
        controller.setDaltonizer(DaltonizerMode.DEUTERANOMALY)
        assertTrue(controller.setDaltonizer(DaltonizerMode.OFF).isSuccess)
        assertEquals(0, secureInt("accessibility_display_daltonizer_enabled"))
        // Mode value survives the disable (system Settings behavior).
        assertEquals(12, secureInt("accessibility_display_daltonizer"))
        assertEquals(DaltonizerMode.OFF, controller.readDaltonizer())
    }

    @Test
    fun daltonizer_enabledWithUnrecognizedValue_readsAsUnrepresentable() {
        grantElevated()
        Settings.Secure.putInt(context.contentResolver, "accessibility_display_daltonizer", 42)
        Settings.Secure.putInt(context.contentResolver, "accessibility_display_daltonizer_enabled", 1)
        assertNull(controller.readDaltonizer())
    }

    @Test
    fun daltonizer_enabledWithTheRecognizedOffValue_readsAsOff() {
        grantElevated()
        Settings.Secure.putInt(context.contentResolver, "accessibility_display_daltonizer", -1)
        Settings.Secure.putInt(context.contentResolver, "accessibility_display_daltonizer_enabled", 1)
        assertEquals(DaltonizerMode.OFF, controller.readDaltonizer())
    }


    @Test
    fun inversion_alwaysOn_stayAwake_roundTrip() {
        grantElevated()
        assertTrue(controller.setInversion(true).isSuccess)
        assertTrue(controller.readInversion())
        assertEquals(1, secureInt("accessibility_display_inversion_enabled"))

        assertTrue(controller.setAlwaysOnDisplay(true).isSuccess)
        assertTrue(controller.readAlwaysOnDisplay())
        assertEquals(1, secureInt("doze_always_on"))

        assertTrue(controller.setStayAwakePlugged(true).isSuccess)
        assertEquals(true, controller.readStayAwakePlugged())
        assertEquals(15, globalInt(Settings.Global.STAY_ON_WHILE_PLUGGED_IN))

        assertTrue(controller.setStayAwakePlugged(false).isSuccess)
        assertEquals(false, controller.readStayAwakePlugged())
        assertEquals(0, globalInt(Settings.Global.STAY_ON_WHILE_PLUGGED_IN))
    }

    @Test
    fun stayAwake_enableDoesNotDropDockBitFromTheAospMask() {
        grantElevated()
        Settings.Global.putInt(context.contentResolver, Settings.Global.STAY_ON_WHILE_PLUGGED_IN, 15)
        assertEquals(true, controller.readStayAwakePlugged())

        assertTrue(controller.setStayAwakePlugged(true).isSuccess)
        assertEquals(15, globalInt(Settings.Global.STAY_ON_WHILE_PLUGGED_IN))
    }

    // DB-077 REPLACES `stayAwake_readsAnyNonZeroPartialMaskAsEnabled`: only 0 and 15 have an answer.
    @Test
    fun stayAwake_readsAMaskItDidNotWriteAsUnrepresentable() {
        grantElevated()
        Settings.Global.putInt(context.contentResolver, Settings.Global.STAY_ON_WHILE_PLUGGED_IN, 1)
        assertNull(controller.readStayAwakePlugged())

        // 7 = AC|USB|WIRELESS, the exact mask this app wrote up to and including v1.9.0.
        Settings.Global.putInt(context.contentResolver, Settings.Global.STAY_ON_WHILE_PLUGGED_IN, 7)
        assertNull(controller.readStayAwakePlugged())
    }

    @Test
    fun alwaysOnDisplay_unavailable_isSuccessfulNoOp() {
        grantElevated()
        val unavailable = AndroidSecureDisplayController(
            context, privilegeManager,
            nightLightAvailable = true,
            alwaysOnDisplayAvailable = false,
        )

        assertTrue(unavailable.setAlwaysOnDisplay(true).isSuccess)
        assertFalse(unavailable.readAlwaysOnDisplay())
        assertEquals(-999, secureInt("doze_always_on"))
    }


    @Test
    fun hdr_unavailableBelowApi34_failsWithoutWriting() {
        grantElevated()
        val old = AndroidSecureDisplayController(context, privilegeManager, sdkInt = 33)
        assertFalse(old.hdrForceSdrAvailable)
        assertNull(old.readHdrForceSdr())
        val result = old.setHdrForceSdr(true)
        assertTrue(result.isFailure)
        assertTrue(result.exceptionOrNull() is UnsupportedOperationException)
        assertEquals(-999, globalInt("are_user_disabled_hdr_formats_allowed"))
    }

    @Test
    fun hdr_disableFormats_roundTripsOnApi34() {
        grantElevated()
        val modern = AndroidSecureDisplayController(
            context, privilegeManager, sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
        )
        assertTrue(modern.hdrForceSdrAvailable)
        // DB-046: an absent row is unrepresentable, not canonical OFF; seed the state under test.
        Settings.Global.putInt(context.contentResolver, "are_user_disabled_hdr_formats_allowed", 1)
        Settings.Global.putString(context.contentResolver, "user_disabled_hdr_formats", "")
        assertEquals(false, modern.readHdrForceSdr())

        assertTrue(modern.setHdrForceSdr(true).isSuccess)
        assertEquals(0, globalInt("are_user_disabled_hdr_formats_allowed"))
        assertEquals(
            "1,2,3,4",
            Settings.Global.getString(context.contentResolver, "user_disabled_hdr_formats"),
        )
        assertEquals(true, modern.readHdrForceSdr())

        assertTrue(modern.setHdrForceSdr(false).isSuccess)
        assertEquals(1, globalInt("are_user_disabled_hdr_formats_allowed"))
        assertEquals("", Settings.Global.getString(context.contentResolver, "user_disabled_hdr_formats"))
        assertEquals(false, modern.readHdrForceSdr())
    }

    @Test
    fun hdr_read_preservesUnrepresentableRows_andAcceptsPermutedCompleteSet() {
        val modern = AndroidSecureDisplayController(
            context, privilegeManager, sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
        )
        Settings.Global.putInt(context.contentResolver, "are_user_disabled_hdr_formats_allowed", 0)

        Settings.Global.putString(context.contentResolver, "user_disabled_hdr_formats", "1,2")
        assertNull(modern.readHdrForceSdr())
        Settings.Global.putString(context.contentResolver, "user_disabled_hdr_formats", "garbage")
        assertNull(modern.readHdrForceSdr())
        Settings.Global.putString(context.contentResolver, "user_disabled_hdr_formats", "4, 2,1,3,3")
        assertEquals(true, modern.readHdrForceSdr())

        listOf(-1, 2).forEach { malformedFlag ->
            Settings.Global.putInt(
                context.contentResolver,
                "are_user_disabled_hdr_formats_allowed",
                malformedFlag,
            )
            Settings.Global.putString(context.contentResolver, "user_disabled_hdr_formats", "")
            assertNull(modern.readHdrForceSdr())
            Settings.Global.putString(context.contentResolver, "user_disabled_hdr_formats", "1,2,3,4")
            assertNull(modern.readHdrForceSdr())
        }
    }

    @Test
    fun hdr_read_treatsAnUntouchedDeviceAsCanonicalOff_notACustomPreference() {
        // DB-049: the rows do not exist until something writes them, which is the state of every
        // stock Android 14+ device. Reading absent as unrepresentable hid the owner-retained
        // control (DB-044) behind a notice claiming a custom preference the device does not have.
        // The absent flag has a defined AOSP default (1 = user-disabled formats allowed), and an
        // absent format list disables nothing, so the pair is HDR-not-disabled, not unknown.
        val resolver = context.contentResolver
        Settings.Global.putString(resolver, "are_user_disabled_hdr_formats_allowed", null)
        Settings.Global.putString(resolver, "user_disabled_hdr_formats", null)
        val modern = AndroidSecureDisplayController(
            context, privilegeManager, sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
        )

        assertEquals(false, modern.readHdrForceSdr())

        // An absent flag still refuses to guess once a real disable list exists.
        Settings.Global.putString(resolver, "user_disabled_hdr_formats", "1,2,3,4")
        assertNull(modern.readHdrForceSdr())
    }

    @Test
    fun hdr_writeFailsWhenNotElevated_evenOnApi34() {
        val modern = AndroidSecureDisplayController(
            context, privilegeManager, sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
        )
        val result = modern.setHdrForceSdr(true)
        assertTrue(result.isFailure)
        assertTrue(result.exceptionOrNull() is SecurityException)
    }

    private class RecordingLivePath(private val stored: () -> String) : HdrLivePath {
        val requests = mutableListOf<Pair<Boolean, String>>()
        override fun isUsable() = true
        override fun request(disabled: Boolean, storeAgain: () -> Unit) {
            requests += disabled to stored()
        }
    }

    @Test
    fun hdr_isAskedLiveOnlyOnceTheSettingsHoldIt_andNeverAfterARefusedWrite() {
        val live = RecordingLivePath {
            "${globalInt("are_user_disabled_hdr_formats_allowed")}/" +
                Settings.Global.getString(context.contentResolver, "user_disabled_hdr_formats")
        }
        val sdk = Build.VERSION_CODES.UPSIDE_DOWN_CAKE
        val modern = AndroidSecureDisplayController(context, privilegeManager, sdkInt = sdk, hdrLive = live)
        assertTrue(modern.setHdrForceSdr(true).isFailure, "below ELEVATED")
        grantElevated()
        val refusing = AndroidSecureDisplayController(
            context, privilegeManager, sdkInt = sdk, settingsWrite = { _, _ -> false }, hdrLive = live,
        )
        assertTrue(refusing.setHdrForceSdr(true).isFailure)
        assertTrue(live.requests.isEmpty())
        assertTrue(modern.setHdrForceSdr(true).isSuccess)
        assertTrue(modern.setHdrForceSdr(false).isSuccess)
        assertEquals(listOf(true to "0/1,2,3,4", false to "1/"), live.requests)
        assertTrue(modern.hdrAppliesLive)
        assertFalse(AndroidSecureDisplayController(context, privilegeManager, sdkInt = 33, hdrLive = live).hdrAppliesLive)
    }
}
