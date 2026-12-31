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

- **Target SDK 37 (Android 17)** — `docs/plans/TARGET_SDK_37.md` (owner, 2026-12-29), after the redesign
  and the finer steps are merged and 1.18.0 is tagged.
  [x] 0 plan · [ ] 1 Robolectric 4.18.1, native tests · 2 emulator job in CI · 3 AGP 9.5.3, Gradle 9.9.4,
  Kotlin 2.4.21 · 4 compile and target 37 · 5 accessibility checks, optional · 6 phone and close-out.
  Findings: 0.
- **Finer brightness steps** — `docs/plans/FINER_BRIGHTNESS_STEPS.md` (owner, 2026-12-30), a go since
  2026-12-31: in 1.18.0 without a bump of its own, as a second merge from `claude/finer-brightness-steps`.
  [x] 0 plan · 1 calculation · [ ] 2 writing and reading · 3 the running service · 4 card, README, changelog ·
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
2. **[2026-12-31] Merge the redesign.** Your phone check, the phone E2E suite (DF-061) and the Carbon review (DF-062) are done, and
   nothing they found blocks it. Squash-merge the pull request from `claude/chart-labels-grant-button`, but do not tag: tag 1.18.0
   only once `claude/finer-brightness-steps`, which holds the fixes, is merged too. Check: `gh pr list --head
   claude/chart-labels-grant-button --state merged` prints a line once it is merged.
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
5. **[2026-12-29] Once 1.18.0 is on your phone, check the teal text in dark theme.**
   Teal text on dark dialogs has slightly less contrast, because the approved grey is lighter than the old one.
   The debug build draws blue instead of teal, so the phone check covered only the red. Look at a dialog with teal
   buttons; it is fine if you read them without effort. No command settles it, only your look (DF-046).
6. **[2026-12-30] Ask alanchan-io, who translated Traditional Chinese in #175, for its new strings.** They are
   the words on a rule card ("plugged in", "near …"), the guide's "Tip:" and "Warning:", the Dashboard's
   "unknown" and the questions before a reset; they show in English until then, which does not block a release.
   Item 1's command with `values-b+zh+Hant` in place of `values-b+zh+Hans` names them without its `| wc -l`, and
   prints 0 with it once they are in (11 on 2026-12-30).
7. **[2026-12-31] Decide whether three small fixes from the Carbon review go into the second merge.** They are: "Try root" in
   Setup freezes the app until root answers, for at most 15 seconds; the guide wrongly says applied settings are lost on a restart
   and the Quick Settings tile can pause; and one Simplified Chinese line about Night Light leaves out that Tideo must be allowed
   in Shizuku. Options: all three, only the texts, or none. Recommended: all three, as one unit before 1.18.0 is tagged. No
   command settles it, only your answer (DF-062).

## Decided non-items

Binding owner declines live in `docs/rebuild/DECIDED_NON_ITEMS.md` (moved there by the owner's
grant, DD-037), including the `docs/plans/REVIEW_TRIAGE_1.9.0.md` declines. Read it before
proposing work; changing it is legislation under PROTOCOLS' rule-review protocol.

## Changelog

Newest first; ledger rows are the durable detail.

- 2026-12-31 — **The Carbon review of the redesign's merge: 11 findings, none blocks it; three small fixes wait for the
  owner's answer (DF-062).**
- 2026-12-31 — **The phone E2E suite ran on 1.18.0-debug: 20 pass, 4 skip, 1 fail that is the phone's; two harness gaps are parked
  until before its next run (DF-061).**
- 2026-12-31 — **The redesign plan is finished and archived in `docs/history/` with its phone-check script and results; four
  findings stay parked (DF-060).**
- 2026-12-31 — **The four fixes from the redesign's phone check passed on the owner's phone, and the Menu card's
  icon is bronze in light theme (DF-059).**
- 2026-12-31 — **The owner's redesign phone check is in (`docs/history/DESIGN_TELLS_PHONE_CHECK_RESULTS.md`), and its findings are fixed here: the widget's Reset (DF-057), readable
  red, an untinted rule editor and a dashed night line (DF-058).**
- 2026-12-31 — **Finer steps Unit 1: the calculation and its rules, in `FinerBrightness` (DF-056). Nothing uses them yet.**
- 2026-12-31 — **The owner's go for finer brightness steps: in 1.18.0, as a second merge after the redesign. Small slider
  moves in the darkest levels stay unnoticed, as today, and the README will say so. The redesign's phone check has a script and a results form.**
- 2026-12-30 — **The Pixel reporter's test passed, so finer brightness steps have a plan: an opt-in switch that stays
  opt-in (owner, DF-054). Neon reviewed the first draft; the owner then chose the tested percentage call and no more reporter tests.**
- 2026-12-30 — **The widget shows Reset again at two rows and full width, from the owner's phone (DF-055).**
- 2026-12-30 — **Redesign Unit 9: the Tideo design system describes the shipped app and matches `design/m3_audit.md` §7, and
  notes on the canvas say where the app differs from the pictures and why.**
- 2026-12-23..30 — **Redesign Units 1 to 7 and 11 to 19 are built; the plan says what each did (DF-020…DF-026,
  DF-043…DF-046, DF-049…DF-053). Units 11 and 13 passed on the owner's phone.**
- 2026-12-14..30 — **Fast paths, Shizuku and root grants (DF-003…DF-017, DF-027…DF-034, DF-037…DF-039, DF-041, DF-042);
  Traditional Chinese by alanchan-io (#175) and the leaking test (DF-035, DF-036); no manual curve points (DF-040); the
  SDK 37 plan (DF-047); Gradle 8.14.9 (DF-048); AMH 18.0.1 and test tooling (DF-001, DF-002, DF-016…DF-019).**
- 2026-12-07..14 — **#170's proximity switch, 1.17.0 / vc35, then 1.17.1 / vc36 for Gradle's advisories; the
  licence-audit follow-ups; the phone E2E suite on ColorOS 17 (DE-072…DE-110).**
- 2026-11-15..12-06 — **AMH 15.1.0 → 18.0.0, the light refactor, `AGENTS.md` held to 30 rules, Brightness
  scale for #165, flash visibility for #161 (DE-042…DE-070).**
- 2026-06-23..11-14 — **v1.0.0 → 1.15.3 (D-096…DD-093, DE-001…DE-038).** 1.15.2's screen
  service-off Apply is still unverified on device.
