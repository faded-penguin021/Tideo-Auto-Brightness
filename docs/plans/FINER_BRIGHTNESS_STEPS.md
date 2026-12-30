# Finer brightness steps

## Status

- **Reviewed draft for the owner, no unit has run.** The owner asked for this plan on 2026-12-30, after the Pixel
  reporter's test passed (AdvancedAutoBrightness issue 26). Building it needs the owner's go-ahead.
- **Decided by the owner, 2026-12-30:** a separate toggle, opt-in, and it stays opt-in; the README gets a
  troubleshooting bullet; Neon reviews this plan before it is committed.
- **Decided here, open to the owner:** D1 to D10 below. Two of them change what the owner was told in the
  session before the Android source had been read: D1 (which call) and D3 (where it applies).
- Gemini 4 Neon reviewed it the same day; "The review" says what became of each finding.
- Claims are marked **measured** (on a phone, or computed), **read** (Android's documentation
  or source, see Sources), **inferred**, or **assumed** (listed under Assumptions, with the unit that tests it).
- **Levels are on Tideo's 0–255 scale** unless a number says `RAW` (Android's 0 to 1 scale) or % (the slider).

## The short version

- **The problem.** Android's `screen_brightness` setting takes whole numbers. On the reporter's Pixel 8 Pro,
  going from 1 to 2 moves the slider from 0 % to 13.7 %. Nothing in between can be reached.
- **The fix.** Newer Android versions have a call that takes fractions and needs only the permission Tideo already
  has. The reporter's test reached all five in-between levels, and the last one held.
- **What users get.** One new switch in Live Debug, off by default, shown only on phones that have the call.
  With it on, Tideo uses tenths of a level at the dark end: the largest jump falls from 13.7 % to 4.3 %, and
  above level 2 every jump is below 1 %.
- **What does not change.** With the switch off, nothing. The Tasker calculations, the golden vectors, profiles
  and backups stay as they are either way.
- **The risk is not the call but what surrounds it:** Android's two-way sync between whole and fractional
  brightness, and noticing when the user moves the slider. Both shaped the design (D3, D6).
- **Who can use it at first.** Phones on Android 17 QPR2 (API 37.2) or later. The call itself came with API 36.1, but
  only in slider percentages; 37.2 added the scale Tideo needs (D1). The owner's OnePlus reports 37.0, so it will
  not show the switch.

## Evidence

### The reporter's test (measured, Pixel 8 Pro, SDK 37.2, 2026-12-30)

