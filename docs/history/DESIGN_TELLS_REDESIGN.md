# Minor redesign: remove the AI design tells, keep the good design

## Status

- **Spec, plus the units marked done below.** The owner asked for this plan on 2026-11-16. That request
  authorised **Unit 0 only**: committing this file on the session branch `ccr-51963cf9-268nmr`.
  Every later unit needs the owner's separate go-ahead.
- **Owner guidance (2026-11-16).**
  - A minor redesign, not a new look: the palette, fonts, layout grid, screens and navigation stay.
  - **Good design stays, AI-made or not.** Only patterns that fail the test below change.
  - Any label change accounts for i18n and accessibility (the label rules below).
  - The plan uses Claude Design (Units 2 and 9).
  - The README stays as is: its text and `docs/banner.png`. **Its screenshots no longer do**
    (owner, 2026-12-25): Unit 17 replaces them and the F-Droid ones, with the captions that quote
    their numbers.
- **Unit 1 is done** (2026-12-29): Gemini 4 Carbon reviewed the plan at `-e high`, in Neon's place
  (owner). "Unit 1: the review" below holds each finding and what became of it.
- **Unit 2 is done, and the decisions are no longer provisional** (2026-12-29): the owner answered from
  the canvas. "Unit 2: the owner's answers" under Decisions holds them, and they win over the older
  wording of D1–D14, the label rules and the units (DF-044).
- **Extended on 2026-12-23** with a render audit of every screen but Tools, which the owner asked
  for: findings R1–R18, decisions D11–D14 and proposed Units 11–16, amended the same day after a
  fresh-context Opus review.
- **Unit 3 is done** (2026-12-29): `design/m3_audit.md` §7 now holds the test, the Keep list and the
  label rules, and §2.4 the light-theme colours. **They bind; where this file words one differently,
  they win.** Label-rule numbers cited in this file mean this file's own list.
- **Unit 4 is done** (2026-12-29): no stripe on either card, and the version is 1.18.0 / vc36.
- **Unit 12 is done** (2026-12-29): the light theme's colours, the neutral surfaces and the sliders
  without dots.
- **Unit 5 is done** (2026-12-29): sentence-case sans labels, mono unit marks, no Menu tagline.
- **Unit 6 is done** (2026-12-30): the status is a dot and a neutral word, whole at font scale 2.
- **Unit 7 is done** (2026-12-30): one title per graph group, R9's indent, no single-item headings.
- **Unit 14 is done** (2026-12-30): no stored token on screen, and day names in the app's language.
- **Unit 15 is done** (2026-12-30): both resets ask first.
- **Unit 16 is done** (2026-12-30): rules under their titles, titles at the start, a card per trigger, R24.
- **Unit 18 is done** (2026-12-30): content stops at 640 dp on a wide window, and a tablet's chart keeps its height.
- **Unit 19 is done** (2026-12-30): the home-screen widget in three sizes, following the theme.
- **Unit 17 is done** (2026-12-30): eight new screenshots, rendered in the release colours.
- **Unit 9 is done** (2026-12-30): the design system matches the shipped app, and the canvas notes where they differ.
- **Unit 10 is done and the plan is archived** (2026-12-31, DF-060): the owner's phone check and recheck passed. The phone
  E2E suite and the PR-time Carbon review still come before the merge.
- Line numbers below were right when written and drift; find the code by its name.
- **Updated on 2026-12-25** for the app's third language, Traditional Chinese (`zh-Hant`, #175), and
  with Unit 17. "Chinese" below means both scripts unless one is named. On that day
  `values-b+zh+Hant` had every string and `values-b+zh+Hans` lacked 134; Owner queue item 1 carries
  the command that counts them.
- No unit opens a PR, replies on an issue, tags or releases.

## Context

**Why.** On 2026-11-16 the owner asked for an audit of the app's design for AI tells. The audit
compared the four screenshots in `docs/screenshots/` and the UI code with published catalogues of
AI design tells: chiefly Impeccable's "slop" catalogue (46 rules, most checked by its detector)
and the Hallmark ban list, plus Pangram's frequency data for AI writing. Those sources are blogs
and tool vendors, so their rules are informed opinion, not measurement. Claude Design's own
checklists say the same about the strongest one: both its Design and Design System types list
"left-border cards" among the AI tropes to avoid (read 2026-11-16).

**Where the tells came from.** The palette is from the Tasker scenes (`Color.kt`) and is not a
tell. The patterns below arrived with the S13c' polish pass (2026-06-20,
`docs/history/STATE_rebuild.md` row S13c', `design/m3_audit.md` §6), which ran an owner-forwarded
"Pro-Tool aesthetic" spec (m3_audit §2.5).

**The screenshots predate the code.** They show a text "‹ Back" button, while every scaffold now
draws an `ArrowBack` icon (`SettingsControls.kt:311`, `SettingsScaffold.kt:46`,
`AppShell.kt:47`). `circadian.png` draws "Compression taper" under "Taper midpoint: 190"; the
current build does not (rendered 2026-12-23 at font scales 1, 1.3 and 2).

## The test: slop or good design

A catalogue match is not a verdict. Each pattern gets one of three:

- **Remove (slop):** decoration that carries no information, or copy that contradicts what the app
  is. It goes.
- **Fix (a real defect, AI or not):** the pattern hurts reading, i18n or accessibility. It is
  repaired, keeping its job.
- **Keep (good design):** it does a job for the user, even if AI output often uses it too. It stays.

The question for each: *what does the user lose if it disappears?* Nothing means remove. Something
means keep it, or fix how it does its job.

