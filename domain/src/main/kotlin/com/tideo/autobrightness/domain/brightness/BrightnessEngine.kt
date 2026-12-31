package com.tideo.autobrightness.domain.brightness

import com.tideo.autobrightness.domain.circadian.DynamicScaleEngine
import com.tideo.autobrightness.domain.circadian.DynamicScaleInput
import com.tideo.autobrightness.domain.circadian.DynamicScaleResult
import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

/*
 * ROUNDING-MODE CONTRACT: Tideo reproduces three DISTINCT rounding idioms from the source project for bit-for-bit identity to golden vectors (D-028/D-030):
 *   1. `Math.round(x * 10^n) / 10^n` (round3/roundN): ties toward +∞, NOT banker's rounding.
 *   2. `new BigDecimal(x).setScale(scale, HALF_UP)`: exact-binary double constructor (not valueOf).
 *   3. NO clamping where source omits it: lux_alpha not clamped to [0,1] (D-010(a)); ^0.33 bases not coerceAtLeast'd; post-curve not re-clamped (D-010(b)).
 * Do NOT "simplify" to kotlin.math.round/%.2f — these are immutable fixtures for parity.
 */

// Tasker task548 result: calculated brightness (round1) + compressed scale (%AAB_ScaleDynamicCompress, read by task561).
data class CompressedScaleResult(val calculatedBrightness: Double, val effectiveScale: Double)

class BrightnessEngine {
    companion object {
        // Tasker task535 A3b (was task544 act28/29) / prof759 / task545: lux_alpha factor while %AAB_Proximity is "near" (DD-024).
        const val PROXIMITY_ALPHA_DAMP = 0.1

        const val MAX_SETTLING_STEPS = 20

        /** DC-070: the band, stretched to hold the reading where task546's `< 0.2` case or 0-dp rounding leave it out. */
        fun settledRange(band: Pair<Double, Double>, reading: Double): ClosedFloatingPointRange<Double> =
            minOf(band.first, band.second, reading)..maxOf(band.first, band.second, reading)
    }

