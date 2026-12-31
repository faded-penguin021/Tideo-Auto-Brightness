package com.tideo.autobrightness.platform.privilege

import android.Manifest
import android.app.AppOpsManager
import android.app.Application
import android.os.PowerManager
import androidx.test.core.app.ApplicationProvider
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class RootGrantTest {
    private val app: Application = ApplicationProvider.getApplicationContext()
    private val pkg = app.packageName
    private val originalExec = RootShell.exec
    private val originalAnswer = RootShell.answer.value
    private val scripts = mutableListOf<String>()
    private var root: () -> String? = { "" }
    private val manager = AndroidPrivilegeManager(app)

    @Before
    fun setUp() {
        RootShell.exec = { script, _ -> scripts += script; root() }
        RootShell.answer.value = null
    }

    @After
    fun tearDown() {
        RootShell.exec = originalExec
        RootShell.answer.value = originalAnswer
    }

    private fun setExempt(exempt: Boolean) =
        shadowOf(app.getSystemService(PowerManager::class.java)).setIgnoringBatteryOptimizations(pkg, exempt)

    @Test
    fun theBatteryExemption_andItsUndo_goThroughRoot() {
        root = { setExempt(true); "" }
        assertTrue(manager.grantViaRoot(ShizukuGrant.BATTERY_EXEMPTION))
        root = { setExempt(false); "" }
        assertTrue(manager.grantViaRoot(ShizukuGrant.BATTERY_EXEMPTION_OFF))
        assertEquals(listOf("cmd deviceidle whitelist +$pkg", "cmd deviceidle whitelist -$pkg"), scripts)
        assertEquals(true, manager.rootGranted().value)
    }

    @Test
    fun aCommandThatRan_isNoSuccessUntilAndroidAgrees() {
        val appOps = shadowOf(app.getSystemService(AppOpsManager::class.java))
        fun setMode(mode: Int) = appOps.setMode(AppOpsManager.OPSTR_GET_USAGE_STATS, app.applicationInfo.uid, pkg, mode)
        setMode(AppOpsManager.MODE_IGNORED)
        assertFalse(manager.grantViaRoot(ShizukuGrant.USAGE_ACCESS))
        assertEquals("appops set $pkg GET_USAGE_STATS allow", scripts.single())
        assertEquals(true, manager.rootGranted().value)
        root = { setMode(AppOpsManager.MODE_ALLOWED); "" }
        assertTrue(manager.grantViaRoot(ShizukuGrant.USAGE_ACCESS))
    }

    @Test
    fun withoutRoot_nothingIsGranted() {
        root = { null }
        assertFalse(manager.grantViaRoot(ShizukuGrant.BATTERY_EXEMPTION_OFF), "in effect already, but not by this")
        assertEquals(false, manager.rootGranted().value)
    }

    @Test
    fun theOneTimeGrant_keepsItsCommand_andRaisesTheTier() {
        root = { shadowOf(app).grantPermissions(Manifest.permission.WRITE_SECURE_SETTINGS); "" }
        assertTrue(manager.tryGrantViaRoot())
        assertEquals("pm grant $pkg android.permission.WRITE_SECURE_SETTINGS", scripts.single())
        assertEquals(Tier.ELEVATED, manager.currentTier())
    }
}
