package com.tideo.autobrightness.app.ui.graph

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.ui.theme.Dimens
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.pow

/** Whether an axis is drawn on a linear or base-10 logarithmic scale. */
enum class AxisScale { Linear, Log10 }

/** One polyline series in data-space coordinates (x,y). [dashed] draws a dashed stroke (reference lines). */
data class ChartSeries(
    val label: String,
    val points: List<Offset>,
    val color: Color,
    val strokeWidthPx: Float = 4f,
    val dashed: Boolean = false,
    /** Whether this series appears in the legend (override scatter etc. opt out). */
    val inLegend: Boolean = true,
    /** Map this series against the RIGHT (secondary) y-axis instead of the left (S13d — dual-axis
     *  dimming graph). Requires [ChartCanvas]'s `secondaryYRange` to be set; ignored otherwise. */
    val onSecondaryAxis: Boolean = false,
)

/** A reference line: vertical at data-[x] or horizontal at data-[y] (e.g. a threshold or marker). */
data class ChartMarker(
    val color: Color,
    val x: Float? = null,
    val y: Float? = null,
    val label: String? = null,
)

/**
 * A set of tappable scatter points (data-space) drawn as larger dots — the recorded manual-override
 * training points. [onTap] receives the data-space point nearest the touch (within the dot radius),
 * enabling tap-to-delete (S12.7g / F36).
 */
data class ChartScatter(
    val points: List<Offset>,
    val color: Color,
    val radiusPx: Float = 12f,
    val onTap: ((Offset) -> Unit)? = null,
)

/**
 * Reusable Compose-Canvas chart engine with axes, ticks (1/2/5×10ⁿ step), gridlines, polylines,
 * markers, axis titles, legend, draggable scrub, and tappable scatter. D-104: generic label staggering
 * prevents collision. Keep generic; don't special-case here.
 */
