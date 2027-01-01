package com.tideo.autobrightness.platform.brightness

import android.content.Context
import android.provider.Settings
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.domain.brightness.FinerBrightness
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class FinerBrightnessWriteTest {
    private lateinit var context: Context
    private lateinit var phone: FakePhone
    private lateinit var prefs: FinerBrightnessPrefs
    private lateinit var controller: AndroidScreenBrightnessController
    private var scale = 255

    private class FakePhone(private val context: Context) : BrightnessSlider {
        var now = 1_000L
        var panelMaximum = 0.63
        var syncMs = 200L
        var refuses = false
        var dropsToMinimum = false
        var getterThrows = false
        var offScale = false
        var permissionRevoked = false
        var level = 1.0
        val sent = mutableListOf<Double>()
        val wholeWrites = mutableListOf<Int>()
        var reads = 0
        private val pending = mutableListOf<Pair<Long, () -> Unit>>()

        var setting: Int
            get() = Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, -1)
            set(value) { Settings.System.putInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, value) }

        fun advance(ms: Long) {
            now += ms
            while (pending.isNotEmpty() && pending.first().first <= now) pending.removeAt(0).second()
        }

        fun writeSetting(raw: Int): Boolean {
            if (permissionRevoked) throw SecurityException("WRITE_SETTINGS revoked")
            wholeWrites += raw
            if (raw == setting) return true
            setting = raw
            pending += (now + syncMs) to { level = FinerBrightness.reachableLevel(raw.toDouble(), panelMaximum) }
            return true
        }

        fun userMovesTo(newLevel: Double) {
            level = newLevel
            setting = Math.round(newLevel).toInt()
        }

        override fun percent(): Double {
            reads++
            if (getterThrows) error("getter")
            if (offScale) return -1.0
            return FinerBrightness.percentFor(level, panelMaximum)
        }

        override fun setPercent(percent: Double) {
            sent += percent
            if (refuses || permissionRevoked) throw SecurityException("Package android does not belong to 10123")
            val stored = if (dropsToMinimum) 1.0 else FinerBrightness.levelFor(percent, panelMaximum)
            level = stored
            pending += (now + syncMs) to { setting = Math.round(stored).toInt() }
        }
    }

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        phone = FakePhone(context).apply { userMovesTo(80.0) }
        prefs = prefs()
        controller = controller()
    }

    private fun prefs(build: String = "build-1", process: String = "process-1") = FinerBrightnessPrefs(context, build, process)

    private fun controller(prefs: FinerBrightnessPrefs = this.prefs, slider: BrightnessSlider? = phone) =
        AndroidScreenBrightnessController(
            context,
            settingsApiMax = { scale },
            rawWrite = phone::writeSetting,
            finerPrefs = prefs,
            slider = slider,
            clock = { phone.now },
        )

    private fun cycle(level: Double, on: AndroidScreenBrightnessController = controller): BrightnessWriteResult {
        on.beginCycle()
        return on.writeExact(level).also { phone.advance(1_000) }
    }

    private fun fractionsOn() {
        prefs.enabled = true
        cycle(40.0)
        controller.beginCycle()
        assertEquals(0.63, assertNotNull(prefs.maximum), 1e-6)
        phone.wholeWrites.clear()
    }

    @Test
    fun switchedOff_theNewCallIsNeverMade() {
        prefs.maximum = 0.63
        for (level in listOf(40.0, 1.4, 200.0)) {
            val result = cycle(level)
            assertNull(result.exactLevel)
            assertEquals(Math.round(level).toInt(), result.acknowledgedDomain)
            assertEquals(Math.round(level).toDouble(), controller.readExact())
            assertFalse(controller.isSelfWrite(77))
        }
        controller.write(3)
        controller.writeWhole(255)
        assertEquals(0, phone.sent.size)
        assertEquals(0, phone.reads, "nor is the slider read")
        assertEquals(listOf(40, 1, 200, 3, 255), phone.wholeWrites)
    }

    @Test
    fun aPhoneWithoutTheCall_staysOnWholeSteps() {
        prefs.enabled = true
        val plain = controller(slider = null)
        assertNull(AndroidBrightnessSlider.of(context), "Robolectric's SDK has no such call")
        repeat(3) { assertNull(cycle(1.4, plain).exactLevel) }
        assertEquals(FinerBrightnessStatus.UNTRIED, prefs.status)
    }

    @Test
    fun aPhoneThatWorks_writesWholeStepsOnce_thenFractions() {
        prefs.enabled = true
        assertNull(cycle(40.0).exactLevel)
        assertEquals(listOf(40), phone.wholeWrites)
        assertEquals(FinerBrightnessStatus.UNTRIED, prefs.status)

        val result = cycle(1.4)
        assertEquals(1.4, result.exactLevel)
        assertEquals(WriteStatus.ACKNOWLEDGED, result.status)
        assertEquals(1, result.acknowledgedDomain)
        assertEquals(1.4, phone.level, 1e-6)
        assertEquals(0.63, assertNotNull(prefs.maximum), 1e-6)
        assertEquals(FinerBrightnessStatus.WORKING, prefs.status)

        controller.beginCycle()
        assertEquals(1.4, controller.readExact())
        controller.write(3)
        assertEquals(3.0, phone.level, 1e-6)
        assertEquals(listOf(40), phone.wholeWrites, "whole targets go through the new call too")
    }

    @Test
    fun theStoredMaximum_servesTheNextStartAtOnce_onThisBuildOnly() {
        fractionsOn()
        cycle(1.4)
        val restarted = controller(prefs(process = "process-2"))
        restarted.beginCycle()
        assertEquals(1.4, restarted.readExact(), "read from the slider, with no write to remember")
        assertEquals(1.2, cycle(1.2, restarted).exactLevel)
        assertNull(prefs(build = "build-2").maximum)
    }

    @Test
    fun aStoredMaximumOutsideZeroToOne_countsAsNone() {
        prefs.enabled = true
        for (bad in listOf(0.0, -0.5, 1.01, Double.NaN, Double.POSITIVE_INFINITY)) {
            prefs.maximum = bad
            assertNull(prefs.maximum, "$bad")
            assertNull(cycle(1.4, controller()).exactLevel, "$bad")
        }
        prefs.maximum = 1.0
        assertEquals(1.0, prefs.maximum)
        assertEquals(1.4, cycle(1.4, controller()).exactLevel)
    }

    @Test
    fun aRefusal_fallsBackInTheSameWrite_andLastsUntilAnUpdateOrTheSwitch() {
        fractionsOn()
        phone.refuses = true
        val result = cycle(1.4)
        assertNull(result.exactLevel)
        assertEquals(1, result.acknowledgedDomain)
        assertEquals(listOf(1), phone.wholeWrites)
        assertEquals(1, phone.sent.size, "a throw is not tried twice")
        assertEquals(FinerBrightnessStatus.REFUSED, prefs.status)
        assertFalse(controller.rewriteDue)

        repeat(3) { cycle(5.0 + it) }
        assertEquals(1, phone.sent.size)
        assertEquals(FinerBrightnessStatus.REFUSED, prefs(process = "process-2").status)
        assertEquals(FinerBrightnessStatus.UNTRIED, prefs(build = "build-2").status)

        prefs.enabled = true
        assertEquals(FinerBrightnessStatus.REFUSED, prefs.status, "already on, so nothing was switched")
        prefs.enabled = false
        assertEquals(FinerBrightnessStatus.REFUSED, prefs.status)
        prefs.enabled = true
        assertEquals(FinerBrightnessStatus.UNTRIED, prefs.status)
        cycle(1.4)
        assertEquals(2, phone.sent.size)
        assertEquals(FinerBrightnessStatus.REFUSED, prefs.status)
    }

    @Test
    fun aRevokedPermission_isNotTheStoredRefusal() {
        fractionsOn()
        phone.permissionRevoked = true
        assertEquals(WriteStatus.DENIED, cycle(1.4).status)
        assertEquals(FinerBrightnessStatus.UNTRIED, prefs.status)
        phone.permissionRevoked = false
        assertEquals(1.4, cycle(1.4).exactLevel)
    }

    @Test
    fun aSilentDropToTheMinimum_isTriedTwice_thenRewrittenOnceTheLateSyncHasLanded() {
        fractionsOn()
        phone.dropsToMinimum = true
        controller.beginCycle()
        val result = controller.writeExact(20.0)
        assertEquals(2, phone.sent.size)
        assertNull(result.exactLevel)
        assertEquals(20, result.acknowledgedDomain)
        assertEquals(FinerBrightnessStatus.FAILED_FOR_NOW, prefs.status)
        assertTrue(controller.rewriteDue)

        phone.advance(100)
        controller.writeWhole(20)
        assertTrue(controller.rewriteDue, "the wrong value may still be on its way")
        phone.advance(150)
        assertEquals(1, phone.setting, "and it was")
        controller.writeWhole(20)
        assertEquals(20, phone.setting)
        assertFalse(controller.rewriteDue)

        phone.advance(1_000)
        cycle(1.4)
        assertEquals(2, phone.sent.size, "not tried again while Tideo runs")
        assertEquals(FinerBrightnessStatus.UNTRIED, prefs(process = "process-2").status)
    }

    @Test
    fun aGetterThatThrows_isAFailureForNow_notARefusal() {
        fractionsOn()
        controller.beginCycle()
        phone.getterThrows = true
        assertNull(controller.writeExact(1.4).exactLevel)
        assertEquals(FinerBrightnessStatus.FAILED_FOR_NOW, prefs.status)
    }

    @Test
    fun aMaximumThatDropped_costsOneCycleInWholeSteps() {
        fractionsOn()
        phone.panelMaximum = 0.567
        assertEquals(60.0, cycle(60.0).exactLevel, "the slider reads back as asked")
        assertEquals(54, phone.setting)
        assertNull(cycle(60.0).exactLevel)
        assertEquals(listOf(60), phone.wholeWrites)
        assertEquals(20.3, cycle(20.3).exactLevel)
        assertEquals(20.3, phone.level, 1e-4)
        assertEquals(0.567, assertNotNull(prefs.maximum), 1e-6)
        controller.beginCycle()
        assertEquals(20.3, controller.readExact())
        assertEquals(FinerBrightnessStatus.WORKING, prefs.status)
    }

    @Test
    fun aMaximumThatIsOffAgain_fallsBack() {
        fractionsOn()
        phone.panelMaximum = 0.567
        cycle(60.0)
        cycle(60.0)
        controller.beginCycle()
        phone.panelMaximum = 0.5
        assertEquals(60.0, controller.writeExact(60.0).exactLevel)
        phone.advance(1_000)
        assertNull(cycle(60.0).exactLevel)
        assertEquals(FinerBrightnessStatus.FAILED_FOR_NOW, prefs.status)
        assertNull(prefs.maximum)
        assertFalse(controller.rewriteDue)
    }

    @Test
    fun aLateSync_isWaitedFor_beforeTheMethodChanges() {
        prefs.enabled = true
        prefs.maximum = 0.63
        controller.writeWhole(40)
        phone.advance(100)
        controller.beginCycle()
        assertNull(controller.writeExact(30.0).exactLevel, "the sync of 40 would overwrite a fraction")
        phone.advance(249)
        controller.beginCycle()
        assertNull(controller.writeExact(20.0).exactLevel)
        phone.advance(250)
        controller.beginCycle()
        assertEquals(1.4, controller.writeExact(1.4).exactLevel)
        phone.advance(1_000)
        assertEquals(1.4, phone.level, 1e-6)
    }

    @Test
    fun aWholeSettingThatLags_isNotJudged_andIsTideosOwn() {
        fractionsOn()
        controller.beginCycle()
        controller.writeExact(1.4)
        phone.advance(50)
        assertEquals(40, phone.setting)
        assertTrue(controller.isSelfWrite(phone.setting), "still the value from before the fade")
        controller.beginCycle()
        assertEquals(1.2, controller.writeExact(1.2).exactLevel)
        phone.advance(1_000)
        assertEquals(1, phone.setting)
        controller.beginCycle()
        assertEquals(1.1, controller.writeExact(1.1).exactLevel)
        assertEquals(FinerBrightnessStatus.WORKING, prefs.status)
    }

    @Test
    fun theUsersMove_isTold_apartFromTideos() {
        fractionsOn()
        cycle(1.4)
        phone.userMovesTo(2.0)
        assertTrue(controller.isSelfWrite(phone.setting), "one level is missed, as with whole steps")
        phone.userMovesTo(4.0)
        assertFalse(controller.isSelfWrite(phone.setting))
        controller.beginCycle()
        assertEquals(4.0, controller.readExact())
        phone.userMovesTo(2.0)
        controller.clearSelfWriteMarker()
        assertFalse(controller.isSelfWrite(phone.setting))
    }

    @Test
    fun aLevelAboveThePanel_isRememberedAsAsked() {
        fractionsOn()
        val result = cycle(200.0)
        assertEquals(200.0, result.exactLevel)
        assertEquals(200, result.requestedDomain)
        assertEquals(161, result.acknowledgedDomain)
        assertEquals(161, phone.setting)
        controller.beginCycle()
        assertEquals(200.0, controller.readExact())
        assertEquals(1.4, controller.writeExact(1.4).exactLevel, "161 for 200 confirms the maximum")
    }

    @Test
    fun aMoveToTheLevelAskedFor_isTheUsers_onceThePanelReachesIt() {
        fractionsOn()
        cycle(200.0)
        phone.panelMaximum = 1.0
        phone.userMovesTo(200.0)
        assertFalse(controller.isSelfWrite(phone.setting))
    }

    @Test
    fun theDeviceScale_writesNoFraction_evenWhenChosenMidCycle() {
        fractionsOn()
        controller.beginCycle()
        assertEquals(10.5, controller.writeExact(10.5).exactLevel)
        scale = 4095
        phone.advance(1_000)
        assertNull(controller.writeExact(10.5).exactLevel)
        repeat(3) { assertNull(cycle(5.0 + it).exactLevel) }
        assertEquals(1, phone.sent.size)
        scale = 255
        phone.advance(1_000)
        cycle(40.0)
        assertEquals(1.4, cycle(1.4).exactLevel)
    }

    @Test
    fun switchingOff_keepsTheMethodForTheRunningCycle() {
        fractionsOn()
        controller.beginCycle()
        controller.writeExact(10.5)
        prefs.enabled = false
        assertEquals(1.4, controller.writeExact(1.4).exactLevel)
        phone.advance(100)
        controller.beginCycle()
        assertEquals(1.6, controller.writeExact(1.6).exactLevel, "the last write is under 250 ms old")
        phone.advance(250)
        assertNull(cycle(1.4).exactLevel)
    }

    @Test
    fun aWholeWrite_neverUsesTheNewCall_andEndsTheCyclesFractions() {
        fractionsOn()
        controller.beginCycle()
        controller.writeExact(10.5)
        val result = controller.writeWhole(255)
        assertNull(result.exactLevel)
        assertEquals(listOf(255), phone.wholeWrites)
        assertNull(controller.writeExact(1.4).exactLevel)
        assertEquals(1, phone.sent.size)
    }

    @Test
    fun aWholeWriteThatChangedNothing_saysNothingAboutTheMaximum() {
        phone.userMovesTo(10.4)
        prefs.enabled = true
        cycle(10.0)
        assertNull(cycle(10.0).exactLevel, "Android ignored the write, so the slider is still at 10.4")
        assertNull(prefs.maximum)
        cycle(12.0)
        assertEquals(10.5, cycle(10.5).exactLevel)
        assertEquals(0.63, assertNotNull(prefs.maximum), 1e-6)
    }

    @Test
    fun aMovedSlider_isNotUsedToWorkOutTheMaximum() {
        prefs.enabled = true
        cycle(40.0)
        phone.userMovesTo(25.0)
        assertNull(cycle(30.0).exactLevel)
        assertEquals(30.5, cycle(30.5).exactLevel)
        assertEquals(0.63, assertNotNull(prefs.maximum), 1e-6)
    }

    @Test
    fun androidsOwnLevelDuringAHandOff_saysNothingAboutTheMaximum() {
        fractionsOn()
        cycle(250.0)
        controller.handOffToSystem()
        phone.userMovesTo(255.0)
        controller.reclaimFromSystem()
        assertEquals(1.4, cycle(1.4).exactLevel)
    }

    @Test
    fun aReadingBelowTheSlider_isNotALevel() {
        fractionsOn()
        phone.offScale = true
        phone.setting = 80
        assertEquals(80.0, controller.readExact())
    }
}
