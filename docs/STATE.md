# STATE — project state & session memory

> **Length guard (DA-004).** Thresholds are in `amh.conf`; the compression rules, and the rule for
> what may sit in `Current state` at all, are `docs/PROTOCOLS.md` → **Working-memory compression**,
> and they bind whether or not you follow this pointer. Prose-only — no guard judges it.

## Project

Native Kotlin/Compose rebuild of Tasker `Advanced_Auto_Brightness_V3.3`: `:domain` pure JVM,
`:platform` Android adapters, `:app` Compose/DataStore/FGS. BASIC runs core brightness; ELEVATED
adds super dimming and Privileged Display.

## Current state

Harness AMH 18.0.1, scripts and hand-applied seed prose together (DE-069, DF-001); the live ledger is
`LEDGER_F.md`. **Release standing is NOT recorded here:** the session banner computes it
(`scripts/session-facts.sh`, DC-030), settled by hand with
`git ls-remote --tags --refs origin 'refs/tags/v*'`.

The tree declares 1.18.0 / vc36; whether that is already tagged, so that the next code unit owes
a bump, is the session banner's call. Never bump twice in one train. The app ships English,
Simplified and Traditional Chinese. Tideo reads and writes the brightness setting as 0–255 by default (DE-023); where the device config's maximum is not 255,
Live Debug → Brightness scale lets the user pick it, device-local (DE-065). The light-stall
findings H1/H2 are DD-003/DD-002, no round script is alive (RUNBOOK §6, DB-010), the force-stop
investigation stays closed (DB-051…DB-060), and Scorecard.dev is a run-once local input.

## Active work

Every unit below runs on the owner's go-ahead.

- **Minor redesign: remove the AI design tells, keep the good design** —
  `docs/plans/DESIGN_TELLS_REDESIGN.md` (owner, 2026-11-16). The owner decided every pair from the
  before-and-after canvas; the plan's "Unit 2: the owner's answers" wins over its older wording (DF-044).
  [x] 0 plan · [x] 1 review (DF-043) · [x] 11 chart labels (DF-021) ·
  [x] 13 buttons, chips, touch targets (DF-022) · [x] 8 dropped ·
  [x] 2 design system and canvas (DF-044) ·
  [x] 3 design rules (`design/m3_audit.md` §7) ·
  [x] 4 Dashboard card, 1.18.0 / vc36 ·
  [x] 12 light theme and surfaces ·
  [x] 5 labels and mono ·
  [x] 6 the status ·
  [x] 7 headers ·
  [x] 14 untranslated and raw values ·
  [x] 15 Apply bar (DF-023) and reset confirmations ·
  [x] 16 consistency ·
  [x] 18 wide windows (DF-051) ·
  [x] 19 home-screen widget (DF-052) ·
  [x] 17 new README and F-Droid screenshots (DF-053) ·
  [ ] 9 Claude Design catch-up, next · then 10.
  Findings: 25 (21 fixed, 1 proposed, 3 parked).
- **Target SDK 37 (Android 17)** — `docs/plans/TARGET_SDK_37.md` (owner, 2026-12-29), after the redesign
  is merged and its version is tagged.
  [x] 0 plan · [ ] 1 Robolectric 4.18.1, native tests · 2 emulator job in CI · 3 AGP 9.5.3, Gradle 9.9.4,
  Kotlin 2.4.21 · 4 compile and target 37 · 5 accessibility checks, optional · 6 phone and close-out.
  Findings: 0.
- **Finer brightness steps** — `docs/plans/FINER_BRIGHTNESS_STEPS.md` (owner, 2026-12-30), waiting for the owner's
  go (Owner queue 2).
  [x] 0 plan · [ ] 1 calculation · 2 writing and reading · 3 the running service · 4 card, README, version ·
  5 the owner's phone and close-out.
  Findings: 0.

## Owner queue

> **Protected section (D-167).** Never delete it, and never silently drop items during compression
> — a ladder guard warns if the header vanishes. Items leave only when done, answered or triaged;
> then delete the item and record the outcome as a Changelog line or a ledger row. How to test an
> item before restating it, and why every session's final message must:
> `docs/PROTOCOLS.md` → **Session discipline** 7.
>
> **Plain language here — exempt from the tree's terse, ledger-ID-first register (DB-079, owner,
> 2026-08-23)** because a person decides from it: say what to do, on what, what result means it
> worked, and the command that settles it, with ledger IDs last. Keep the Open questions format —
> fork, options, recommendation (D-167), dated (DA-006); credential leaks and external-content
> escalations land here too.