@Composable
fun ChartCanvas(
    series: List<ChartSeries>,
    xRange: ClosedFloatingPointRange<Float>,
    yRange: ClosedFloatingPointRange<Float>,
    modifier: Modifier = Modifier,
    xScale: AxisScale = AxisScale.Linear,
    markers: List<ChartMarker> = emptyList(),
    scatter: ChartScatter? = null,
    xAxisLabel: String? = null,
    yAxisLabel: String? = null,
    /** Optional secondary (right) y-axis range; series with `onSecondaryAxis=true` map against it. */
    secondaryYRange: ClosedFloatingPointRange<Float>? = null,
    secondaryYAxisLabel: String? = null,
    /** Custom formatter for linear x-axis tick labels (e.g. hour → "HH:MM"); null = default numeric. */
    xTickFormatter: ((Float) -> String)? = null,
    showLegend: Boolean = false,
    interactive: Boolean = false,
    /** A2 (D-156): TalkBack text alternative. */
    contentDescription: String? = null,
    height: Dp = 240.dp,
    axisColor: Color = Color.Gray,
    gridColor: Color = Color.Gray.copy(alpha = 0.25f),
    labelColor: Color = Color.Gray,
) {
    val measurer = rememberTextMeasurer()
    val labelStyle = TextStyle(color = labelColor, fontSize = 9.sp)
    val readoutStyle = TextStyle(color = labelColor, fontSize = 10.sp)
    val density = LocalDensity.current
    // Height cap for reachability in a low window: a phone held sideways, or split screen.
    val lowWindow = LocalConfiguration.current.screenHeightDp.dp < Dimens.lowWindowHeight
    val effectiveHeight = if (lowWindow) height.coerceAtMost(160.dp) else height
    val leftPad = with(density) { (if (yAxisLabel != null) 46.dp else 34.dp).toPx() }
    val bottomPad = with(density) { (if (xAxisLabel != null) 32.dp else 18.dp).toPx() }
    val topPad = with(density) { 8.dp.toPx() }
    val rightPad = with(density) { (if (secondaryYRange != null) 46.dp else 10.dp).toPx() }

    var scrubPx by remember { mutableStateOf<Float?>(null) }

    // Tasker: task663 "_GenerateGraph" — D-023 Graph Metrics (%AAB_Debug 7), DC-001: time each
    // (re)generation. Deduped by content signature so scrub/recompose redraws are not re-timed; null
    // off this debug level → no timing work. Plain holder (not State): mutating it never recomposes.
    val graphMetrics = LocalGraphMetricsSink.current
    val lastGraphSig = remember { intArrayOf(Int.MIN_VALUE) }

    Column(modifier = modifier.fillMaxWidth()) {
        if (showLegend) ChartLegend(series.filter { it.inLegend }, scatter, labelColor)

        var canvasModifier: Modifier = Modifier.fillMaxWidth().height(effectiveHeight)
        if (interactive) {
            canvasModifier = canvasModifier.pointerInput(Unit) {
                // Horizontal-only: vertical drag scrolls parent; horizontal drives scrub.
                detectHorizontalDragGestures(
                    onDragEnd = { scrubPx = null },
                    onDragCancel = { scrubPx = null },
                ) { change, _ -> scrubPx = change.position.x }
            }
        }
        if (scatter?.onTap != null || interactive) {
            canvasModifier = canvasModifier.pointerInput(scatter) {
                detectTapGestures { tap ->
                    val plotLeft = leftPad
                    val plotW = (size.width - rightPad - plotLeft).coerceAtLeast(1f)
                    val plotTop = topPad
                    val plotBottom = size.height - bottomPad
                    val plotH = (plotBottom - plotTop).coerceAtLeast(1f)
                    val hit = scatter?.let { sc ->
                        val pxPoints = sc.points.map {
                            Offset(
                                xToPx(it.x, xScale, xRange, plotLeft, plotW),
                                yToPx(it.y, yRange, plotTop, plotH),
                            )
                        }
                        val idx = nearestIndex(pxPoints, tap, sc.radiusPx * 1.8f)
                        if (idx >= 0) sc.points[idx] else null
                    }
                    when {
                        hit != null -> scatter?.onTap?.invoke(hit)
                        interactive -> scrubPx = tap.x
                    }
                }
            }
        }
        // D-156: TalkBack access for leaf Canvas node.
        contentDescription?.let { cd ->
            canvasModifier = canvasModifier.semantics { this.contentDescription = cd }
        }

        Canvas(modifier = canvasModifier) {
            val drawStartNanos = if (graphMetrics != null) System.nanoTime() else 0L
            val plotLeft = leftPad
            val plotRight = size.width - rightPad
            val plotTop = topPad
            val plotBottom = size.height - bottomPad
            val plotW = (plotRight - plotLeft).coerceAtLeast(1f)
            val plotH = (plotBottom - plotTop).coerceAtLeast(1f)

            fun toPxX(x: Float) = xToPx(x, xScale, xRange, plotLeft, plotW)
            fun toPxY(y: Float) = yToPx(y, yRange, plotTop, plotH)
            fun toPxYSec(y: Float) = yToPx(y, secondaryYRange ?: yRange, plotTop, plotH)

            drawAxisTicks(
                xScale, xRange, yRange, measurer, labelStyle, gridColor,
                plotLeft, plotRight, plotTop, plotBottom, ::toPxX, ::toPxY, xTickFormatter,
            )
            // Right-side ticks for the secondary axis (no gridlines — they belong to the left axis).
            if (secondaryYRange != null) {
                niceTicks(secondaryYRange.start, secondaryYRange.endInclusive).forEach { v ->
                    val py = toPxYSec(v)
                    val txt = measurer.measure(formatTick(v), labelStyle)
                    drawText(txt, topLeft = Offset(plotRight + 4f, py - txt.size.height / 2f))
                }
            }

            drawLine(axisColor, Offset(plotLeft, plotTop), Offset(plotLeft, plotBottom), 2f)
            drawLine(axisColor, Offset(plotLeft, plotBottom), Offset(plotRight, plotBottom), 2f)
            if (secondaryYRange != null) {
                drawLine(axisColor, Offset(plotRight, plotTop), Offset(plotRight, plotBottom), 2f)
            }

            xAxisLabel?.let {
                val t = measurer.measure(it, labelStyle)
                drawText(t, topLeft = Offset((plotLeft + plotRight) / 2f - t.size.width / 2f, size.height - t.size.height - 1f))
            }
            yAxisLabel?.let {
                val t = measurer.measure(it, labelStyle)
                // rotate -90° around its centre, parked along the left edge.
                val cx = t.size.width / 2f
                val cy = (plotTop + plotBottom) / 2f
                rotate(degrees = -90f, pivot = Offset(cx, cy)) {
                    drawText(t, topLeft = Offset(cx - t.size.width / 2f, cy - t.size.height / 2f))
                }
            }
            secondaryYAxisLabel?.let {
                val t = measurer.measure(it, labelStyle)
                val cx = size.width - t.size.height / 2f
                val cy = (plotTop + plotBottom) / 2f
                rotate(degrees = 90f, pivot = Offset(cx, cy)) {
                    drawText(t, topLeft = Offset(cx - t.size.width / 2f, cy - t.size.height / 2f))
                }
            }

            markers.forEach { m ->
                m.x?.let { drawLine(m.color, Offset(toPxX(it), plotTop), Offset(toPxX(it), plotBottom), 2f) }
                m.y?.let { drawLine(m.color, Offset(plotLeft, toPxY(it)), Offset(plotRight, toPxY(it)), 2f) }
            }

            series.forEach { s ->
                val mapY: (Float) -> Float = if (s.onSecondaryAxis) ::toPxYSec else ::toPxY
                if (s.points.size < 2) {
                    s.points.firstOrNull()?.let { p ->
                        drawCircle(s.color, radius = 5f, center = Offset(toPxX(p.x), mapY(p.y)))
                    }
                    return@forEach
                }
                val path = Path()
                s.points.forEachIndexed { i, p ->
                    val px = toPxX(p.x)
                    val py = mapY(p.y)
                    if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
                }
                val effect = if (s.dashed) PathEffect.dashPathEffect(floatArrayOf(14f, 10f)) else null
                drawPath(path, s.color, style = Stroke(width = s.strokeWidthPx, pathEffect = effect))
            }

            scatter?.points?.forEach { p ->
                val c = Offset(toPxX(p.x), toPxY(p.y))
                drawCircle(scatter.color, radius = scatter.radiusPx, center = c)
                drawCircle(Color.White, radius = scatter.radiusPx, center = c, style = Stroke(width = 2f))
            }

            val markerLabels = markers.mapNotNull { m ->
                if (m.x == null || m.label == null) return@mapNotNull null
                toPxX(m.x) to measurer.measure(m.label, TextStyle(color = m.color, fontSize = 8.sp))
            }
            val labelBounds = placeMarkerLabels(
                markerLabels.map { (lineX, text) -> MarkerLabel(lineX, text.size.width.toFloat(), text.size.height.toFloat()) },
                horizontalLines = markers.mapNotNull { m -> m.y?.let(::toPxY) },
                plot = Rect(plotLeft, plotTop, plotRight, plotBottom),
            )
            markerLabels.zip(labelBounds) { (_, text), bounds ->
                rotate(degrees = -90f, pivot = bounds.center) {
                    drawText(text, topLeft = bounds.center - Offset(text.size.width / 2f, text.size.height / 2f))
                }
            }

            val sx = scrubPx
            if (interactive && sx != null) {
                val px = sx.coerceIn(plotLeft, plotRight)
                drawLine(axisColor, Offset(px, plotTop), Offset(px, plotBottom), 1.5f)
                val dataX = pxToX(px, xScale, xRange, plotLeft, plotW)
                val lines = buildList {
                    add("x: ${xTickFormatter?.invoke(dataX) ?: formatReadout(dataX)}")
                    series.filter { it.inLegend && it.points.size >= 2 }.forEach { s ->
                        seriesValueAt(s.points, dataX)?.let { v ->
                            val py = if (s.onSecondaryAxis) toPxYSec(v) else toPxY(v)
                            drawCircle(s.color, radius = 5f, center = Offset(px, py))
                            add("${s.label}: ${formatReadout(v)}")
                        }
                    }
                }
                drawReadoutBox(measurer, readoutStyle, lines, px, plotLeft, plotRight, plotTop, gridColor, axisColor)
            }

            if (graphMetrics != null) {
                val sig = graphSignature(series, xRange, yRange, markers, scatter?.points)
                if (sig != lastGraphSig[0]) {
                    lastGraphSig[0] = sig
                    graphMetrics.onChartDrawn((System.nanoTime() - drawStartNanos) / 1_000_000.0)
                }
            }
        }
    }
}

