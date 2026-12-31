package com.tideo.autobrightness.app.ui

import android.Manifest
import android.app.Application
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.navigation.compose.rememberNavController
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.state.DisplayTogglesViewModel
import com.tideo.autobrightness.app.state.GrantMessage
import com.tideo.autobrightness.app.state.PrivilegedDisplayUiState
import com.tideo.autobrightness.app.state.ShizukuGrantsUiState
import com.tideo.autobrightness.app.state.ShizukuGrantsViewModel
import com.tideo.autobrightness.app.ui.onboarding.OnboardingContent
import com.tideo.autobrightness.app.ui.onboarding.OnboardingScreen
import com.tideo.autobrightness.app.ui.onboarding.OnboardingUiState
import com.tideo.autobrightness.app.ui.screens.PrivilegedDisplayContent
import com.tideo.autobrightness.app.ui.screens.ToolsContent
import com.tideo.autobrightness.platform.privilege.AndroidPrivilegeManager
import com.tideo.autobrightness.platform.privilege.PrivilegeManager
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.ShizukuGrant
import com.tideo.autobrightness.platform.privilege.ShizukuGrantGateway
import com.tideo.autobrightness.platform.privilege.Tier
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class ShizukuGrantsUiTest {

    @get:Rule
    val compose = createComposeRule()

    private val requested = mutableListOf<ShizukuGrant>()
    private val running = ShizukuGrantsUiState(shizukuRunning = true, inEffect = setOf(ShizukuGrant.BATTERY_EXEMPTION_OFF))

    private fun show(content: @Composable () -> Unit) = compose.setContent { MaterialTheme { content() } }

    private fun showPrivilegedDisplay(state: PrivilegedDisplayUiState, onAuthorize: () -> Unit = {}) =
        show { PrivilegedDisplayContent(state = state, onBack = {}, onAuthorizeShizuku = onAuthorize) }

    private fun showTools(grants: ShizukuGrantsUiState) = show {
        ToolsContent(
            onBack = {}, onRunWizard = { _, _ -> null }, onApplyWizard = {},
            grants = grants, onRequestGrant = requested::add,
        )
    }

    private fun showOnboarding(state: OnboardingUiState) = show {
        OnboardingContent(
            state = state, onRequestNotifications = {}, onRequestWriteSettings = {}, onRequestLocation = {},
            onOpenAppInfo = {}, onCopyAdb = {}, onRequestShizuku = {}, onTryRoot = {}, onRequestUsageAccess = {},
            onDone = {}, onRequestGrant = requested::add,
        )
    }

    @Test
    fun elevatedButUnauthorized_isOfferedShizuku() {
        var asked = 0
        showPrivilegedDisplay(
            PrivilegedDisplayUiState(tier = Tier.ELEVATED, shizukuAvailability = ShizukuAvailability.RUNNING),
        ) { asked++ }
        compose.onNodeWithTag("pd_grant_card").assertDoesNotExist()
        compose.onNodeWithTag("pd_authorize_shizuku").performScrollTo().performClick()
        assertEquals(1, asked)
        compose.assertAllInteractiveNodesAreLabeled()
    }

    @Test
    fun authorizationIsOffered_onlyWhileElevatedRunningAndUnauthorized() {
        val offered = PrivilegedDisplayUiState(tier = Tier.ELEVATED, shizukuAvailability = ShizukuAvailability.RUNNING)
        assertTrue(offered.offersShizukuAuthorization)
        assertFalse(offered.copy(shizukuUsable = true).offersShizukuAuthorization)
        assertFalse(offered.copy(tier = Tier.BASIC).offersShizukuAuthorization)
        assertFalse(offered.copy(shizukuAvailability = ShizukuAvailability.INSTALLED_NOT_RUNNING).offersShizukuAuthorization)
    }

    @Test
    fun tools_switchAsksForTheExemption() {
        showTools(running)
        compose.onNodeWithTag("battery_exempt").performScrollTo().assertIsOff().performClick()
        assertEquals(listOf(ShizukuGrant.BATTERY_EXEMPTION), requested)
        compose.assertAllInteractiveNodesAreLabeled()
    }

    @Test
    fun tools_batteryCard_describesItselfLikeItsNeighbours() {
        showTools(running)
        val text = ApplicationProvider.getApplicationContext<Application>().getString(R.string.tools_battery_desc)
        compose.onNodeWithText(text).performScrollTo().assertIsDisplayed()
    }

    @Test
    fun tools_switchUndoesTheExemption() {
        showTools(running.copy(inEffect = setOf(ShizukuGrant.BATTERY_EXEMPTION)))
        compose.onNodeWithTag("battery_exempt").performScrollTo().assertIsOn().performClick()
        assertEquals(listOf(ShizukuGrant.BATTERY_EXEMPTION_OFF), requested)
    }

    @Test
    fun tools_withoutShizuku_showsTheStateAndSaysWhatToDo() {
        showTools(running.copy(shizukuRunning = false))
        compose.onNodeWithTag("battery_exempt").performScrollTo().assertIsOff().assertIsNotEnabled()
        compose.onNodeWithTag("battery_needs_shizuku").assertExists()
    }

    @Test
    fun onboarding_offersUsageAccessThroughShizuku_andShowsAFailure() {
        showOnboarding(
            OnboardingUiState(
                grants = running.copy(
                    requested = ShizukuGrant.USAGE_ACCESS,
                    message = GrantMessage(R.string.pd_grant_shizuku_failed, "why"),
                ),
            ),
        )
        compose.onNodeWithTag("allow_usage_shizuku").performScrollTo().performClick()
        assertEquals(listOf(ShizukuGrant.USAGE_ACCESS), requested)
        compose.onNodeWithTag("allow_usage_shizuku_message").assertExists()
    }

    @Test
    fun onboarding_withoutShizuku_keepsOnlyTheSystemScreen() {
        showOnboarding(OnboardingUiState())
        compose.onNodeWithTag("allow_usage_shizuku").assertDoesNotExist()
    }

    @Test
    fun viewModel_showsAFailure_andOnSuccessTheGrantInEffectInstead() {
        val app = ApplicationProvider.getApplicationContext<Application>()
        val granted = mutableSetOf<ShizukuGrant>()
        lateinit var finish: (ShizukuGrantGateway.Result) -> Unit
        val vm = ShizukuGrantsViewModel(
            app,
            object : PrivilegeManager by AndroidPrivilegeManager(app) {
                override fun shizukuAvailability() = ShizukuAvailability.RUNNING
                override fun isInEffect(grant: ShizukuGrant) = grant in granted
                override fun requestShizukuGrant(grant: ShizukuGrant, onResult: (ShizukuGrantGateway.Result) -> Unit) {
                    finish = onResult
                }
            },
        )
        vm.request(ShizukuGrant.DUMP)
        assertEquals(R.string.pd_grant_requesting, vm.state.value.messageFor(ShizukuGrant.DUMP)?.res)
        assertNull(vm.state.value.messageFor(ShizukuGrant.USAGE_ACCESS))
        finish(ShizukuGrantGateway.Result.PermissionDenied)
        assertEquals(R.string.pd_grant_shizuku_denied, vm.state.value.messageFor(ShizukuGrant.DUMP)?.res)
        assertTrue(vm.state.value.offers(ShizukuGrant.DUMP))

        vm.request(ShizukuGrant.DUMP)
        granted += ShizukuGrant.DUMP
        finish(ShizukuGrantGateway.Result.Success)
        assertNull(vm.state.value.message)
        assertFalse(vm.state.value.offers(ShizukuGrant.DUMP))
    }

    @Test
    fun aFailureMessage_goesOnceTheGrantIsMadeSomeOtherWay() {
        val denied = running.copy(
            requested = ShizukuGrant.DUMP, message = GrantMessage(R.string.pd_grant_shizuku_denied),
        )
        assertEquals(R.string.pd_grant_shizuku_denied, denied.messageFor(ShizukuGrant.DUMP)?.res)
        assertNull(denied.copy(inEffect = setOf(ShizukuGrant.DUMP)).messageFor(ShizukuGrant.DUMP))
    }

    @Test
    fun whileARequestIsOpen_itsButtonIsDisabled() {
        showTools(
            running.copy(
                requested = ShizukuGrant.BATTERY_EXEMPTION, message = GrantMessage(R.string.pd_grant_requesting),
            ),
        )
        compose.onNodeWithTag("battery_exempt").performScrollTo().assertIsNotEnabled()
    }

    @Test
    @Config(qualifiers = "w411dp-h891dp")
    fun batteryOutcome_isWhollyVisible_atTheEndOfThePage() {
        var grants by mutableStateOf(running)
        show { ToolsContent(onBack = {}, onRunWizard = { _, _ -> null }, onApplyWizard = {}, grants = grants) }
        repeat(6) { compose.onRoot().performTouchInput { swipeUp() } }
        compose.onNodeWithTag("battery_exempt").assertIsDisplayed()
        grants = running.copy(
            requested = ShizukuGrant.BATTERY_EXEMPTION, message = GrantMessage(R.string.pd_grant_requesting),
        )
        val text = ApplicationProvider.getApplicationContext<Application>().getString(R.string.pd_grant_requesting)
        val message = compose.onNodeWithText(text).getUnclippedBoundsInRoot()
        val screen = compose.onRoot().getUnclippedBoundsInRoot()
        assertTrue(message.bottom <= screen.bottom, "message ends at ${message.bottom}, screen at ${screen.bottom}")
    }

    private val rooted = running.copy(shizukuRunning = false, rootGranted = true)

    @Test
    fun tools_withRootAndNoShizuku_theSwitchWorks_andItsFailureShows() {
        var grants by mutableStateOf(rooted)
        show {
            ToolsContent(
                onBack = {}, onRunWizard = { _, _ -> null }, onApplyWizard = {},
                grants = grants, onRequestGrant = requested::add,
            )
        }
        compose.onNodeWithTag("battery_needs_shizuku").assertDoesNotExist()
        compose.onNodeWithTag("battery_exempt").performScrollTo().assertIsOff().performClick()
        assertEquals(listOf(ShizukuGrant.BATTERY_EXEMPTION), requested)
        grants = rooted.copy(
            requested = ShizukuGrant.BATTERY_EXEMPTION, message = GrantMessage(R.string.pd_grant_root_requesting),
        )
        compose.onNodeWithTag("battery_exempt").assertIsNotEnabled()
        grants = grants.copy(message = GrantMessage(R.string.pd_grant_root_failed))
        val failed = ApplicationProvider.getApplicationContext<Application>().getString(R.string.pd_grant_root_failed)
        compose.onNodeWithText(failed).assertExists()
    }

    @Test
    fun onboarding_offersRootOnlyWithoutShizuku() {
        val app = ApplicationProvider.getApplicationContext<Application>()
        var grants by mutableStateOf(rooted)
        show {
            OnboardingContent(
                state = OnboardingUiState(grants = grants), onRequestNotifications = {}, onRequestWriteSettings = {},
                onRequestLocation = {}, onOpenAppInfo = {}, onCopyAdb = {}, onRequestShizuku = {}, onTryRoot = {},
                onRequestUsageAccess = {}, onDone = {}, onRequestGrant = requested::add,
            )
        }
        compose.onNodeWithText(app.getString(R.string.root_allow_action)).performScrollTo().performClick()
        assertEquals(listOf(ShizukuGrant.USAGE_ACCESS), requested)
        grants = rooted.copy(shizukuRunning = true)
        compose.onNodeWithText(app.getString(R.string.root_allow_action)).assertDoesNotExist()
        compose.onNodeWithText(app.getString(R.string.shizuku_allow_action)).assertExists()
    }

    private class RootedPrivileges(app: Application) : PrivilegeManager by AndroidPrivilegeManager(app) {
        val root = MutableStateFlow<Boolean?>(null)
        val granted = mutableSetOf(ShizukuGrant.WRITE_SECURE_SETTINGS)
        val asked = mutableListOf<String>()
        var shizuku = ShizukuAvailability.NOT_INSTALLED
        var works = true

        override fun shizukuAvailability() = shizuku
        override fun isInEffect(grant: ShizukuGrant) = grant in granted
        override fun rootGranted() = root
        override fun rootAvailable() = true.also { asked += "id"; root.value = it }
        override fun grantViaRoot(grant: ShizukuGrant): Boolean {
            asked += grant.name
            if (works) granted += grant
            return works
        }
        override fun requestShizukuGrant(grant: ShizukuGrant, onResult: (ShizukuGrantGateway.Result) -> Unit) {
            asked += "shizuku"
        }
    }

    private val io = StandardTestDispatcher()

    private fun rootedVm(set: RootedPrivileges.() -> Unit = {}): Pair<ShizukuGrantsViewModel, RootedPrivileges> {
        val app = ApplicationProvider.getApplicationContext<Application>()
        val privileges = RootedPrivileges(app).apply(set)
        return ShizukuGrantsViewModel(app, privileges, io) to privileges
    }

    @Test
    fun viewModel_grantsThroughRoot_onlyWithoutShizuku() {
        val (vm, privileges) = rootedVm { works = false }
        privileges.root.value = true
        vm.request(ShizukuGrant.USAGE_ACCESS)
        assertTrue(privileges.asked.isEmpty(), "su must not run on the caller's thread")
        assertEquals(R.string.pd_grant_root_requesting, vm.state.value.messageFor(ShizukuGrant.USAGE_ACCESS)?.res)
        io.scheduler.runCurrent()
        assertEquals(R.string.pd_grant_root_failed, vm.state.value.messageFor(ShizukuGrant.USAGE_ACCESS)?.res)
        privileges.works = true
        vm.request(ShizukuGrant.USAGE_ACCESS)
        io.scheduler.runCurrent()
        assertNull(vm.state.value.message)
        assertFalse(vm.state.value.offersRoot(ShizukuGrant.USAGE_ACCESS))
        assertTrue(vm.state.value.offersRoot(ShizukuGrant.BATTERY_EXEMPTION))
        assertFalse(vm.state.value.offersRoot(ShizukuGrant.DUMP), "DF-042")
        privileges.shizuku = ShizukuAvailability.RUNNING
        vm.refresh()
        vm.request(ShizukuGrant.BATTERY_EXEMPTION)
        assertEquals(listOf("USAGE_ACCESS", "USAGE_ACCESS", "shizuku"), privileges.asked)
    }

    @Test
    fun setup_asksForRootOnce_andOnlyWhereItCouldHelp() {
        val (vm, privileges) = rootedVm()
        assertFalse(vm.state.value.rootGranted)
        repeat(2) { vm.findRootForUsageAccess() }
        assertTrue(privileges.asked.isEmpty(), "su must not run on the caller's thread")
        io.scheduler.runCurrent()
        vm.findRootForUsageAccess()
        io.scheduler.runCurrent()
        assertEquals(listOf("id"), privileges.asked)
        assertTrue(vm.state.value.offersRoot(ShizukuGrant.USAGE_ACCESS))
        listOf<RootedPrivileges.() -> Unit>(
            { granted -= ShizukuGrant.WRITE_SECURE_SETTINGS },
            { shizuku = ShizukuAvailability.RUNNING },
            { granted += ShizukuGrant.USAGE_ACCESS },
            { root.value = false },
        ).forEach { case ->
            val (other, asks) = rootedVm(case)
            other.findRootForUsageAccess()
            io.scheduler.runCurrent()
            assertTrue(asks.asked.isEmpty())
        }
    }

    @Test
    fun setup_tryRoot_waitsOffTheMainThread_andSaysSo() {
        val app = ApplicationProvider.getApplicationContext<Application>()
        var asked = 0
        val vm = ShizukuGrantsViewModel(
            app,
            object : PrivilegeManager by AndroidPrivilegeManager(app) {
                override fun tryGrantViaRoot() = false.also { asked++ }
            },
            io,
        )
        show { OnboardingScreen(rememberNavController(), vm) }
        compose.onNodeWithTag("grant_root").performScrollTo().performClick()
        compose.onNodeWithText(app.getString(R.string.pd_grant_root_requesting)).assertExists()
        compose.onNodeWithTag("grant_root").assertIsNotEnabled()
        assertEquals(0, asked, "su must not run on the caller's thread")
        io.scheduler.runCurrent()
        compose.onNodeWithText(app.getString(R.string.pd_grant_root_failed)).assertExists()
        compose.onNodeWithTag("grant_root").assertIsEnabled()
        assertEquals(1, asked)
    }

    private fun displayVm(
        finish: ((ShizukuGrantGateway.Result) -> Unit) -> Unit = {},
        usable: () -> Boolean = { false },
        root: Boolean = false,
    ): DisplayTogglesViewModel {
        val app = ApplicationProvider.getApplicationContext<Application>()
        shadowOf(app).grantPermissions(Manifest.permission.WRITE_SECURE_SETTINGS)
        return DisplayTogglesViewModel(
            app,
            privilegeManager = object : PrivilegeManager by AndroidPrivilegeManager(app) {
                override fun shizukuAvailability() = ShizukuAvailability.RUNNING
                override fun shizukuUsable() = usable()
                override fun tryGrantViaRoot() = true
                override fun requestShizukuAuthorization(onResult: (ShizukuGrantGateway.Result) -> Unit) = finish(onResult)
            },
            io = Dispatchers.Unconfined,
            keyNotHonoured = flowOf(true),
            rootProbe = { root },
        )
    }

    @Test
    fun ignoredNightLightKey_warnsWhileShizukuRunsUnauthorized_DE017() {
        assertTrue(displayVm().state.value.nightLightNeedsShizuku)
        assertFalse(displayVm(usable = { true }).state.value.nightLightNeedsShizuku)
        assertFalse(displayVm(root = true).state.value.nightLightNeedsShizuku, "root carries the temperature too")
    }

    @Test
    fun authorizeCard_showsOnlyItsOwnOutcome() {
        var usable = false
        lateinit var answer: (ShizukuGrantGateway.Result) -> Unit
        val vm = displayVm(finish = { answer = it }, usable = { usable })
        vm.tryRootGrant()
        assertNull(vm.state.value.authorizationMessage)
        vm.requestShizukuAuthorization()
        answer(ShizukuGrantGateway.Result.PermissionDenied)
        assertEquals(R.string.pd_grant_shizuku_denied, vm.state.value.authorizationMessage?.res)
        vm.requestShizukuAuthorization()
        usable = true
        answer(ShizukuGrantGateway.Result.Success)
        assertNull(vm.state.value.authorizationMessage)
        assertFalse(vm.state.value.offersShizukuAuthorization)
    }
}
