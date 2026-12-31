package com.tideo.autobrightness.app.ui

import android.app.Application
import android.content.ComponentName
import android.content.pm.ActivityInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.SystemClock
import android.view.View
import androidx.activity.ComponentActivity
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.BuildConfig
import com.tideo.autobrightness.app.runtime.CircadianLocationStatus
import com.tideo.autobrightness.app.runtime.LiveRuntimeState
import com.tideo.autobrightness.app.runtime.PipelineState
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.settings.toBrightnessCurveConfig
import com.tideo.autobrightness.app.settings.toDynamicScalingConfig
import com.tideo.autobrightness.app.state.DashboardUiState
import com.tideo.autobrightness.app.ui.graph.circadianCurve
import com.tideo.autobrightness.app.ui.screens.CircadianContent
import com.tideo.autobrightness.app.ui.screens.CurveBrightnessContent
import com.tideo.autobrightness.app.ui.screens.DashboardContent
import com.tideo.autobrightness.app.ui.screens.MenuContent
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import com.tideo.autobrightness.domain.brightness.BrightnessEngine
import com.tideo.autobrightness.domain.wizard.OverridePoint
import com.tideo.autobrightness.platform.privilege.Tier
import org.junit.Assume.assumeFalse
import org.junit.Rule
import org.junit.Test
import org.junit.rules.ExternalResource
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import java.util.Date
import java.util.SimpleTimeZone
import java.util.TimeZone
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.roundToInt
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(instrumentedPackages = ["com.tideo.autobrightness.app.ui"])
class StoreScreenshotsTest {

    private val zone = TimeZone.getDefault()

    @get:Rule(order = 0)
    val setUp = object : ExternalResource() {
        override fun before() {
            assumeFalse("DF-053: only the release variant draws the teal; run testReleaseUnitTest -PstoreScreenshots", BuildConfig.DEBUG)
            SystemClock.setCurrentTimeMillis(NOW_MS)
            TimeZone.setDefault(SimpleTimeZone(Math.floorMod(NOW_MS - Date().time, DAY_MS).toInt(), "shot"))
            val app = ApplicationProvider.getApplicationContext<Application>()
            shadowOf(app.packageManager).addOrUpdateActivity(
                ActivityInfo().apply {
                    packageName = app.packageName
                    name = ComponentName(app, ComponentActivity::class.java).className
                    theme = android.R.style.Theme_Material_Light_NoActionBar
                },
            )
        }

        override fun after() {
            TimeZone.setDefault(zone)
            LiveRuntimeState.reset()
        }
    }

    @get:Rule(order = 1)
    val compose = createComposeRule()

    private fun shoot(path: String, content: @Composable () -> Unit) {
        lateinit var view: View
        compose.setContent {
            view = LocalView.current
            TideoTheme { TideoRootSurface(content) }
        }
        compose.waitForIdle()
        listOf("exp_lat", "exp_lon").forEach { tag ->
            compose.onAllNodesWithTag(tag).fetchSemanticsNodes()
                .forEach { assertEquals("", it.config[SemanticsProperties.EditableText].text) }
        }
        val root = view.rootView
        val bitmap = Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
        compose.runOnUiThread { root.draw(Canvas(bitmap)) }
        assertEquals(1440, bitmap.width)
        if (path.startsWith(STORE)) assertEquals(3048, bitmap.height)
        val format = if (path.endsWith(".jpg")) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG
        File("build/store-screenshots/$path").apply { parentFile!!.mkdirs() }
            .outputStream().use { bitmap.compress(format, 95, it) }
    }