@Composable
private fun ChartLegend(series: List<ChartSeries>, scatter: ChartScatter?, labelColor: Color) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 2.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        series.forEach { s ->
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.testTag("legend_${s.label}")) {
                Canvas(modifier = Modifier.width(22.dp).height(8.dp)) {
                    val y = size.height / 2f
                    val effect = if (s.dashed) PathEffect.dashPathEffect(floatArrayOf(8f, 6f)) else null
                    drawLine(s.color, Offset(0f, y), Offset(size.width, y), strokeWidth = 4f, pathEffect = effect)
                }
                Text(
                    "  ${s.label}",
                    style = MaterialTheme.typography.labelSmall,
                    color = labelColor,
                )
            }
        }
        if (scatter != null && scatter.points.isNotEmpty()) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.testTag("legend_points")) {
                Canvas(modifier = Modifier.size(10.dp)) {
                    drawCircle(scatter.color, radius = size.minDimension / 2f, center = center)
                }
                Text(stringResource(R.string.chart_overrides_label), style = MaterialTheme.typography.labelSmall, color = labelColor)
            }
        }
    }
}

private fun xToPx(x: Float, xScale: AxisScale, xRange: ClosedFloatingPointRange<Float>, plotLeft: Float, plotW: Float): Float =
    when (xScale) {
        AxisScale.Linear -> {
            val span = (xRange.endInclusive - xRange.start).takeIf { it != 0f } ?: 1f
            plotLeft + (x - xRange.start) / span * plotW
        }
        AxisScale.Log10 -> {
            val lo = log10(xRange.start.coerceAtLeast(1e-3f))
            val hi = log10(xRange.endInclusive.coerceAtLeast(lo + 1e-3f))
            val v = log10(x.coerceAtLeast(1e-3f))
            plotLeft + ((v - lo) / (hi - lo)) * plotW
        }
    }