| # | Pattern | Where | Verdict and reason |
|---|---|---|---|
| T1 | Side-tab accent border on a rounded card (Impeccable's "most recognizable tell"; Claude Design's checklists) | `AabCard.kt:72-80`: `AabCardVariant.Hero` draws a 3 dp teal bar (`Dimens.accentEdge`); used once, by `BrightnessInstrument` (Dashboard). `HeroNavCard` has the same bar behind `prominent`, which its only caller sets to `false` (`AabNav.kt:92`, `MenuScreen.kt:109`). | **Remove.** It marks the one card that already leads by its 64 sp figure, and it is the same colour as everything else teal, so it says nothing. |
| T2 | Uppercase tracked mono labels above values (Hallmark: "uppercase mono-cap labels before each heading"; Impeccable: monospace as "technical" shorthand) | `KeyValueRow` (`AabCard.kt:116`), `BrightnessInstrument.kt:78`, `DashboardScreen.kt:338`, the Menu tagline (`AppShell.kt:92`); style `AabDataCaption` in `Type.kt` (Plex Mono, 1.6 sp tracking). | **Fix.** Small muted labels over values are good and stay. What is wrong is how they are drawn: the 1.6 sp tracking also spreads the Chinese labels (`环境光`, Traditional `環境光`) and taglines (`随环境光按确定规则调节亮度`, Traditional `確定性的環境亮度調整`), Plex Mono has no Han glyphs so those labels fall back anyway, and `.uppercase()` hands TalkBack an all-caps copy instead of the resource string. Labels become the label rules below. |
| T3 | Redundant headers (Impeccable specimen "Redundant UX Writing") | `GraphSettingsGroup` caption "Affects the X graph" (`GraphScaffold.kt:126`), then a `SectionHeader` title, then a divider (`CircadianScreen.kt:193-194, 223-224`; also Reactivity and Super Dimming). A "Profiles & Contexts" `SectionHeader` over the single "Profiles & Contexts" card (`MenuScreen.kt:107-109`). A "Quick actions" heading over one button and a link (`DashboardScreen.kt:152`). | **Fix.** Three labels for one group make the reader parse twice. The graph's name stays (it is G2R-F82's requirement, D-066); the repetition goes. |
| T4 | Marketing buzzwords | `about_intro`, `guide_welcome_body` ("more intelligent"), `guide_outro` ("Enjoy your new intelligent auto brightness!"), `guide_s4_body` ("A smart dead zone"), `help_form_2c` ("Subtle but powerful"). The first four say the same in Chinese: Simplified `智能`, Traditional `聰明` and `智慧`. | **Keep (owner, 2026-12-29).** The review found that all five are the Tasker project's own text (`extraction/scenes/about.md`, `user_guide.md`, task741), not something the polish pass added. |
| T5 | Status pill: outlined capsule with a coloured dot | `BrightnessInstrument.kt:154-172` | **Fix, lightly.** The state and its colour are useful at a glance and stay; the capsule and the dot are decoration, and the dot repeats the colour the text can carry. |

**Kept, though AI output often has them too.**
- **The big brightness figure** (64 sp, tabular). It is the app's main output. Impeccable's "hero
  metric" rule targets decorative numbers; this one is the product.
- **Tabular mono for live numbers** (`tnum` in `AabDataDisplay`): digits keep their width, so a
  changing value does not jitter.
- **The 2×2 stat strip** (ambient light, circadian factor, profile, context): the four inputs
  behind the figure, at a glance.
- **Hairline edges on cards** (5% white). They separate `#383838` cards from the `#333333`
  ground, where a shadow barely shows. Hairline plus shadow is an opt-in Impeccable rule only, and
  the shadow does give depth in light theme, so both stay.
- **Gold data values** (m3_audit B4, owner-forwarded): emphasis on what the user reads. D11 changes
  their shade in light theme only.
- **The ⓘ help on every field**: per-setting help is the point of a tuning app.
- **`tween`-only motion** (`AabMotion.kt`), **12–16 dp corners**, **Plex Sans and Plex Mono**
  (no source flags Plex; the faces named as overused are Inter, Geist, Space Grotesk and
  Instrument Serif), and the Tasker palette.
- **Em dashes** in the strings (68 of 744). A writing tell, but one that costs the reader nothing.

## Render audit (2026-12-23)

**What was rendered.** 16 screens in light and dark at 411 dp, then again in Simplified Chinese
(Traditional came two days later and has not been rendered), at 360 dp with
font scales 1 and 1.3, and at 360 dp with font scale 2. `ScreenRenderTest` holds the 411 dp cases, the
360 dp grant card and the chart in R1; for the other sizes, change a case's qualifiers and call
`RuntimeEnvironment.setFontScale`. The live Profiles & Contexts screen, its dialogs and the date picker
were rendered once from a scratch test, so it has no kept case beyond its rule cards and rule editor.
Not seen: the User Guide's page (read as HTML), the time picker, the save-profile dialog (its render
never went idle), shadows and the real teal, since tests draw the debug blue. Contrast ratios are
computed from the release hex values in `Color.kt`.

T1–T5 all show on the renders as the table above describes them.

**Owner verdicts (2026-12-23).** Dark-mode contrast is fine as it is, so nothing below changes a dark
text colour, except the red "Off" of D4, which the owner judges by eye. Gold text on light surfaces is
not readable enough (R3). Font scale 2 at 360 dp is rare, so what breaks only there is parked (R16).
**A computed ratio is not a verdict on readability (owner, 2026-12-29):** a low one is a reason to look
at a render, never a defect by itself.

