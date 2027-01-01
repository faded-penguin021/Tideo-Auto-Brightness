# Finer brightness steps

## Status

- **Approved.** The owner asked for this plan on 2026-12-30, after the Pixel reporter's test passed
  (AdvancedAutoBrightness issue 26), and gave the go for Units 1 to 5 on 2026-12-31.
- **Order: 1, 2, 3, 4, 5. Units 2, 3 and 4 run hands-off in the plan runner,** one fresh session each, with no further
  approval. Unit 5 is the owner's, so the runner ends there. "Running it" under Units says how.
- **Unit 1 is done (2026-12-31, DF-056):** the calculation and its rules, in `FinerBrightness`, and `exactBrightness` on the
  engine's output.
- **Unit 2 is done (2027-01-01, DF-065):** the call, the stored switch, maximum and outcome, and the fallback, inside
  `AndroidScreenBrightnessController`.
- **Unit 3 is done (2027-01-01, DF-066):** the cycle, fade and wake-up write use it through `BrightnessMove`; the
  override, calibration and panic use it directly. Nothing changes for users, since nothing can turn the switch on. Unit 4 is next, and needs to know:
  - `FinerBrightnessPrefs.enabled` is the switch, `status` what the card shows, and `AndroidBrightnessSlider.isAvailable`
    whether the card is shown. The prefs are read at the start of each cycle, so the card only has to store the switch.
  - For Live Debug's decimal: `BrightnessWriteResult.exactLevel` is the fraction asked for, null for a whole write, and
    `OverrideDiagnostic.settledExact` is the level the user left the slider at.
  - One addition to D6: the fade's band check also skips a whole setting that lags while the slider is where Tideo left it,
    and any reading while a wrong value's late sync is due (DF-066).
- **Unit 4 is done (2027-01-01, DF-067):** the Live Debug card with its status, the decimal in Brightness Writes, both README
  bullets, the changelog line, the guide, and `DEVICE_TEST_SCRIPT.md` steps 91 to 94. Unit 5 uses steps 91, 92 and 94.
- **Decided by the owner, 2026-12-30:** a separate toggle, opt-in, and it stays opt-in; the README gets a
  troubleshooting bullet; build on the call the reporter already tested, and ask the reporter for no more tests.
- **Decided by the owner, 2026-12-31:** D3 (the switch covers every write), D4 (falling back) and D10 as written; D6 without
  extra detection below level 3, which the README says; D9, in 1.18.0 as a second merge after the redesign.
- Gemini 4 Neon reviewed the first draft, which used a newer form of the call and a second test app. The owner asked for
  no second review, so what is new since then has been read by nobody else. "The review" lists it.
- Claims are marked **measured** (on a phone, or computed), **read** (Android's documentation
  or source, see Sources), **inferred**, or **assumed** (listed under Assumptions).
- **Levels are on Tideo's 0–255 scale.** A % is a position on Android's brightness slider, and a "point" is one
  percentage point of it.

## The short version

- **The problem.** Android's `screen_brightness` setting takes whole numbers. On the reporter's Pixel 8 Pro,
  going from 1 to 2 moves the slider from 0 % to 13.7 %. Nothing in between can be reached.
- **The fix.** Android 16 QPR2 (API 36.1) added a call that takes slider percentages, fractions included, and needs only
  the permission Tideo already has. The reporter's test reached all five in-between levels, and the last one held.
- **What users get.** One new switch in Live Debug, off by default, shown only on phones that have the call.
  With it on, Tideo uses tenths of a level at the dark end: the largest jump falls from 13.7 % to 4.3 %, and
  above level 2 every jump is below 1 %.
- **What does not change.** With the switch off, nothing. The Tasker calculations, the golden vectors, profiles
  and backups stay as they are either way.
- **The risk is not the call but what surrounds it:** Android's two-way sync between whole and fractional
  brightness (D3), turning a level into a percentage (D1), and noticing when the user moves the slider (D6).
- **What is given up without another test:** fast fades on a Pixel, and what the result looks like, are first seen
  after release. If Android loses a fraction, the user gets today's whole step.