private fun pxToX(px: Float, xScale: AxisScale, xRange: ClosedFloatingPointRange<Float>, plotLeft: Float, plotW: Float): Float =
    when (xScale) {
        AxisScale.Linear -> {
            val span = xRange.endInclusive - xRange.start
            xRange.start + (px - plotLeft) / plotW * span
        }
        AxisScale.Log10 -> {
            val lo = log10(xRange.start.coerceAtLeast(1e-3f))
            val hi = log10(xRange.endInclusive.coerceAtLeast(lo + 1e-3f))
            10f.pow(lo + (px - plotLeft) / plotW * (hi - lo))
        }
    }

private fun yToPx(y: Float, yRange: ClosedFloatingPointRange<Float>, plotTop: Float, plotH: Float): Float {
    val span = (yRange.endInclusive - yRange.start).takeIf { it != 0f } ?: 1f
    return plotTop + plotH - (y - yRange.start) / span * plotH
}

private fun DrawScope.drawReadoutBox(
    measurer: TextMeasurer,
    style: TextStyle,
    lines: List<String>,
    scrubPx: Float,
    plotLeft: Float,
    plotRight: Float,
    plotTop: Float,
    bgColor: Color,
    borderColor: Color,
) {
    if (lines.isEmpty()) return
    val measured = lines.map { measurer.measure(it, style) }
    val boxW = (measured.maxOf { it.size.width } + 12f)
    val lineH = measured.first().size.height.toFloat()
    val boxH = lineH * lines.size + 10f
    // place to the right of the scrub line unless it would clip the right edge.
    val left = if (scrubPx + 10f + boxW < plotRight) scrubPx + 10f else scrubPx - 10f - boxW
    val top = plotTop + 4f
    drawRoundRect(
        color = bgColor.copy(alpha = 0.92f),
        topLeft = Offset(left, top),
        size = androidx.compose.ui.geometry.Size(boxW, boxH),
        cornerRadius = androidx.compose.ui.geometry.CornerRadius(6f, 6f),
    )
    measured.forEachIndexed { i, t ->
        drawText(t, topLeft = Offset(left + 6f, top + 5f + i * lineH))
    }
}