| # | Finding | Where | Goes to |
|---|---|---|---|
| R1 | **"Now" is drawn over the sun-event labels.** Three causes. The overlap check compares a label only with the one before it in the list, and "Now" is last, so it is checked against Dusk alone. The rotation pivot is not the label's centre, so half of each label sticks out above the plot and long ones drift left: "Sunrise" ends up beside Dawn's line. The row offset uses the label's own length, not that of the label it must clear. Short labels are also crossed by their own line, and the curve is painted over the labels. Estimated at latitude 40–52° and 411 dp, "Now" touches a label for about a fifth of the day. Every chart with a labelled marker shares the code. | `ChartCanvas.kt`, the D-104 stagger | Unit 11 |
| R2 | **At 360 dp and normal text size, "Try root" is not visible** while Shizuku runs: the row gives it no width, and the card grows a tall empty area. At 411 dp it wraps to two or three lines; at font scale 1.3, "Use Shizuku" breaks inside a word. | `OnboardingScreen.kt:393`, `PrivilegedDisplayScreen.kt:343` | Unit 13 |
| R3 | **Gold and light-teal text fail on light surfaces.** Gold is 1.63:1 on white and 1.27:1 on the live-readout cards; the lighter teal is 2.8–3.0:1, and 2.3:1 on the onboarding cards. The gold covers every live value, the active profile and rule, the Night Light warning, the Sunrise and Sunset buttons and the changed rows in the settings list. | `AabGold` and `secondary` as text; `tertiary` as text | D11, Unit 12 |
| R4 | **In light theme the unused part of every slider is bright gold**, louder than the chosen part, because Material draws it in `secondaryContainer`, which is gold in light and grey in dark. "Reset to auto" and "Save" turn solid gold for the same reason, and outshine the primary buttons. | `Theme.kt:46,67` | D12, Unit 12 |
| R5 | **Sliders with 50–110 steps draw a dot per step**, which merge into a stripe along the track. The dots carry no information at that density. Panic Sensitivity's 11 positions are countable and keep theirs. | `IntSliderSettingField` | Unit 12 |
| R6 | **Some surfaces are Material's default purple-grey**, not the app's neutrals: the onboarding cards, `ErrorBanner`, dialogs, menus and the off state of switches. The colour schemes never set the `surfaceContainer*` roles. | `Theme.kt`; raw `Card`s in `OnboardingScreen.kt` | D12, Unit 12 |
| R7 | **The first row touches the top bar.** Hand-off's opening text, the Curve legend, the first card on Privileged Display, About and Licenses, and the context rules' opening text have no gap above them. | `SettingsColumn`; the licenses list; `ContextsModal` (`ProfilesContextsScreen.kt:505`), which has its own column | Unit 13 |
| R8 | **A section's rule floats between its title and its content**, because `SectionHeader` emits the title and the rule as two children and the card's spacing falls between them. | `SettingsControls.kt:52` | Unit 16 |
| R9 | **Neighbouring cards indent differently:** a `GraphSettingsGroup` pads 12 dp and an `AabCard` 16 dp, so Circadian's and Reactivity's fields do not line up. | `GraphScaffold.kt:124` | Fixed in Unit 7 |
| R10 | **Two screens centre their title** (Dashboard, Live Debug), and so does onboarding; every other screen with a back arrow left-aligns it. | `AabTopBar` | Unit 16 |
| R11 | **Live Debug's radio rows are 24 dp tall**, against the app's own 48 dp floor (D-156), and they sit directly against each other. `TouchTargetsA11yTest` does not cover them. | `LiveDebugScreen.kt:313,403` | Unit 13 |
| R12 | **The rule editor is one flat list**, against m3_audit §2.5, and "Only while plugged in" is the app's one switch to the left of its label. The list matters little: a trigger's fields sit right under its own switch and only show while it is on. | `TriggerSection`; `RuleEditor` | The switch: Unit 13. The list: Unit 16 |
| R13 | **English and raw values in the Chinese app.** The Sunrise and Sunset buttons, the day names, every part of a rule's summary ("1 app(s)", "plugged in", "on battery", "near …", "Always active"), the settings list's "device default", the User Guide's "Tip:" and "Warning:". Seen in Simplified; Traditional has them too, since these texts are in no string file. In every language the stored `SUNRISE` shows in the From button and the summary, and the settings list shows `true`, `false` and the raw colour-correction mode. The literal check misses them because they are built outside `Text(...)`. | `TriggerEditors.kt:53,129,138,253`; `UserGuideScreen.kt:156,161`; `SettingsDisplay.kt` | Unit 14 |
| R14 | **Privileged Display hides Apply and drops edits.** Its Apply bar scrolls away at the foot of the page, where the other draft screens pin it, and going back discards unapplied changes without the question those screens ask. | `PrivilegedDisplayScreen.kt` | D13, Unit 15 |
| R15 | **"Reset settings to defaults" and "Restore factory profiles" act at once**, among harmless buttons of the same weight. The first replaces the current settings; the second overwrites any built-in profile the user changed. Deleting or overwriting one profile does ask (D-114). | `ProfilesContextsScreen.kt:261` | Fixed 2026-12-30 (D14, Unit 15) |
| R16 | **Only at font scale 2:** two-line top-bar titles are cut off, the Menu wordmark loses its last letter, axis titles overlap the ticks, legends and "Circadian" break mid-word, two-line field labels run into the control above, and the sunrise times are cut. The Dashboard status also disappeared, until Unit 6. | fixed heights in `AabTopBar`, `AabMenuBanner`, `ChartCanvas` | Parked: reopens on a user's report. |
| R17 | **Repeated words:** "Disable HDR (experimental)" under "Experimental", a "Night Light" switch under "Night Light", "Not calibrated" twice on the calibration card. | string resources | Parked: reopens when a unit edits one of these strings. |
| R18 | **In dark theme a selected chip looks disabled and an unselected one looks selected.** With Monday to Friday chosen, those days are a faint grey fill (1.22:1 on the page) without an outline or a tick, while Sunday and Saturday stand out by their outline. The colour-correction chips do the same. This is a state cue, not the text contrast the owner found fine. | `TriggerEditors.kt:184`, `PrivilegedDisplayScreen.kt:460` | Unit 13 |
| R19 | **When the phone and the profile disagree, Privileged Display can undo a switch flip, or drop an edit without asking.** The read-back takes a draft equal to the profile, or to the last draft it produced, as "no edit" and writes the device's value over it. Measured on Robolectric by the Unit 15 reviewer, 2026-12-23, and older than that unit: (a) device ON, profile OFF: flipping it OFF never holds; (b) after an Apply, flipping another switch back bounces once, since Apply and Discard keep the last read-back; (c) with the service on, the same flip holds, but is lost on leaving the app and returning, against device step 39a. | `readBackDraft` | Fixed 2026-12-23 (DF-024) |
| R20 | **Discard does nothing when only the phone differs from the profile:** the read-back puts the same values straight back, so both buttons stay enabled. Older than Unit 15, but the pinned bar makes it easier to meet. | `DraftSettingsViewModel.discard`, the DB-034 read-back | Fixed with R19: Discard is greyed out where it would change nothing |
| R21 | **A test can fail a full ladder at random.** `apply_snapsDraftToValidatedCommit_soDirtyClears_D164` waits for the store, then checks `dirty`, which the view model updates later (the race of DB-036). It failed one full run on 2026-12-29 and passed three runs of its class. No user impact. | `DraftSettingsViewModelTest` | Parked: reopens when it next fails a run. Fix: wait with the file's own `awaitVm`; changing an old test owes its fresh-context pass |
| R22 | **On a wide window everything stretches.** Rendered on 2026-12-29 at 1280 × 800, 800 × 1280 and 891 × 411 dp (Dashboard, Menu, Curve, Misc): nothing overlaps or is cut off, but on the tablet in landscape buttons, fields and sliders are over 1,200 dp wide, and the chart is squashed to phone-landscape height. It exists today, whatever SDK the app targets. | Each screen's own scroll column; `ChartCanvas` caps its height at 160 dp in any landscape | Fixed 2026-12-30 (Unit 18) |
| R23 | **The reason after "Degraded:" is English and technical** ("Background restricted: IllegalStateException"), in every language, because the service stores that text. It shows only when Android refused to start the service. | `AutoBrightnessRuntime.startMonitoring` | Parked: a runtime change, which this plan excludes; reopens on a user's report. |
| R24 | **A rule card hides a battery range when the rule also asks for "plugged in"**: with "from 20 %" set too, it says only "plugged in". The rule itself checks both. | `ContextTriggers.summary` | Fixed 2026-12-30 (Unit 16): "plugged in · Battery 20-100%" |
| R25 | **The home-screen widget was left out, and its buttons vanish at its smallest size.** Rendered 2026-12-30: at the 180 × 110 dp it declares as its minimum it needs 219 dp of height, so the figure is cut through and both buttons get none; at 280 × 220 dp everything fits. It also keeps what the app dropped: captions in capitals, a gold status in every state, a dark card in light theme, 9 sp text. | `widget_dashboard.xml`, `dashboard_widget_info.xml`, `DashboardWidgetProvider` | Fixed 2026-12-30 (Unit 19) |

The owner decided R25's look on pictures (Unit 19). None of R16, R17 and R19–R24 is a fork: none is irreversible, versioned or a change of process, and
leaving R16, R17 and R23 changes nothing the user sees today. R24 makes the card say what the rule already checks. R3, R4 and R6 waited on the owner seeing D11
and D12; the other findings change only layout, drawing or missing translations, except R19 and
R20, which restore what DB-034 and device step 39a already promise. R1–R15, R18–R20,
R22, R24 and R25 are fixed; R16, R17, R21 and R23 are parked (DF-060).

**Looked at and kept.**
- **"Dim shell" never shows on the dimming chart**, since it lies exactly under "Dim %". That is
  Tasker's graph and an owner decline (`DECIDED_NON_ITEMS.md`, DE-046).
