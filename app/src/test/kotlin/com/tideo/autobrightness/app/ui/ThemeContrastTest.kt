package com.tideo.autobrightness.app.ui

import androidx.compose.material3.ColorScheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import com.tideo.autobrightness.app.ui.theme.AabDarkColorScheme
import com.tideo.autobrightness.app.ui.theme.AabGold
import com.tideo.autobrightness.app.ui.theme.AabLightColorScheme
import com.tideo.autobrightness.app.ui.theme.AabTeal
import com.tideo.autobrightness.app.ui.theme.AabTealAccent
import com.tideo.autobrightness.app.ui.theme.RELEASE_TEAL
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** DF-046: the light theme's text colours. Debug builds draw blue, so the teal is checked by its release value. */
class ThemeContrastTest {

    private val light: ColorScheme = AabLightColorScheme

    private fun assertReadable(name: String, text: Color, surface: Color) {
        val (low, high) = listOf(text.luminance(), surface.luminance()).sorted()
        val ratio = (high + 0.05f) / (low + 0.05f)
        assertTrue(ratio >= 4.5f, "$name is $ratio:1")
    }

    @Test
    fun lightSecondaryText_isReadableOnEverySurfaceItIsUsedOn() {
        assertReadable("secondary on surface", light.secondary, light.surface)
        assertReadable("secondary on background", light.secondary, light.background)
        assertReadable("secondary on surfaceVariant", light.secondary, light.surfaceVariant)
        assertReadable("secondary on surfaceContainerHigh", light.secondary, light.surfaceContainerHigh)
        assertReadable("onSecondary on secondary", light.onSecondary, light.secondary)
    }

    @Test
    fun lightTertiaryText_isReadableOnEverySurfaceItIsUsedOn() {
        assertEquals(AabTeal, light.tertiary)
        assertReadable("release teal on surface", RELEASE_TEAL, light.surface)
        assertReadable("release teal on background", RELEASE_TEAL, light.background)
    }

    @Test
    fun darkAccents_stay() {
        assertEquals(AabGold, AabDarkColorScheme.secondary)
        assertEquals(AabTealAccent, AabDarkColorScheme.tertiary)
    }
}