private fun DrawScope.drawAxisTicks(
    xScale: AxisScale,
    xRange: ClosedFloatingPointRange<Float>,
    yRange: ClosedFloatingPointRange<Float>,
    measurer: TextMeasurer,
    labelStyle: TextStyle,
    gridColor: Color,
    plotLeft: Float,
    plotRight: Float,
    plotTop: Float,
    plotBottom: Float,
    xToPx: (Float) -> Float,
    yToPx: (Float) -> Float,
    xTickFormatter: ((Float) -> String)? = null,
) {
    niceTicks(yRange.start, yRange.endInclusive).forEach { v ->
        val py = yToPx(v)
        drawLine(gridColor, Offset(plotLeft, py), Offset(plotRight, py), 1f)
        val txt = measurer.measure(formatTick(v), labelStyle)
        drawText(txt, topLeft = Offset(0f, py - txt.size.height / 2f))
    }

    when (xScale) {
        AxisScale.Linear -> {
            niceTicks(xRange.start, xRange.endInclusive).forEach { v ->
                val px = xToPx(v)
                drawLine(gridColor, Offset(px, plotTop), Offset(px, plotBottom), 1f)
                val txt = measurer.measure(xTickFormatter?.invoke(v) ?: formatTick(v), labelStyle)
                drawText(txt, topLeft = Offset(px - txt.size.width / 2f, plotBottom + 2f))
            }
        }
        AxisScale.Log10 -> {
            val lo = floor(log10(xRange.start.coerceAtLeast(1e-3f))).toInt()
            val hi = kotlin.math.ceil(log10(xRange.endInclusive.coerceAtLeast(1e-3f))).toInt()
            for (d in lo..hi) {
                val v = 10f.pow(d)
                if (v < xRange.start || v > xRange.endInclusive) continue
                val px = xToPx(v)
                drawLine(gridColor, Offset(px, plotTop), Offset(px, plotBottom), 1f)
                val txt = measurer.measure(formatDecade(d), labelStyle)
                drawText(txt, topLeft = Offset(px - txt.size.width / 2f, plotBottom + 2f))
            }
        }
    }
}

/** "Nice" ticks using 1/2/5×10ⁿ step (F55). */
internal fun niceTicks(min: Float, max: Float, target: Int = 5): List<Float> {
    val span = max - min
    if (span <= 0f || target < 1) return listOf(min)
    val rawStep = span / target
    val mag = 10.0.pow(floor(log10(rawStep.toDouble()))).toFloat()
    val norm = rawStep / mag
    val niceNorm = when {
        norm < 1.5f -> 1f
        norm < 3f -> 2f
        norm < 7f -> 5f
        else -> 10f
    }
    val step = niceNorm * mag
    val first = kotlin.math.ceil(min / step) * step
    val ticks = mutableListOf<Float>()
    var v = first
    var guard = 0
    while (v <= max + step * 1e-3f && guard < 1000) {
        ticks.add(v)
        v += step
        guard++
    }
    return ticks
}