- **The User Guide's striped callouts** look like T1 but follow Tasker's guide (D-085), and a tip's
  and a warning's stripe say which is which.
- **The circadian charts' UTC axis** is Tasker's frame (D-065).

## Label rules (i18n and accessibility)

Every unit that touches a label keeps these.

1. **Casing comes from the string, never from code.** No `.uppercase()` on display text. The
   resource string is what is drawn and what TalkBack reads, in every locale.
2. **No letter spacing on text that may be Chinese.** Labels use `labelMedium` with its own
   spacing (0.5 sp), not 1.6 sp tracking.
3. **Labels in Plex Sans, numbers in Plex Mono.** A label in Chinese falls back to the system Han
   face either way; the split keeps the two roles distinct.
4. **No string resource changes for a style change.** Units 5 and 6 change no key and no English
   text, so no `values-b+zh+*` file is touched there.
5. **A removed key is removed from every locale in the same commit** (`dashboard_quick_actions`
   if nothing else uses it, from both Chinese files), or lint's extra-translation check fails.
6. **TalkBack output is tested, not assumed.** Robolectric checks that each changed label's
   semantics text equals its resource string, that `KeyValueRow` still merges label and value
   (D-156), and that the status text is announced in every state.
7. **Large text.** At font scale 2.0 no changed label clips or overlaps (Robolectric where it can
   see it; the owner's phone in Unit 10 otherwise).
8. **Contrast.** Labels stay on `onSurfaceVariant` (`#ECECEC` on `#383838` dark, `#1A1C1B` on
   `#FFFFFF` light). The status always reads from its word alone; its colour is judged on a render.
9. **Retired** with Unit 8 (it covered rewritten copy and its Chinese).
10. **Tests and renders cover every shipped language**: English, `zh-Hans` and `zh-Hant`, as
    `locales_config.xml` lists them. The two Chinese scripts differ in wording and length, so one
    does not stand for the other.
11. **A new key names both Chinese files.** It falls back to English in each until translated. Owner
    queue item 1 counts the Simplified ones by command and has no room for more text (771 of its 800
    bytes), so the first unit to add a key (14 or 15) also adds one queue item for Traditional, with
    #175's author to ask and the same command on `values-b+zh+Hant`. Key lists stay in this plan.

## Claude Design

Claude Design now lives in Claude as two artifact types, both reachable from an agent session's
Artifact tool (checked 2026-11-16): **Design System** (tokens, components with live previews,
guidelines, built from a codebase) and **Design** (a canvas of artboards, 390×844 for a phone
screen). The `DesignSync` tool is reserved for the user-started `/design-sync` skill, and
standalone claude.ai/design closes on 2026-12-14 (its tool description, read 2026-11-16), so this
plan uses the artifact types only. The owner has no Design System artifact yet.

Two uses:
- **A Tideo design system, built from the code** (Unit 2): tokens from `Color.kt`, `Type.kt`,
  `Shape.kt` and `Dimens.kt` exactly; components for the card, `KeyValueRow`, the status text and
  `GraphSettingsGroup`; a README that carries the test above, the Keep list and the label rules.
  Its own checklist adds 4.5:1 text contrast in every theme.
- **A before-and-after canvas** (Unit 2): every visual decision as a pair of pictures, so the owner
  sees each change before any Kotlin.

Limits, stated so nobody leans on them: both are private claude.ai pages outside the repository.
An agent without claude.ai access cannot read them, so `design/m3_audit.md` stays the binding
in-repo rule and the artifacts are review aids. The canvas shows Robolectric renders of the real Compose
screens in the release teal, "after" being a throwaway patch that was never committed, so the units may
still differ from it in detail. It has no shadows (DF-020); Compose is the source of truth.

**Unit 2's links (2026-12-29):** the design system, https://claude.ai/artifact/Pc1PyakxG7wpSx1HagrWBB;
the canvas, https://claude.ai/artifact/KaVt184EFLZoEw8B3gYhYd, 36 pairs on five pages, a sixth page with
what the owner's answers changed, and since 2026-12-30 a seventh with Unit 19's widget.

## Decisions

Each has options and a recommendation. **Decided by the owner on 2026-12-29:** (a), or the
recommendation, for D1–D3, D5, D6, D10–D12 and D14, all provisional until they have seen Unit 2's
canvas; D4 (a) with "Off" in red, judged by eye there; D7 keep the text, so D8 falls away; D9 minor.
D13 was decided on 2026-12-23.

**Unit 2: the owner's answers (2026-12-29, DF-044).** They went through the whole screens and the light
controls one by one, and gave the other pairs a quick look: "looks good to me". Canvas page 6 shows the result.
- **D2, kept as shown on pages 1 and 2:** every label is sentence case, "Perceived brightness" included. The
  owner first asked for that one in capitals and took it back on seeing it (DF-045), so page 6's
  pictures are wrong on that label only.
- **D4, changed:** the colored dot stays, without the capsule: a 6 dp dot in today's colours, then the word in
  `onSurfaceVariant` in every state. That settles the red "Off".
- **Menu tagline, dropped** in Unit 5, with `app_tagline` removed from all three string files (label rule 5). The
  wordmark then centres on the sun by itself.
- **R5, left to the session, consistent with dark:** no dots on these sliders, in both themes.
- **Kept as shown:** D1, D3, D5, D6, D11 ("kind of bronze, I dig it"), D12, and Unit 16 with R8–R10 and R12, R9
  going into Unit 7. On the two Chinese Dashboards the owner is neutral: they do not read the scripts.

- **D1. The Dashboard card without the stripe (T1).** (a) Drop the stripe only; the Hero keeps its
  padding and 6 dp elevation. (b) Also drop the Hero to resting elevation. **Recommend (a)**, the
  smaller change. `AabCardVariant.Hero` keeps its name, so call sites do not move; the dead
  `prominent` bar in `HeroNavCard` goes too.
- **D2. Label style (T2).** (a) Sentence-case Plex Sans, `labelMedium`, `onSurfaceVariant`. (b)
  Keep uppercase, but drawn from an uppercase string resource per locale, with no extra tracking.
  **Recommend (a):** (b) adds keys to translate for a look the owner did not ask to keep.
- **D3. Where mono stays (T2).** Numbers that change and their unit marks (`AabDataDisplay`, the
  64 sp figure, `/ 255`, `DiagnosticCard` values). Labels and the Menu tagline move to sans.
  **Recommend this; no alternative proposed.**
- **D4. The status (T5).** (a) Plain text in the label row, no capsule and no dot, coloured by
  state: `onSurfaceVariant` for Active and for Android (handed off), `secondary` (gold) for Starting,
  Paused and Override, `error` for Off. Today the text is `onSurface` in every state and only the dot is
  coloured, so if the owner finds red "Off" hard to read on the canvas it becomes `onSurfaceVariant` too.
  (b) Keep the pill. **Recommend (a):** it keeps the `dashboard_status` test tag,
  the colour and TalkBack's announcement.
- **D5. Graph-group headers (T3).** (a) Title first, then "Affects the X graph" as a `bodySmall`
  supporting line, no divider inside a `GraphSettingsGroup`. (b) Delete the caption. **Recommend
  (a):** it keeps G2R-F82's graph name and the `group_<graph>` test contract (m3_audit §3 row 4)
  and drops one header of three. The string `graph_affects` is unchanged.
- **D6. Single-item headings (T3).** Delete the Menu's "Profiles & Contexts" `SectionHeader` and
  the Dashboard's "Quick actions" heading. **Recommend this.** The card's own title and the
  button's label say the same thing.
- **D7. Copy scope (T4). Decided: no string changes (owner, 2026-12-29),** since the text is the
  Tasker project's own.
- **D8. Chinese for the rewritten copy.** Fell away with D7.
- **D9. Version. Decided: minor (owner, 2026-12-29).** The branch already carries new features (the
  experimental fast paths, root grants, Traditional Chinese), so playbook 6 makes it 1.18.0. The
  versionCode stays 36, which never shipped (no `v1.17.1` tag on 2026-12-29). If `v1.17.1` is tagged
  before Unit 4 runs, Unit 4 bumps to vc37 instead.
- **D10. How the rule is held.** (a) m3_audit §7 (the test, the Keep list, the label rules) plus a
  pointer in RUNBOOK's design-coherence block, prose only, mirrored in the Claude Design system's
  README. (b) Also a `scripts/guards/` check. **Recommend (a):** a grep could catch `.uppercase()`
  on a `Text` but not the judgement the test asks for, and a partial guard would claim more than
  it holds.
- **D11. Gold and light teal as text in light theme (R3).** The palette is frozen, so this is the
  owner's. (a) In light theme only, the `secondary` role becomes a dark amber (`#7A5900`: 6.45:1 on
  white, 5.02:1 on the live-readout cards) with white `onSecondary`, and `tertiary` becomes the
  normal teal (5.17:1 on white). Text drawn with a raw `AabGold` on a light surface moves to the role,
  and so do the gold borders of the active profile and rule, which sit beside that text. Dark theme, the
  gold banners, the Menu icon (until DF-059) and the gold chart lines stay (m3_audit §2.4), and so does gold on a dark
  ground in both themes: the Menu wordmark and the two Resume buttons. "Shown in gold" in
  `settings_diff_changed` still holds in dark and is near enough in light, so it stays. (b) Leave
  light theme as it is. **Recommend (a).** The User Guide already does this with `#8A6500`, which
  reaches only 4.14:1 on the live-readout cards.
