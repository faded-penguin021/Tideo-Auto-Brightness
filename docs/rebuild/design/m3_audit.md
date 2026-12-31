# S13a — Material 3 design-system audit & redesign plan

**Segment:** S13a (design-system foundation). **Scope:** establish the reusable token primitives
(`ui/theme/Dimens.kt`, `Shape.kt`, `Type.kt`) and a written per-screen redesign plan that S13b
(component library) and S13c (restyle) execute against. **No logic, no recolor, no new deps.**

This document is the *plan*; the tokens are the *foundation*. S13b builds the components the plan
names; S13c applies them screen-by-screen and checks off the rows here.

**§7 (2026-12-29) wins over every older section.** It and the colour table of §2.4 bind new work now;
existing code reaches them unit by unit under the redesign in `docs/STATE.md` → Active work, so code
that still shows the older look there is pending, not a precedent.

---

## 1. Binding constraints (from the S13 brief — carried into every later sub-segment)

- **Color is fixed.** The teal+gold `AabLightColorScheme`/`AabDarkColorScheme` (S12.5a, `Color.kt`)
  stay. The restyle is **layout / spacing / elevation / typography / motion**, never recoloring. The
  owner approved three exceptions, all in §2.4's table: darker `secondary` and `tertiary` in light
  theme, the app's own neutrals for the container roles (DF-046), and a readable `error` (DF-058). Any other recolour needs the owner.
- **No new dependencies** — Compose M3 + foundation only.
- **Hard fence (do not modify):** `ChartCanvas.kt`, `domain/`, golden vectors, `runtime/`, gradle,
  manifest, `SettingsValidator`. Charts (S13d) build *on top of* `ChartCanvas`.
- **i18n:** new/affected UI strings go through `stringResource` (`HardcodedStringCheckTest` ratchet,
  ceiling 92). S13a adds **no** UI strings (tokens are `dp`/`sp`/shape values + a markdown doc).
- **Behaviour-preserving:** all S13a token values equal the literals they replace, so wiring them in
  is visually a no-op and existing screen tests stay green. Emphasis/spacing *changes* are S13c.

---

## 2. Token foundation delivered by S13a

### 2.1 Spacing & dimensions — `ui/theme/Dimens.kt`

Replaces the scattered `dp` literals (census: `2,4,6,8,10,12,16,20,24,28,400`). Two layers:

| Layer | Tokens | Notes |
|---|---|---|
| Raw 4 dp grid (+2 dp sub-step) | `space1`=2 · `space2`=4 · `space3`=8 · `space4`=12 · `space5`=16 · `space6`=24 · `space7`=32 | use when no semantic token fits |
| Semantic | `screenPaddingHorizontal`=16 · `screenPaddingVertical`=12 · `fieldSpacing`=10 · `sectionSpacing`=8 · `fieldRowPaddingTight`=2 · `rowGap`=12 · `rowGapWide`=16 | named for intent |
| Cards | `cardPadding`=16 · `heroCardPadding`=20 · `cardElevation`=1 · `cardElevationRaised`=3 | feeds S13b `AabCard` |
| Components | `iconSize`=24 · `touchTarget`=48 · `dividerThickness`=1 · `chartHeight`=200 | `chartHeight` feeds S13d slots |

**Off-grid flag for S13c:** `fieldSpacing` = 10 dp (carried from S12.5b draft-edit screens) and
`heroCardPadding` = 20 dp are the two non-4 dp-grid semantic tokens. Kept as-is here for behaviour
parity; S13c should decide whether to normalise 10→8/12 and 20→24 (one-line change in `Dimens.kt`).

Referenced today (S13a acceptance — "≥1 screen"): `components/SettingsScaffold.kt::SettingsColumn`
(every settings screen inherits it) and `screens/MenuScreen.kt`.

### 2.2 Shape — `ui/theme/Shape.kt`

`AabShapes` = the M3 default shape scale, formalised + wired into `TideoTheme`:
extraSmall 4 / small 8 / medium 12 / large 16 / extraLarge 28 dp.