    fun evaluate(input: BrightnessPolicyInput): BrightnessPolicyOutput {
        input.overrides.manualBrightness?.let { manual ->
            return BrightnessPolicyOutput(
                targetBrightness = manual.coerceIn(input.curve.minBrightness, input.curve.maxBrightness),
                transitionDurationMs = 0,
                animationSteps = 1,
                animationWaitMs = 0,
                luxAlpha = 1.0,
                dimmingAlpha = 0.0,
                smoothedLux = input.lux,
                dynamicThreshold = 0.0,
                thresholdLow = input.lux,
                thresholdHigh = input.lux,
                scaleDynamic = 1.0,
                scaleDynamicCompress = 1.0,
            )
        }

        val prev = input.previous
        // Tasker task554 act1: %AAB_LastRawLux, the centre of every band this reading stores.
        val lastRawLux = bigScale(input.lux, 3)
        val outcome: EvaluationOutcome
        val smoothedLux: Double
        val luxAlpha: Double
        val dynamicThreshold: Double
        val threshDynamicPercent: Double
        val absThresholds: Pair<Double, Double>
        if (prev == null) {
            // Tasker task544 act10–16 first run; act14 seeds a 0 % band at the reading (parity_gaps gap-08).
            outcome = EvaluationOutcome.FIRST_RUN
            smoothedLux = input.lux
            luxAlpha = 1.0
            dynamicThreshold = 0.0
            threshDynamicPercent = 0.0
            absThresholds = input.lux to input.lux
        } else {
            dynamicThreshold = dynamicThreshold(input.lux, prev.smoothedLux, input.thresholds)
            val relativeChange = round3(abs(input.lux - prev.smoothedLux) / (prev.smoothedLux + 1.0))
            // Tasker task544 act19–23 stop below the threshold; act35 passes the new smoothed lux as par1.
            val stop = relativeChange < dynamicThreshold
            val smoothed = if (stop) {
                prev.smoothedLux to 0.0
            } else {
                smoothLux(
                    rawLux = input.lux,
                    previousSmoothedLux = prev.smoothedLux,
                    thresholdDynamicPercent = prev.threshDynamicPercent,
                    deltaFactor = input.thresholds.deltaFactor,
                    zone1End = input.thresholds.zone1End,
                    proximityNear = input.proximityNear,
                )
            }
            val par1 = if (stop) input.lux else smoothed.first
            threshDynamicPercent = thresholdPercent(par1, dynamicThreshold)
            absThresholds = absoluteThresholds(par1, lastRawLux, dynamicThreshold)
            val placed = if (input.settlingStep > 0) {
                settlingPlacement(prev.smoothedLux, smoothed.first, lastRawLux, absThresholds, input.settlingStep)
            } else {
                null
            }
            outcome = when {
                placed != null -> EvaluationOutcome.SETTLED
                stop -> EvaluationOutcome.DEAD_BAND_STOP
                else -> EvaluationOutcome.SMOOTHED
            }
            smoothedLux = placed?.first ?: smoothed.first
            luxAlpha = placed?.second ?: smoothed.second
        }

        val mappedBrightness = mapLuxToBrightness(smoothedLux, input.curve)
        val dynamic = if (input.dynamicScaling.enabled) dynamicScale(input.time, input.dynamicScaling, input.context) else null
        val scaleDynamic = dynamic?.scaleDynamic ?: input.overrides.baseScaleOverride ?: 1.0

        // Tasker task661 act10-14: ScalingUse → task548 taper; else linear mapped*Scale+Offset.
        val scaleResult = if (input.curve.scalingUse) {
            compressedDynamicScale(mappedBrightness, scaleDynamic, input.curve)
        } else {
            CompressedScaleResult(
                calculatedBrightness = mappedBrightness * input.curve.scale + input.curve.offset,
                effectiveScale = scaleDynamic,
            )
        }
        // Tasker task661 act16-21: clamp [MinBright, MaxBright] AFTER scaling; Math.round (ties toward +∞); Long first, DD-012.
        val targetBrightness = Math.round(scaleResult.calculatedBrightness)
            .coerceIn(input.curve.minBrightness.toLong(), input.curve.maxBrightness.toLong()).toInt()
        val exactBrightness = scaleResult.calculatedBrightness.takeUnless { it.isNaN() }
            ?.coerceIn(input.curve.minBrightness.toDouble(), input.curve.maxBrightness.toDouble())
            ?: targetBrightness.toDouble()

        val (steps, wait, throttle) = calculateAnimation(
            alpha = luxAlpha,
            animation = input.animation,
            cycleTimeMs = prev?.cycleTimeMs,
        )

        val dimmingAlpha = dimmingAlpha(targetBrightness, input.curve.minBrightness)

        return BrightnessPolicyOutput(
            targetBrightness = targetBrightness,
            transitionDurationMs = throttle,
            animationSteps = steps,
            animationWaitMs = wait,
            luxAlpha = luxAlpha,
            dimmingAlpha = dimmingAlpha,
            smoothedLux = smoothedLux,
            dynamicThreshold = dynamicThreshold,
            thresholdLow = absThresholds.first,
            thresholdHigh = absThresholds.second,
            scaleDynamic = scaleDynamic,
            scaleDynamicCompress = scaleResult.effectiveScale,
            dimDynamic = dynamic?.dimDynamic,
            outcome = outcome,
            threshDynamicPercent = threshDynamicPercent,
            lastRawLux = lastRawLux,
            exactBrightness = exactBrightness,
        )
    }

    // DC-070: a settling step that stalls outside the range, or the last one allowed, lands on its nearest edge.
    private fun settlingPlacement(
        from: Double,
        stepped: Double,
        reading: Double,
        band: Pair<Double, Double>,
        step: Int,
    ): Pair<Double, Double>? {
        val range = settledRange(band, reading)
        if (stepped in range) return null
        val progressed = abs(stepped - reading) < abs(from - reading)
        if (progressed && step < MAX_SETTLING_STEPS) return null
        val edge = (if (progressed) stepped else from).coerceIn(range)
        val alpha = (from - edge) / (from - reading)
        return edge to alpha
    }

