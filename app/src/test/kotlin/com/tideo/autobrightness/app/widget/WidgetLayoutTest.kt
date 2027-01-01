package com.tideo.autobrightness.app.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.util.SizeF
import android.view.View
import android.view.View.MeasureSpec
import android.view.ViewGroup
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.RemoteViews
import android.widget.TextView
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.ui.theme.AabAmberLight
import com.tideo.autobrightness.app.ui.theme.AabErrorDark
import com.tideo.autobrightness.app.ui.theme.AabErrorLight
import com.tideo.autobrightness.app.ui.theme.AabGold
import com.tideo.autobrightness.app.ui.theme.AabOnDark
import com.tideo.autobrightness.app.ui.theme.AabOnLight
import com.tideo.autobrightness.app.ui.theme.AabSurfaceDark
import com.tideo.autobrightness.app.ui.theme.AabSurfaceLight
import com.tideo.autobrightness.app.ui.theme.AabTeal
import com.tideo.autobrightness.app.ui.theme.AabTealAccent
import java.io.File
import kotlin.math.ceil
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.GraphicsMode

/** Lays the widget out at the sizes a launcher gives it, and draws each to `build/ui-renders/widget-*.png`. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class WidgetLayoutTest {
    private val active =
        WidgetModel(true, true, false, brightness = 142, lux = 21450.0, profile = "Default", context = "Night")

    private val context: Context get() = ApplicationProvider.getApplicationContext()

    private fun use(language: String = "en", night: Boolean = false, fontScale: Float = 1f) {
        RuntimeEnvironment.setQualifiers("$language-w411dp-h891dp-${if (night) "night" else "notnight"}-xhdpi")
        RuntimeEnvironment.setFontScale(fontScale)
    }

    private fun widget(name: String, model: WidgetModel, w: Int, h: Int): View {
        val pick = RemoteViews::class.java.getDeclaredMethod("getRemoteViewsToApply", Context::class.java, SizeF::class.java)
        pick.isAccessible = true
        val views = pick.invoke(DashboardWidgetProvider.renderViews(context, model), context, SizeF(w.toFloat(), h.toFloat()))
        val view = (views as RemoteViews).apply(context, FrameLayout(context))
        val (width, height) = px(w) to px(h)
        view.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY))
        view.layout(0, 0, width, height)
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        view.draw(Canvas(bitmap))
        val file = File("build/ui-renders/widget-$name-${w}x$h.png").apply { parentFile!!.mkdirs() }
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return view
    }

    private fun px(dp: Int) = (dp * context.resources.displayMetrics.density).toInt()

    private fun View.all(): List<View> =
        listOf(this) + ((this as? ViewGroup)?.let { g -> (0 until g.childCount).flatMap { g.getChildAt(it).all() } } ?: emptyList())

    private fun View.topIn(root: View): Int = if (this === root) 0 else top + (parent as View).topIn(root)

    private fun View.leftIn(root: View): Int = if (this === root) 0 else left + (parent as View).leftIn(root)

    private fun cutOff(root: View): List<String> = root.all().filterIsInstance<TextView>().filter { text ->
        val lines = text.layout
        text.topIn(root) + text.height > root.height - root.paddingBottom ||
            text.leftIn(root) + text.width > root.width - root.paddingRight ||
            lines.lineCount > 1 || lines.getEllipsisCount(0) > 0 ||
            lines.height > text.height - text.paddingTop - text.paddingBottom ||
            lines.getLineWidth(0) > text.width - text.paddingLeft - text.paddingRight ||
            text is Button && text.height < px(48)
    }.map { it.text.toString() }

    private fun text(root: View, id: Int) = root.findViewById<TextView>(id)

    @Test
    fun smallest_keepsFigureStatusAndAWholeButton() {
        use()
        val root = widget("smallest", active, 180, 110)
        assertEquals("142", text(root, R.id.widget_brightness).text)
        assertEquals("Active", text(root, R.id.widget_status).text)
        val button = root.findViewById<Button>(R.id.widget_toggle)
        assertTrue(button.height >= px(48), "on/off button is ${button.height} px high")
        assertTrue(button.topIn(root) + button.height <= root.height, "on/off button runs off the widget")
    }

    @Test
    fun nothingIsCutOff_atAnySize_inAnyLanguage() {
        val longestStatus = active.copy(running = false)
        val cut = buildList {
            for (language in listOf("en", "b+zh+Hans", "b+zh+Hant")) for (scale in listOf(1f, 1.3f)) {
                use(language, night = language == "b+zh+Hant", fontScale = scale)
                for ((w, h) in SIZES) {
                    cutOff(widget("$language-$scale", longestStatus, w, h)).forEach { add("$language $scale ${w}x$h: $it") }
                }
            }
        }
        assertEquals(emptyList(), cut)
    }

    @Test
    fun eachSize_showsWhatFits_andEveryTapWorks() {
        use()
        val readouts = listOf(R.id.widget_lux, R.id.widget_profile, R.id.widget_context)
        val sizes = mapOf(
            (180 to 110) to emptyList(),
            (210 to 160) to readouts,
            (280 to 220) to readouts + listOf(R.id.widget_title, R.id.widget_reset),
        )
        for ((size, shown) in sizes) {
            val root = widget("size", active, size.first, size.second)
            for (id in shown) assertNotNull(root.findViewById<View>(id), "$size ${context.resources.getResourceEntryName(id)}")
            assertTrue(root.hasOnClickListeners(), "$size: the widget opens the app")
            for (button in root.all().filterIsInstance<Button>()) assertTrue(button.hasOnClickListeners(), "$size ${button.text}")
        }
    }

    @Test
    fun twoRowsHigh_atFullWidth_showsBothButtonsWhole() {
        val longestStatus = active.copy(running = false)
        for (language in listOf("en", "b+zh+Hans", "b+zh+Hant")) for (scale in listOf(1f, 1.3f, 2f)) {
            use(language, night = language == "b+zh+Hant", fontScale = scale)
            val smallest = ceil(180 + 100 * scale).toInt() to ceil(96 + 44 * scale).toInt()
            for ((w, h) in listOf(smallest, 340 to 186, 402 to 179).filter { it.first >= smallest.first && it.second >= smallest.second }) {
                val root = widget("two-rows-$language-$scale", longestStatus, w, h)
                val at = "$language $scale ${w}x$h"
                assertTrue(root.hasOnClickListeners(), "$at: the widget opens the app")
                for (id in listOf(R.id.widget_toggle, R.id.widget_reset, R.id.widget_lux, R.id.widget_profile, R.id.widget_context)) {
                    assertNotNull(root.findViewById<View>(id), "$at has no ${context.resources.getResourceEntryName(id)}")
                }
                for (button in root.all().filterIsInstance<Button>()) assertTrue(button.hasOnClickListeners(), "$at ${button.text}")
                assertEquals(emptyList(), cutOff(root), at)
            }
        }
    }

    @Test
    fun threeRowsHigh_atFullWidth_keepsTheFullLayout() {
        for (scale in listOf(1f, 1.3f)) {
            use(fontScale = scale)
            for ((w, h) in listOf(340 to 220, 340 to 279, 402 to 272)) {
                val root = widget("three-rows-$scale", active, w, h)
                assertNotNull(root.findViewById<View>(R.id.widget_title), "$scale ${w}x$h has no title")
                assertEquals(emptyList(), cutOff(root), "$scale ${w}x$h")
            }
        }
    }

    @Test
    fun captions_areSentenceCase() {
        use()
        val root = widget("captions", active, 280, 220)
        assertEquals(
            listOf("Brightness", "Lux", "Profile", "Context"),
            listOf(R.id.widget_caption_brightness, R.id.widget_caption_lux, R.id.widget_caption_profile, R.id.widget_caption_context)
                .map { text(root, it).text.toString() },
        )
    }

    @Test
    fun status_isAColouredDotAndANeutralWord_inEveryState() {
        val off = active.copy(enabled = false, running = false, brightness = null, lux = null, context = null)
        for (night in listOf(false, true)) {
            use(night = night)
            val waiting = if (night) AabGold else AabAmberLight
            val states = listOf(
                Triple("Off", off, if (night) AabErrorDark else AabErrorLight),
                Triple("Starting…", active.copy(running = false), waiting),
                Triple("Paused", active.copy(paused = true), waiting),
                Triple("Android", active.copy(handedOff = true), AabTeal),
                Triple("Active", active, if (night) AabTealAccent else AabTeal),
            )
            for ((word, model, dot) in states) for ((w, h) in listOf(180 to 110, 280 to 220)) {
                val root = widget("$word-${if (night) "dark" else "light"}", model, w, h)
                val status = text(root, R.id.widget_status)
                assertEquals(word, status.text)
                assertEquals((if (night) AabOnDark else AabOnLight).toArgb(), status.currentTextColor, word)
                val image = assertNotNull(root.all().filterIsInstance<ImageView>().singleOrNull(), "$word has no dot")
                assertEquals(PorterDuffColorFilter(dot.toArgb(), PorterDuff.Mode.SRC_ATOP), image.colorFilter, word)
            }
        }
    }

    @Test
    fun card_followsTheTheme() {
        fun card(night: Boolean): Int {
            use(night = night)
            val root = widget(if (night) "dark" else "light", active, 280, 220)
            return Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
                .also { root.draw(Canvas(it)) }.getPixel(root.width / 2, px(6))
        }
        assertEquals(AabSurfaceLight, Color(card(night = false)))
        assertEquals(AabSurfaceDark, Color(card(night = true)))
    }

    private companion object {
        val SIZES = listOf(180 to 110, 180 to 140, 180 to 190, 204 to 154, 204 to 214, 210 to 220, 280 to 220, 411 to 117)
    }
}