| Token | Intended use |
|---|---|
| `extraSmall` (4) | chips, small inline affordances |
| `small` (8) | text fields, buttons |
| `medium` (12) | standard `AabCard` / section containers (S13b) |
| `large` (16) | hero cards, dialogs, bottom sheets |
| `extraLarge` (28) | full-bleed banners / prominent surfaces |

### 2.3 Typography — `ui/theme/Type.kt`

`AabTypography` = explicit M3 type scale (default font), wired into `TideoTheme`. The six roles the
UI renders today are restated with standard metrics; the rest inherit M3 defaults. Role map:

| Role | Use | S13c emphasis note |
|---|---|---|
| `titleLarge` (22) | hero card titles, prominent headings | candidate for SemiBold |
| `titleMedium` (16, Medium) | `SectionHeader` (primary-tinted) | already weighted |
| `bodyLarge` (16) | field labels, switch/slider text | — |
| `bodyMedium` (14) | derived readouts, subtitles, secondary | — |
| `bodySmall` (12) | helper / validation / long-press help | — |
| `labelLarge` (14, Medium) | button text | M3 button default |

### 2.4 ColorScheme role-mapping (the S12.5a scheme, with the owner's 2026-12-29 changes, DF-046)

The palette is frozen but for §1's three exceptions; this is the contract for *which semantic role*
carries *which brand colour*, so UI code reaches for `MaterialTheme.colorScheme.*` and never a raw
`AabTeal`/`AabGold` literal outside the sanctioned uses below the table.

| M3 role | Dark value | Light value | Semantic use in AAB |
|---|---|---|---|
| `primary` | `AabTeal` #007C63 | `AabTeal` | brand teal: app bars, primary buttons, section headers, "on" indicators, switches |
| `onPrimary` | `AabOnTeal` #FFFFFF | #FFFFFF | text/icons on teal |
| `primaryContainer` | `AabTeal` | `AabTealAccent` #00A986 | hero/prominent cards (Menu) |
| `secondary` | `AabGold` #FFC107 | dark amber #7A5900 | gold "strong" accent, warnings, emphasis |
| `onSecondary` | `AabOnGold` #2A2000 | #FFFFFF | text on `secondary` |
| `secondaryContainer` | `AabPanelDark` #404040 | `AabSurfaceVariantLight` #DCE5E1 | unused slider track, tonal buttons |
| `onSecondaryContainer` | `AabOnDark` #ECECEC | `AabOnLight` #1A1C1B | text on those |
| `tertiary` | `AabTealAccent` #00A986 | `AabTeal` #007C63 | teal accent headings |
| `background` | `AabBackgroundDark` #333333 | `AabBackgroundLight` #F6F8F7 | scene background |
| `surface` | `AabSurfaceDark` #383838 | `AabSurfaceLight` #FFFFFF | cards, sheets, fields |
| `surfaceVariant` | `AabPanelDark` #404040 | `AabSurfaceVariantLight` #DCE5E1 | decorative panels, dividers, disabled text |
| `surfaceContainerLowest` | #333333 | #FFFFFF | Material's own components |
| `surfaceContainerLow` | #383838 | #FFFFFF | Material's own components |
| `surfaceContainer` | #404040 | #F6F8F7 | menus |
| `surfaceContainerHigh` | #404040 | #F6F8F7 | dialogs |
| `surfaceContainerHighest` | #404040 | #DCE5E1 | switch off state, raw `Card`s; no teal text on it in light |
| `onSurface` / `onSurfaceVariant` | `AabOnDark` #ECECEC | `AabOnLight` #1A1C1B | body / secondary text |
| `error` | `AabErrorDark` #FF8A80 | `AabErrorLight` #B3261E | invalid-field red, lighter or deeper than Tasker's #D32F2F so it reads (DF-058); `onError` is #333333 in dark, white in light |

