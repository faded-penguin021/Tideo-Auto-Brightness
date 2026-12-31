package com.tideo.autobrightness.app.ui.theme

import androidx.compose.ui.graphics.Color
import com.tideo.autobrightness.BuildConfig

/**
 * AAB brand palette — teal + gold. All values from Tasker scenes, not invented (S12.5a).
 * Dark scheme is faithful; light scheme is derived courtesy (DayNight per brief).
 * See extraction/scenes/about.md for detailed provenance.
 */

// --- Primary teal family (dark blue in debug builds, DD-052) ---
internal val RELEASE_TEAL = Color(0xFF007C63)
val AabTeal = if (BuildConfig.DEBUG) Color(0xFF1565C0) else RELEASE_TEAL             // banner / primary / all "on" indicator dots
val AabTealAccent = if (BuildConfig.DEBUG) Color(0xFF42A5F5) else Color(0xFF00A986)  // lighter accent heading (about.md)
val AabTealLink = if (BuildConfig.DEBUG) Color(0xFF64B5F6) else Color(0xFF00C79E)    // bright link / hyperlink text (about.md)

// --- Gold / amber family ---
val AabGold = Color(0xFFFFC107)        // "strong" accent, warnings, chart current-series

// Chart.js default blue (rgb(54, 162, 235)); Tasker brightness graph curve + override scatter + fit.
val AabChartBlue = Color(0xFF36A2EB)

// --- Neutral surfaces (dark-first, from the scene backgrounds) ---
val AabBackgroundDark = Color(0xFF333333) // scene bg (about.md)
val AabSurfaceDark = Color(0xFF383838)    // card / license box (about.md)
val AabPanelDark = Color(0xFF404040)      // decorative card/panel bg across settings scenes
val AabOnDark = Color(0xFFECECEC)         // legible light text on the charcoal surfaces

// --- Light-scheme neutrals (derived; not in the extraction, kept muted so teal/gold dominate) ---
val AabBackgroundLight = Color(0xFFF6F8F7)
val AabSurfaceLight = Color(0xFFFFFFFF)
val AabSurfaceVariantLight = Color(0xFFDCE5E1)
val AabOnLight = Color(0xFF1A1C1B)
val AabAmberLight = Color(0xFF7A5900)     // DF-046: `secondary` in light theme, where raw gold does not read

// --- Shared semantics ---
val AabErrorDark = Color(0xFFFF8A80)   // DF-058: invalid-field red, one per theme
val AabErrorLight = Color(0xFFB3261E)
val AabOnTeal = Color(0xFFFFFFFF)
val AabOnGold = Color(0xFF2A2000)      // dark text on the gold accent for contrast