1. **[2026-10-04] Get the untranslated Simplified Chinese strings translated; they show in English until
   then.** #143 lists every key the command below lists (body updated 2026-12-14); paste the replies into
   `values-b+zh+Hans/strings.xml`. Missing keys fall back to English, so this does not block a
   release (owner, 2026-10-08). Settles it: `comm -23 <(grep -v 'translatable="false"'
   app/src/main/res/values/strings.xml | grep -o 'name="[^"]*"' | sort) <(grep -o 'name="[^"]*"'
   app/src/main/res/values-b+zh+Hans/strings.xml | sort) | wc -l` prints 0 (147 on 2026-12-30;
   the 37 newest, Live Debug's Shizuku helper and experimental cards, the one-tap Shizuku and root
   grants, the battery card's description, the live HDR help and item 6's, are not on #143 yet).
2. **[2026-12-30] Read the plan for finer brightness steps and say whether it may be built.** It is
   `docs/plans/FINER_BRIGHTNESS_STEPS.md`; the Pixel reporter's test passed (issue 26, DF-054). Look at D3 (the
   switch covers every brightness write), D4 and D6 (the risky parts: falling back, and noticing your slider), D9 (built after
   the redesign, before SDK 37) and D10 (what is first seen after release, now that the reporter tests nothing more).
   Recommended: go, once the redesign is merged and tagged.
3. **[2026-12-27] Choose the release that turns the experimental fast paths on for everyone who never
   touched the switch.** You decided they will become opt-out; someone who switched them off keeps
   them off. Options: the first release after 1.18.0, or once reports come in. Recommended: wait for
   working reports for both app rules and Disable HDR from three phone brands other than OnePlus,
   OPPO and realme, with no open breakage report (DF-038). Check: `gh issue list -R faded-penguin021/Tideo-Auto-Brightness --state all
   --label experimental-works`, and the same with `--state open --label experimental-broke`.
4. **[2026-12-27] After this branch is merged, open both report forms once.** In Tideo: Live Debug →
   Experimental fast paths → Report on GitHub, then "It works" and "Something got worse". Each should
   open a form with a box for the pasted report; GitHub shows them only from `main`. No command
   settles it, only your look (DF-015).
5. **[2026-12-29] When the redesign plan finishes, check the red and teal text in dark theme on your phone.**
   Red and teal text on dark dialogs and error boxes has slightly less contrast, because the approved grey is
   lighter than the old one. Look at a dialog with teal buttons and at a red error box; it is fine if you read
   both without effort. If not, say which one. No command settles it, only your look (DF-046).
6. **[2026-12-30] Ask alanchan-io, who translated Traditional Chinese in #175, for its new strings.** They are
   the words on a rule card ("plugged in", "near …"), the guide's "Tip:" and "Warning:", the Dashboard's
   "unknown" and the questions before a reset; they show in English until then, which does not block a release.
   Item 1's command with `values-b+zh+Hant` in place of `values-b+zh+Hans` names them without its `| wc -l`, and
   prints 0 with it once they are in (11 on 2026-12-30).

## Decided non-items

Binding owner declines live in `docs/rebuild/DECIDED_NON_ITEMS.md` (moved there by the owner's
grant, DD-037), including the `docs/plans/REVIEW_TRIAGE_1.9.0.md` declines. Read it before
proposing work; changing it is legislation under PROTOCOLS' rule-review protocol.

## Changelog

Newest first; ledger rows are the durable detail.

- 2026-12-30 — **The Pixel reporter's test passed, so finer brightness steps have a plan: an opt-in switch that stays
  opt-in (owner, DF-054). Neon reviewed the first draft; the owner then chose the tested percentage call and no more reporter tests.**
- 2026-12-30 — **Redesign Unit 17: the README's and F-Droid's eight screenshots show the new design. They are rendered in the
  release teal by an opt-in test, and show one light reading: 416 lux, brightness 86, 1.15× (DF-053).**