Sanctioned raw-colour uses, the same in both themes:
- **Chart series:** `AabChartBlue`/`AabGold`/`AabTeal` (Chart.js dataset parity, S13d). These encode
  data and are not theme roles.
- **Gold as a fill, and gold on a dark ground:** the `AabGold`/`AabOnGold` banners and their Resume
  buttons, and the Menu's sun and wordmark.

Gold **text, a gold icon or a gold border on a normal surface** is always `secondary`, never a raw `AabGold`: raw
gold is too pale to read there in light theme (owner, 2026-12-23; the Menu card's icon, DF-059).

### 2.5 Component blueprints for S13b (owner UI-overhaul direction, 2026-06-20)

The owner forwarded a "Pro-Tool aesthetic" UI spec (high-contrast, structured, grouped, gold data
accents). It validates this stage and sharpens the S13b component list. It is adopted **with one
correction**: the spec's `#1A1C1E` surface / `Tertiary`-amber proposal is mapped onto the **frozen**
AAB palette (S12.5a, Tasker-provenanced), since "color scheme is fixed — NOT recoloring" is a binding
S13 guardrail. The structure, contrast intent, and gold-for-data emphasis are all honoured; only the
exact hex values defer to the existing scheme (dark surface `#383838`, data accent = `secondary`
`AabGold`, not a new `tertiary`). S13b builds these as the reusable "Lego blocks"; S13c applies them.

**Superseded by §7:** B2's teal left edge; B1's divider where the header opens a `GraphSettingsGroup`;
B4's key style. **Still standing:** B4's gold values (`secondary`, so amber in light theme).

| # | Component (S13b) | Spec | Palette/token mapping |
|---|---|---|---|
| B1 | **`SectionHeader`** (exists — enhance) | group label above settings clusters | `titleSmall`/`titleMedium`, color `primary` (teal) + a thin `outlineVariant` `Divider` immediately below |
| B2 | **`HeroNavCard`** (exists in MenuScreen — promote to shared) | large `ElevatedCard`, **teal left-edge accent** bar, title + optional subtitle + right-aligned chevron | `large` shape, `cardElevationRaised`; left accent = `primary`; icon tint `secondary` (gold, amber in light theme; DF-059); trailing `Icons.AutoMirrored.Filled.KeyboardArrowRight` |
| B3 | **`NavRow`** | clickable row grouped *inside* an `AabCard` (no full-width dividers — card groups), text left + grey chevron right | `onSurface` text, `onSurfaceVariant` chevron; rows share one `AabCard` container |
| B4 | **`KeyValueRow`** (NEW — the critical data readout) | `SpaceBetween` row: **Key** left (`bodyLarge`, `onSurface`) · **Value** right (`bodyLarge` **Bold**, **gold**); subtle bottom border | value color = `secondary` (`AabGold`); bottom border = `outlineVariant`. **This is the high-contrast data-pop the spec calls CRITICAL** — use for every derived/live numeric (Dashboard lux/target, derived form2A/form3A, throttle, dimming readouts) |
| B5 | **`ActionButtonBar`** (exists as `DraftApplyBar` pattern — generalise) | horizontal weight-even tonal/outlined buttons, each with a leading icon | `rowGap` between; `FilledTonalButton`/`OutlinedButton`; equal `weight(1f)` |

Structural rules folded into §3/§4 (apply to ALL screens): strict 16 dp horizontal page padding
(`screenPaddingHorizontal`, no edge-bleed); standardized teal `TopAppBar` with single-line ellipsised
`titleLarge` title; never a flat endless settings list — always grouped in an `AabCard` (`16dp`/`large`
or `medium` shape); collapse a row's secondary actions (Overwrite/Delete vs Load) behind a 3-dot
overflow menu (Profiles/Contexts rule + profile rows — see §3 row 10).

---

## 3. Per-screen redesign plan

Each row: current wireframe gaps (what the S12 functional build left flat) → the target M3 pattern
S13c applies using §2 tokens + S13b components. **S13c checks off the "Done" box.**

Legend for target components (built in S13b — see §2.5 for the owner-spec blueprints):
**`SettingField`** = unified NumberSettingField/IntSliderSettingField/SwitchSettingRow + validation +
help · **`AabCard`** = elevated section container (medium shape, `cardElevation`, `cardPadding`) ·
**`KeyValueRow`** (B4) = key/gold-value data readout · **`SectionHeader`** (B1) = teal label + divider
· **`HeroNavCard`** (B2) / **`NavRow`** (B3) = navigation · **`ActionButtonBar`** (B5) · **`EmptyState`**
= icon+text empty placeholder · **motion** = enter/exit + list-item animation helpers.

| # | Screen (file) | Current wireframe gaps | Target M3 pattern (S13c) | Done |
|---|---|---|---|:--:|
| 1 | **Menu** (`MenuScreen.kt`) | flat `ListItem` rows, no grouping containers, ad-hoc `8/12/16/20` dp (now tokenised), hero card uses raw padding | group Settings/Info rows into `AabCard` sections; hero card → `large` shape + elevation + motion on press; consistent `sectionSpacing` | ✅ |
| 2 | **Dashboard** (`DashboardScreen.kt`) | **14 ad-hoc cards**, mixed `2/8/12/16` dp, no shared card style, dense status blocks, no motion on live values | consolidate to `AabCard` instances (uniform elevation/padding/shape); live lux/target with animated value transitions; status chips for tier/health | ✅ |
| 3 | **Curve & Brightness** (`CurveBrightnessScreen.kt`) | single card + raw fields, `12.dp` literal, derived-readout row visually flat | `SettingField` rows in `AabCard` groups; derived form2A/form3A in a distinct readout card; chart host gets `chartHeight` | ✅ |
| 4 | **Reactivity** (`ReactivityScreen.kt`) | **no cards at all** — bare field stack, no section grouping | wrap threshold/delta/trust groups in `AabCard`; `SettingField` for every row; section headers | ✅ |
| 5 | **Super Dimming** (`SuperDimmingScreen.kt`) | bare stack, lone `2.dp`, ELEVATED-gated rows not visually distinguished | `AabCard` groups; disabled/tier-gated rows get the tier-hint treatment; PWM toggle grouped | ✅ |
| 6 | **Circadian** (`CircadianScreen.kt`) | 3 inconsistent cards, `8.dp` only, sun-source toggle not emphasised, has an empty-state hint inline | unify cards; `EmptyState` for "no location yet"; sun-source as a clear segmented choice | ✅ |
| 7 | **Misc** (`MiscScreen.kt`) | **no cards**, bare slider stack | group experiment sliders into a labelled `AabCard`; consistent `fieldSpacing` | ✅ |
| 8 | **Tools** (`ToolsScreen.kt`) | 4 cards, mixed `8/12/16` dp, wizard/calibration/debug visually equal-weight | `AabCard` per tool with clear titles; wizard CTA emphasised; in-app log view styled | ✅ |
| 9 | **Live Debug** (`LiveDebugScreen.kt`) | 7 cards, mixed `4/8/16` dp, monospace log dense, no empty-state | uniform `AabCard`; scrollable log surface with `EmptyState` when empty; consistent spacing | ✅ |
| 10 | **Profiles & Contexts** (merged, `ProfilesContextsScreen.kt` + `ProfilesScreen.kt`/`ContextsScreen.kt` content) | **no cards on the merged host**, rule list mixes `6/8/10/12/16/28/400` dp, `400.dp` fixed list height, 5 inline empty hints, rule-editor modal minimally styled | rule/profile rows as `AabCard`; replace inline empty hints with `EmptyState`; rule-editor modal styled (`large` shape); drop the fixed `400.dp` for `weight`/intrinsic; motion on add/remove | ✅ |

**S13c completion notes (per row, against the targets above):**
- **1 Menu** — hero → shared `HeroNavCard` (teal edge + press-scale motion); Dashboard/Settings/Info rows → `NavRow` grouped in `AabCard` sections; `SectionHeader(divider=true)`.
- **2 Dashboard** — the plain status/light/brightness/context/health blocks → `AabCard` (uniform elevation/padding); the colour-semantic banners (stale/override) intentionally kept as tinted `Card` (they encode state, not section grouping). Status chips already present (`TierBadge`/`AssistChip`).
- **3 Curve & Brightness** — curve-zone fields grouped in an `AabCard`; derived continuity coefficients now a distinct `AabCard` of gold `KeyValueRow` data-pops (B4).
- **4 Reactivity** — threshold/α groups keep the `GraphSettingsGroup` (carries the `group_<graph>` test contract, G2R-F82); the trailing override/trust switches grouped into an `AabCard`.
- **5 Super Dimming** — already grouped by `GraphSettingsGroup`; `SectionHeader(divider=true)` added; tier-gated rows keep the existing `enabled=` hinting + grant link.
- **6 Circadian** — scaling/taper keep `GraphSettingsGroup`; the date/location block grouped into an `AabCard`. (No literal "no location" empty-state: the `exp_status` line already reports live-vs-fixed and is test-pinned — converting it would break G2R-F39 tests.)
- **7 Misc** — Brightness-range / Animation / Notifications each in an `AabCard`; derived throttle + auto-scale readouts → gold `KeyValueRow` (B4).
- **8 Tools** — `WizardCard`, the diagnostics report, and the power-draw section → `AabCard`.
- **9 Live Debug** — already fully component-consistent via the glass-box `DiagnosticCard` (surfaceVariant + teal title + gold values); left as the right semantic component rather than flattening to a generic `AabCard`. No log list exists yet, so no `EmptyState` was needed. Longer help opens from a title ⓘ (`DiagnosticCard`'s `help`) or a switch's ⓘ, and help and notes are `bodySmall` through `HelperText` (DE-078).
- **10 Profiles & Contexts** — profile/rule/legacy rows → `AabCard`; "no profiles"/"no rules" inline hints → `EmptyState`; rule-editor modal has the screens' `background` (DF-058), and each trigger its own `AabCard`. **Deferred:** the 3-dot overflow for a row's secondary actions and dropping the app-picker `heightIn(max=400.dp)` — both kept as-is because the existing screen tests find `apply/overwrite/delete_*` directly (an overflow menu hides them until expanded) and the picker lives inside a `verticalScroll` parent (a `weight` child is illegal there). Recorded for S14.
- **Cross-cutting motion (§4):** app-wide screen enter/exit wired via `AabMotion.screenEnter/Exit` on the `AppNavGraph` `NavHost`; hero press-scale via `HeroNavCard`.

**Not in S13c (handled in S13d):** About + User-Guide static screens, the six remaining charts
(`ReactivityChart`/`DimmingChart`/`CircadianChart`/`TaperChart`/`PowerDrawChart`/`ExperimentChart`)
filling the `ChartSlot.content` swap points, and removing `PlaceholderScreen.kt`/`ChartPlaceholder.kt`.

---

## 4. Cross-cutting gaps (apply via S13b components, all screens)

- **No shared card style** → `AabCard` (medium shape, `cardElevation`, `cardPadding`) everywhere a
  raw `Card(...)`/bare `Column` group exists today; group settings into cards, never a flat list (§2.5).
- **Low-contrast data** → `KeyValueRow` (B4) renders every derived/live numeric with a **bold gold**
  value against the key, giving the "Pro-Tool" data-pop the owner spec requires (Dashboard, derived
  curve coefficients, throttle, dimming readouts).
- **Edge-bleed / inconsistent app bars** → strict `screenPaddingHorizontal`; teal single-line
  ellipsised `TopAppBar` everywhere (§2.5 structural rules).
- **Stacked secondary actions** → 3-dot overflow menu for a row's secondary actions (Profiles/Contexts).
- **No empty-states** → `EmptyState` for: Circadian (no location), Live Debug (empty log),
  Profiles/Contexts (no profiles / no rules), Tools (no recorded wizard samples — D-044c note).
- **No motion** → S13b motion helpers: screen enter/exit, list add/remove, press feedback on hero/CTA.
- **Inconsistent field rendering** → fold `NumberSettingField`/`IntSliderSettingField`/`SwitchSettingRow`
  into one `SettingField` surface so validation/help/`[committed]`-bracket behaviour is uniform
  (behaviour-preserving — S12.5b semantics kept).
- **Ad-hoc `dp`** → §2.1 tokens (Menu + SettingsColumn already migrated in S13a as the reference).

---

## 5. S13a acceptance checklist

- [x] `Dimens.kt` / `Shape.kt` / `Type.kt` created with decided values.
- [x] Tokens referenced by ≥1 screen (`SettingsColumn` shared by all settings screens; `MenuScreen`)
      and wired into `TideoTheme` (typography + shapes).
- [x] Audit enumerates all 9 screens + the merged Profiles/Contexts screen (§3) with gap→target rows.
- [x] ColorScheme role-mapping documented (§2.4); color scheme unchanged (behaviour-preserving).
- [x] Build green (`:app:assembleDebug :app:testDebugUnitTest :app:lintDebug`).

---

## 6. S13c' — the polish pass (visual-elevation sibling of S13d)

S13c made the app *consistent*; S13c' makes the instrument *land*. Palette frozen; type, layout, depth
and motion only. No `domain`/`runtime`/`ChartCanvas`/golden/gradle/manifest edits.

**Superseded by §7:** the `Hero` accent edge and its `accentEdge` token, the tracked mono uppercase
captions, the status pill's capsule and the banner's tagline. **Still standing:** the hairline and shadow, the
gold tabular values, and the rest.

- [x] **Typography (§03, the big lever).** Bundled **IBM Plex Sans** (UI) + **IBM Plex Mono** (readouts)
      as SIL-OFL `.ttf` in `res/font` (licence `docs/licenses/IBM-Plex-OFL.txt`; not a gradle dep).
      `Type.kt` now drives `AabSans`/`AabMono`, two new instrument roles (`AabDataDisplay` tabular +
      `AabDataCaption` tracked-uppercase), and `titleLarge` → SemiBold. Lands app-wide via `TideoTheme`.
- [x] **Surface ladder (§04).** `AabCard` gains a `variant` (`Resting`/`Hero`/`Well`): hairline 1px
      highlight + honest shadow, a teal accent-edge `Hero`, and a recessed `Well`. New tokens
      `cardElevationHero`/`accentEdge`.
- [x] **Data-pop (§05).** `KeyValueRow` rebuilt as an instrument readout line — tracked mono caption /
      big tabular gold value / demoted `unit:` param / value crossfade. `DiagnosticCard.goldValue()` runs
      now render in Plex Mono tabular. `testTag`/`value_*` contracts preserved.
- [x] **Dashboard hero (§06).** New `BrightnessInstrument.kt`: the applied 0–255 level in near-white
      Plex Mono, a thin teal `Canvas` track eased via `animateFloatAsState` (NOT `ChartCanvas`), a status
      pill + master switch; greys out when off. Lux · circadian · context demoted to a readout strip.
      Kept `dashboard_brightness`/`dashboard_status`/`service_switch`/`last_sample_age`/`tier_badge`.
- [x] **Declutter Profiles & Contexts (§07).** A `SegmentedButton` splits the screen into **Profiles** /
      **Rules** (one job at a time); profile-row secondary actions (Overwrite/Delete) collapse into a
      per-row overflow menu (Apply stays primary) — **this clears the S13c-deferred §3-row-10 overflow
      item**; the legacy Tasker import is demoted to a collapsed `ExpandableSection`. (The app-picker
      `heightIn(max=400.dp)` stays — still illegal as a `weight` child of a `verticalScroll` — recorded.)
- [x] **Motion / spacing / banner / icons (§08).** `fieldSpacing` 10→12, `heroCardPadding` 20→24,
      `sectionSpacing` 8→16 (grid-normalised); the brand banner gets the Plex wordmark + tracked-mono
      tagline; nav icons muted to `onSurfaceVariant`.
- [x] Build green (`:app:assembleDebug :app:testDebugUnitTest :app:lintDebug :domain:test :platform:test`);
      `HardcodedStringCheckTest` ceiling 92 unchanged (count held at 89). Tests touched: only layout/casing
      assertions (KeyValueRow uppercase captions; the profile overflow menu).

---

## 7. Slop or good design (owner, 2026-12-29, DF-043…DF-046)

Binding for every UI change, and held by prose only: no guard or test checks it as a whole. This file
is not in `RULE_FILES`, so the ladder does not warn when it changes; changing §7 or §2.4 still owes the
rule-review protocol.

### 7.1 The test

Before adding a visual pattern, or removing one because AI output often uses it, ask **what the user
loses if it disappears**.

- **Nothing:** remove it, or do not add it. It is decoration that carries no information.
- **Something, but it hurts reading, i18n or accessibility:** fix how it does its job.
- **Something:** keep it, however often AI output has it too.

A match in a catalogue of AI design tells is not a verdict, and neither is a computed contrast ratio:
each is a reason to look at a render. A change to the look is shown to the owner as before-and-after
pictures.

### 7.2 Removed or fixed: do not bring back

- **An accent stripe on a card's edge.** The User Guide's striped callouts stay: they follow Tasker's
  guide (D-085), and the stripe tells a tip from a warning.
- **Uppercase, tracked, monospaced labels.** See the label rules.
- **A capsule around the status.** The status is a 6 dp dot in the state's colour, then the word in
  `onSurfaceVariant` in every state.
- **The Menu tagline.**
- **More than one header for one group.** A `GraphSettingsGroup` shows its title, then "Affects the X
  graph" as a `bodySmall` line, with no divider under that title. A later section in the same group
  keeps its divider. A single card or button gets no heading that repeats its own title.
- **Tick dots on a slider with too many steps to count.** Panic Sensitivity's 11 stay.

### 7.3 Keep

- The big brightness figure: it is the app's main output.
- Tabular Plex Mono for live numbers, so a changing value does not jitter.
- The Dashboard's 2×2 strip of the inputs behind that figure.
- The hairline edge and the shadow on cards.
- Gold data values (§2.5 B4).
- The ⓘ help on every field.
- `tween`-only motion, 12–16 dp corners, Plex Sans and Plex Mono, and the Tasker palette.
- Text that is the Tasker project's own, "intelligent" and "smart" included, and em dashes in strings.

### 7.4 Label rules (i18n and accessibility)

1. **Casing comes from the string, never from code.** No `.uppercase()` on display text: the string is
   what is drawn and what TalkBack reads, in every language. Labels are sentence case.
2. **No added letter spacing on text that may be Chinese.** Labels are `labelMedium` with its own spacing,
   in `onSurfaceVariant`.
3. **Labels in Plex Sans; changing numbers and their unit marks (`/ 255`) in Plex Mono,** without tracking.
4. **A style change changes no string.**
5. **A removed key goes from every language's file in the same commit,** or lint fails on the extra
   translation.
6. **TalkBack output is tested.** A Robolectric test checks that a changed label's semantics text equals its
   string, that `KeyValueRow` still merges label and value (D-156), and that the status is announced
   in every state.
7. **Large text.** At font scale 2 no changed label clips or overlaps, checked in Robolectric where it
   can see that and on the owner's phone otherwise.
8. **Colour is never the only cue.** The status reads from its word alone.
9. **Tests and renders of a changed label cover every language in `locales_config.xml`.** The two Chinese scripts differ in
   wording and length, so one does not stand for the other.
10. **A new key is added to `values/`** and shows in English in both Chinese apps until translated;
    the commit body says so.