    fun smoothLux(
        rawLux: Double,
        previousSmoothedLux: Double,
        thresholdDynamicPercent: Double,
        deltaFactor: Double,
        zone1End: Double,
        proximityNear: Boolean = false,
    ): Pair<Double, Double> {
        val luxDelta = round3(abs((rawLux - previousSmoothedLux) / (previousSmoothedLux + 1.0)))
        val effectiveDelta = round3(luxDelta - (thresholdDynamicPercent / 100.0))
        // Tasker task535: lux_alpha NOT clamped to [0,1] (D-010(a)); A3b damps it before the blend while near (DD-024).
        val undamped = round3(1.0 - exp(-deltaFactor * effectiveDelta))
        val luxAlpha = if (proximityNear) round3(undamped * PROXIMITY_ALPHA_DAMP) else undamped
        val smoothed = rawLux * luxAlpha + previousSmoothedLux * (1.0 - luxAlpha)
        // Tasker task535: BigDecimal(raw).setScale(2|0, HALF_UP) — exact-binary constructor.
        val rounded = if (smoothed < zone1End) bigScale(smoothed, 2) else bigScale(smoothed, 0)
        return rounded to luxAlpha
    }

    fun dynamicThreshold(rawLux: Double, smoothedLux: Double, cfg: ThresholdConfig): Double {
        val logLux = log10(smoothedLux + 1.0)
        val exponent = -cfg.threshSteepness * (logLux - cfg.threshMidpoint)
        val threshSig = round3(cfg.threshDim + (cfg.threshBright - cfg.threshDim) / (1.0 + exp(exponent)))
        val threshLow = round3(cfg.threshDark - ((cfg.threshDark - cfg.threshDim) / cfg.zone1End) * smoothedLux)
        return if (smoothedLux < cfg.zone1End) threshLow else threshSig
    }

    fun thresholdPercent(currentLux: Double, dynamicThreshold: Double): Double =
        if (currentLux < 0.2) 1.0 else bigScale(dynamicThreshold * 100.0, if (currentLux < 10) 2 else 0)

    fun absoluteThresholds(currentLux: Double, lastRawLux: Double, dynamicThreshold: Double): Pair<Double, Double> {
        // Tasker task546: par1 < 0.2 → ("1","0","0.1") special-case.
        if (currentLux < 0.2) return 0.0 to 0.1
        val dynamicPercent = dynamicThreshold * 100.0
        val low = lastRawLux * (1.0 - (dynamicPercent / 100.0))
        val high = lastRawLux * (1.0 + (dynamicPercent / 100.0))
        // Tasker task546: BigDecimal HALF_UP, 2-dp if par1 < 10, else 0-dp.
        val scale = if (currentLux < 10) 2 else 0
        return bigScale(low, scale) to bigScale(high, scale)
    }

    fun mapLuxToBrightness(smoothedLux: Double, cfg: BrightnessCurveConfig): Double {
        // Tasker task661: NO coerceAtLeast on ^0.33 bases, NO clamp to [min,max] here (D-010(b)).
        return when {
            smoothedLux < cfg.zone1End -> cfg.form1A * sqrt(smoothedLux)
            smoothedLux < cfg.zone2End -> cfg.form2A + cfg.form2B * (
                (smoothedLux - cfg.form2C).pow(0.33) -
                    (cfg.zone1End - cfg.form2C).pow(0.33)
                )
            else -> cfg.maxBrightness - (cfg.form3A / smoothedLux) * cfg.maxBrightness
        }
    }

