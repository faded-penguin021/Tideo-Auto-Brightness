package com.tideo.autobrightness.app.probe

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.TextView
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.GraphicsMode
import java.io.File
import kotlin.test.assertContains
import kotlin.test.assertFalse
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class BrightnessProbeActivityTest {
    private fun texts(view: View): List<TextView> = when (view) {
        is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
        is TextView -> listOf(view)
        else -> emptyList()
    }

    @Test
    fun `an Android version without the call says so and lets the report be copied`() {
        val activity = Robolectric.buildActivity(BrightnessProbeActivity::class.java).setup().get()
        val root = activity.window.decorView
        val bitmap = Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
        root.draw(Canvas(bitmap))
        File("build/ui-renders/brightness-probe.png").apply { parentFile!!.mkdirs() }
            .outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }

        val buttons = texts(root).filterIsInstance<Button>()
        val copy = buttons.single { it.text == "Copy report" }
        assertFalse(copy.isEnabled)
        buttons.single { it.text == "Start test" }.performClick()
        assertContains(texts(root).joinToString("\n") { it.text }, "this Android version lacks the call")
        assertTrue(copy.isEnabled)
    }
}