- **D12. Light `secondaryContainer`, and the purple-grey surfaces (R4, R6).** (a) Light
  `secondaryContainer` becomes the existing `#DCE5E1`, as dark already uses its own neutral, with
  `onSecondaryContainer` `AabOnLight` in place of the dark gold-brown, and the
  `surfaceContainer*` roles take the app's own neutrals: in light `Lowest` and `Low` `#FFFFFF`,
  plain and `High` `#F6F8F7`, `Highest` `#DCE5E1`; in dark `#333333`, `#383838`, and `#404040` from
  plain up. Teal text on `#DCE5E1` is 4.02:1, so dialogs, which use `High`, must not take it. "Reset
  to auto" and "Save" lose their gold fill in light. (b) Change only the slider track and the
  onboarding cards. **Recommend (a):** no new hue, and it covers dialogs, menus and switches too. It
  needs R18's chip fix first, or selected chips fade in light as they do in dark.
- **D13. Privileged Display's Apply bar (R14). Decided: (a) (owner, 2026-12-23).** (a) Pin `DraftApplyBar` as the bottom bar, only where
  it shows today (ELEVATED), and ask before back discards **the user's own edits**. Not
  `DraftSettingsScaffold` as it is: it has no slot for the ⓘ, always draws the bar, and asks whenever
  the draft differs from the profile, which the device read-back causes without any edit (DB-039).
  (b) Pin the bar without the question. (c) Leave it. **Recommend (a).** It changes behaviour, and
  `PrivilegedDisplayScreenTest` scrolls to Apply, so that pre-existing test must change.
- **D14. Confirming the two resets (R15).** (a) Both go through the existing `ConfirmDialog`. (b)
  Leave them. **Recommend (a)**, extending D-114.

**Out of scope, with reasons.**
- The README's text and the banner (owner), except the screenshot captions Unit 17 corrects.
- Screenshots or a store listing in Chinese: `fastlane/metadata/android/` holds only `en-US`.
- The Menu icons picked from `material-icons-core` by name (Play for Super Dimming, Refresh for
  Reactivity, Star for Hand-off). That is a real usability problem, not slop, and no source in the
  audit covers it; fixing it needs new vector drawables or a new dependency, so it is its own
  change.
- Everything on the Keep list.

## Constraints every unit keeps

- **Look stays.** No recolour (RUNBOOK design-coherence block) beyond what the owner approves in D11
  and D12; `MaterialTheme.colorScheme.*` and `Dimens.*` only.
- **Test contracts stay.** Every `testTag` m3_audit §6 and the screen tests pin.
- **No runtime, domain, golden, gradle or manifest change**, except Unit 4's version, a test-only build
  setting if Unit 17 needs one, Unit 19's `DashboardWidgetProvider` (which owes a glue review), and `ChartCanvas` only in Units 11 and 18, which D-104 allows for generic engine
  fixes. So no other unit owes a glue review for runtime code; the rule-review
  protocol applies to Unit 3 only. A unit that changes any pre-existing test, a casing-only edit
  included, owes the fresh-context pass (PROTOCOLS Session discipline 12).
- **Codemap first.** `python3 scripts/codemap.py impact <file>` before editing each Kotlin file.
- **i18n.** New text through `stringResource`; `HardcodedStringCheckTest` stays green.
- **Evidence.** There is no emulator. Robolectric proves structure, tags and semantics;
  `ScreenRenderTest` shows the layout, before and after, and each code unit looks at the screens it
  touches (DF-020); the Claude Design canvas shows intent; the owner's phone (Unit 10) shows the
  real look. A unit that changes the look shows the owner its before and after renders, and they may
  still walk a decision back.

## Units (sequential)

Each code or docs unit ends shippable: STATE Changelog line, ladder green, commit,
`--guards-only`, push.

**0. Commit the plan (no device).**
- Write this file to `docs/plans/DESIGN_TELLS_REDESIGN.md`.
- In STATE `## Active work`, add the item with a one-line unit checklist; add a Changelog line.
- Run `--guards-only`, commit, run `--guards-only` again, push. **Stop.**

**1. Review of the plan. Done 2026-12-29 (DF-043),** by Carbon at `-e high` in Neon's place (owner).
Findings and dispositions: "Unit 1: the review" below.

**2. Claude Design: the design system and the before-and-after canvas (no repo code).**
- Create a Design System artifact named "Tideo" from the code, following its type's
  `from-code.md`: exact tokens for both themes, the four components, the README described above.