    fun compressedDynamicScale(mappedBrightness: Double, scaleDynamic: Double, cfg: BrightnessCurveConfig): CompressedScaleResult {
        if (mappedBrightness == 0.0) return CompressedScaleResult(cfg.minBrightness.toDouble(), scaleDynamic)
        val exponent = round3(-cfg.taperSteepness * (mappedBrightness - cfg.taperMidpoint))
        val compressionFactor = round3(1.0 / (1.0 + exp(exponent)))
        val taperEffect = round3(1.0 - compressionFactor)
        val taperedScale = round3(1.0 + (scaleDynamic - 1.0) * taperEffect)
        val dynamicCap = round3(cfg.maxBrightness / mappedBrightness)
        val dynamicFloor = round3(2.0 - dynamicCap)

        val effectiveScale = round3(
            if (scaleDynamic > 1.0) min(taperedScale, dynamicCap) else max(taperedScale, dynamicFloor),
        )

        return CompressedScaleResult(roundN(mappedBrightness * effectiveScale + cfg.offset, 1), effectiveScale)
    }

    // Tasker task661 act10-21: map → (ScalingUse ? task548 taper : mapped*Scale+Offset) → clamp to [MinBright, MaxBright]. This unit is in golden vector `calculated.csv`.
    fun calculatedBrightness(lux: Double, cfg: BrightnessCurveConfig, scaleDynamic: Double): Double {
        val mapped = mapLuxToBrightness(lux, cfg)
        val calc = if (cfg.scalingUse) {
            compressedDynamicScale(mapped, scaleDynamic, cfg).calculatedBrightness
        } else {
            mapped * cfg.scale + cfg.offset
        }
        return calc.coerceIn(cfg.minBrightness.toDouble(), cfg.maxBrightness.toDouble())
    }

    fun dynamicScale(time: TimeContext, scaling: DynamicScalingConfig, context: BrightnessContext): DynamicScaleResult =
        DynamicScaleEngine.compute(
            DynamicScaleInput(
                nowSecOfDay = time.secondsOfDay,
                morningStart = time.morningStart,
                morningEnd = time.morningEnd,
                eveningStart = time.eveningStart,
                eveningEnd = time.eveningEnd,
                sunlightDurationMinutes = time.sunlightDurationMinutes,
                isPolar = context.isPolarDayNight,
                steepness = scaling.steepness,
                dimSpreadPercent = scaling.dimSpreadPercent,
                scaleSpreadPercent = scaling.spreadPercent,
            )
        )

    fun calculateAnimation(alpha: Double, animation: AnimationConfig, cycleTimeMs: Double?): Triple<Int, Long, Long> {
        val clamped = alpha.coerceIn(0.0, 1.0)
        // Tasker task543: Math.round (ties toward +∞), not kotlin.math.round.
        val loops = Math.round(1.0 + clamped * (animation.maxSteps - 1.0)).toInt().coerceAtLeast(1)
        val rawWait = (1.0 - clamped) * (animation.maxWaitMs - animation.minWaitMs) + animation.minWaitMs
        val wait = Math.round(rawWait)
        var throttle = Math.round(loops.toLong() * wait + 10.0)
        if (cycleTimeMs != null && cycleTimeMs <= 2000.0) {
            throttle += Math.round(cycleTimeMs)
        }
        return Triple(loops, wait, throttle)
    }

    private fun round3(value: Double): Double = roundN(value, 3)

    // Tasker idiom Math.round(v * factor) / factor (ties toward +∞, not ties-to-even).
    private fun roundN(value: Double, digits: Int): Double {
        val factor = 10.0.pow(digits)
        return Math.round(value * factor).toDouble() / factor
    }

    // Tasker idiom new BigDecimal(v).setScale(scale, ROUND_HALF_UP) — exact-binary constructor.
    private fun bigScale(v: Double, scale: Int): Double =
        BigDecimal(v).setScale(scale, RoundingMode.HALF_UP).toDouble()

    private fun dimmingAlpha(targetBrightness: Int, minBrightness: Int): Double {
        val span = (255 - minBrightness).coerceAtLeast(1)
        return (1.0 - ((targetBrightness - minBrightness).toDouble() / span)).coerceIn(0.0, 1.0)
    }
}
