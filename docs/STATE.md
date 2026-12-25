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

The tree declares 1.17.1 / vc36; whether that is already tagged, so that the next code unit owes
a bump, is the session banner's call. Never bump twice in one train. The app ships English, Simplified
and Traditional Chinese. Tideo reads and writes the brightness setting as 0–255 by default (DE-023);
where the device config's maximum is not 255, Live Debug → Brightness scale lets the user pick it,
device-local (DE-065). **This tree's debug build is the brightness test app**, package suffix `.probe`,
not the usual debug app (DF-032; Owner queue item 2). The light-stall findings H1/H2 are
DD-003/DD-002, no round script is alive (RUNBOOK §6, DB-010), the force-stop investigation stays
closed (DB-051…DB-060), and Scorecard.dev is a run-once local input.

## Active work

Every unit below runs on the owner's go-ahead.

- **Faster Shizuku paths and Android 17 display APIs** — `docs/plans/PRIVILEGED_FAST_PATHS.md`.
  Its new paths are an experimental opt-in in Live Debug, off by default (DF-003…DF-005).
  [x] 0–5, 4b, 10, 11 · [ ] 7 and 9 deferred until direct sun (owner, DF-028) ·
  [ ] 13 close-out, after 7 and 9 · 12 parked, ColorOS refuses the setter (DF-032) ·
  6 and 8 dropped (DF-013, DF-006).
  Findings: 0.
- **Minor redesign: remove the AI design tells, keep the good design** —
  `docs/plans/DESIGN_TELLS_REDESIGN.md`; Unit 1 is the owner's Neon `-e high` review of every decision.
  [x] 0 plan · [ ] 1 Neon review, next · [x] 11 (DF-021) · [x] 13 (DF-022) ·
  [ ] 15 Apply bar done (DF-023), the reset confirmations wait on D14 ·
  [ ] 2–10, 12, 14, 16, and 17, new README and F-Droid screenshots.
  Findings: 20 (8 fixed, 10 proposed, 2 parked).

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
   then.** #143 lists them, except the 24 newest: Live Debug's Shizuku helper and experimental cards, the
   one-tap Shizuku grants, the battery card's description and the live HDR help. Paste the replies into
   `values-b+zh+Hans/strings.xml`; this does not block a release (owner, 2026-10-08). Settles it:
   `comm -23 <(grep -v 'translatable="false"' app/src/main/res/values/strings.xml | grep -o 'name="[^"]*"' |
   sort) <(grep -o 'name="[^"]*"' app/src/main/res/values-b+zh+Hans/strings.xml | sort) | wc -l`
   prints 0 (134 on 2026-12-25).
2. **[2026-12-25] Wait for the Pixel reporter's test result, and keep the test app out of `main` (issue 26).**
   You posted the brightness test app there. Its commits `e4383eb` and `1b7c016` are on
   `claude/brightness-probe` below newer work, so undo both before that branch is merged. Settles it:
   `gh issue view 26 -R faded-penguin021/AdvancedAutoBrightness --comments` shows a report with a
   "RESULT:" line; "works" means finer brightness steps can be designed (DF-032).

## Decided non-items

Binding owner declines live in `docs/rebuild/DECIDED_NON_ITEMS.md` (moved there by the owner's
grant, DD-037), including the `docs/plans/REVIEW_TRIAGE_1.9.0.md` declines. Read it before
proposing work; changing it is legislation under PROTOCOLS' rule-review protocol.

## Changelog

Newest first; ledger rows are the durable detail.

- 2026-12-25 — **The leaking Robolectric test is found and fixed (DF-034); the redesign plan covers
  Traditional Chinese and gains Unit 17, new screenshots (owner); this file compressed (DF-035).**
- 2026-12-25 — **Traditional Chinese added by alanchan-io, AI-assisted and reviewed by them (#175).**
- 2026-12-15..25 — **Fast-paths plan: Units 1–5, 4b, 10 and 11 done, 6 and 8 dropped, 12 parked
  (DF-003…DF-013, DF-015, DF-017, DF-027…DF-032).**
- 2026-12-23 — **Redesign Units 11, 13 and half of 15, after a render audit; UI changes are now
  rendered and looked at (DF-020…DF-026). Maestro not adopted (DF-019).**
- 2026-12-14..22 — **AMH 18.0.1 (DF-001, DF-002); PROTOCOLS read by section (DF-016); the shipped
  suite runs beside Gradle (DF-018); #170 confirmed by its reporter (DF-014).**
- 2026-12-07..14 — **1.17.0, then 1.17.1 / vc36: #170's proximity switch, licence-audit follow-ups,
  the phone E2E suite on ColorOS 17 (DE-072…DE-111).**
- 2026-11-15..12-06 — **AMH 17.0.0 and 18.0.0, the light refactor, flash visibility for #161 and
  brightness scale for #165 (DE-042…DE-070).**
- 2026-06-23..11-14 — **v1.0.0 → 1.15.3 (D-096…DD-093, DE-001…DE-038).** 1.15.2's screen
  service-off Apply is still unverified on device.