- Create a Design canvas, "Tideo redesign: before and after", using the Tideo system and the release
  teal. **The owner decides from it, so it must show, not describe:** one before-and-after pair per
  visual decision, in the theme where it matters, captioned with the decision's number and one plain
  sentence.
  - Whole screens: Dashboard and Menu in dark and light, Circadian in both, Dashboard in both Chinese
    scripts.
  - Close-ups: the status in all six states in both themes (D4), one graph group and Super Dimming's
    two-section group (D5), gold against amber on a card, on a live-readout card and on the active
    profile (D11), a slider, "Reset to auto", a dialog and the onboarding cards in light (D12, R5), and
    Unit 16's section rule, card padding (R9), title alignment (Setup included) and rule editor.
  - "Before" matches the tree as it is, with Units 11 and 13 in.
- The owner looks at both and answers per pair: keep, change or drop. Each decision they change is
  amended here and in a new ledger row that points at DF-043.
- Record both links in this file and a STATE line. Acceptance: every pair has the owner's answer.

**3. Design rules first (docs; rule review). Done 2026-12-29.**
- `design/m3_audit.md`: add §7 with the test, the Keep list and the label rules; mark B2's teal
  edge and §6's accent edge and tracked-mono captions as superseded by §7; record that B4's gold
  values and the hairline stand. If D11 or D12 survives the canvas, change §1's "Color is fixed" and the
  §2.4 role table to match, adding its missing `secondaryContainer` and `surfaceContainer*` rows, or Unit
  12 breaks a rule this unit just wrote.
- RUNBOOK design-coherence block: one sentence pointing at m3_audit §7, and "frozen" qualified by any
  approved D11 or D12. That block is in
  `RULE_FILES`, so the rule-review protocol runs (fresh context, strongest tier, verdict in the
  commit body), and the layer is named: prose only (D10).
- Acceptance: the review's findings triaged; `--guards-only` green.

**4. The Dashboard card and the version bump. Done 2026-12-29.**
- `AabCard`: drop the Hero stripe and `Dimens.accentEdge` (D1). `HeroNavCard`: delete only the stripe;
  its `prominent` parameter stays, since three tests call the card with its default.
- Version per D9 (`app/build.gradle.kts`, the versionCode's `fastlane/.../changelogs/` file naming the
  look change), following playbook 6, which includes re-pinning `MATH_EXPLAINED.md` (DE-039).
- Acceptance: full `scripts/ladder.sh` green.