- **The owner's OnePlus** has the call and refuses it, so it will show the switch. That lets the owner check the
  fallback on a real phone.

## Evidence

### The reporter's test (measured, Pixel 8 Pro, SDK 37.2, 2026-12-30)

| Asked for | Slider read back | Whole setting |
|---|---|---|
| setting 1, 2, 3 (today's method) | 0.00, 13.69, 19.36 % | 1, 2, 3 |
| 2.74 / 5.48 / 8.22 / 10.95 / 6.85 % (the new call) | the same five numbers | 1 / 1 / 1 / 2 / 1 |
| the last one, 3 s later | 6.85 % | |

It shows that an ordinary app with "modify system settings" can store fractions, and that Android keeps them.
**It does not show** a fast fade, delivery of the brightness event to an app, or what the eye sees: the read-back is the
stored level, not the light from the panel. It is one phone.

### How big a step is (computed, checked against the phone)

Android's slider follows the HLG curve over the range the panel currently allows (read). With DE-005's maximum of
0.63 for this Pixel, the formula gives 0.00, 13.69 and 19.36 % for settings 1 to 3, the reporter's three numbers.

| From → to | Pixel (maximum 0.63) | A panel with maximum 1 |
|---|---|---|
| 1 → 2 | 13.69 % | 10.87 % |
| 2 → 3 | 5.67 % | 4.50 % |
| 5 → 6 | 3.23 % | 2.57 % |
| 10 → 11 (Tideo's default minimum) | 2.22 % | 1.76 % |
| 15 → 16 | 1.67 % | 1.43 % |
| 25 → 26 | 0.86 % | 0.97 % |
| 60 → 61 | 0.32 % | 0.33 % |

In tenths, 1.0 → 1.1 is 4.33 %, 1.1 → 1.2 is 1.79 %, 1.4 → 1.5 is 1.02 %, 2.0 → 2.1 is 0.67 % and 10.0 → 10.1 is
0.23 % on the Pixel. To replay: `slider(v) = HLG((v − 1) / 254 / maximum)`, where `HLG(x)` is `0.5·√(12x)` up to
`12x = 1`, then `0.17883277·ln(12x − 0.28466892) + 0.55991073`.

### What Android does (read, `android16-qpr2-release` and `android17-qpr2-release`)

1. **The call.** `DisplayManager.setBrightness(int displayId, float value, int unit)` and `getBrightness(displayId,
   unit)`, both added in 36.1. Setting needs `WRITE_SETTINGS`; reading needs nothing.
2. **Two public units.** `PERCENTAGE` (36.1) is the slider position, relative to the panel's *current* minimum and
   maximum, which Android says may change with the surroundings. `RAW` (37.2) is the 0 to 1 scale underneath. In AOSP a
   whole setting `n` from 1 up is exactly `(n − 1) / 254` on that scale.
3. **Android syncs the whole setting and the fraction in both directions, asynchronously**
   (`BrightnessSynchronizer`). A fraction is rounded into `screen_brightness`; a whole number written there is
   turned into a fraction *a moment later*, overwriting whatever fraction was stored by then.
4. **A small slider move can leave the whole setting alone.** Going from 5.48 % to 8.22 % keeps it at 1, as the
   reporter's table shows, so today's observer on that setting gets nothing. The public event
   `EVENT_TYPE_DISPLAY_BRIGHTNESS` (36.1) reports such a change.
5. **Writing the same whole value again does nothing.** `SettingsState` returns early when the value, its writer and
   its default are unchanged, and no observer runs. With the setting at 1 and the fraction at 1.4, writing 1 may
   therefore leave 1.4 on the screen.
6. **The public call does not clear the caller's identity** before storing, while its privileged sibling does. An OEM that
   writes a setting from inside that path does it in the app's name. That fits the OnePlus refusal in
   DF-032, "Package android does not belong to" the caller (inferred). Other OEMs may refuse too.

### Phones known so far

| Phone | Result |
|---|---|
| Pixel 8 Pro, 37.2 | Works (measured) |
| OnePlus CPH2653, 37.0 | Throws `SecurityException` (DF-032). Earlier, on another build, `cmd display set-brightness` gave no error and dropped the screen to the minimum for every value (owner, issue 26, 2026-10-22) |
| Anything else | Unknown. A web search on 2026-12-30 found no report from Samsung, Xiaomi or others. That is no evidence either way |

The second OnePlus result is why no error is not proof of success (D4).

## Decisions

### D1. Which call: percentages, with the panel's maximum worked out

| Route | For | Against |
|---|---|---|
| **`PERCENTAGE`, 36.1 and later (chosen by the owner)** | Tested on the reporter's phone. Reaches more phones. The owner's phone can test the refusal. | A percentage depends on the panel's current maximum, which Tideo must work out. |
| `RAW`, 37.2 and later | No conversion. It was the first draft's choice. | Never tried on a phone, so it would need another test. Fewer phones. |
| Both | Exact where `RAW` exists. | Two paths for the same result. |
| `Settings.System.screen_brightness_float` | Would not need the new call. | Not a public setting, and `BrightnessSynchronizer` in both branches syncs through the display service, not through it. |
| Shizuku or root for the call | Would cover a phone that refuses apps. | The one phone known to refuse also refuses the shell (DF-032), so it gains nothing there. |
| A dark overlay, or Extra Dim, over level 1 or 2 | Any Android version. | A different feature: super dimming already uses Extra Dim, and even steps would need a calibration of its own. |

**Working out the maximum.** After an ordinary whole-number write, Tideo reads the percentage. From the level and the
percentage, the formula above gives the maximum. The reporter's setting 2 and setting 3 each give 0.6302, and either one
predicts the other's percentage to 0.01 (computed).

- It needs a level of 2 or more, because level 1 is 0 % on any maximum, and a reading below 100 %.
- It costs nothing visible: the first light cycle after switching on runs in whole steps as today, and the next one reads the result.
- The value is kept on the phone for this Android build, so later starts and wake-ups use fractions at once.
- D4 notices when it no longer fits.

**Parked: `RAW`.** Reopens if a report shows that the worked-out maximum gives wrong levels.

### D2. The toggle: its own, opt-in, on this phone only

Owner's decision, 2026-12-30: separate, opt-in, and it stays that way. The rest follows from precedent:

- It is a card in Live Debug, next to Brightness scale and Proximity sensor, which are also about one phone's hardware.
- It is stored on the device, like those two: not in profiles, not in backups. A restore onto another phone must not turn it on.
- The card is shown only if the phone has the call (looked up by name, since we compile against 36), and Brightness scale
  is on 0–255. The phone's own scale has no known place in the formula. The writer checks the scale too, so changing it
  later stops the fractions as well as hiding the card.
- It cannot be changed while the display calibration runs, like the Brightness scale card.
- **Not chosen:** the "Experimental fast paths" switch. It gates two other features and will become opt-out (DF-038).
- **Not chosen:** no switch, on wherever the check passes. One phone is too little evidence, and the owner decided.

### D3. While it is on, every write uses the new call; fractions only below level 25

The owner was first told that Tideo would use the new call at the low end only. Fact 3 argues against that. A fade from
30 to 1.4 would write whole numbers and then fractions within milliseconds, and Android's delayed sync of the last whole
number could overwrite the fraction. Tideo waits 5 to 30 ms between frames; the sync waits up to 200 ms for its echo.

- **One method per light cycle.** The switch and the method are read at the start of a cycle, not per frame. Tideo changes
  method only if its last write is at least 250 ms old; otherwise that cycle keeps the previous one.
- **Two deliberate exceptions:** panic (D7), and the display calibration. The calibration keeps writing whole numbers, after a
  250 ms wait, so its measurements mean what they mean today.
- **Below 25, targets are rounded to tenths; from 25 up, to whole numbers.** Level 25 is about 63 % of the slider on the
  Pixel. Around there a whole step drops below 1 % of the slider on both panels in the table, so fractions add nothing.
- **Why tenths.** Tasker's own task548 rounds to one decimal when dynamic scaling is on, so both cases give the
  same grid. Finer than that would mean changing a ported calculation for one jump, 1.0 → 1.1.
  **Parked:** reopens on a report that 1.0 → 1.1 is still visible with the switch on.
- Frames within a fade are not rounded, so a fade from 1 to 2 is smooth.
- Levels below 1 are sent as 0 %, and levels above the panel's maximum as 100 %.

### D4. The check: compare what was stored, and fall back by itself

**After every write,** Tideo reads the percentage back. This replaces today's read-back, so a frame should cost about the
same.

| Reading | What Tideo does |
|---|---|
| Within 0.1 point of the request | Carries on |
| Anything else, like the OnePlus dropping to the minimum | Writes once more. If that reading is wrong too, it falls back |
| The call throws | Falls back |

**At the start of the next cycle,** if nobody moved the slider since, Tideo compares the whole setting, which Android
rounds by itself, with the level it meant. This tests the worked-out maximum.

| Whole setting | What Tideo does |
|---|---|
| Within one level (for 100 %, of the maximum's own level: 161 on the Pixel) | Carries on |
| More than one level off | The maximum has changed. That cycle runs in whole steps and works it out again. If the next check is off too, it falls back |

- **Falling back** means today's whole numbers, and the card says so. If it happens because of a wrong reading, Tideo waits
  250 ms at the end of that cycle and writes the target again, because Android's delayed sync of the wrong value may have
  landed after the first whole write. It happens inside the cycle, so it cannot run beside a pause or a screen-off, and panic cancels it.
- **A refusal is remembered** for this Android build (`Build.FINGERPRINT`, as DC-057 does), until a system update or
  until the user switches off and on. **The other failures are remembered only until Tideo restarts,** since a hot panel,
  or a user moving the slider at that instant, could cause them.
- Tideo remembers what it asked for as well as what it read, so a level above the maximum does not start a new fade every cycle.
- **What it cannot see:** a maximum that shifts too little to move the whole setting. At level 10, a 10 % lower maximum
  makes the screen up to one level darker than meant. It also sees what Android stored, not the panel: a phone that stores
  fractions but shows whole steps gives today's behaviour, and the card would still say "working".
- **Not chosen:** a test run when the switch is turned on. It would darken the screen for seconds to learn what the
  first real writes show.
- **Not chosen:** a list of brands. DC-057 already settled on behaviour, not brand.

### D5. The calculation: one extra output, nothing changed

`BrightnessEngine.evaluate` already has the unrounded result just before `Math.round`. It gains a second output with that
value, clamped to the same minimum and maximum. The whole-number target stays and keeps feeding the dashboard, super
dimming, PWM mode and the debug texts. Golden vectors and reference tests stay byte-identical (rule 14).

- PWM mode raises the target to a whole level. That floor still wins, so with it on there are no fractions below it.
- Minimum brightness stays a whole number, 10 by default. Someone who wants the darkest range must lower it
  to 1, so the README bullet says so.
- **Not chosen:** turning the target into a fraction everywhere. It would touch about every consumer and many existing
  tests, to show a decimal hardly anyone needs.

### D6. Noticing the user's own change

This matters only with Override Detection on; it is off by default. Tideo looks when it does today, on a change of the whole
setting. After a write through the new call, a change is the user's when **both** hold:

- today's rule: more than one whole level away from the last write (DC-005);
- the slider reading is more than 1 point away from what was read back after that write.

- **Why both.** The whole setting can lag behind a fast fade, and a hot phone that lowers its maximum
  changes the slider reading without anyone touching it: at level 10, a 10 % lower maximum moves it by 2.2 points (computed).
  Neither does both at once.
- **What is missed (owner, 2026-12-31).** A move of one level or less, as today. In the darkest levels one level is up to
  14 % of the slider, so a small move there goes unnoticed. The README says so. **Parked:** listening to Android's brightness
  event and comparing slider readings below level 3, the earlier version of this decision, reopens on a user's report.
- Android's late sync (fact 3) rounds the last write to a whole number, so it is never more than one level away.
- **During a fade,** the existing band check with its two-level tolerance stays.
- The pause, the settle delay and the notification are unchanged. The training point and the diagnostics carry the
  decimal: the stored point already is a decimal number, but the steps before it are whole numbers today.

### D7. Panic, and leaving the fraction behind

**Panic writes twice:** 100 % first, ignoring any error, then 255 the way it does today. With only the second write, a
fraction written just before could still be on its way through Android's sync, which would then overwrite the 255. The old
write runs whatever happens, so panic never depends on the new call.

**Switching off writes nothing special.** Because of fact 5 the screen can stay at 1.4 until Tideo next needs a different
whole level. That is less than half a level off, and an extra write could hit a paused or stopped service.

### D8. What the user sees

- The card holds the switch, one line of explanation, and a status: nothing yet, working, "this phone refused, using whole
  steps", or "didn't work this time, using whole steps until Tideo restarts".
- Live Debug's Brightness Writes card shows the decimal. The dashboard keeps whole numbers.
- New English strings wait for both Chinese translations, as usual.

### D9. When to build it

The owner's decision, 2026-12-31: in 1.18.0, since the reporter has waited since October. **Two merges, one release:** the
redesign goes first, untagged, and this follows from `claude/finer-brightness-steps`, based on that branch. The SDK 37 plan
starts after the tag.

- **No version bump here.** The tree is already 1.18.0 / vc36, and `release-preflight.yml` compares with the last release tag
  (v1.17.0 / vc35), not with `main`. So this PR passes, as long as 1.18.0 is not tagged before it is merged.
- **After the redesign's squash merge,** merge `main` into this branch; a rebase would need a force push.

### D10. No more tests by the reporter

The owner's decision, 2026-12-30: the reporter has given enough. The feature ships once it works in tests with a fake phone and
the owner's OnePlus shows the fallback. The reporter hears about it when it is released, and trying it is up to them.

- **What this costs:** on the first phone where the feature really works, it runs for the first time after release.
- **Why that is acceptable:** it is off by default, the call itself is proven there, and each known failure ends in today's
  whole steps or in a slider move that is not noticed.
- **Not chosen:** a test build for the reporter, or a second small test app as in the first draft.

## README text

For Troubleshooting, landing with Unit 4 (final wording to match the card):

> - **Brightness jumps at the dark end.** Android's brightness setting only takes whole steps, and the lowest ones are
>   large: on a Pixel 8 Pro, going from 1 to 2 moves the slider by about 14 %. On Android 16 QPR2 or later, *Live Debug* →
>   *Finer brightness steps* lets Tideo use the levels in between. It is off by default. If you don't see it, your phone
>   doesn't offer this, or *Brightness scale* isn't on 0–255. Some phones, such as a OnePlus 13, refuse it: Tideo then keeps
>   using whole steps and says so there. For the darkest levels, also lower *Min brightness*.
> - **Tideo doesn't notice a small move of the brightness slider in the dark.** With *Use override detection* on, Tideo ignores
>   a change of one step of Android's setting, so that rounding doesn't pause it. In the darkest steps that is a
>   visible part of the slider, up to about 15 % on a Pixel 8 Pro, with or without *Finer brightness steps*. Move the slider
>   further and Tideo pauses as usual.

## Units

One at a time, each ending as RUNBOOK playbook 5 says: STATE line, green ladder, commit, `--guards-only`, push (in a runner
session the runner pushes). Units 1 to 3 change nothing for users, because nothing can turn the switch on before Unit 4.

### Running it

From the main checkout, on `claude/finer-brightness-steps` with a clean tree. A worktree has no `.orch/neon.sh`, and the runner
refuses to start without a reviewer.

```bash
bash ~/.claude/plan-runner/bin/plan-runner.sh --dry-run docs/plans/FINER_BRIGHTNESS_STEPS.md
bash ~/.claude/plan-runner/bin/plan-runner.sh --approve 2 docs/plans/FINER_BRIGHTNESS_STEPS.md
```

`--approve 2` is only the runner's confirmation of the first unit it starts. For each session it starts:

- **The commit that finishes a unit** ticks its box below and adds a Status bullet that names it, as Unit 1's does:
  "**Unit 2 is done (date, DF-NNN):** what it built, and what the next unit needs to know."
- **The runner stops at certain words in that bullet:** parked, blocked, unreviewed, owner queue, "waits for the owner", "needs
  the owner". Use them only if the unit really cannot finish.
- **Do not split a unit.** If it does not fit in one session, commit what is coherent, leave the box open and write the
  handoff note; the next session continues it.
- **Comment budgets are full in all three modules** (2026-12-31), so a new comment line costs an old one. Unit 3's
  `BrightnessPipelineController.kt` is also at its line limit.

### The list

- [x] **1 — Calculation and rules (`:domain`).**

As pure functions: the extra output (D5), also on the early return for a manual
level; the grid (D3); level to percentage and back; the maximum from a level and a percentage (D1); D4's two tables; D6's rule.
- Acceptance: new tests cover the reporter's table (each whole setting predicts the others to 0.01), the step table,
  levels below 1 and above the maximum, every row of D4, both halves of D6, both OnePlus failures, a maximum that drops by 10 %, and a
  late sync. `git diff` shows no change to a golden file, a reference or an existing test.

- [x] **2 — Writing and reading (`:platform`).**

The call, the stored switch, maximum and refusal, the choice of method inside
`AndroidScreenBrightnessController`, and a separate whole-number write for panic and calibration. A stored maximum
outside 0 to 1 counts as none. The
write result gains the exact level as an extra field with a default, so existing tests compile unchanged.
- Acceptance: with the switch off, existing tests pass and the new call is never made. A fake phone that works, refuses, silently drops
  to the minimum, changes its maximum, and syncs late gives D4's outcome each time. With the device scale chosen, no fraction is
  written. Glue review.

- [x] **3 — The running service (`:app`).**

Every place that treats the level as a whole number today: the cycle's starting level and its "did
anything change" test, the fade, the write without animation, the initial brightness on wake, the settled level of an override,
its training point and its diagnostics. Also D3's choice per cycle, D4's second check, D7 and the calibration.
`BrightnessPipelineController.kt` is at its limit of 315 lines, which a test enforces, so new code goes in its own file.
- Acceptance: tests for a fade from 30 to 1.4 with no whole-number write in it; 1.4 to 1.1 actually written; 200 under a maximum of 161 not
  written again each cycle; the first cycle in whole steps and the second in fractions; a slider move from 1.4 to 4 that
  pauses; a move from 1.4 to 2, a late sync, a whole setting lagging after a fast fade to 25, and a maximum that drops by 10 % at level 10, that do not; the switch
  changed mid-fade; waking at 1.4 without a dip; panic mid-fade with a call that throws. Glue review.

- [x] **4 — The card, README and changelog.**

The card and its strings, both README bullets, the Live Debug decimal,
`codemap/features.toml`, new steps in `DEVICE_TEST_SCRIPT.md` with their `e2e/scenarios.toml` rows (then run
`e2e/run.sh tests/unit`, which the ladder does not), a line in the F-Droid
changelog of vc36 (it has 492 of its 500 bytes, so another line gets shorter), the `MATH_EXPLAINED.md` check (DE-039), and the new strings added to the two translation items in the Owner queue.
- Acceptance: full ladder green, and the card rendered in both themes as off, on and untried, working, refused, failed for now, and disabled during
  calibration, then looked at beside its neighbours.

- [ ] **5 — Owner: the OnePlus check, then the close-out.**

The runner stops here. The owner does the phone check, and an ordinary session does the rest with the runner stopped. It
passes when all of these are a yes:
- the card is there; switching it on shows "this phone refused" after the light changes, with no flicker or dark screen;
- brightness, override and panic then work as before;
- switching off and on tries once more and refuses again.

Then: one ledger row that says what was never seen on a phone, a STATE line, this file deleted. A line for the reporter is drafted for
the owner to post once the release is out. Their answer, if any, is handled as an ordinary report.

## Risks

| Risk | What limits it |
|---|---|
| A fast fade on a real phone loses its last fraction | One method per cycle (D3). What is left is today's whole step |
| The worked-out maximum is wrong or changes | D4's second check, and working it out again |
| A phone accepts the call and does something else | Read-back and fallback (D4) |
| Tideo pauses for its own change | Both conditions (D6), and today's settle window |
| More distinct writes at the dark end cost battery | Android saves each stored level. Today a fade from 1 to 2 stores one; then it would be one per frame, 50 at most by default. The dead band still decides when a fade starts. Not measured |
| Nobody has seen the result before release | Opt-in for good, and the fallback |

## Assumptions

| Assumed | Tested by |
|---|---|
| Twenty or more fractional writes, 5 to 30 ms apart, end on the last one | Nothing before release |
| Level 1 is 0 % on phones that accept the call. It is 8.6 % on the OnePlus, which refuses (DF-032) | D4's second check, on each phone: a phone where it is not falls back |
| Finer steps look better, not only read better | Users, after release |

## Findings

None yet. Entries follow PROTOCOLS → Session discipline 5.

## The review

Gemini 4 Neon, effort medium, 2026-12-30, on the **first draft**, with excerpts of the Android source. It read the code
but ran nothing. The repository claims below were checked before they were accepted.

**Not reviewed by anyone else,** at the owner's request: working out the maximum (D1), the second table in D4,
the calibration exception in D3, and shipping without a Pixel test (D10).

| Finding on the first draft | What became of it |
|---|---|
| Level 0 would send an invalid value and look like a refusal | Accepted, D3 |
| Cycle, wake and override code compare whole numbers, so 1.4 → 1.1 would never be written | Accepted, Unit 3 lists each place |
| A level above the panel's maximum could restart the fade every cycle | Accepted, D4 |
| One odd reading would have turned the feature off until a system update | Accepted: a second try, and only refusals are remembered that long |
| "A rounded copy of our write is ours" would ignore a drag from 1.4 to 1 for good | Gone with the simpler D6: a move that small is missed anyway |
| A lagging whole setting after a fast fade could cause a false pause | Accepted, D6 |
| Changing the switch mid-fade mixes the two methods | Accepted, D3 |
| Changing Brightness scale would hide the card but keep the fractions | Accepted, D2 and Unit 2 |
| The special write when switching off is needless | Accepted, removed |
| The second write after a fallback is needless, since repeating a value does nothing | Rejected in part: the case it covers is Android having changed the value in between. It now runs inside the cycle |
| Panic's extra write is needless, since 255 always differs from a low level | Rejected: a delayed sync of the last fraction could still overwrite the 255. D7 says so |
| The controller file is at its 315-line limit; `MATH_EXPLAINED.md`, translations, the calibration lock and the main-display filter were missing | Accepted |
| Old markers survive a screen-off, so a user's move to exactly the same level could be missed | Not changed: the same is true today, and the screen already shows that level |
| The last unit was not a yes-or-no check; scales were mixed | Accepted |
| Findings about `RAW` readings and the second test app | No longer apply |

## Sources

- The reporter's results and the earlier OnePlus commands: <https://github.com/faded-penguin021/AdvancedAutoBrightness/issues/26>
- API reference: <https://developer.android.com/reference/android/hardware/display/DisplayManager>, and the 36.1 difference
  report: <https://developer.android.com/sdk/api_diff/36.1/changes/android.hardware.display.DisplayManager>
- Android source, branches `android16-qpr2-release` and `android17-qpr2-release` of
  <https://android.googlesource.com/platform/frameworks/base/>: `DisplayManagerService.java` (`setBrightnessByUnit`,
  `getBrightnessByUnit`), `BrightnessSynchronizer.java`, `BrightnessUtils.java`,
  `DisplayBrightnessController.java` (17 only), `SettingsState.java` (`Setting.update`, 17 only)
- Ledger: DE-005 and DE-006 (this Pixel's range and steps), DC-005 (drift tolerance), DC-057 (check by behaviour), DE-065
  (Brightness scale), DF-032 (the OnePlus refusal), DF-033 (the event), DF-038 (the other switch), DF-054 (the test's result)