    @Test @Config(qualifiers = "w360dp-h740dp-$DARK") fun readme_dashboard() = shoot("$README/dashboard.png") { Dashboard() }
    @Test @Config(qualifiers = "w360dp-h1303dp-$DARK") fun readme_curve() = shoot("$README/curve.png") { Curve() }
    @Test @Config(qualifiers = "w360dp-h1756dp-$DARK") fun readme_circadian() = shoot("$README/circadian.png") { Circadian() }
    @Test @Config(qualifiers = "w360dp-h1355dp-$DARK") fun readme_menu() = shoot("$README/menu.png") { Menu() }
    @Test @Config(qualifiers = PHONE) fun store_dashboard() = shoot("$STORE/1.jpg") { Dashboard() }
    @Test @Config(qualifiers = PHONE) fun store_curve() = shoot("$STORE/2.jpg") { Curve() }
    @Test @Config(qualifiers = PHONE) fun store_circadian() = shoot("$STORE/3.jpg") { Circadian() }
    @Test @Config(qualifiers = PHONE) fun store_menu() = shoot("$STORE/4.jpg") { Menu() }

    @Composable
    private fun Dashboard() = DashboardContent(
        DashboardUiState(
            serviceEnabled = true, serviceRunning = true, tier = Tier.ELEVATED, rawLux = LIVE.lastRawLux,
            smoothedLux = LIVE.smoothedLux, shownBrightness = LIVE.shownBrightness,
            currentBrightness = LIVE.currentBrightness, circadianScale = LIVE.scaleDynamicCompress,
            activeProfile = "Default", lastSampleMs = NOW_MS,
        ),
        onToggleService = {}, onResume = {}, onOpenOnboarding = {}, onBack = {}, canAddTile = true, canAddWidget = true,
    )

    @Composable
    private fun Curve() = CurveBrightnessContent(
        SETTINGS, SETTINGS, emptyList(), epoch = 0, dirty = false, onEdit = {}, onApply = {}, onDiscard = {},
        onBack = {}, onReset = {}, live = LIVE,
        overridePoints = listOf(OverridePoint(3.0, 14.0), OverridePoint(110.0, 46.0), OverridePoint(6500.0, 176.0)),
        previewContext = EmptyCoroutineContext,
    )

    @Composable
    private fun Circadian() {
        LiveRuntimeState.claim(LIVE)
        LiveRuntimeState.publish(LIVE, LIVE, activeContext = null, nowMs = NOW_MS)
        CircadianContent(
            SETTINGS, SETTINGS, epoch = 0, dirty = false, onEdit = {}, onApply = {}, onDiscard = {}, onBack = {},
            onReset = {}, live = LIVE, todayDate = "2026-06-24",
            locationStatus = CircadianLocationStatus(0.0, 0.0), // only hides the "No location yet" card; no coordinate may show
        )
    }

    @Composable
    private fun Menu() = MenuContent(activeContext = null, tier = Tier.ELEVATED, onNavigate = {}, onRecheckPermissions = {})

    private companion object {
        const val DARK = "night-xxxhdpi"
        const val PHONE = "w360dp-h762dp-$DARK"
        const val README = "docs/screenshots"
        const val STORE = "fastlane/metadata/android/en-US/images/phoneScreenshots"
        const val DAY_MS = 86_400_000L
        const val NOW_MS = 1_782_293_400_000L

        val SETTINGS = AabSettings(
            scalingEnabled = true, detectOverrides = true,
            form1A = 5.833, zone1End = 23, form2B = 8.781f, form2C = 16, zone2End = 18_207,
        )

        val LIVE = run {
            val lux = 416.0
            val scale = circadianCurve(
                SETTINGS.toDynamicScalingConfig(), latitude = null, longitude = null, dateEpochSec = NOW_MS / 1000L, pickScale = true,
            ).points.first { it.x == 9.5f }.y.toDouble()
            val curve = SETTINGS.toBrightnessCurveConfig()
            val engine = BrightnessEngine()
            val brightness = engine.calculatedBrightness(lux, curve, scale).roundToInt()
            PipelineState(
                serviceOn = true, smoothedLux = lux, lastRawLux = 421.0, lastSampleMs = NOW_MS, scaleDynamic = scale,
                scaleDynamicCompress = engine.compressedDynamicScale(engine.mapLuxToBrightness(lux, curve), scale, curve).effectiveScale,
                lastAppliedBrightness = brightness, targetBrightness = brightness,
            )
        }
    }
}
