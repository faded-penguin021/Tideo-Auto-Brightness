# parity_gaps.md — engine ↔ Tasker-oracle divergences (S4 → S5)

S4 built the Tasker reference oracle (`domain/src/test/.../reference/TaskerReference.kt`) and
committed golden vectors (`domain/src/test/resources/golden/*.csv`). `CorePipelineParityTest`
asserts the current production `BrightnessEngine` against those vectors at tolerance `1e-9`.

**Status (S5 closed all 7 gaps):** 0 `@Ignore` annotations remain in `domain/src/test`. All
production engine helpers (`smoothLux`, `dynamicThreshold`, `absoluteThresholds`,
`mapLuxToBrightness`, `compressedDynamicScale`, `calculateAnimation`, `BrightnessFormulae`) pass
their golden-vector parity tests at 1e-9. `SoftwareDimming` (`finalDimLevel`, `dimShell`) is
additionally covered by `superdimming.csv` (2016 rows). `OverrideRules` and `InitialBrightness`
are covered by dedicated unit-test classes. See `../LEDGER.md` D-030 for residual deviations.

The rows below are preserved as a historical record of each gap's root cause and S5 fix.

## Root-cause summary

Two systemic causes account for all gaps, both already foreseen (risk register #2, D-010):

- **R1 — rounding tie semantics.** Tasker's Java uses `Math.round` (ties toward **+∞**) and
  `BigDecimal(double).setScale(n, HALF_UP)`. The production engine uses `kotlin.math.round`
  (ties to **even**). They differ only on exact half-way values, but those occur in the golden
  grid (e.g. `Math.round(296.5)=297` vs `kotlin.math.round(296.5)=296`). **S5 fix:** route every
  engine rounding through Java `Math.round` / BigDecimal helpers mirroring `TaskerReference`.
- **R2 — clamping/structure the engine added that Tasker does not have** (D-010a/b): luxAlpha
  coercion, mapped-brightness clamping, threshold special-cases, and the always-on compressed-scale
  path. **S5 fix:** move/remove the coercions to match the Tasker control flow.

---

## gap-01 — smoothing (task535) — `smoothing_matchesEngine`

- Vectors: `golden/smoothing.csv` (16 512 rows), engine helper `BrightnessEngine.smoothLux`.
- Divergences:
  - **R2:** `BrightnessEngine.smoothLux` clamps `luxAlpha.coerceIn(0,1)`; task535 does **not**
    clamp (D-010a). When `effective_delta < 0` (raw lux within the dynamic threshold of the
    previous smoothed value), the oracle's `lux_alpha` is negative and the smoothed value moves
    *past* `par2`; the engine pins `alpha=0` and holds. Many small-delta rows differ.
  - **R1:** final smoothed value — oracle uses `BigDecimal(raw).setScale(2|0, HALF_UP)`; engine
    uses `roundN` over `kotlin.math.round`. Differs on exact halves and on exact-binary edge
    values the `*100/100` idiom cannot represent.
- Reference value vs engine value: see test failure dump (`engine=(…) ref=(…)`).
- **S5:** drop the `coerceIn` on `luxAlpha`; replace `roundN(_,2)`/`round(_)` final rounding with
  BigDecimal HALF_UP matching task535.

## gap-02 — absolute thresholds (task546) — `absoluteThresholds_matchesEngine`

- Vectors: `golden/threshold.csv` columns `threshAbsLow/High` (688 rows); helper
  `BrightnessEngine.absoluteThresholds`.
- Divergences:
  - **R2:** task546 has a hard special-case `par1 < 0.2 → ("1","0","0.1")` (132/688 grid rows);
    the engine has none.
  - **R1:** task546 rounds via BigDecimal HALF_UP to 2-dp (`par1<10`) or 0-dp (`par1≥10`); the
    engine returns the raw unrounded product.
- **S5:** port the `<0.2` and `<10/≥10` BigDecimal-rounded branches into the threshold writer.

## gap-03 — lux→brightness mapping (task661) — `mapping_matchesEngine`

- Vectors: `golden/mapping.csv` column `mappedRaw` (688 rows); helper
  `BrightnessEngine.mapLuxToBrightness`.
- Divergences (**R2**, D-010b): the engine clamps the mapped value to `[minBright, maxBright]`
  *inside* the mapping helper (361/688 grid rows clamp), and wraps the `^0.33` bases in
  `coerceAtLeast(0.0)`. task661 does **neither** — `mapped_brightness` is raw; the `[min,max]`
  clamp happens only later, on `calculated_brightness` *after* scaling + offset (act16–21). Order
  matters when `mapped < minBright`: Tasker scales the sub-floor value first, the engine floors it
  first. (The `coerceAtLeast` never bites for in-zone lux but is still non-faithful.)
- **S5:** return raw mapped brightness from the mapping; apply the `[min,max]` clamp at the end of
  the calculated-brightness pipeline; drop the `coerceAtLeast` wrappers. Cross-check against the
  `calculatedBrightness` reference path which encodes the correct clamp position.

## gap-04 — animation (task543) — `animation_matchesEngine`

- Vectors: `golden/animation.csv` (927 rows); helper `BrightnessEngine.calculateAnimation`.
- Divergence (**R1**): e.g. `alpha=0.5, animSteps=20` → `loops = round(1 + 0.5·19) = round(10.5)`;
  oracle `Math.round=11`, engine `kotlin.math.round=10`. Same tie issue can hit `wait`/`throttle`.
- **S5:** compute `loops`/`wait`/`throttle` with Java `Math.round` semantics.

## gap-05 — dynamic threshold (task544) — `dynamicThreshold_matchesEngine`

- Vectors: `golden/threshold.csv` column `dynamicThreshold` (688 rows); helper
  `BrightnessEngine.dynamicThreshold`.
- Divergence (**R1**): e.g. `lux=2.45` linear branch
  `0.3 − ((0.3−0.25)/35)·2.45 = 0.2965`; oracle `round3 → Math.round(296.5)=297 → 0.297`, engine
  `kotlin.math.round(296.5)=296 → 0.296`. Formula/structure otherwise identical.
- **S5:** route `round3` through Java `Math.round`.

## gap-06 — compressed dynamic scale / taper (task548) — `taper_matchesEngine`

- Vectors: `golden/taper.csv` column `calculatedBrightness` (1148 rows); helper
  `BrightnessEngine.compressedDynamicScale`.
- Divergence (**R1**): e.g. `mapped=6.5, scale=0.5` final `round1` tie — oracle `3.3`, engine
  `3.2`. The sigmoid/cap/floor structure matches; only the rounding ties differ.
- **S5:** route `round3`/`round1` through Java `Math.round`.

## gap-07 — contract test fixture wrong — `rapidLuxSpike_isSmoothedByTaskerFormula`

- Pre-existing failure flagged in D-019, now CHARACTERIZED by the oracle: for the fixture
  (lux 20→800, deltaFactor 1.8) `effective_delta ≈ 37.1` ⇒
  `lux_alpha = round3(1 − exp(−1.8·37.1)) = 1.0` in **both** the engine **and** the Tasker
  reference. The test's assertion `luxAlpha < 1.0` is therefore **incorrect** — a delta that large
  legitimately yields `alpha = 1.0` (no smoothing, snap to raw). This is a bad test expectation,
  not an engine bug.
- **S5:** rewrite the contract assertion to a fixture whose delta actually produces `alpha < 1.0`
  (e.g. a small lux step), or assert `alpha == 1.0` for this spike; then remove the `@Ignore`.
  Logged here so S5 does not "fix" the engine to satisfy a wrong test.

## gap-08 — dead-band orchestration (task554 act1 → task544 act10–act35) — `LightCycleParityTest`

Closed 2026-09-24 (DC-063). The golden vectors test task535, task544's Java and task546 one at a
time, and every helper matched. What went untested was the orchestration in `evaluate` that
decides which of them runs and with what arguments, and it diverged:

- **No act19.** The engine gated on an absolute band around the previous reading instead of
  `relative_change < dynamic_threshold` against smoothed lux, so it smoothed where Tasker stops,
  with α often negative.
- **The band was one reading late.** task546 centres both of its calls (act20, act35) on
  `%AAB_LastRawLux`, which task554 act1 has just set to the **current** reading,
  `BigDecimal(raw).setScale(3, HALF_UP)`. The engine centred on the previous one, so a return to
  the previous level was refused by prof760 (100 → 30 → 100 lx left the screen at 30 lx's
  brightness).
- **task535 subtracted this cycle's threshold.** Tasker's task535 reads the stored
  `%AAB_ThreshDynamic`, the rounded percent that act14, act20 or act35 last wrote.
- **act35's `par1` is the new smoothed lux**, not the reading. It alone picks task546's `< 0.2`
  special case and its 2-vs-0-decimal scale.
- **The first-run seed (act14, XML L16026).** act14 evaluates `(%dynamic_threshold)*100` with
  maths on, before act18 has set that task-local. Tasker's user guide: "uninitialized variables
  used in mathematical expressions are replaced with 0". So the seed is `%AAB_ThreshDynamic = 0`
  and both limits equal the reading. The engine now does the same, and an identical repeat reading
  is refused, as in Tasker.
- **The proximity damp (acts 27–33; closed 2026-09-24, DC-064).** Tasker's ×0.1 changes only the
  global `%LuxAlpha` (act29, else act31 undamped). act27 has already stored `%SmoothedLux` from the
  undamped α, and act33 hands Map Lux `%lux_results2`, also undamped, which task661 act2 → act24
  sizes the animation from. `%AAB_Proximity` has no other reader but the Debug scene, so in Tasker
  proximity changes no brightness. The S14 port (D-087) damped inside the EMA and sized the
  animation from the damped α: while near, 100 → 30 lx smoothed to 95 instead of 50, the return to
  100 was then act19-stopped, and 800 lx smoothed to 161. The engine now smooths, maps and animates
  undamped and reports `luxAlpha × 0.1` on a smoothed cycle while near; `LightCycleParityTest` replays
  the oracle with proximity near.
  **Superseded 2026-10-03 (DD-022):** the owner's Tasker V2 damps `%lux_results2` itself
  (`round3(× 0.1)`, its pasted A30) and passes it as Map Lux's par2, so the animation is sized from the
  damped α while smoothing stays undamped. The engine and oracle follow, so this stays parity and
  is no deviation; while near, the same target arrives in fewer steps under a shorter throttle.
  **Superseded 2026-10-04 (DD-024):** the owner moved the damp into task535 (A3b, before the
  blend), so while near smoothing itself moves a tenth as far, and task545's exit re-runs task544 on
  `%AAB_LastRawLux`. The engine, the oracle and the pipeline follow. The one remaining departure is
  DC-070's settling, which keeps running while near (DD-024).

**Still open, related, not part of gap-08:**
- **task618's wake path.** Set Initial Brightness polls the light sensor itself (act8, code373),
  maps `Math.round(raw)` and stores `SmoothedLux = round2(raw)`, and never seeds a band.
  `setInitialBrightness` maps the unrounded smoothed or raw lux from state, and a wake after
  hibernate has neither. Not checked against the first-run row, because it is not that path.
- **The throttle watchdog's idle anchor.** task566 measures idle time from `%LastAAB`, which only a
  first run or a smoothed cycle sets. `ThrottleController.onSample` re-anchors on every sample
  outside the stored band. That already included samples dropped while busy or in the cooldown,
  and since gap-08 it also includes act19 stops, so restoring the throttle ceiling can come up to
  10 s late. It predates gap-08 and is left as it was.

---

## Cross-validation: task661 (runtime) vs task663 (plot copy) — PASS (no gap)

`mapping661VsPlot663_agree` runs both 3-zone formulas over the full golden lux grid × all variants
and asserts equality at `1e-9`. They agree by construction: task661's zone-2 upper anchor is
`%AAB_Form2D`, which `defaults_audit.md` (D-008/D-025) confirms is the derived value `≡ Zone1End`,
exactly what task663 hard-codes. No disagreement found → nothing to re-derive from XML.

---

## Maintenance-era deviations (deliberate, not gaps to close)

These are places where the shipped app knowingly departs from the Tasker source. Unlike the S4→S5
rows above, they are not defects awaiting a fix — each was argued and accepted, and the ledger row
carries the reasoning.

### dev-01 — override commit consults `SCREEN_BRIGHTNESS_MODE` (DC-006, 1.10.0)

task567 / prof755 decide a manual override from the observed brightness alone; they never look at
the brightness mode. Tideo now does: if the mode is not MANUAL when the pause would commit,
`handleOverride` calls `forceManualMode()` and dismisses the event instead of pausing.

The justification is narrow and worth restating precisely, because it is easy to overstate: a
non-MANUAL mode does **not** prove the framework's adaptive controller wrote the value. The user may
have enabled adaptive brightness themselves, or the OEM may have restored it. What it proves is that
Tideo no longer owns the display mode it writes against, which makes the event **ambiguous** — and an
ambiguous event must not be labelled "Manual Override Detected". A recovery that itself fails still
does not pause, for the same reason.

Tasker had no equivalent situation to model: it ran as the only writer on a device the user had
configured for it. Reported as issue #127.

### dev-02 — the commit guard tolerates ±1 domain unit (DC-005, 1.10.0)

task567 act8 re-reads and compares for equality. Tideo compares with a one-domain-unit deadband,
because on a device whose raw range is 3000+ one domain step is 12–16 raw units and any round trip
crossing a boundary paused the pipeline. The cost is stated rather than hidden: a persistent
deviation of ≤1 domain unit is deliberately undetectable. It is bounded in magnitude, which a
time-based grace period would not be.

### dev-03 — the bright-light hand-off's entry, resume and minimum (DD-071, 1.15.0)

The hand-off ports the owner's AAB build of 2026-10-15 (DD-070), not the V3.3 XML, which has no
such feature. Three departures were owner-approved on 2026-10-15:

1. **Effective threshold.** Tideo enters at `max(stored lux, the live curve's minimum)`. AAB
   blocks Apply on a low value and silently raises the stored global after a curve save or a
   profile load. Tideo never blocks Apply and never rewrites a profile, so undoing a curve edit
   restores the user's own value.
2. **Resume and service start keep a valid hand-off.** AAB's enable forces MANUAL and then
   re-decides; Tideo keeps Android in charge when the lux still clears the threshold, with no mode
   flip.
3. **The minimum is found by a downward whole-lux scan from 100 000 lx** for the lowest lux from
   which the unclamped base curve stays at or above 0.9 × max. AAB bisects, which is not exact on
   the non-monotone curves DD-012 allows. No such lux means the feature never enters. Lux is
   stored whole and AAB's decimal imports rounded up; the default is 25 132 against AAB's 25 130
   because Tideo derives Form3A with form2B as `8.8f`.

Tideo also never saves its own AUTOMATIC as the user's pre-service mode (DD-073); AAB keeps no
saved mode, so it has nothing to depart from. The HBM readout's departures are DD-079 and DD-080.

### dev-04 — flashes can be limited to inside Tideo or turned off (DE-041, DE-062, 1.16.0)

AAB's Flash action always draws over every app and has no switch. Tideo keeps that as the default,
**On**, and adds **Off (outside Tideo)** and **Off (everywhere)** in Live Debug → Flashes; the
owner waived AAB-first for it on #161. The state gates every flash in `AabFlash`, confirmations
included, while the manual override keeps its heads-up notification.

### dev-05 — the foreground app can be pushed instead of polled (DF-027, 1.18.0)

Tasker's prof762 fires on its own App Changed event. Tideo polls UsageStats every 2.5 s, and with
the experimental switch on, Shizuku running and Usage Access granted, its helper pushes each change
instead, which is closer to Tasker. Two differences from the poll: SystemUI never counts as the app in
front, and nothing re-evaluates while the app stays the same. Off by default.

### dev-06 — "Disable HDR" can apply at once (DF-029, 1.18.0)

AAB has no HDR control, so there is no Tasker behaviour to match. Tideo's own stores Android's HDR
preferences, which may need a reboot; with the experimental switch on and Shizuku running, the helper
also asks the display service to apply them live. Off by default.
