package com.tideo.autobrightness.app.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.test.junit4.createComposeRule
import com.tideo.autobrightness.app.state.ShizukuGrantsUiState
import com.tideo.autobrightness.app.ui.screens.ToolsContent
import com.tideo.autobrightness.app.ui.theme.TideoTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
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
        val root = view.rootView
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
}