| Asked for | Slider read back | Whole setting |
|---|---|---|
| setting 1, 2, 3 (today's method) | 0.00, 13.69, 19.36 % | 1, 2, 3 |
| 2.74 / 5.48 / 8.22 / 10.95 / 6.85 % (the new call) | the same five numbers | 1 / 1 / 1 / 2 / 1 |
| the last one, 3 s later | 6.85 % | |

It shows that an ordinary app with "modify system settings" can store fractions, and that Android keeps them.
**It does not show** the `RAW` unit (D1), a fast fade, delivery of the brightness event to an app, or what the
eye sees: the read-back is the stored level, not the light from the panel. It is one phone.

### How big a step is (computed, checked against the phone)

Android's slider follows the HLG curve over the range the panel currently allows (read). With DE-005's ceiling of
0.63 `RAW` for this Pixel, the formula gives 0.00, 13.69 and 19.36 % for settings 1 to 3, the reporter's three numbers.

| From → to | Pixel (ceiling 0.63) | A panel with no ceiling |
|---|---|---|
| 1 → 2 | 13.69 % | 10.87 % |
| 2 → 3 | 5.67 % | 4.50 % |
| 5 → 6 | 3.23 % | 2.57 % |
| 10 → 11 (Tideo's default minimum) | 2.22 % | 1.76 % |
| 15 → 16 | 1.67 % | 1.43 % |
| 25 → 26 | 0.86 % | 0.97 % |
| 60 → 61 | 0.32 % | 0.33 % |

In tenths, 1.0 → 1.1 is 4.33 %, 1.1 → 1.2 is 1.79 %, 1.4 → 1.5 is 1.02 %, 2.0 → 2.1 is 0.67 % and 10.0 → 10.1 is
0.23 % on the Pixel. To replay: `slider(v) = HLG((v − 1) / 254 / ceiling)`, where `HLG(x)` is `0.5·√(12x)` up to
`12x = 1`, then `0.17883277·ln(12x − 0.28466892) + 0.55991073`.

### What Android does (read, `android16-qpr2-release` and `android17-qpr2-release`)

1. **The call.** `DisplayManager.setBrightness(int displayId, float value, int unit)` and `getBrightness(displayId,
   unit)`, both added in 36.1. Setting needs `WRITE_SETTINGS`; reading needs nothing.
2. **Two public units.** `PERCENTAGE` (36.1) is the slider position, relative to the panel's *current* minimum and
   maximum, which Android says may change with the surroundings. `RAW` (37.2) is the 0 to 1 scale underneath.
   In AOSP a whole setting `n` from 1 up is exactly `(n − 1) / 254` on it. In the source, reading `RAW` also depends on an
   internal feature flag, so the documentation alone does not prove that a 37.2 phone answers.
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
| Pixel 8 Pro, 37.2 | `PERCENTAGE` works (measured) |
| OnePlus CPH2653, 37.0 | `PERCENTAGE` throws `SecurityException` (DF-032). Earlier, on another build, `cmd display set-brightness` gave no error and dropped the screen to the minimum for every value (owner, issue 26, 2026-10-22) |
| Anything else | Unknown. A web search on 2026-12-30 found no report from Samsung, Xiaomi or others. That is no evidence either way |

The second OnePlus result is why no error is not proof of success (D4).

## Decisions

### D1. Which call: `RAW` only

| Route | For | Against |
|---|---|---|
| **`RAW`, 37.2 and later (chosen)** | Same scale as today's whole numbers, so level 2 stays level 2. No conversion that depends on the surroundings. | Fewer phones at first. The Pixel test used the other unit, so Unit 1 must test this one. |
| `PERCENTAGE`, 36.1 and later | Tested on the Pixel. Reaches phones on 36.1 to 37.1. | To hit level 1.4, Tideo must know the panel's current range. We found no public call that gives it, so it would have to be derived from readings and followed as it moves. |
| Both | Widest reach. | Two paths and a range tracker, for phones nobody has asked about. |
| `Settings.System.screen_brightness_float` | Would not need the new call. | Not a public setting, and `BrightnessSynchronizer` in both branches syncs through the display service, not through it. |
| Shizuku or root for the call | Would cover a phone that refuses apps. | The one phone known to refuse also refuses the shell (DF-032), so it gains nothing there. |
| A dark overlay, or Extra Dim, over level 1 or 2 | Any Android version. | A different feature: super dimming already uses Extra Dim, and even steps would need a calibration of its own. |

**Parked: `PERCENTAGE`.** Reopens when a user on 36.1 to 37.1 asks for finer steps.
**If `RAW` fails on the Pixel in Unit 1,** stop: building the `PERCENTAGE` route instead is the owner's choice.

### D2. The toggle: its own, opt-in, on this phone only

Owner's decision, 2026-12-30: separate, opt-in, and it stays that way. The rest follows from precedent:

- It is a card in Live Debug, next to Brightness scale and Proximity sensor, which are also about one phone's hardware.
- It is stored on the device, like those two: not in profiles, not in backups. A restore onto another phone must not turn it on.
- The card is shown only if the phone has the call and the unit (looked up by name, since we compile
  against 36), and Brightness scale is on 0–255. The phone's own scale has no known mapping to `RAW`. The writer
  checks the scale too, so changing it later stops the fractions as well as hiding the card.
- It cannot be changed while the display calibration runs, like the Brightness scale card.
- **Not chosen:** the "Experimental fast paths" switch. It gates two other features and will become opt-out (DF-038).
- **Not chosen:** no switch, on wherever the check passes. One phone is too little evidence, and the owner decided.

### D3. While it is on, every write uses the new call; fractions only below level 25

The owner was told that Tideo would use the new call at the low end only. Fact 3 argues against that. A fade from 30 to
1.4 would write whole numbers and then fractions within milliseconds, and Android's delayed sync of the last whole
number could overwrite the fraction. Tideo waits 5 to 30 ms between frames; the sync waits up to 200 ms for its echo.

- **One method at a time.** The choice sits inside `AndroidScreenBrightnessController`, so fades, wake, resume and
  calibration cannot mix the two by accident. Panic is the one deliberate exception (D7).
- **The switch is read at the start of a light cycle,** not per frame, so changing it during a fade counts from the
  next cycle.
- **Below 25, targets are rounded to tenths; from 25 up, to whole numbers.** Level 25 is about 63 % of the slider on the
  Pixel. Around there a whole step drops below 1 % of the slider on both panels in the table, so fractions add nothing.
- **Why tenths.** Tasker's own task548 rounds to one decimal when dynamic scaling is on, so both cases give the
  same grid. Finer than that would mean changing a ported calculation for one jump, 1.0 → 1.1.
  **Parked:** reopens on a report that 1.0 → 1.1 is still visible with the switch on.
- Frames within a fade are not rounded, so a fade from 1 to 2 is smooth.
- Levels below 1 are sent as level 1, the bottom of `RAW`. Tideo allows a minimum of 0, and a negative value would be
  refused.

### D4. The check: compare what was stored, and fall back by itself

After each write, Tideo reads the exact level back at once. This replaces today's read-back, so a frame should cost
about the same.

| Reading | Meaning | What Tideo does |
|---|---|---|
| Equal to the request, within 0.03 of a level (`RAW` 0.0001, Android's own tolerance) | Works | Carries on |
| Lower than the request, but at least level 77 (`RAW` 0.3) | The panel's ceiling, such as 200 read back as 161 on the Pixel | Carries on. It remembers both numbers, so the next cycle does not see a difference and fade again |
| Higher than the request, or lower than both the request and level 77 | Something else, like the OnePlus dropping to the minimum | Writes once more. If the second reading is wrong too, it falls back |
| The call throws | Refused | Falls back |

- **Falling back** means today's whole numbers from the next frame on, and the card says so. At the end of that cycle
  Tideo waits 250 ms and writes the target again, because Android's delayed sync of the wrong value may have landed
  after the first whole write. It happens inside the cycle, so it cannot run beside a pause or a screen-off, and panic
  cancels it.
- **A refusal is remembered** for this Android build (`Build.FINGERPRINT`, as DC-057 does), until a system update or
  until the user switches off and on. **Wrong readings are remembered only until Tideo restarts,** since a hot panel,
  or a user moving the slider at that instant, could cause them.
- **Level 77 is assumed, not measured.** The only manual ceiling on record is 161 (`RAW` 0.63, DE-005). A panel that
  lowers its ceiling below 77 when hot would get whole steps until the restart, which is today's behaviour.
- **Not chosen:** a test run when the switch is turned on. It would darken the screen for seconds to learn what the
  first real write shows.
- **Not chosen:** a list of brands. DC-057 already settled on behaviour, not brand.
- **Limit:** the check sees what Android stored, not the panel. If a phone stores fractions but shows whole steps, the
  user gets today's behaviour, and the card would still say "working".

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

This matters only with Override Detection on; it is off by default. Two signals can say "something changed": today's
observer on the whole setting, and Android's brightness event for the main display. Without the event, a user who moves
the slider from 5 % to 8 % would be ignored (fact 4). A signal only makes Tideo look. What it then compares is the exact
level, against its own last read-back.

- **Last write below level 25:** both signals count, and a difference of more than 0.05 of a level is the user's.
- **Last write at 25 or higher:** only today's signal counts, and the change must show in the whole setting (today's
  rule, DC-005) *and* in the exact level, by more than one level each. The whole setting can lag behind a fast fade,
  and on its own that would look like the user.
- **One exception, for one second after a write:** a reading that is exactly that write rounded to a whole number is
  Android's sync arriving late (fact 3). After that second it is the user's. Without the time limit, someone who drags from 1.4
  down to 1 would be ignored for good. It stays even if Unit 1 sees no late sync, because one phone cannot show that it
  never happens; the cost of being wrong is one missed drag within that second.
- **During a fade,** the existing band check with its two-level tolerance stays. So a small nudge *during* a fade
  at the dark end is still missed, as today. **Parked:** reopens on a report of it.
- The pause, the settle delay and the notification are unchanged. The training point and the diagnostics carry the
  decimal: the stored point already is a decimal number, but the steps before it are whole numbers today.
- **Not chosen:** polling. The event exists wherever `RAW` does.

### D7. Panic, and leaving the fraction behind

**Panic writes twice:** `RAW` at full brightness first, ignoring any error, then 255 the way it does today. With only the
second write, a fraction written just before could still be on its way through Android's sync, which would then overwrite
the 255. The old write runs whatever happens, so panic never depends on the new call.

**Switching off writes nothing special.** Because of fact 5 the screen can stay at 1.4 until Tideo next needs a different
whole level. That is less than half a level off, and an extra write could hit a paused or stopped service.

### D8. What the user sees

- The card holds the switch, one line of explanation, and a status: nothing yet, working, or "this phone refused, using
  whole steps".
- Live Debug's Brightness Writes card shows the decimal. The dashboard keeps whole numbers.
- New English strings wait for both Chinese translations, as usual.

### D9. When to build it

After the redesign is merged and tagged, so 1.18.0 does not grow, and **before** the SDK 37 plan: this work does not need
it, and a tester is waiting now. The alternative, after SDK 37, gains little: that plan compiles against 37.0, which lacks
`RAW`, so the lookup by name stays either way. Its Android 17 emulator might test parts of this, if one with 37.2
exists (not checked). It is a new feature, so a minor version bump.

### D10. Two rounds with the reporter, not one

A small test app first, then a real Tideo build. **Not chosen:** only the Tideo build. That costs the reporter one round
less, but if `RAW` or the event does not work there, three units of code were built on it.

## README text

For Troubleshooting, landing with Unit 5 (final wording to match the card):

> - **Brightness jumps at the dark end.** Android's brightness setting only takes whole steps, and the lowest ones are
>   large: on a Pixel 8 Pro, going from 1 to 2 moves the slider by about 14 %. On Android 17 QPR2 or later, *Live Debug* →
>   *Finer brightness steps* lets Tideo use the levels in between. It is off by default. If you don't see it, your phone
>   doesn't offer this, or *Brightness scale* isn't on 0–255. If your phone refuses it, Tideo returns to whole steps by
>   itself and says so there. For the darkest levels, also lower *Minimum brightness*.

## Units

One at a time, each ending as RUNBOOK playbook 5 says: STATE line, green ladder, commit, `--guards-only`, push. At most
two code units per session. Units 2 to 4 change nothing for users, because nothing can turn the switch on before Unit 5.

**1. Second test app (gate; debug-only, never merged).** Extend the `claude/brightness-probe` branch, which is no longer
on GitHub and exists only on the owner's laptop. It tests:
- (a) five `RAW` levels between settings 1 and 2, held;
- (b) twenty fractional frames 5 ms apart, ending on 1.4, which must hold for 3 s;
- (c) a whole number followed at once by a fraction, to see D3's race;
- (d) 1.4, then whole 1, to see fact 5;
- (e) "move the slider a little": was the event received, and did the whole setting change;
- (f) level 200, above the Pixel's ceiling: what `RAW` and the whole setting read afterwards.

Acceptance: the probe's JVM tests pass, and the reporter's report shows (a), (b) and (e) working, and (f) reading between 77 and 200.
(c) and (d) are information; the design holds with either answer. If (a), (b) or (f) fails, stop (D1, D4). If only (e) fails, stop too: the
owner chooses between shipping without small-move detection and dropping the plan.

**2. Calculation and rules (`:domain`).** As pure functions: the extra output (D5), also on the early return for a manual
level; the grid (D3); level to `RAW` and back, with levels below 1; D4's table; D6's "is it the user" rule.
- Acceptance: new tests cover every row of D4's table, both OnePlus failures, a late sync inside and after the second, and the
  step table above. `git diff` shows no change to a golden file, a reference or an existing test.

**3. Writing and reading (`:platform`).** The call, the stored switch and refusal, the choice inside the controller, a
separate whole-number write for panic, and the event beside the observer. The write result gains the exact level
as an extra field with a default, so existing tests compile unchanged.
- Acceptance: with the switch off, existing tests pass and the new call is never made. A fake phone that works, refuses, silently drops
  to the minimum, has a ceiling, and syncs late gives D4's outcome each time. With the device scale chosen, no fraction is
  written. Glue review.

**4. The running service (`:app`).** Every place that treats the level as a whole number today: the cycle's starting level and its "did
anything change" test, the fade, the write without animation, the initial brightness on wake, the settled level of an override,
its training point and its diagnostics. Also D7, the second write after a fallback, and calibration's levels above the ceiling.
`BrightnessPipelineController.kt` is at its limit of 315 lines, which a test enforces, so new code goes in its own file.
- Acceptance: tests for a fade from 30 to 1.4 with no whole-number write in it; 1.4 to 1.1 actually written; 200 under a ceiling of 161 not
  written again each cycle; a slider move from 1.2 to 1.5, and one from 1.4 to 1 after the second, that pause; a late sync, and
  a whole setting lagging after a fast fade to 25, that do not; the switch changed mid-fade; waking at 1.4 without a dip; panic mid-fade with a call
  that throws. Glue review.

**5. The card, README and version.** The card and its strings, the README bullet, the Live Debug decimal,
`codemap/features.toml`, new steps in `DEVICE_TEST_SCRIPT.md` with their `e2e/scenarios.toml` rows, the version bump with its
F-Droid changelog and `MATH_EXPLAINED.md` check (DE-039), and the new strings added to the two translation items in the Owner queue.
- Acceptance: full ladder green, and the card rendered in both themes as off, on and untried, working, refused, and disabled during calibration, then looked
  at beside its neighbours.

**6. Phones and close-out.** The reporter gets a debug build, since they handle test builds and reports. It passes when all of these are a yes:
- with minimum brightness 1 and the switch on, the jump between 1 and 2 is gone;
- a slow dimming in the evening shows no visible steps;
- with Override Detection on, a small slider move at the dark end pauses Tideo;
- a full evening of normal use gives no pause they did not cause;
- on the owner's OnePlus there is no card, and brightness, override and panic work as before.

Then: one ledger row, a STATE line, this file deleted.

## Risks

| Risk | What limits it |
|---|---|
| Android's sync overwrites a fraction | One method at a time (D3); Unit 1 (b) and (c) |
| A phone accepts the call and does something else | Read-back and fallback (D4) |
| Tideo pauses for its own change | The exact comparison and the one-second exception (D6), and today's settle window |
| A phone is left at a wrong level after the fallback | The second write after 250 ms (D4) |
| More distinct writes at the dark end cost battery | Android saves each stored level. Today a fade from 1 to 2 stores one; then it would be one per frame, 50 at most by default. The dead band still decides when a fade starts. The evening in Unit 6 is the only check, and a coarse one |
| One tester | Opt-in for good, a fallback, and the owner's phone as the "unchanged" check |

## Assumptions

| Assumed | Tested by |
|---|---|
| `RAW` works for an ordinary app on a 37.2 Pixel, reading included (fact 2) | Unit 1 (a) |
| A ceiling shows as a lower reading, never below level 77 | Unit 1 (f), for this Pixel when cool |
| An app with a foreground service receives the brightness event. DF-033 did not show it | Unit 1 (e) with the app open; Unit 6 with Tideo in the background |
| The Pixel's build behaves like the public source | Unit 1 (b) to (d) |
| Finer steps look better, not only read better | Unit 6 |

## Findings

None yet. Entries follow PROTOCOLS → Session discipline 5.

## The review

Gemini 4 Neon, effort medium, 2026-12-30, on the first draft with excerpts of the Android source. It read the code
but ran nothing. The repository claims below were checked before they were accepted. The revised plan was not reviewed again.

| Finding | What became of it |
|---|---|
| Level 0 would send a negative value and look like a refusal | Accepted, D3 |
| Cycle, wake and override code compare whole numbers, so 1.4 → 1.1 would never be written | Accepted, Unit 4 lists each place |
| A reading at the panel's ceiling was neither a pass nor a failure, and could restart the fade every cycle | Accepted, D4's table and Unit 1 (f) |
| The 0.377 behind the 0.3 limit was an Adaptive Brightness cap, not a manual one | Accepted, the limit is now marked as assumed |
| One odd reading would have turned the feature off until a system update | Accepted: a second try, and only refusals are remembered that long |
| "A rounded copy of our write is ours" would ignore a drag from 1.4 to 1 for good | Accepted in part: limited to one second. Neon would drop it unless Unit 1 sees a late sync; one phone cannot rule that out |
| A lagging whole setting after a fast fade could cause a false pause above 25 | Accepted, D6 |
| Changing the switch mid-fade mixes the two methods | Accepted, D3 |
| Changing Brightness scale would hide the card but keep the fractions | Accepted, D2 and Unit 3 |
| The special write when switching off is needless | Accepted, removed |
| The second write after a fallback is needless, since repeating a value does nothing | Rejected in part: the case it covers is Android having changed the value in between. It now runs inside the cycle |
| Panic's extra write is needless, since 255 always differs from a low level | Rejected: a delayed sync of the last fraction could still overwrite the 255. D7 now says so |
| The controller file is at its 315-line limit; `MATH_EXPLAINED.md`, translations, the calibration lock and the main-display filter were missing | Accepted |
| Old markers survive a screen-off, so a user's move to exactly the same level could be missed | Not changed: the same is true today, and the screen already shows that level |
| Unit 6 was not a yes-or-no check; scales were mixed; the short version did not explain 36.1 against 37.2 | Accepted |

## Sources

- The reporter's results and the earlier OnePlus commands: <https://github.com/faded-penguin021/AdvancedAutoBrightness/issues/26>
- API reference: <https://developer.android.com/reference/android/hardware/display/DisplayManager>, and the 36.1 difference
  report: <https://developer.android.com/sdk/api_diff/36.1/changes/android.hardware.display.DisplayManager>
- Android source, branches `android16-qpr2-release` and `android17-qpr2-release` of
  <https://android.googlesource.com/platform/frameworks/base/>: `DisplayManagerService.java` (`setBrightnessByUnit`,
  `getBrightnessByUnit`, `convertBrightnessToRawUnit`), `BrightnessSynchronizer.java`, `BrightnessUtils.java`,
  `DisplayBrightnessController.java`, `SettingsState.java` (`Setting.update`, 17 only)
- Ledger: DE-005 and DE-006 (this Pixel's range and steps), DC-005 (drift tolerance), DC-057 (check by behaviour), DE-065
  (Brightness scale), DF-032 (the OnePlus refusal), DF-033 (the event), DF-038 (the other switch), DF-054 (the test's result)