**5. Labels and mono. Done 2026-12-29.**
- Three labels (`KeyValueRow`, "Perceived brightness", the Dashboard's stat strip) take the D2 style and lose
  `.uppercase()`, and the Menu tagline goes (DF-044, DF-045). `AabDataCaption` also draws the unit marks (`/ 255`,
  `KeyValueRow`'s `unit`), so it stays Plex Mono for them, without the tracking (D3).
- Four pre-existing tests assert the capitals: `ComponentLibraryTest`, `ComponentsA11yTest`,
  `SettingsScreensTest` ("ZONE 2 ALIGNMENT", "ZONE 3 ALIGNMENT") and `BrightnessReadoutsTest`. Changing
  them owes the fresh-context pass.
- Tests per label rules 6, 7 and 10, in all three languages.
- Acceptance: full ladder green.

**6. The status. Done 2026-12-30.**
- The status per D4. The label beside it gives way first, so the status keeps its width at font scale
  2, where today it disappears (R16). Tests: `dashboard_status` found in every state, its text
  announced, its dot's colour per state.
- Acceptance: full ladder green.

**7. Headers. Done 2026-12-30.**
- `GraphSettingsGroup` per D5 on Circadian, Reactivity and Super Dimming; the two single-item
  headings per D6, with label rule 5 for `dashboard_quick_actions`. If the owner keeps R9 on the
  canvas, its 16 dp padding goes in here, so the three screens are touched once.
- The group's title stays a `SectionHeader`, whose heading TalkBack jumps to and
  `SettingsScreensA11yTest` pins. Super Dimming's group holds a second section, PWM, which keeps its
  divider: D5's "no divider" is about a group's first title.
- Acceptance: full ladder green.

**8. Copy. Dropped (owner, 2026-12-29):** D7 keeps the text.

**11. Chart labels (R1; waits on no decision). Done 2026-12-23 (DF-021).**
- First move today's label placement, unchanged, out of the draw loop into a pure function that takes
  every labelled marker's position and measured size, so a test can fail on it. Keep it generic
  (D-104).
- Then fix it: place the labels in x order. Each upright label sits just right of its own line, or
  left of it at the plot's right edge, in the first row where it touches no label already placed and,
  where such a row exists, no other marker's line. All stay inside the plot. Labels are drawn after the
  curves.
- Test, seen failing on today's placement: "Now" between Dawn and Sunrise, on Noon, and beside Sunset;
  no two labels overlap, none is crossed by its own line, none leaves the plot.
- Acceptance: that test and the full ladder green. The `circadian-chart-now` render illustrates it; its
  events move with the clock, so it is not the proof.

**12. Light theme and surfaces (R3–R6, per D11 and D12). Done 2026-12-29.**
- After Unit 13, whose chip fix D12 needs, and after Unit 4. The light roles of D11, with the raw
  `AabGold` sites D11 names moved to `secondary` (`goldValue` is not composable, so its callers pass the
  colour in); the scheme roles of D12; onboarding's raw `Card`s become `AabCard`s and keep their 6 dp
  spacing; no dots on `IntSliderSettingField` (transparent tick colours), whose `steps` stay for TalkBack.
- Test: `secondary` and `tertiary` text reach 4.5:1 on the light surfaces they are used on, computed from
  the release values. Other pairs are looked at on the renders, among them `ErrorBanner` and the
  live-readout cards' titles.
- Acceptance: full ladder green; the dark renders differ only in the R5 and R6 surfaces.
- One addition: Panic Sensitivity's unused track is `surface` in both themes. The new neutral is that
  card's own colour in light, as it already was in dark, so the track could not be seen.

**13. Buttons, chips and touch targets (R2, R7, R11, R18, R12's switch; waits on no decision). Done
2026-12-23 (DF-022).**
- R2 first: the grant buttons wrap as a `FlowRow` on both screens. Test at 360 dp, seen failing: every
  button is displayed inside the card.
- Selected chips take the `primary` fill in both themes, like a switch that is on.
- Then the gap under the top bar, in `ContextsModal` too; 48 dp radio rows, added to
  `TouchTargetsA11yTest`; "Only while plugged in" as a normal switch row.
- Acceptance: full ladder green; the renders of each touched screen looked at in both themes.

**14. Untranslated text (R13). Done 2026-12-30 (DF-049).**
- Reuse what exists: `circadian_event_labels` already has 日出 and 日落 in both Chinese files, and
  `DayOfWeek.getDisplayName`, given the app's own locale, gives the day names in each script, with the
  week still starting on Sunday. `pd_daltonizer_*` already names the colour-correction modes. The rest get
  string resources (label rule 11), which ends Traditional's full coverage until they are translated. A
  stored token or boolean is translated where it is shown and never where it is saved, so
  `SettingsDisplay.valueFor` stays raw: JVM tests pin it.
- Traps: a time can carry an offset (`SUNRISE+30`; `SolarTimeTokens` splits it); rules store days as 1 =
  Sunday, `DayOfWeek` counts 1 = Monday; full day names need a separator in the summary; the app count is a
  plural. R13 also missed the summary's "battery 20-80%" and the Dashboard's "unknown".
- `ContextsLocationRoundTripTest` calls `summary()` without resources; if that call must change, the
  test owes the fresh-context pass.
- Acceptance: full ladder green; in each Chinese script the rule editor and rule cards show Sunrise,
  Sunset and the day names translated, and no raw token in any of the three languages.
- As built: the day chips show the name's first two characters, so the English ones still fit one row; the
  cards show "Mon, Tue". New keys, all but the tag still to be translated: `app_language_tag`,
  `dashboard_degraded_unknown`, `guide_tip`, `guide_warning` and `contexts_summary_*` (`apps`, `plugged_in`,
  `on_battery`, `near`, `always`). Until then a Chinese card says "1 apps", since Chinese has no singular.

**15. Apply bar and confirmations (R14, R15, per D13 and D14). R14 done 2026-12-23 (DF-023), R15
2026-12-30 (DF-050).**
- Both resets on `ProfilesContextsScreen` go through `ConfirmDialog`. `ProfilesBody` has the same two
  buttons but only tests reach it. New keys follow label rule 11.
- Tests: each reset does nothing until confirmed, and nothing on cancel.
- As built: the question replaces the Load & manage dialog, and Cancel returns to it. Its title is the button's own
  text, so only three keys wait for translation: `confirm_restore`, `confirm_restore_factory_msg` and
  `confirm_reset_defaults_msg`.
- Acceptance: full ladder green.

**16. Consistency (R8, R10, R12's list, R24). Done 2026-12-30.**
- One `SectionHeader` child, left-aligned titles
  (Setup draws its own bar, not `AabTopBar`), a card per trigger in the rule editor, and R24's battery range on the rule card. Few users would notice these, so the owner may decline the unit or any part.
- As built: the canvas's sizes, and Setup uses `AabTopBar`. The card's padding moves "Sa" to a second row at
  411 dp, as 360 dp already did, and the Sunrise and Sunset times now wrap where they would be cut off (font
  scale 1.3 at 360 dp; part of R16).
- Acceptance: full ladder green; the renders of each touched screen looked at in both themes.

**17. New screenshots for the README and F-Droid (owner, 2026-12-25).**
- After every unit that changes the look, 18 and 19 included, so they are made once. They come from Robolectric
  renders, not a phone.
- Replace the four in `docs/screenshots/` (Dashboard, Curve, Circadian and Menu, whole screens) and
  the four in `fastlane/metadata/android/en-US/images/phoneScreenshots/` (the same screens, one phone
  screen high, 1440 × 3048), in English and dark theme as now. Keep all eight
  file names. The README's `.png` files hold JPEG data today, so write real PNGs there; the F-Droid
  ones stay JPEGs.
- Settle first: the renders must show the release teal. `ScreenRenderTest` runs on the debug build,
  which draws blue (`Color.kt`), and release unit tests are switched off in `app/build.gradle.kts`.
  The way chosen changes no colour in either app build. Passing a teal `colorScheme` is not enough: the
  Menu banner and the live-readout cards' titles read `AabTeal` directly. Set the F-Droid capture's pixel
  size outright, since a dp width can round to 1439.
- Use one plausible set of values across the four screens, and correct the README captions that quote
  numbers (55/255, 1.15×, 416 lux, brightness 86); the Dashboard one also says "applied brightness" where
  the app says "Perceived brightness". "Now" on the Circadian chart follows the clock, so
  fix it or render when it sits clear of the sun events. A render has no status bar or card shadow
  (DF-020); draw neither in by hand.
- Acceptance: full ladder green; all eight images opened and compared with the screens they replace.

**18. Wide windows: tablets, foldables, landscape (R22; owner, 2026-12-29). Done 2026-12-30 (DF-051).**
- It changes the look, so it runs before Unit 17's screenshots. The owner asked for it here,
  not in the SDK 37 plan, if the stretching is there today, and it is. Phones held upright do not change.
- One shared modifier caps the content at 640 dp and centres it, with the width in `Dimens`. It goes on
  `SettingsColumn`, on the buttons and hint inside `DraftApplyBar`, on the User Guide's text and "Done"
  button, on the pinned buttons of Profiles & Contexts, and on the screens with a scroll column of their own:
  Dashboard, Menu, Setup, Live Debug, Profiles & Contexts with its dialogs, the rule editor, the settings list
  and the licences. Bars, backgrounds and the scrolling area keep the full width.
- `ChartCanvas` keeps its 160 dp cap only where the window is low (under 480 dp high, also in `Dimens`), not in
  every landscape.
- Not in this unit: two columns, a navigation rail or a tablet layout. They would be a new design.
- Tests, seen failing first: at 1280 dp wide no button, field or slider is wider than 640 dp; in a
  1280 × 800 window the chart keeps its full height, and at 891 × 411 it is still capped.
- Acceptance: full ladder green; the existing upright phone renders are byte-identical before and after
  (`cmp`), Circadian aside, whose "Now" line follows the clock; new `ScreenRenderTest` cases at the three sizes of R22, looked at in both themes.

- As built: the modifier is `readableWidth()`. The settings list needed nothing, since it only shows in a Material
  dialog, which stops at 560 dp. The calibration overlay's text and progress bar are capped too. The chart's cap
  follows the window's height alone, so an upright phone in split screen gets it as well.

**19. The home-screen widget (R25; owner, 2026-12-30).**
- **Needs the owner's answer on pictures first.** Unit 2's canvas never showed the widget, and D1–D14 do not cover it.
  Render it before and after, light and dark, in the three languages, at its smallest and usual sizes and at font
  scale 1.3, and add the pairs to the canvas. Each point below is one pair; the owner may keep, change or drop it.
- **Small sizes.** `RemoteViews` with one layout per size (Android 12 and later, so every phone Tideo supports). The
  smallest keeps the brightness figure, the status and the on/off button; nothing is cut off at any size the widget
  can be given. If that cannot be done at 180 × 110 dp, raise the minimum size instead.
- **The status like the Dashboard's:** a small dot in the state's colour, then a neutral word, in all five states.
- **Captions in sentence case**, by changing the four English `widget_caption_*` strings (label rule 1). No key is added
  and the Chinese ones stay. The 9 sp captions get the size of the other small labels.
- **Light theme.** Colours move from the layout to colour resources with a `values-night` set, using the values of
  m3_audit §2.4, so light theme gets a light card. The debug build's own drawables keep their blue (DD-052), but
  their dark card fill must follow the theme too. The
  alternative is to keep it dark in both.
- **Plex Sans and Plex Mono** only if a launcher is shown to draw an app's own font in a widget. A render cannot
  show that, so try it on the phone; otherwise the system font stays.
- Unchanged: what it shows at its usual size, what its two buttons do, the tap that opens the app, and when it updates.
- `DashboardWidgetProvider` is runtime code, so this unit owes the glue review.
- Tests, seen failing first: at 180 × 110 dp the on/off button is whole and at least 48 dp high; at every size and
  font scale 1.3 no view is cut off; each state's word and dot colour.
- Acceptance: full ladder green; the renders looked at; the owner's answers recorded here.
- **The owner's answer (2026-12-30), from page 7 of the canvas (W1–W7): the card follows the theme, and the rest is a go as
  drawn.** As built (DF-052):
  - 180 × 110 dp can be done, so the minimum size stays. Three layouts: small (figure, status, on/off), medium (adds lux,
    profile and context, from 140 dp high) and full (adds the name and Reset, from 190 dp; today's needs 219). The last
    two limits grow with the font scale, and the figure shrinks to the room left.
  - `WidgetLayoutTest` holds eight sizes: no text or button is cut off at font scales 1 and 1.3, in the three languages.
    At scale 2, looked at in English only, the word "Brightness" or "Context" can be shortened with "…".
  - The status sits beside "Brightness", as on the Dashboard; beside the name it made the name wrap.
  - The system font stays: Android loads widget layouts in a restricted context, where `TextView` skips an app's own
    font (read in Android 16's framework bytecode, not tried on a launcher).

**9. Claude Design catch-up (after every unit above that runs). Done 2026-12-30.**
- As built: Neon compared the system's text and tokens with §7, §2.4 and the code. The canvas has a note under each of the 27
  boards the app differs from; page 7, the widget, was built as drawn. The four component previews and the notes were not
  rendered here, so look at them once.
- Update the Tideo design system's components and README to the code as shipped, and add an
  "after" note to the canvas wherever the code differs from the mockup, with the reason.
- Acceptance: the system's README and m3_audit §7 say the same.

**10. Device check and close-out.**
- Owner queue item: install the debug build and check the Dashboard, Menu, Curve, Circadian,
  Reactivity, Super Dimming and Live Debug screens in dark and light theme, in English,
  Simplified and Traditional Chinese, at the largest font size, and with TalkBack on the Dashboard; plus, at normal size, every
  other screen Units 11–16 touched, one screen with a chart held sideways (Unit 18), the widget at its smallest and usual sizes in both themes (Unit 19), with the reset and discard questions of Unit 15. It passes when the
  Remove and Fix verdicts all hold, the R findings of the units that ran are gone, every Keep item is
  unchanged but for D11's light shade, nothing overlaps or clips beyond the parked R16, and TalkBack
  reads each label as written.
- The steps are in `DESIGN_TELLS_PHONE_CHECK.md`, the owner's results in `DESIGN_TELLS_PHONE_CHECK_RESULTS.md`.
- Once it passes: one ledger row for the redesign, a STATE Changelog line, the Active work item
  removed, and this file with those two moved to `docs/history/`. Code comments cite the ledger row, never this file.
- **Then, before the merge (owner, 2026-12-31, all deferred until the phone check):** the phone E2E suite, then the
  PR-time Carbon review, which must see the tree with this plan already archived.

## Unit 1: the review

Gemini 4 Carbon, `-e high`, 2026-12-29, on tree `255744e`. It read the code and documents but ran
nothing. The session checked every accepted claim against the tree. All the contrast ratios this plan
stated recomputed the same. Its verdict on the plan's method, sources, Keep list, outside-the-repo canvas
and lack of a guard: sound.

| # | Finding | Disposition |
|---|---|---|
| C1 | D4 leaves out the "Android" (handed off) state; red "Off" on dark is 2.35:1 | State added. The ratio is not a defect by itself: the owner judges the red by eye (Unit 2) |
| C2 | D11 would darken gold text that sits on a dark ground, and leave the active borders gold | Accepted: D11, Unit 12 |
| C3 | Low ratios in light: live-readout card titles 4.02:1, `ErrorBanner` 3.87:1; Menu tagline 3.15:1 | Rejected as defects: ratio only, and all three look that way today. Unit 12's test narrowed so it does not fail on them; looked at on the renders |
| C4 | Light `onSecondaryContainer` would stay gold-brown | Accepted: D12 |
| C5 | Unit 5 would take mono from the unit marks, against D3 | Accepted: Unit 5 |
| C6 | Unit 14 misses offsets, day numbering, plurals, two raw texts and the JVM tests | Accepted: Unit 14 |
| C7 | The five "buzzword" strings are Tasker's own text | Accepted; the owner keeps all five: D7, D8, Unit 8 |
| C8 | Unit 17: some teal is read outside the theme; the capture can be 1439 px wide; a caption's name is old | Accepted: Unit 17 |
| C9 | Owner queue item 1 has no room for more keys and checks only Simplified | Accepted: label rule 11 |
| C10 | D5 without a `SectionHeader` breaks heading tests; Super Dimming's group has a second section | Accepted: Unit 7 |
| C11 | Two more tests assert capitals; casing edits owe the fresh-context pass; the overlap note is stale | Accepted: Unit 5, Constraints |
| C12 | Unit 15 still describes the finished half, and misses a second pair of reset buttons | First half accepted. The second pair is reached only by tests |
| C13 | The branch's features make the next version a minor one; Unit 4 omits `MATH_EXPLAINED.md` | Accepted: D9, Unit 4 |
| C14 | Unit 12: how to hide slider dots; onboarding's spacing would double | Accepted: Unit 12 |
| C15 | Setup draws its own top bar; m3_audit §2.4 lacks rows; Unit 2's canvas is older than D11, D12 and Unit 16 | Accepted: Units 2, 3, 16 |
| C16 | `HeroNavCard`'s `prominent` default is used by three tests; line numbers drifted; the widget's captions are capitals in its strings | First two accepted. The widget stayed as it was, since label rule 1 lets a string choose its casing; since 2026-12-30 it has its own unit, 19 |
| C17 | Order: run Unit 12 before 5, and R9 inside Unit 7 | Accepted, R9 only if the owner keeps it |

## Sources

- Impeccable, "The visible tells of AI design": https://924b8765.impeccable-2rv.pages.dev/slop
- Hallmark banned anti-patterns: https://instagit.com/Nutlope/hallmark/hallmark-banned-anti-patterns/
- The Fountain Institute, "7 Signs a UI Has Been Vibe Coded":
  https://www.thefountaininstitute.com/blog/signs-vibe-coded-ui
- Pangram, "9 Signs of AI Writing, Backed by Data": https://www.pangram.com/signs-of-ai-writing
- aiskill.market, "Banning Inter": https://aiskill.market/blog/banning-inter-the-font-tell
- Claude Design: the Design and Design System artifact types' instructions (their AI-trope
  checklists), read through the Artifact tool on 2026-11-16.