- 2026-12-30 — **Redesign Unit 19: the home-screen widget has three layouts, so its on/off button stays whole down to the
  smallest size; its card follows the light or dark theme, and its status is a coloured dot and a neutral word (owner's
  go on the canvas's page 7, DF-052).**
- 2026-12-30 — **Redesign Unit 18: on a tablet, an unfolded phone or a phone held sideways the content stops at 640 dp and
  sits in the middle, and only a low window makes the charts lower (DF-051). The plan gains Unit 19 for the home-screen
  widget, whose buttons vanish at its smallest size (owner).**
- 2026-12-30 — **Redesign Unit 16: section rules sit right under their titles, Dashboard, Live Debug and Setup titles
  start at the left like the other screens', each trigger in the rule editor has its own card, and a rule card
  names the battery range beside "plugged in" (DF-044).**
- 2026-12-30 — **Redesign Unit 15: "Restore factory profiles" and "Reset settings to defaults" ask first, and Cancel goes
  back to Load & manage; three new strings wait for both Chinese translations, and a render can now show a dialog
  (DF-050).**
- 2026-12-30 — **Redesign Unit 14: Sunrise, Sunset and the day names follow the app's language, and the rule cards, the
  settings list, the guide's callouts and the Dashboard's "unknown" show words from the string files instead of
  stored values; eight new strings wait for both Chinese translations (DF-049).**
- 2026-12-30 — **Redesign Unit 7: a graph's settings group shows its title, then "Affects the X graph" in small text,
  with no rule and the same 16 dp indent as the other cards; the Menu's "Profiles & Contexts" heading and the
  Dashboard's "Quick actions" one, with its string, are gone (DF-044).**
- 2026-12-30 — **Redesign Unit 6: the Dashboard status is a 6 dp dot and a neutral word, without its capsule, and
  stays whole at the largest text size, where the label beside it wraps (DF-044).**
- 2026-12-30 — **Gradle 8.14.4 → 8.14.9 for 12 advisories Dependabot does not show, still 1.18.0 / vc36; the SDK 37 plan
  takes no Gradle below 9.9.4 (DF-048).**
- 2026-12-29 — **The target SDK 37 plan is written, tried in a throwaway clone and reviewed by Carbon; the redesign plan
  gains Unit 18 for wide windows (DF-047).**
- 2026-12-29 — **Redesign Unit 5: labels above values are sentence case in Plex Sans without tracking, in every
  language; unit marks stay Plex Mono; the Menu tagline and its string are gone (DF-044, DF-045).**
- 2026-12-29 — **Redesign Unit 12: in light theme gold text and the active borders are dark amber and accent text the
  normal teal; both themes use the app's own neutrals for menus, dialogs, slider tracks and the Setup cards; integer
  sliders draw no dots (DF-044, DF-046).**
- 2026-12-29 — **Redesign Unit 4: the Dashboard card and `HeroNavCard` lose the teal stripe, and the unreleased
  1.17.1 becomes 1.18.0, still vc36, because the branch adds features; the math guide is re-pinned.**
- 2026-12-29 — **Redesign Unit 3: `design/m3_audit.md` §7 holds the slop-or-good test, the Keep list and the label
  rules, §2.4 the approved light-theme colours, and the RUNBOOK's design block points there.**
- 2026-12-29 — **Redesign Unit 2: the Tideo design system and the before-and-after canvas are built from the code and from
  renders of the real screens; the owner kept every change but two: the status dot stays, without
  its capsule, and the Menu tagline goes (DF-044, DF-045).**
- 2026-12-29 — **Redesign Unit 1: Carbon reviewed the plan, the owner decided D1–D14 provisionally, and the
  plan is amended (DF-043).**
- 2026-12-29 — **`SHIZUKU_USAGE.md` says what root can do in Shizuku's place, feature by feature (owner), and
  "Disable HDR" (DF-041), usage access and the battery exemption (DF-042) work through root as well.**
- 2026-12-28 — **Manual curve point editing declined and added to the decided non-items (DF-040).**
- 2026-12-28 — **`SHIZUKU_USAGE.md` rewritten for readability from a Neon draft; its facts are unchanged.**
- 2026-12-25 — **Traditional Chinese added by alanchan-io, AI-assisted and reviewed by them (#175); the
  leaking Robolectric test failed a second time (DF-035), was found and fixed (DF-036). The redesign plan
  covers Traditional Chinese and gains Unit 17, new screenshots (owner).**
- 2026-12-14..27 — **Fast-paths plan closed and its file deleted: the helper card, the experimental switch with
  its report and issue forms, one-tap Shizuku grants, the pushed foreground app and live "Disable HDR" are in;
  6 to 9 dropped, 12 parked until DF-032's condition (DF-003…DF-013, DF-015, DF-017, DF-027…DF-034). The switch will
  become opt-out in a later release (owner, DF-038). Phone passes: DF-037, and the closing E2E run: DF-039.**
- 2026-12-23 — **Redesign Units 11, 13 and the first half of 15, with the read-back fixes R19 and R20
  (DF-021…DF-026); Units 11 and 13 and step 39e passed on the owner's phone. Every screen but Tools was rendered and audited, and UI
  changes are now rendered to PNG and looked at before they are done (DF-020).**
- 2026-12-14..23 — **Harness and tests: AMH 18.0.1 and Windows-host fixes (DF-001, DF-002), PROTOCOLS read by
  section (DF-016), the guard suite beside Gradle (DF-018), Maestro not adopted (DF-019).**
- 2026-12-17 — **#170's reporter confirmed on v1.17.0 that the proximity switch brings "Hey Google" back; it
  is in the README's Troubleshooting (DF-014).**
- 2026-12-07..14 — **#170's proximity switch, 1.17.0 / vc35, then 1.17.1 / vc36 for Gradle's advisories; the
  licence-audit follow-ups; the phone E2E suite on ColorOS 17 (DE-072…DE-110).**
- 2026-11-15..12-06 — **AMH 15.1.0 → 18.0.0, the light refactor, `AGENTS.md` held to 30 rules, Brightness
  scale for #165, flash visibility for #161 (DE-042…DE-070).**
- 2026-06-23..11-14 — **v1.0.0 → 1.15.3 (D-096…DD-093, DE-001…DE-038).** 1.15.2's screen
  service-off Apply is still unverified on device.