internal fun seriesValueAt(points: List<Offset>, x: Float): Float? {
    if (points.size < 2) return points.firstOrNull()?.takeIf { abs(it.x - x) < 1e-3f }?.y
    if (x < points.first().x || x > points.last().x) return null
    for (i in 0 until points.size - 1) {
        val a = points[i]
        val b = points[i + 1]
        if (x in a.x..b.x || x in b.x..a.x) {
            val dx = b.x - a.x
            if (abs(dx) < 1e-6f) return a.y
            val t = (x - a.x) / dx
            return a.y + t * (b.y - a.y)
        }
    }
    return null
}

internal data class MarkerLabel(val lineX: Float, val length: Float, val thickness: Float)

/** D-104, DF-021: bounds of each upright label beside its line, in the first free row, in the order given. */
internal fun placeMarkerLabels(labels: List<MarkerLabel>, horizontalLines: List<Float>, plot: Rect): List<Rect> {
    val gap = 4f
    val placed = mutableMapOf<Int, Rect>()
    labels.indices.sortedBy { labels[it].lineX }.forEach { i ->
        val label = labels[i]
        val rightOfLine = label.lineX + gap
        val left = if (rightOfLine + label.thickness <= plot.right) rightOfLine else label.lineX - gap - label.thickness
        val topRow = plot.top + 2f
        val rows = (listOf(topRow) + placed.values.map { it.bottom + gap } + horizontalLines.map { it + gap })
            .filter { it >= topRow }
            .sorted()
            .map { top -> Rect(left, top, left + label.thickness, top + label.length) }
        val free = rows.filter { row -> row.bottom <= plot.bottom && placed.values.none(row::overlaps) }
        placed[i] = free.firstOrNull { row -> horizontalLines.none { it in row.top..row.bottom } }
            ?: free.firstOrNull()
            ?: rows.first()
    }
    return labels.indices.map(placed::getValue)
}

internal fun nearestIndex(points: List<Offset>, target: Offset, maxDist: Float): Int {
    var best = -1
    var bestD = maxDist
    points.forEachIndexed { i, p ->
        val d = (p - target).getDistance()
        if (d <= bestD) {
            bestD = d
            best = i
        }
    }
    return best
}

// D-023/DC-001: content signature of a chart's plotted inputs — equal inputs ⇒ equal value, so a
// redraw with unchanged data (scrub, recompose) is not re-timed. Excludes ChartScatter.onTap: a fresh
// lambda each recompose would defeat the dedupe, so scatter contributes only its points.
internal fun graphSignature(
    series: List<ChartSeries>,
    xRange: ClosedFloatingPointRange<Float>,
    yRange: ClosedFloatingPointRange<Float>,
    markers: List<ChartMarker>,
    scatterPoints: List<Offset>?,
): Int {
    var h = series.hashCode()
    h = 31 * h + xRange.hashCode()
    h = 31 * h + yRange.hashCode()
    h = 31 * h + markers.hashCode()
    h = 31 * h + (scatterPoints?.hashCode() ?: 0)
    return h
}

private fun formatTick(v: Float): String =
    if (v >= 1000f || v == v.toInt().toFloat()) v.toInt().toString() else "%.2f".format(v)

/** Scrub-tooltip format: ~3 sig figs by magnitude, trailing zeros trimmed. */
private fun formatReadout(v: Float): String {
    val a = abs(v)
    val s = when {
        a == 0f -> "0"
        a >= 1000f -> v.toInt().toString()
        a >= 100f -> "%.0f".format(v)
        a >= 10f -> "%.1f".format(v)
        a >= 1f -> "%.2f".format(v)
        a >= 0.1f -> "%.3f".format(v)
        else -> "%.4f".format(v)
    }
    return if ('.' in s) s.trimEnd('0').trimEnd('.') else s
}

private fun formatDecade(d: Int): String = when {
    d < 0 -> "%.2f".format(10.0.pow(d))
    d <= 3 -> 10.0.pow(d).toInt().toString()
    else -> "1e$d"
}
