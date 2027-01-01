package com.tideo.autobrightness.app.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import com.tideo.autobrightness.app.runtime.CircadianLocationStatus
import com.tideo.autobrightness.app.runtime.PipelineState
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.settings.BatteryTrigger
import com.tideo.autobrightness.app.settings.ContextRule
import com.tideo.autobrightness.app.settings.ContextTriggers
import com.tideo.autobrightness.app.settings.LocationTrigger
import com.tideo.autobrightness.app.settings.SavedProfile
import com.tideo.autobrightness.app.settings.toDynamicScalingConfig
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.state.AppEntry
import com.tideo.autobrightness.app.state.CalibrationBadge
import com.tideo.autobrightness.app.state.DashboardUiState
import com.tideo.autobrightness.app.state.DisplayCalibrationUi
import com.tideo.autobrightness.app.state.GrantMessage
import com.tideo.autobrightness.app.state.LiveDebugUiState
import com.tideo.autobrightness.app.state.NightLightDebug
import com.tideo.autobrightness.app.state.PrivilegedDisplayUiState
import com.tideo.autobrightness.app.state.ServiceHealthUiState
import com.tideo.autobrightness.app.state.ShizukuGrantsUiState
import com.tideo.autobrightness.app.ui.components.BrightnessInstrument
import com.tideo.autobrightness.app.ui.components.SettingsDiffList
import com.tideo.autobrightness.app.ui.graph.CircadianScaleChart
import com.tideo.autobrightness.app.ui.graph.TaperChart
import com.tideo.autobrightness.app.ui.graph.nowUtcHour
import com.tideo.autobrightness.app.ui.onboarding.OnboardingContent
import com.tideo.autobrightness.app.ui.onboarding.OnboardingUiState
import com.tideo.autobrightness.app.ui.screens.AboutContent
import com.tideo.autobrightness.app.ui.screens.CircadianContent
import com.tideo.autobrightness.app.ui.screens.ContextRulesSection
import com.tideo.autobrightness.app.ui.screens.CurveBrightnessContent
import com.tideo.autobrightness.app.ui.screens.DashboardContent
import com.tideo.autobrightness.app.ui.screens.ErrorBanner
import com.tideo.autobrightness.app.ui.screens.FinerBrightnessCard
import com.tideo.autobrightness.app.ui.screens.HandoffContent
import com.tideo.autobrightness.app.ui.screens.LicenseGroup
import com.tideo.autobrightness.app.ui.screens.LiveDebugContent
import com.tideo.autobrightness.app.ui.screens.LoadManageDialog
import com.tideo.autobrightness.app.ui.screens.MenuContent
import com.tideo.autobrightness.app.ui.screens.MiscContent
import com.tideo.autobrightness.app.ui.screens.OpenSourceLicensesContent
import com.tideo.autobrightness.app.ui.screens.OssLibrary
import com.tideo.autobrightness.app.ui.screens.PrivilegedDisplayContent
import com.tideo.autobrightness.app.ui.screens.ProfileCard
import com.tideo.autobrightness.app.ui.screens.ReactivityContent
import com.tideo.autobrightness.app.ui.screens.RuleEditor
import com.tideo.autobrightness.app.ui.screens.SuperDimmingContent
import com.tideo.autobrightness.app.ui.screens.ToolsContent
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import com.tideo.autobrightness.domain.brightness.BrightnessCurveConfig
import com.tideo.autobrightness.domain.wizard.OverridePoint
import com.tideo.autobrightness.platform.brightness.BrightnessWriteResult
import com.tideo.autobrightness.platform.brightness.FinerBrightnessChoice
import com.tideo.autobrightness.platform.brightness.FinerBrightnessStatus
import com.tideo.autobrightness.platform.brightness.WriteStatus
import com.tideo.autobrightness.platform.display.NightLightAutoMode
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.ShizukuGrant
import com.tideo.autobrightness.platform.privilege.Tier
import kotlin.coroutines.EmptyCoroutineContext
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowDialog
import java.io.File
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class ScreenRenderTest {

    @get:Rule
    val compose = createComposeRule()

    private fun render(name: String, content: @Composable () -> Unit) {
        lateinit var view: View
        compose.setContent {
            view = LocalView.current
            TideoTheme(content = content)
        }
        compose.waitForIdle()
        draw(name, view.rootView)
    }

    private fun loadManage(name: String, button: String? = null) {
        compose.setContent {
            TideoTheme { LoadManageDialog(emptyList(), {}, {}, {}, {}, {}, {}, {}, {}) }
        }
        button?.let { compose.onNodeWithTag(it).performScrollTo().performClick() }
        compose.waitForIdle()
        draw(name, ShadowDialog.getLatestDialog().window!!.decorView)
    }

    private fun addRuleWindow(name: String) {
        compose.setContent {
            TideoTheme {
                Column { ContextRulesSection(emptyList(), listOf("Default"), emptyList(), onSave = {}, onDelete = {}) }
            }
        }
        compose.onNodeWithTag("add_context_rule").performClick()
        compose.waitForIdle()
        draw(name, ShadowDialog.getLatestDialog().window!!.decorView)
    }

    private fun draw(name: String, root: View) {
        val bitmap = Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
        compose.runOnUiThread { root.draw(Canvas(bitmap)) }
        val file = File("build/ui-renders/$name.png").apply { parentFile!!.mkdirs() }
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        val pixels = IntArray(bitmap.width * bitmap.height)
        bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        assertTrue(pixels.any { it != pixels[0] }, "blank render: ${file.absolutePath}")
    }

    private fun tools(name: String, shizukuRunning: Boolean) = render(name) {
        ToolsContent(
            onBack = {}, onRunWizard = { _, _ -> null }, onApplyWizard = {},
            grants = ShizukuGrantsUiState(shizukuRunning = shizukuRunning),
        )
    }

    @Test
    @Config(qualifiers = "w411dp-h2000dp-xhdpi")
    fun tools_light() = tools("tools-light", shizukuRunning = true)

    @Test
    @Config(qualifiers = "w411dp-h2000dp-night-xhdpi")
    fun tools_dark_withoutShizuku() = tools("tools-dark-no-shizuku", shizukuRunning = false)

    private fun screen(name: String, content: @Composable () -> Unit) = render(name) { TideoRootSurface(content) }

    @Test @Config(qualifiers = LIGHT) fun menu_light() = screen("menu-light") { Menu() }
    @Test @Config(qualifiers = DARK) fun menu_dark() = screen("menu-dark") { Menu() }
    @Test @Config(qualifiers = LIGHT) fun dashboard_light() = screen("dashboard-light") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = DARK) fun dashboard_dark() = screen("dashboard-dark") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = DARK) fun dashboard_banners() = screen("dashboard-banners") { Dashboard(PAUSED) }
    @Test @Config(qualifiers = LIGHT) fun dashboardStatus_light() = screen("dashboard-status-light") { StatusStates() }
    @Test @Config(qualifiers = DARK) fun dashboardStatus_dark() = screen("dashboard-status-dark") { StatusStates() }
    @Test @Config(qualifiers = "b+zh+Hans-$DARK") fun dashboard_zhHans() = screen("dashboard-zh-hans") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = "b+zh+Hant-$DARK") fun dashboard_zhHant() = screen("dashboard-zh-hant") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = "b+zh+Hans-$LIGHT") fun misc_zhHans() = screen("misc-zh-hans") { Misc() }
    @Test @Config(qualifiers = "b+zh+Hant-$LIGHT") fun misc_zhHant() = screen("misc-zh-hant") { Misc() }
    @Test @Config(qualifiers = NARROW, fontScale = 2f) fun dashboard_largeText() =
        screen("dashboard-large-text") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = NARROW, fontScale = 2f) fun menu_largeText() = screen("menu-large-text") { Menu() }
    @Test @Config(qualifiers = LIGHT) fun curve_light() = screen("curve-light") { Curve() }
    @Test @Config(qualifiers = DARK) fun curve_dark() = screen("curve-dark") { Curve() }
    @Test @Config(qualifiers = LIGHT) fun handoff_light() = screen("handoff-light") { Handoff() }
    @Test @Config(qualifiers = DARK) fun handoff_dark() = screen("handoff-dark") { Handoff() }
    @Test @Config(qualifiers = LIGHT) fun reactivity_light() = screen("reactivity-light") { Reactivity() }
    @Test @Config(qualifiers = DARK) fun reactivity_dark() = screen("reactivity-dark") { Reactivity() }
    @Test @Config(qualifiers = LIGHT) fun superDimming_light() = screen("super-dimming-light") { SuperDimming(Tier.BASIC) }
    @Test @Config(qualifiers = DARK) fun superDimming_dark() = screen("super-dimming-dark") { SuperDimming(Tier.ELEVATED) }
    @Test @Config(qualifiers = LIGHT) fun circadian_light() = screen("circadian-light") { Circadian() }
    @Test @Config(qualifiers = DARK) fun circadian_dark() = screen("circadian-dark") { Circadian() }
    @Test @Config(qualifiers = LIGHT) fun misc_light() = screen("misc-light") { Misc() }
    @Test @Config(qualifiers = DARK) fun misc_dark() = screen("misc-dark") { Misc() }
    @Test @Config(qualifiers = LIGHT) fun privilegedDisplay_light() = screen("privileged-display-light") { PrivilegedDisplay(Tier.ELEVATED) }
    @Test @Config(qualifiers = DARK) fun privilegedDisplay_dark() = screen("privileged-display-dark") { PrivilegedDisplay(Tier.ELEVATED) }
    @Test @Config(qualifiers = "w411dp-h891dp-xhdpi") fun privilegedDisplay_phone() =
        screen("privileged-display-phone") { PrivilegedDisplay(Tier.ELEVATED, edited = true) }
    @Test @Config(qualifiers = "w411dp-h891dp-night-xhdpi") fun privilegedDisplay_onlyTheDeviceDiffers() =
        screen("privileged-display-device-differs") { PrivilegedDisplay(Tier.ELEVATED, dirty = true) }
    @Test @Config(qualifiers = NARROW) fun privilegedDisplay_grantNarrow() = screen("privileged-display-grant-360dp") { PrivilegedDisplay(Tier.BASIC) }
    @Test @Config(qualifiers = LIGHT) fun liveDebug_light() = screen("live-debug-light") { LiveDebug() }
    @Test @Config(qualifiers = DARK) fun liveDebug_dark() = screen("live-debug-dark") { LiveDebug() }
    @Test @Config(qualifiers = "w411dp-h1400dp-xhdpi") fun finerSteps_light() = screen("finer-steps-light") { FinerStates() }
    @Test @Config(qualifiers = "w411dp-h1400dp-night-xhdpi") fun finerSteps_dark() = screen("finer-steps-dark") { FinerStates() }
    @Test @Config(qualifiers = "w360dp-h3400dp-night-xhdpi", fontScale = 2f) fun finerSteps_largeText() =
        screen("finer-steps-large-text") { FinerStates() }
    @Test @Config(qualifiers = LIGHT) fun ruleCards_light() = screen("rule-cards-light") { RuleCards() }
    @Test @Config(qualifiers = DARK) fun ruleCards_dark() = screen("rule-cards-dark") { RuleCards() }
    @Test @Config(qualifiers = LIGHT) fun profileParts_light() = screen("profile-parts-light") { ProfileParts() }
    @Test @Config(qualifiers = DARK) fun profileParts_dark() = screen("profile-parts-dark") { ProfileParts() }
    @Test @Config(qualifiers = PHONE) fun loadManage_light() = loadManage("load-manage-light")
    @Test @Config(qualifiers = PHONE) fun restoreQuestion_light() = loadManage("restore-question-light", "restore_factory")
    @Test @Config(qualifiers = PHONE_DARK) fun restoreQuestion_dark() = loadManage("restore-question-dark", "restore_factory")
    @Test @Config(qualifiers = PHONE) fun resetQuestion_light() = loadManage("reset-question-light", "reset_defaults")
    @Test @Config(qualifiers = PHONE_DARK) fun resetQuestion_dark() = loadManage("reset-question-dark", "reset_defaults")
    @Test @Config(qualifiers = "b+zh+Hans-$PHONE") fun resetQuestion_zhHans() = loadManage("reset-question-zh-hans", "reset_defaults")
    @Test @Config(qualifiers = "b+zh+Hant-$PHONE") fun restoreQuestion_zhHant() = loadManage("restore-question-zh-hant", "restore_factory")
    @Test @Config(qualifiers = NARROW, fontScale = 2f) fun restoreQuestion_largeText() =
        loadManage("restore-question-large-text", "restore_factory")
    @Test @Config(qualifiers = PHONE) fun addRule_light() = addRuleWindow("add-rule-window-light")
    @Test @Config(qualifiers = PHONE_DARK) fun addRule_dark() = addRuleWindow("add-rule-window-dark")
    @Test @Config(qualifiers = PHONE) fun taper_light() = screen("taper-light") { TaperChart(BrightnessCurveConfig(), 15) }
    @Test @Config(qualifiers = PHONE_DARK) fun taper_dark() = screen("taper-dark") { TaperChart(BrightnessCurveConfig(), 15) }
    @Test @Config(qualifiers = LIGHT) fun ruleEditor_light()= screen("rule-editor-light") { Editor() }
    @Test @Config(qualifiers = DARK) fun ruleEditor_dark() = screen("rule-editor-dark") { Editor() }
    @Test @Config(qualifiers = LIGHT) fun ruleEditor_newRule_light() = screen("rule-editor-new-light") { Editor(NEW_RULE) }
    @Test @Config(qualifiers = DARK) fun ruleEditor_newRule_dark() = screen("rule-editor-new-dark") { Editor(NEW_RULE) }
    @Test @Config(qualifiers = "w360dp-h2000dp-night-xhdpi") fun ruleEditor_narrow() = screen("rule-editor-360dp") { Editor() }
    @Test @Config(qualifiers = "w360dp-h2400dp-xhdpi", fontScale = 1.3f) fun ruleEditor_narrowLargerText() =
        screen("rule-editor-360dp-larger-text") { Editor() }
    @Test @Config(qualifiers = NARROW, fontScale = 2f) fun ruleEditor_largeText() =
        screen("rule-editor-large-text") { Editor(NEW_RULE) }
    @Test @Config(qualifiers = "b+zh+Hans-$LIGHT") fun ruleCards_zhHans() = screen("rule-cards-zh-hans") { RuleCards() }
    @Test @Config(qualifiers = "b+zh+Hant-$DARK") fun ruleCards_zhHant() = screen("rule-cards-zh-hant") { RuleCards() }
    @Test @Config(qualifiers = "b+zh+Hans-$LIGHT") fun ruleEditor_zhHans() = screen("rule-editor-zh-hans") { Editor() }
    @Test @Config(qualifiers = "b+zh+Hant-$DARK") fun ruleEditor_zhHant() = screen("rule-editor-zh-hant") { Editor() }
    @Test @Config(qualifiers = "b+zh+Hans-$LIGHT") fun profileParts_zhHans() = screen("profile-parts-zh-hans") { ProfileParts() }
    @Test @Config(qualifiers = "b+zh+Hant-$DARK") fun profileParts_zhHant() = screen("profile-parts-zh-hant") { ProfileParts() }
    @Test @Config(qualifiers = LIGHT) fun onboarding_light() = screen("onboarding-light") { Onboarding() }
    @Test @Config(qualifiers = DARK) fun onboarding_dark() = screen("onboarding-dark") { Onboarding() }
    @Test
    @Config(qualifiers = DARK)
    fun onboarding_rooted() = screen("onboarding-rooted") {
        OnboardingContent(
            OnboardingUiState(canWrite = true, tier = Tier.ELEVATED, grants = ShizukuGrantsUiState(rootGranted = true)),
            onRequestNotifications = {}, onRequestWriteSettings = {}, onRequestLocation = {}, onOpenAppInfo = {},
            onCopyAdb = {}, onRequestShizuku = {}, onTryRoot = {}, onRequestUsageAccess = {}, onDone = {},
        )
    }

    @Test
    @Config(qualifiers = "w411dp-h2000dp-night-xhdpi")
    fun tools_rooted_afterAFailure() = render("tools-rooted-failed") {
        ToolsContent(
            onBack = {}, onRunWizard = { _, _ -> null }, onApplyWizard = {},
            grants = ShizukuGrantsUiState(
                rootGranted = true, requested = ShizukuGrant.BATTERY_EXEMPTION,
                message = GrantMessage(R.string.pd_grant_root_failed),
            ),
        )
    }

    @Test @Config(qualifiers = LIGHT) fun about_light() = screen("about-light") { AboutContent("1.0.0", onBack = {}) }
    @Test @Config(qualifiers = DARK) fun about_dark() = screen("about-dark") { AboutContent("1.0.0", onBack = {}) }
    @Test @Config(qualifiers = LIGHT) fun licenses_light() = screen("licenses-light") { OpenSourceLicensesContent(LICENSES) {} }
    @Test @Config(qualifiers = DARK) fun licenses_dark() = screen("licenses-dark") { OpenSourceLicensesContent(LICENSES) {} }

    @Test @Config(qualifiers = TABLET) fun dashboard_tablet() = screen("wide-dashboard-tablet") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = TABLET_DARK) fun dashboard_tabletDark() = screen("wide-dashboard-tablet-dark") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = TABLET) fun menu_tablet() = screen("wide-menu-tablet") { Menu() }
    @Test @Config(qualifiers = TABLET_DARK) fun menu_tabletDark() = screen("wide-menu-tablet-dark") { Menu() }
    @Test @Config(qualifiers = TABLET) fun curve_tablet() = screen("wide-curve-tablet") { Curve() }
    @Test @Config(qualifiers = TABLET_DARK) fun curve_tabletDark() = screen("wide-curve-tablet-dark") { Curve() }
    @Test @Config(qualifiers = TABLET) fun misc_tablet() = screen("wide-misc-tablet") { Misc() }
    @Test @Config(qualifiers = TABLET_DARK) fun ruleEditor_tabletDark() = screen("wide-rule-editor-tablet-dark") { Editor() }
    @Test @Config(qualifiers = TABLET) fun onboarding_tablet() = screen("wide-onboarding-tablet") { Onboarding() }
    @Test @Config(qualifiers = TABLET) fun liveDebug_tablet() = screen("wide-live-debug-tablet") { LiveDebug() }
    @Test @Config(qualifiers = TABLET) fun licenses_tablet() = screen("wide-licenses-tablet") { OpenSourceLicensesContent(LICENSES) {} }
    @Test @Config(qualifiers = TABLET_UPRIGHT) fun dashboard_tabletUpright() = screen("wide-dashboard-tablet-upright") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = TABLET_UPRIGHT) fun curve_tabletUpright() = screen("wide-curve-tablet-upright") { Curve() }
    @Test @Config(qualifiers = TABLET_UPRIGHT_DARK) fun menu_tabletUprightDark() = screen("wide-menu-tablet-upright-dark") { Menu() }
    @Test @Config(qualifiers = SIDEWAYS) fun curve_sideways() = screen("wide-curve-sideways") { Curve() }
    @Test @Config(qualifiers = SIDEWAYS_DARK) fun dashboard_sidewaysDark() = screen("wide-dashboard-sideways-dark") { Dashboard(ACTIVE) }
    @Test @Config(qualifiers = SIDEWAYS_DARK) fun menu_sidewaysDark() = screen("wide-menu-sideways-dark") { Menu() }

    @Test
    @Config(qualifiers = "w411dp-h1300dp-night-xhdpi")
    fun circadianChart_nowBesideSunEvents() = screen("circadian-chart-now") {
        fun longitudeWhereNowIs(hoursAfterSolarNoon: Float) = (12f + hoursAfterSolarNoon - nowUtcHour()) * 15.0
        Column {
            listOf(
                JUNE_SOLSTICE to -9f, JUNE_SOLSTICE to -8.2f, JUNE_SOLSTICE to 0.3f, JUNE_SOLSTICE to 8.2f,
                DECEMBER_SOLSTICE to 0.3f,
            ).forEach { (date, hours) ->
                CircadianScaleChart(
                    SETTINGS.toDynamicScalingConfig(), latitude = 52.0, longitude = longitudeWhereNowIs(hours),
                    dateEpochSec = date,
                )
            }
        }
    }

    @Composable
    private fun Menu() = MenuContent(
        activeContext = null, tier = Tier.ELEVATED, onNavigate = {}, onRecheckPermissions = {},
    )

    @Composable
    private fun Dashboard(state: DashboardUiState) = DashboardContent(
        state, onToggleService = {}, onResume = {}, onOpenOnboarding = {}, onBack = {},
        canAddTile = true, canAddWidget = true,
    )

    @Composable
    private fun StatusStates() = Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        listOf(
            ACTIVE.copy(serviceEnabled = false), ACTIVE.copy(serviceRunning = false),
            ACTIVE.copy(paused = true, pausedByOverride = true), ACTIVE.copy(paused = true),
            ACTIVE.copy(handedOff = true), ACTIVE,
        ).forEach { BrightnessInstrument(it, onToggleService = {}) }
    }

    @Composable
    private fun Curve() = CurveBrightnessContent(
        SETTINGS.copy(zone1End = 40), SETTINGS, emptyList(), epoch = 0, dirty = true,
        onEdit = {}, onApply = {}, onDiscard = {}, onBack = {}, onReset = {}, live = LIVE,
        overridePoints = listOf(OverridePoint(3.0, 18.0), OverridePoint(120.0, 80.0), OverridePoint(9000.0, 230.0)),
        previewContext = EmptyCoroutineContext,
    )

    @Composable
    private fun Handoff() = HandoffContent(
        SETTINGS.copy(handoffEnabled = true), SETTINGS.copy(handoffEnabled = true), epoch = 0, dirty = false,
        onEdit = {}, onApply = {}, onDiscard = {}, onBack = {}, onReset = {},
        calibration = DisplayCalibrationUi(CalibrationBadge.UNCALIBRATED, serviceRunning = true),
        previewContext = EmptyCoroutineContext,
    )

    @Composable
    private fun Reactivity() = ReactivityContent(
        SETTINGS, SETTINGS, epoch = 0, dirty = false, onEdit = {}, onApply = {}, onDiscard = {}, onBack = {},
        onReset = {}, live = LIVE,
    )

    @Composable
    private fun SuperDimming(tier: Tier) = SuperDimmingContent(
        SETTINGS.copy(dimmingEnabled = tier == Tier.ELEVATED), SETTINGS, epoch = 0, dirty = false, tier = tier,
        live = LIVE, onEdit = {}, onApply = {}, onDiscard = {}, onBack = {}, onOpenOnboarding = {}, onReset = {},
        circadianLat = 52.0, circadianLon = 5.0,
    )

    @Composable
    private fun Circadian() = CircadianContent(
        SETTINGS, SETTINGS, epoch = 0, dirty = false, onEdit = {}, onApply = {}, onDiscard = {}, onBack = {},
        onReset = {}, live = LIVE, todayDate = "2026-12-21", defaultLatLon = 52.0 to 5.0,
    )

    @Composable
    private fun Misc() = MiscContent(
        SETTINGS, SETTINGS, emptyList(), epoch = 0, dirty = false, onEdit = {}, onApply = {}, onDiscard = {},
        onBack = {}, onReset = {}, live = LIVE,
    )

    @Composable
    private fun PrivilegedDisplay(tier: Tier, dirty: Boolean = false, edited: Boolean = false) = PrivilegedDisplayContent(
        PrivilegedDisplayUiState(
            tier = tier, nightLightAvailable = true, alwaysOnDisplayAvailable = true, hdrAvailable = true,
            daltonizerPreferenceCustom = true, stayAwakePreferenceCustom = true,
            shizukuAvailability = ShizukuAvailability.RUNNING, adbCommand = ADB_COMMAND,
            nightLightAutoMode = NightLightAutoMode.TWILIGHT,
        ),
        onBack = {}, draftDirty = dirty, draftEdited = edited,
    )

    @Composable
    private fun LiveDebug() = LiveDebugContent(
        LiveDebugUiState(
            pipeline = LIVE.copy(
                lastBrightnessWrite = BrightnessWriteResult(1, 1, null, 1, 255, WriteStatus.ACKNOWLEDGED, exactLevel = 1.4),
            ),
            serviceRunning = true, scaleOfferedMaximum = 4095, hasProximitySensor = true,
            debugLevel = 1, nightLight = NightLightDebug(enabled = true, temperatureK = 3200),
            finerBrightness = FinerBrightnessChoice(enabled = true, status = FinerBrightnessStatus.WORKING),
        ),
        onSelectDebug = {}, onBack = {},
    )

    @Composable
    private fun FinerStates() = Column(Modifier.padding(16.dp), Arrangement.spacedBy(8.dp)) {
        FinerBrightnessCard(FinerBrightnessChoice(), enabled = true) {}
        FinerBrightnessStatus.entries.forEach { FinerBrightnessCard(FinerBrightnessChoice(true, it), enabled = true) {} }
        FinerBrightnessCard(FinerBrightnessChoice(true, FinerBrightnessStatus.WORKING), enabled = false) {}
        FinerBrightnessCard(FinerBrightnessChoice(), enabled = false) {}
    }

    @Composable
    private fun RuleCards() = Column {
        ContextRulesSection(
            RULES, listOf("Default"), emptyList(), onSave = {}, onDelete = {}, activeContext = "Home",
            hasUsageAccess = { false },
        )
    }

    /** The active profile, an error banner, and the changed-settings list on a dialog's ground. */
    @Composable
    private fun ProfileParts() = Column(Modifier.padding(16.dp), Arrangement.spacedBy(12.dp)) {
        ProfileCard(SavedProfile("Default", SETTINGS, builtIn = true), {}, {}, {}, isActive = true)
        ProfileCard(SavedProfile("Outdoors", SETTINGS.copy(minBrightness = 30)), {}, {}, {})
        ErrorBanner("Zone 2 must end above zone 1.", "error")
        Surface(color = MaterialTheme.colorScheme.surfaceContainerHigh) {
            SettingsDiffList(SETTINGS.copy(minBrightness = 30), Modifier.padding(24.dp))
        }
    }

    @Composable
    private fun Editor(rule: ContextRule = RULES.first()) = RuleEditor(
        rule, listOf("Default"), listOf(AppEntry("com.example.video", "Video player")),
        solarTimes = 27_000L to 58_200L, onCancel = {}, onSave = {}, onUseCurrentSsid = {},
        onUseCurrentLocation = {}, hasUsageAccess = { false }, onRequestUsageAccess = {},
    )

    @Composable
    private fun Onboarding() = OnboardingContent(
        OnboardingUiState(
            sideloaded = true, notificationsGranted = true, shizukuAvailability = ShizukuAvailability.RUNNING,
            adbCommand = ADB_COMMAND, grants = ShizukuGrantsUiState(shizukuRunning = true),
        ),
        onRequestNotifications = {}, onRequestWriteSettings = {}, onRequestLocation = {}, onOpenAppInfo = {},
        onCopyAdb = {}, onRequestShizuku = {}, onTryRoot = {}, onRequestUsageAccess = {}, onDone = {},
    )

    private companion object {
        const val LIGHT = "w411dp-h3400dp-xhdpi"
        const val DARK = "w411dp-h3400dp-night-xhdpi"
        const val PHONE = "w411dp-h891dp-xhdpi"
        const val PHONE_DARK = "w411dp-h891dp-night-xhdpi"
        const val NARROW ="w360dp-h900dp-night-xhdpi"
        const val TABLET = "w1280dp-h800dp-land-mdpi"
        const val TABLET_DARK = "w1280dp-h800dp-land-night-mdpi"
        const val TABLET_UPRIGHT = "w800dp-h1280dp-port-mdpi"
        const val TABLET_UPRIGHT_DARK = "w800dp-h1280dp-port-night-mdpi"
        const val SIDEWAYS = "w891dp-h411dp-land-xhdpi"
        const val SIDEWAYS_DARK = "w891dp-h411dp-land-night-xhdpi"
        const val ADB_COMMAND =
            "adb shell pm grant com.tideo.autobrightness android.permission.WRITE_SECURE_SETTINGS"
        const val JUNE_SOLSTICE = 1_782_043_200L // 2026-06-21T12:00Z
        const val DECEMBER_SOLSTICE = 1_797_854_400L // 2026-12-21T12:00Z

        val SETTINGS = AabSettings(scalingEnabled = true)
        val LIVE = PipelineState(
            serviceOn = true, smoothedLux = 120.0, lastRawLux = 131.0, threshDynamic = 0.18, threshAbsLow = 98.0,
            threshAbsHigh = 142.0, luxAlpha = 0.42, cycleTimeMs = 41.0, animationSteps = 20, animationWaitMs = 25L,
            throttleMs = 510L, scaleDynamic = 1.08, scaleDynamicCompress = 1.05, lastAppliedBrightness = 96,
            targetBrightness = 96,
        )
        val ACTIVE = DashboardUiState(
            serviceEnabled = true, serviceRunning = true, tier = Tier.ELEVATED, rawLux = 131.0, smoothedLux = 120.0,
            shownBrightness = 96, circadianScale = 1.05, dimmingStrength = 12.0, activeProfile = "Default",
        )
        val PAUSED = ACTIVE.copy(
            tier = Tier.NONE, paused = true, pausedByOverride = true, stale = true, activeContext = "Home",
            circadianLocation = CircadianLocationStatus(),
            health = ServiceHealthUiState(degradedMode = true, degradedReason = "sensor"),
        )
        val RULES = listOf(
            ContextRule(
                "home", "Home", "Default", priority = 10,
                triggers = ContextTriggers(
                    wifi = listOf("Home Wi-Fi"), timeRange = listOf("SUNRISE", "22:30"), days = listOf(2, 3, 4, 5, 6),
                    battery = BatteryTrigger(min = 20, onPower = true), location = LocationTrigger(52.0, 5.0, 200.0),
                    apps = listOf("com.example.video"),
                ),
            ),
            ContextRule("video", "", "Outdoors", priority = 1, triggers = ContextTriggers(apps = listOf("a", "b"))),
        )
        val NEW_RULE = ContextRule("new", "", "Default")
        val LICENSES = listOf(
            LicenseGroup(
                "Apache License 2.0", "Apache License\nVersion 2.0, January 2004\nhttp://www.apache.org/licenses/",
                listOf(OssLibrary("androidx.core:core", "Core", "1.17.0", "The Android Open Source Project")),
            ),
        )
    }
}
