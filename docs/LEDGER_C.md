# DEVIATIONS & DISCOVERIES LEDGER C — permanent registry (DC-001…)

> **Append-only registry — NEVER archived, compressed, or truncated.** The continuation of
> `LEDGER_B.md`, which closed at its 1000-line cap (D-153 mechanism, DA-001 line-based
> cap). Code comments and docs cite entries as bare `DC-0NN` and must always resolve here, so no
> entry may ever be deleted or summarized away. **Append new maintenance deviations as DC-001,
> DC-002, … at the bottom** — one continuous sequence, never restart numbering. Code + golden
> vectors are ground truth; an entry that conflicts with current code is historical, and the code
> settles present behaviour. **Search before appending (DA-006):** grep the ledger files for the topic
> first — extend or cite an existing row rather than append a near-duplicate.
>
> **Rows are immutable (AMH 10.0.0).** The ` [cited]` marker is metadata and may be synchronized in
> place — the citation rung requires it to track the citation set in BOTH directions, so any
> append-only guard must permit adding AND dropping it (AMH 10.3.0). Otherwise correct a detail with
> a new row and append `Corrected by <ID>.` to the old row, or replace its whole conclusion with a
> new row and append `Superseded by <ID>.` The first pointer is final; which verb is honest is the
> reviewer's call, not a guard's.
>
> **Paths in rows (AMH 14.0.0).** A row's immutability covers its text, not the lifetime or location
> of a file it names. A new path reference must resolve in the tree where the row is authored; a
> committed row's target may later move or disappear, and that drift leaves the historical text
> alone. A new path that does not resolve, and any citation of a plan's path (PROTOCOLS **Session
> discipline** 5), are both forbidden — and both are **prose-only here**: this repository ships no
> path-reference guard and nothing scans rows for plan paths, so the rule-review pass is the whole
> enforcement.
>
> **Boundaries determine when machinery intervenes, not how much content an author should produce
> (AMH 12.0.0/13.0.0).** `LEDGER_ROW_SENTENCE_CAP` and `LEDGER_ROW_CHAR_CAP` are rejection
> boundaries for new rows; `LEDGER_LINE_CAP` is a rollover boundary; this volume's byte size is
> measurement only, reported and never judged. Crossing a rejection boundary rejects the row;
> passing one proves no more than the absence of obvious oversizing, and is not a verdict on
> concision, scope or quality. Never merge sentences, repunctuate, or drop useful qualifiers solely
> to move a counter; nearing a boundary is a classification signal, so split the material or reduce
> it to its durable conclusion. The keys are
> named here and deliberately not restated as a number, because nothing checks this preamble
> against the config and a copied number goes stale the first time a cap moves. Read them from
> `amh.conf`; a green ladder deliberately does not print the limits. Bytes are counted with
> `LC_ALL=C` over the whole row, line breaks included, so ASCII is one
> byte per character and non-ASCII UTF-8 is charged by encoded bytes. Capture the durable lesson,
> not the whole debugging narrative — the narrative stays in the commit and its PR body (which
> survive the squash as the merged commit's message) and `docs/history/` is frozen (DB-010). But
> the SEQUENCE of work does not survive: intermediate states inside a train are destroyed, so
> anything a later session must be able to look up belongs in the row, not in the history around
> it. Rows already present at HEAD are historical and exempt.
>
> **File cap & rollover.** THIS FILE holds at most `LEDGER_LINE_CAP` lines from `amh.conf`,
> named rather than restated for the same reason as the row cap above; the ladder prints the
> live count against it on every run. The FINAL row may finish past the cap, but no row
> may ever START past it: when this file stands at more than that many lines, create
> **`LEDGER_D.md`** with this same header discipline and start numbering at **DD-001**.
> The suffix advances as an odometer over A–Z without limit (`_Z` → `_AA`, `_AZ` → `_BA`,
> `_ZZ` → `_AAA`). The volumes form a chain walked from `LEDGER.md`; a volume after a missing
> link is unreachable and is not a volume, however well its name is shaped. The ladder computes
> and prints the next reachable volume name when rollover is due.
> Existing rows are never moved, renumbered, or rewritten by a rollover.

- DC-001 [cited]: **Graph Metrics debug (%AAB_Debug = 7) now times chart (re)draws, as it should.**
  The port miscategorised it: the only `GRAPH_METRICS` emit was `PipelineCycleRunner`'s `"cycle Xms"`
  pipeline-cycle timer (`%AAB_CycleTotal`), which `features_spec.md §4` explicitly says level 7 is NOT,
  while the Compose charts emitted nothing, so the category flashed nothing on a graph screen. The fix
  times each `ChartCanvas` (re)generation and flashes it under `GRAPH_METRICS` via `GraphMetricsSink` /
  `LocalGraphMetricsSink`, provided by `AutoBrightnessApp` only at level 7 and deduped by
  `graphSignature` so scrub/recompose redraws with unchanged inputs are not re-timed. The
  miscategorised pipeline emit is deleted; cycle time stays in `PipelineState.cycleTimeMs` (Live Debug).
  Faithful to Tasker task663 `_GenerateGraph`'s render toasts (D-023).

- DC-002 [cited]: **The self-write marker now records what Android STORED, not what we asked for
  (#126/#127).** `write()` assigned the marker after `putInt` returned, ignored `putInt`'s Boolean and
  demanded exact equality, so an OEM that clamps or quantizes made every one of our own writes look
  external, an echo dispatched before the marker existed was unfilterable, and a refused write was
  indistinguishable from a successful one. It is now a transaction returning `BrightnessWriteResult`
  (requested, acknowledged, the `deviceMax` THIS write converted with, status): the marker is armed
  before `putInt` and moved to the read-back value on success, `@Volatile selfWriteInProgress` covers
  the gap, and `finally` restores the previous marker and clears the flag on every exit including the
  rethrow. `WriteStatus.WRITTEN_UNACKNOWLEDGED` (putInt true, read-back failed) is deliberately not
  "failed" — `ok=false` would assert nothing moved — and keeps the REQUESTED raw as the marker so the
  write's own echo is still filtered, while `REFUSED` and `DENIED` restore the previous one; `DENIED`
  stays distinct because it also says `WRITE_SETTINGS` is gone. `forceManualMode()` returns `putInt`'s
  own Boolean, so a REFUSED mode write reports false as well as a denied one — deliberate, because the
  caller wants to know whether MANUAL is actually in force, not merely that no exception was thrown.
  `isSelfWrite` matches the acknowledged raw OR the requested raw, because a provider that applies
  asynchronously echoes the requested value after the read-back has already recorded the pre-write
  one; `write()` is `@Synchronized` so the marker pair and the flag cannot interleave (uncontended
  today — the three pipeline writers share the serialized consumer, and `PanicHandler` is ordered
  after it by `emergencyStop`'s `cancelAndJoin`, which is a different mechanism in a different file
  and must not be mistaken for the consumer serialising it).

- DC-003 [cited]: **What DC-002's read-back cannot do, recorded so it is not rediscovered as a bug.**
  The read-back is corroboration, not proof of authorship: it catches only SYNCHRONOUS normalization,
  so a provider that re-writes the key milliseconds later still reads as external, and if a foreign
  write lands between our `putInt` and our read-back we adopt ITS value as the acknowledged marker,
  so that override is filtered until our next write re-points the marker — a sharper cost than the
  `selfWriteInProgress` flag's, which clears the instant the write returns, and there is no local
  test that separates "the provider clamped our value" from "someone else wrote in that window".
  `REFUSED` likewise assumes `putInt == false` stored nothing, so a provider that stores the value
  and still returns false has its own echo read as external and pauses the pipeline. The cost of the
  read-back is one extra binder read per WRITE, which on the animation path is per frame — up to
  `animSteps` extra round-trips per sweep, on top of the band read `AnimationRunner` already does.
  `isOnScreenSelfWrite()` is deleted as it had no production caller; D-049 stays cited from
  `AnimationRunner` and `PipelineCycleRunner`.

- DC-004 [cited]: **Both override detectors now consult what the provider acknowledged, and the
  baseline records it (#126).** `AnimationRunner` was a second detector that read brightness directly
  and consulted neither the observer nor the self-write marker, so on a device that normalizes our
  writes out of the sweep band it aborted the sweep, `runCycle` returned before the `ctx.update` that
  refreshes `lastAppliedBrightness`, and `handleOverride` then compared the settled value against the
  PREVIOUS cycle's baseline and paused — a false pause with no foreign writer anywhere. `animate()`
  now returns `AnimationOutcome.Completed|Overridden` carrying the latest ACKNOWLEDGED frame write and,
  for the abort, the read that actually tripped the two-read detector (sealed, because "Overridden with
  no triggering read" is unreachable); an out-of-band read counts toward the threshold only if it also
  differs from `acknowledgedDomain`, which is exact-safe because a device that stored our frame reports
  `toDomain` of the very raw the acknowledgement holds. `lastAppliedBrightness` is now set from the
  acknowledgement at every write site — acknowledged wins, `WRITTEN_UNACKNOWLEDGED` records the
  requested value as an explicit diagnosable assumption, and `REFUSED`/`DENIED` leave the previous
  baseline because that is the truthful one when nothing landed. The band plus two-read debounce stays
  authoritative for wrong-direction and overshoot, so this does not reinstate the D-054 exact-match
  defect: the acknowledgement is an extra in-band condition ANDed in, never a replacement for the band.

- DC-005 [cited]: **The override settle keeps `%AAB_CycleTime` only, and the commit guard gains a
  one-step deadband.** The plan for #126 asked to restore D-049 #1's "fallback to throttle", on the
  belief it was never implemented; it WAS, and D-062(2)/F71 deliberately removed it, because
  `%AAB_Throttle` gates only the prof760 main loop while task567 act7 is a separate settle, and
  `override_settleIsNotGatedByThrottleCooldown` pins that a 60 s cooldown must not delay a pause.
  Reinstating it was therefore rejected against the evidence; what the wake path really needed is the
  floor, since `hibernate()` nulls `cycleTimeMs` and `delay(0)` returns WITHOUT suspending, so the
  re-read could share a dispatch with the event that asked for it — `MIN_SETTLE_MS = 1` is a yield
  floor, not a settling estimate, and no larger number is defensible from anything on hand. The commit
  comparison is now `abs(settled - lastApplied) <= 1` in domain space rather than exact: at the
  reporter's scale one domain step is 12–16 raw units, so any round trip crossing a boundary paused
  the pipeline. This is a deliberate deadband, not a formality — a persistent one-step deviation is
  made undetectable on purpose, accepted because 1/255 is imperceptible and because the blindness is
  bounded in MAGNITUDE, unlike a grace period, which is blind to a change of any size for its duration.

- DC-006 [cited]: **A non-MANUAL brightness mode at commit time dismisses the override instead of
  labelling it user input (#127).** `OverrideRules.shouldCommitPause` takes `isManualMode` (defaulting
  to true, so the pre-settle gate stays state-only and a failed mode read fails toward pausing); when
  it is false `handleOverride` calls `forceManualMode()` and returns without pausing, and the next
  cycle re-establishes our brightness normally. The claim is deliberately narrow: a non-MANUAL mode
  proves only that Tideo no longer owns the display mode it writes against — the user may have enabled
  adaptive brightness themselves — so the event is AMBIGUOUS, which is not the same as proving the
  framework wrote it. When the recovery itself fails the app still does not pause: pausing would print
  "Manual Override Detected", the exact misattribution this exists to stop, and a failed mode write
  means `WRITE_SETTINGS` is gone so the brightness writes are failing too — now checkable rather than
  assumed, since `WriteStatus.DENIED` says the same thing and the diagnostic shows both. This is a
  DEVIATION from Tasker (task567/prof755 never consult the mode) and adds a second mode-recovery site
  beside `setInitialBrightness`, since `runCycle`'s sits inside `if (target != from)`.

- DC-007 [cited]: **Two override diagnostics with different lifetimes, and the event now says which
  detector fired.** Both detector paths converged on `OverrideDetected(observedBrightness)`, so nothing
  downstream could tell the observer route from the animation abort and any recorded `source` would
  have been a guess; the event now carries `OverrideSource{OBSERVER, ANIMATION_BAND}` through
  `postOverrideDetected` and `handleOverride`, which also finally gives `observed` a use — the
  parameter was dead, the function deciding entirely on the post-settle re-read. `lastBrightnessWrite`
  is CONTINUOUS, written once per cycle that writes (not per frame — 50 state updates per sweep would
  churn every Compose consumer), so requested-vs-acknowledged-vs-`deviceMax` is readable on a device
  good enough never to fire an override at all, which is what the owner's device check asks for and
  what a single event-scoped record cannot deliver. `overrideDiagnostic` is EVENT-scoped, written where
  an override is detected or dismissed, and carries source, disposition, observed, settled, expected,
  mode and the write in force. Two records rather than five loose nullables because `PipelineState` is
  a coherent single-consumer snapshot and loose fields admit combinations that cannot occur; two rather
  than one because collapsing them loses the normalization readout in exactly the well-behaved case.
  They identify the mechanism CLASS, never the writer — nothing in the app can identify that.

- DC-008 [cited]: **The band detector's self-explanation now shifts with the provider, not just the
  last acknowledgement — the DC-004 exact match only covered a SYNCHRONOUS device.** With a provider
  that applies a write a frame late, the read-back inside `write()` returns the PREVIOUS frame's
  value, so every band read differed from the acknowledgement by one frame step and every sweep on a
  normalizing device still tripped — the #126 shape surviving its own fix, and an asymmetric sibling
  gate against `isSelfWrite`, which this train had already taught to match a set. The band is now
  SHIFTED by `acknowledgedDomain - requestedDomain` of the latest acknowledged frame, which explains
  a clamped range and a lagging one alike and is exactly today's band on a device that stores what it
  is given. Four sibling defects went with it: `AnimationOutcome` carries `lastResult` (any status),
  so a sweep of unacknowledged or refused frames follows the same baseline rule as the two direct
  write sites instead of freezing the baseline; the abort path no longer null-clobbers
  `lastBrightnessWrite`; `hibernate()` nulls `lastAppliedBrightness`, because a stale non-null
  baseline is neither treated as unknown nor true of the screen, which is what made the wake path's
  second event pause; and the commit re-checks `detectOverrides` after the settle, which the monitor
  gated but the commit did not.

- DC-009 [cited]: **Reclaiming MANUAL is itself a brightness event, and it must be ordered and
  suppressed like one.** Flipping the mode back makes many OEM builds re-assert `SCREEN_BRIGHTNESS`;
  that write is not one of ours, so it returned as a NEW override which — the mode now being MANUAL —
  passed the very gate that had just dismissed the first one, handing #127 back one event later.
  `reclaimManualMode()` therefore arms the F64/DB-082 settle window before `forceManualMode()`, as
  every other Tideo-initiated transition does. The reclamation also had to move BEFORE the drift
  check: the framework's own auto-brightness frequently lands within the ±1 deadband, so ordering
  drift first dismissed the event as harmless and left the device in AUTOMATIC indefinitely, since
  `runCycle` only reclaims the mode when the target actually changes. Disposition reporting is
  unchanged — `DISMISSED_DRIFT` still wins — but the recovery no longer depends on it.

- DC-010: **A device check injected in RAW units does not test the DOMAIN rule it is aimed at.**
  §2 10b pinned the ±1 deadband with "one domain step" and "twice that offset" of raw, but on a
  12-bit panel (`deviceMax` 4095, 16.06 raw per domain step) the doubled step quantises back to a
  domain delta of 1 at 28 start values, which would have failed a correct build, while one step
  quantises to 0 at 14 more and tests nothing. The check now converts — `raw(n) = round(n × M / 255)`
  for the domain value it wants — so the injected distance is exactly 1 then 2. The same arithmetic
  explains the 2026-08-30 round's headline oddity, two identical `+20` writes reading "no override"
  then "override": 161→181 is domain 10→11 and 181→201 is 11→13, and both dispositions are correct.

- DC-011: **A pass signal another actor can produce is not evidence, even when the check can fail.**
  §2 10c read `screen_brightness_mode` back as `0` to show Tideo had reclaimed MANUAL, but an OEM
  build may clear the mode on any manual `screen_brightness` write, so the expected observation can
  arrive whether or not the reclaim ran — DB-083's shape (a check that cannot fail on a well-behaved
  phone) one step along, since this one does fail on a device that never clears the mode and passes
  vacuously on one that always does. The check now requires the `DISMISSED_MODE` disposition on the
  Live Debug card as its attribution and records a bare `0` as SKIPPED.

- DC-012: **The pause latch is sticky, so a check that pauses disarms every check after it.**
  `OverrideMonitor` drops an observed change when `isAlreadyPaused`, and only an explicit Resume
  (notification action or UI) clears `paused` — no timeout, no cycle, no screen-off does. §2 10b's
  control pauses deliberately, so running 10b then 10c in order leaves the pipeline paused and 10c
  observes nothing while reporting exactly the quiet its pass condition asks for. Both checks now
  open by requiring System Status → "Manual override" to read `No`. The general shape: a suite whose
  steps mutate the state their successors gate on must re-establish that state per step, not once.

- DC-013: **A confounded pass signal is often separable by a second observable the check already
  has.** DC-011 called §2 10c unattributable because the OEM can clear `screen_brightness_mode`
  itself, but the check's other observable settles it when the injected value is far outside the ±1
  deadband: if the OEM had cleared the mode first, Tideo would read MANUAL, fail the drift test and
  PAUSE, so quiet at that distance can only be the mode branch — the mode readback is confounded
  while the pause outcome is not. Quiet at a NEARBY value stays worthless, since the deadband
  dismisses it under either explanation, which is why the injected distance is now load-bearing and
  said so in the step.

- DC-014: **`deviceMax` resolved 255 on a device whose provider range is 0–4095, and that
  supersedes DC-010's account of the 2026-08-30 round.** `Resources.getSystem().getInteger(
  config_screenBrightnessSettingMaximum)` returned the AOSP default rather than the vendor's value;
  the owner's system slider at maximum reads `4095` from `settings get system screen_brightness`,
  while the Live Debug card reads `Device max: 255` and `Raw requested: 10` for domain 10 — the
  `deviceMax == 255` identity branch of `toDevice`/`toDomain`. Two consequences: the whole 0–255
  domain is written into the bottom 6.2% of the panel, and `toDomain` clamps every provider value
  above 255 to 255, so a slider move anywhere in the upper 94% of the range reads as a domain delta
  of 0 and is dismissed as drift. DC-010 read the panel's 12-bit depth as the app's M and explained
  the round's two `+20` results as quantisation; the app converts at 255, so those injections were
  20 domain apart, both far outside the deadband, and the first one's silence is unexplained rather
  than correct. The rule DC-010 states still holds wherever M ≠ 255 — what was wrong was verifying
  the number the hardware has instead of the number the code uses.

- DC-015: **A quiet injection is two different events wearing one face.** A check that records only
  "did it pause" cannot separate `handleOverride` running and judging the value from the monitor
  never delivering it — a closed gate, the F64/DB-082 settle window, or the DC-003 self-write
  adoption — and only the first is the check passing. §2 10b now records "Last override" and
  "Override seen" after each half, where a fresh `DISMISSED_DRIFT` is the pass and a stale or absent
  timestamp means the event was dropped upstream.

- DC-016: **Both consequences DC-014 drew are withdrawn, and the detection one was a reasoning
  error rather than a wrong device fact.** The pause test compares an observed value against Tideo's
  OWN last write, never against a second user value, so even a read clamped to 255 still registers a
  large delta against a baseline of 10 — override detection cannot go blind at high brightness by
  that mechanism whatever `deviceMax` resolves to, and the owner confirms it never has. The 6.2%
  ceiling is withdrawn on the owner's report that brightness works normally; the override history
  spanning the full domain corroborates it for the SHIPPED app but not for this branch, being
  v1.9.2 data on a persisted history. What survives is narrower and unresolved: the 1.10.0-debug
  card reads `Device max: 255` and `Raw requested: 10` for domain 10 on a device whose provider
  stores 4095 at full slider, so either the display is wrong or this train regressed a resolution
  that worked in 1.9.2 — and §2 10d is nothing but a reading of that card, so it cannot be trusted
  until this is settled. Pair the two at one instant to settle it: the card's "Current brightness"
  against `settings get system screen_brightness`, where an equal pair means the app really is
  writing raw-identity and a ratio near 16 means only the display is wrong.

- DC-017: **The device's `config_screenBrightnessSettingMaximum` really is 255, so `deviceMax` reads
  it correctly and nothing about it regressed.** `adb shell cmd overlay lookup --verbose --user
  current android android:integer/config_screenBrightnessSettingMaximum` (owner, 2026-08-30)
  resolved to `255` from "the default configuration of android", the one other package in the stack
  skipped for want of an entry — no runtime resource overlay touches this resource on that phone.
  That kills both horns of the fork DC-016 left open: the Live Debug card is right, and the
  discovery block is byte-identical between `v1.9.2` and this branch (`git show
  v1.9.2:platform/src/main/kotlin/com/tideo/autobrightness/platform/brightness/ScreenBrightnessController.kt`),
  so this train cannot have regressed it and 1.9.2 converted on the same identity branch. The
  provider's 0–4095 range is therefore OEM-private and not derivable from this resource by ANY
  `Resources` object, which also means "resolve it through `context.resources` instead" would return
  the same 255 here. All that is left unsettled is whether the OEM normalizes Tideo's 255-scale
  write on the way in, which §2 10d now reads directly.

- DC-018: **A ratio cannot say who did the scaling, so DC-016's settling test could not settle
  anything.** It paired the card's "Current brightness" (app domain 0–255) against `settings get
  system screen_brightness` (provider raw) and read a ratio near 16 as proof that only the display
  was wrong, but that same ratio is produced just as well by the app writing raw-identity and the
  provider normalizing it afterwards — the two hypotheses the comparison existed to separate. Its
  equal branch was sound and its ratio branch was not, which is enough to void it, and the card
  already answers what it was asking: "Raw requested" and "Device max" come off the same
  `BrightnessWriteResult` that `toDevice` produced, so `Raw requested: 10` for domain 10 IS the
  identity branch, with no adb needed. The discriminator is a SETTLED provider reading rather than
  an instantaneous pair — drive the top of the domain, let it settle, then read `screen_brightness`
  and `screen_brightness_float`: about 4095 with a float near 1.0 means the OEM normalized our write
  and there is no ceiling, while a value that stays near 255 with a float near 0.06 means the
  ceiling is real. The general shape: where two mechanisms predict the same number, take the reading
  where they predict different ones — here, after the provider has finished with the value.

- DC-019: **`Resources.getSystem()` is documented as unaffected by runtime resource overlays, which
  is exactly how OEMs retune framework config.** `deviceMax` resolves
  `config_screenBrightnessSettingMaximum` through that global object, so on a phone that DOES ship
  an RRO for it Tideo would convert against AOSP's 255 while the provider expects the overlaid
  range, silently and with no diagnostic; `context.resources` is an application `Resources` and does
  apply overlays. DC-017 establishes this is not the owner's phone's defect — no overlay exists
  there and both paths return 255 — so switching is latent-defect hygiene for other hardware rather
  than a fix for anything observed, and it stays frozen with every other conversion change until the
  owner rules (STATE Open questions).

- DC-020: **The 2026-08-30 round already carries a lead the identity branch cannot explain.** Its §2
  10b starting raw, read straight from the provider while the app was driving the bottom of the
  curve, was `161` — exactly round(10 × 4095/255) — at a level the Live Debug card reports the app
  requesting as raw `10` on a `Device max: 255`. On the identity branch Tideo cannot have written
  161, so either something else rescaled our write or the value predates it, and the first is
  precisely the hypothesis DC-018's settled reading tests. It is a lead and not evidence: the 161
  and the card reading were taken at different moments in the round, and the raw could equally be
  slider residue from before the app last wrote.

- DC-021: **The best remaining explanation is that the 0–4095 scale lives BELOW the app-facing
  Settings API rather than inside Tideo.** On that reading OxygenOS keeps AOSP's 0–255 contract for
  `Settings.System.SCREEN_BRIGHTNESS` as apps see it and stores a 12-bit value underneath, so
  Tideo's identity branch is right and the shell's `settings get` reports the stored scale rather
  than the app's — domain 10 written, 10 read back, 161 in the shell. It accounts for everything
  observed at once: the card, the slider, the byte-identical 1.9.2 behaviour, and the absence of the
  per-cycle re-sweep the rival model requires, since a `read()` returning 161 against a target of 10
  would re-animate every cycle forever and the owner reports none. It also rehabilitates DC-010's
  arithmetic while relocating its attribution — the 10b injections were 1 and 3 domain apart, not
  the 20 DC-014 computed, because the shell's 181 and 201 reach the app as 11 and 13. **It stays a
  hypothesis:** every reading so far is consistent with it and none is consistent ONLY with it, and
  §2 10d driven at the top of the domain is what separates it from a real ceiling.

- DC-022: **A model that explains a quiet half is still not a reading of it, so §2 10b stays
  re-opened.** DC-021 predicts the observed quiet-then-pause exactly and it is tempting to call 10b
  passed on the strength of that fit, but DC-015 already names why the inference is unavailable: a
  quiet half is `handleOverride` judging the value and the monitor never delivering it wearing one
  face, and the fit is equally good either way. Marking it passed would certify a check that may
  never have run, to save one observation the re-run takes anyway — "Last override" after each half,
  where a fresh `DISMISSED_DRIFT` is the pass. What DC-021 does change is the framing: DC-014's
  "unexplained, not correct" overstated it, because a correct build now has a natural account of
  that silence, and the re-run decides between the account and the drop.

- DC-023: **`deviceMax`, `requestedRaw` and `acknowledgedRaw` all name hardware, and every one of
  them is an app-facing Settings API value.** `deviceMax` is `config_screenBrightnessSettingMaximum`
  and the other two bracket `Settings.System.SCREEN_BRIGHTNESS`, so `settingsApiMax`,
  `requestedSettingValue` and `readBackSettingValue` — with the Live Debug labels moving to
  "Settings API max" and "Settings value requested" — describe what the code actually reads
  whichever way DC-021 resolves; this is a naming defect in its own right, not a consequence of the
  hypothesis, and the present names are what made DC-014 read a provider number as the app's. It is
  deferred to AFTER the round rather than taken now, because §2 10b and 10d cite those two card
  labels verbatim and the owner would be reading a script that no longer matches the APK in hand.

- DC-024: **`screen_brightness_float` does not exist on the owner's device** — `settings get system
  screen_brightness_float` returns `null` (owner, 2026-08-30), so the float half of §2 10d's reading
  is dead there and the settled integer alone carries the verdict. Consistent with DC-021, where the
  OEM has replaced the platform float path with its own 12-bit integer rather than layering on it,
  though a missing setting is weak evidence for anything on its own.

- DC-025: **Read: the 0–4095 scale sits BELOW the app-facing Settings API, so DC-021 is the
  device's behaviour and not a hypothesis, and nothing is capped.** §2 10d run as written on
  1.10.0-debug vc24 (owner, 2026-08-31) with Tideo driving the top and nothing touched — raw lux
  2061.5, `Service: Running`, `Manual override: No`, `Target brightness: 255` — the card read
  `Requested → acknowledged: 255 → 255`, `ACKNOWLEDGED`, `Raw requested: 255`, `Device max: 255`,
  while the settled `adb shell settings get system screen_brightness` read **4095** (three samples
  at 4095, one transient 3019 ≈ domain 188 between them; `screen_brightness_float` still `null`,
  DC-024). That pair separates the two models where DC-018's ratio could not: the app's own
  read-back of `SCREEN_BRIGHTNESS` returned 255 for the same key the shell read as 4095, so the two
  callers are seeing different scales, and a real 6.2% ceiling would instead have left the stored
  value near 255 with the panel dim. Consequences: the identity branch is correct and Tideo's whole
  0–255 domain reaches the whole panel; the card's five 255s are the right record of that; DC-014's
  "20 domain apart" stays void; and DC-003(b)'s per-cycle re-sweep cannot arise here, because
  `read()` returns the app scale and matches the target. **Not discharged by this:** §2 10b, which
  still needs "Last override" read after each half (DC-015, DC-022).

- DC-026: **The owner's ruling — no fix; the split scale is the device's reality and the workaround
  is where the effort goes** (2026-08-31, "if we fix this it reeks of 'but does it work in theory'").
  Nothing in the conversion path changes: `deviceMax` keeps `Resources.getSystem()`, so DC-019's
  overlay switch is declined as hardening for hardware nobody has, joining auto-learning the device
  maximum in the rejected set, and DC-003's two trades stay as built. What the reading does change
  is every DEVICE CHECK that goes through adb: `settings get/put system screen_brightness` speaks
  the stored 12-bit scale on this phone while the app speaks 0–255, so measure the SHELL's own
  ceiling and convert with that (S = 4095 here), never with the card's `Device max`, which is the
  app-facing maximum and need not equal it. §2 10b's "at M = 255 the conversion is the identity and
  `raw(n) = n`" was exactly that mistake — it would have injected two more domain-adjacent values
  and re-read the same silence — and is rewritten to S. DC-010's rule survives unchanged: pick the
  raw value for the domain value you want; only the scale it converts with was wrong.
  → Its `deviceMax` lookup is gone: from 1.15.3 Tideo reads the setting as 0–255 on every device,
  overruling "the lookup stays" — see DE-023.
  → The owner reopened this ruling for finer resting levels only; that work is parked — see DF-032.

- DC-027: **§2 10b passes on a device — one domain step is dismissed as drift, two steps still
  pause, and the quiet half was JUDGED rather than dropped.** Re-run on 1.10.0-debug vc24 (owner,
  2026-08-31), both injections converted on the shell's own ceiling as DC-026 requires (S = 4095)
  and each read off the Brightness Writes card. `raw(d + 1)`: stored `1092` → domain 68 → injected
  `1108` = domain 69; no pause, `Manual override: No`, `Last override: DISMISSED_DRIFT (OBSERVER)`,
  `Observed / settled / expected: 69 / 69 / 68`, `Requested → acknowledged: 68 → 68 ACKNOWLEDGED`;
  control `raw(d + 2)`: stored `931` → domain 58 → injected `964` = domain 60, and it paused, with
  the notification and `60 / 60 / 58`. That is the reading DC-015 and DC-022 held the check open
  for, discriminating on three axes at once: the disposition names the drift branch, so
  `handleOverride` ran and judged the event rather than a closed gate, the F64/DB-082 settle window
  or DC-003's self-write adoption swallowing it upstream; `Mode at commit: Manual` in both halves
  separates it from 10c's `DISMISSED_MODE`, which needs `Not manual` (DC-013); and the control
  pausing excludes the detection-disabled build the step exists to fail. The card's "Override seen"
  age line sat below the fold in both captures, so freshness rests instead on each
  observed/expected pair matching its own injection exactly — the same discrimination DC-015 asked
  the timestamp for. Incidentally the round reproduces DC-025 away from the ceiling, the shell
  reading `1092` and `931` where the card read domain 68 and 58 (ratios 16.06 and 16.05 against
  S/M = 16.06), and it closes the last owed reading of the #126/#127 train.

- DC-028: **Expected from the code, and worth recording for exactly that reason — the same
  within-deadband injection 1.10.0 dismisses PAUSES v1.9.2, which is 10b's negative control.** The
  shipped build has no deadband (`git show v1.9.2:…/OverrideRules.kt` has no
  `isRepresentationalDrift`, so a one-step foreign write is simply absent from `expectedValues` and
  `isManualOverride` returns true), so the owner's 2026-08-31 back-to-back run — same phone, same
  conversion, S = 4095 — confirms a prediction rather than discovering anything, and it showed up
  as the notification and paused state because the Brightness Writes card postdates v1.9.2. What it
  buys is the one thing a passing run cannot give an injected check by itself: 10b opens by
  admitting it "fails on a device that never shows the bug", DB-083's lesson is that a device check
  must be able to fail on a well-behaved phone, and one injection yielding opposite outcomes on two
  builds is what makes the pass mean something. It corroborates DC-027's quiet half from the other
  side — the write is demonstrably detectable on this hardware and this arithmetic — though the
  `DISMISSED_DRIFT` disposition stays the direct evidence, since this train also moved the settle
  path (DC-005) and the two builds are therefore not identical upstream. Keep v1.9.2 as the
  known-failing baseline for future 10b runs (DC-005, DC-027).

- DC-029: **A `redact.sh --self-test` failure on Windows is a checkout defect, not a regression, and
  the repair needs a forced re-checkout that `git checkout-index -f -a` does not give.** Git for
  Windows sets `core.autocrlf=true` in its SYSTEM config, so this worktree held CRLF while the index
  held LF — `git show HEAD:scripts/redact.sh` carried 0 CR bytes against 611 in the file on disk —
  and the redactor, which compares bytes rather than lines, was diffing its filtered stream against a
  CRLF copy of itself. Installing the seed `.gitattributes` and running `git add --renormalize .`
  both leave that worktree untouched; only deleting the governed files and restoring them with `git
  checkout -- .` converts them, because `checkout-index` skips what it considers unchanged.
  Renormalisation moved just two blobs, so the harness files were already LF in the index and this
  was never a content problem, and `*.bat text eol=crlf` keeps the Gradle wrapper CRLF on disk while
  normalising it in the index. AMH 14.0.0's own `redact.sh` fixes the same false failure a second way
  with a `--baseline` comparison, and both were taken because the attributes file is what stops every
  other byte-comparing rung from relapsing. This upgrade carried scripts and version surfaces only:
  the hand-applied seed prose for 9.2.0 and MAJORs 10.0.0…14.0.0 rewrites binding rules across
  `RULE_FILES`, and the owner directed in session that it land as its own reviewed unit, which is
  why the version advanced ahead of the policy migration it names.

- DC-030 [cited]: **Working memory stopped caching release standing, and the replacement is a repo-local
  session add-on rather than a deletion.** AMH 14.0.0 makes working memory tree-relative, but
  striking `docs/STATE.md`'s "v1.9.2 is the newest release" sentence without replacing it only moves
  the cost onto whoever resumes cold, so `scripts/session-facts.sh` computes the same facts at every
  session start — tree `versionName`/`versionCode`, the newest `v*` tag on origin, and whether this
  version is released — where staleness is impossible by construction. The shipped banner's own
  release line was rejected for the job because it reads the version from the FIRST LINE of
  `VERSION_FILE`, and this project's version lives inside `app/build.gradle.kts`, so setting that key
  would have created a second source of truth free to drift from the build. The script is
  deliberately absent from `scripts/MANIFEST.sha256` and unshipped, with `scripts/bootstrap.sh` as
  the precedent, and it always exits 0, degrading to an explicit UNKNOWN plus the settling command
  both when origin is unreachable and when no `timeout` exists to bound the probe — a bootstrap that
  blocks a session over a network hiccup is worse than one that says it could not look. Only Claude
  Code runs it, since its hook lives in `.claude/settings.json` and Codex was not observed to fire
  any repository hook on 0.152.1, so for Codex this is prose in `docs/HARNESS_LOCAL.md` and nothing
  more. The completed override-attribution plan was deleted
  rather than archived once 14.0.0 withdrew the retained-in-place exception it had been kept under,
  leaving no redirect or tombstone, while the device results it sat beside stay in STATE as an
  explicitly dated observation rather than as current truth.

- DC-031 [cited]: **A disclosure is only as durable as the tier it is stored in, and a caveat in
  working memory does not qualify a claim in a permanent one.** `4e22273` set `AMH_VERSION=14.0.0`
  while the binding prose stayed 9.1.0-era, and recorded that honestly — in `docs/STATE.md`, which
  is compressible, and in a ledger row, which is search-not-read storage; the false-by-omission
  half sat in `amh.conf`, permanent and guard-checked, where `doc-facts.sh` actively affirmed the
  version pairing because both surfaces agreed on the new number. The repair is a second key,
  `AMH_PROSE_VERSION`, next to the claim it qualifies: the guard warns while the two differ and
  FAILS if `AGENTS.md` drops its disclosure paragraph first, so the debt cannot outlive its
  statement, and `docs/HARNESS_LOCAL.md` now reads the upstream changelog forward from that key
  rather than from `AMH_VERSION`, where notes owed from before the bump were invisible to the
  repo's own documented upgrade procedure. Warn, not fail: the split was owner-directed and a red
  branch for its duration is how a rule gets deleted instead of obeyed.
  `[cited]`: `scripts/guards/doc-facts.sh`.
- DC-032: **`AGENTS.md` promised a Codex command rail nobody had measured, and the mandatory review
  found the same defect in two adapter files plus the opposite overclaim in a third.** The
  Conventions section said "Codex's pre-shell hook runs the shipped command guard"; on codex 0.152.1
  no declared hook was observed to fire, so the owner directed the constitution edit and it now says
  declared-but-not-observed, scoped to the version, because no repository check can tell a hook
  invocation from a manual one. The rule review returned NOT CLEAN with three lockstep findings, none
  of them inside the edited hunk: `.codex/config.toml` still said the hooks "run",
  `.claude/settings.json` said they "do not fire at all", and `docs/HARNESS_LOCAL.md` still called the
  reconciliation an open Owner-queue item. The `settings.json` line is the instructive one — an
  overclaim in the opposite direction, forbidden by the very paragraph it contradicted, written by the
  same session that later fixed it, which is how a rule edit fixes one end of a sentence and breaks
  the other. All three were corrected in this unit and a tree-wide grep found no fourth. A second
  rule review was started and then voided unused: DA-005 permits one level of meta and withholds the
  author rationale from the reviewer, and re-running a rule diff until its verdict turns CLEAN is
  Goodhart against the gate the protocol exists to defend.

- DC-033: **The `:platform` suite was recorded as unrunnable on this host on reasoning that fitted
  every piece of evidence and still had the wrong variable.** Robolectric failed 120 of 145 with
  `UnsatisfiedLinkError: no conscrypt_openjdk_jni-windows-aarch_64`, which is true — conscrypt
  publishes no native for Windows on ARM — but that is a property of the JVM, not of the laptop: an
  x86_64 JDK runs under Windows-on-ARM emulation, reports `os.arch=amd64`, loads the
  `windows-x86_64` native, and takes the same suite to 145/145 with no source change. Temurin 21 x64
  is also CI's exact vendor, version and architecture, so the fix moves this environment toward the
  runner rather than away from it, and closes a JDK-vendor difference that was a reproducible-artifact
  risk and not only a verdict one. Two Git-Bash gaps travelled with it: without Developer Mode plus
  `MSYS=winsymlinks:nativestrict` an `ln -s` silently writes a copy, and the Microsoft Store `python3`
  alias answers `command -v` and exits 0 without running Python, so any probe for it gets a false
  positive. The WSL2 route the owner had chosen is no longer needed. The durable half is the shape of
  the error rather than its content — "the artifact does not exist for this platform" was a true
  sentence and still the wrong conclusion, because the platform was a variable and had been read as a
  constant.

- DC-034: **The Codex hook finding was written scoped to one version, and the version moved before
  the unit that wrote it was committed.** DC-030/DC-032 deliberately pinned "not observed to fire"
  to codex 0.152.1 and told the next reader to re-measure on a version bump — the honest form of a
  claim no repository check can settle. The bump arrived immediately: the local CLI is 0.153.2, so
  four rule files were asserting a measurement about a version nobody here runs, which reads as
  current fact rather than as history and is the drift the scoping was supposed to prevent. Fixed by
  measuring again rather than by editing the numeral: on 0.153.2 `codex doctor`'s Configuration block
  still names `~/.codex/config.toml` as the sole `config.toml` with no project layer, and the
  unconditional `AMH session start` banner appeared in none of four `codex exec -s read-only` runs.
  `AGENTS.md`, `.codex/config.toml`, `.claude/settings.json` and the `docs/HARNESS_LOCAL.md` table and
  paragraph now name both versions, while the DC-030 and DC-032 rows keep 0.152.1 alone, because a
  ledger row records what was measured when it was written and rewriting it would forge the history
  that makes the second reading worth anything — and that second reading lands on Linux aarch64 where
  the first was Windows, retiring the Windows-only-quirk hypothesis nobody had been able to exclude,
  so this is a widened claim and not merely a refreshed one. The durable half: a version-scoped
  observation is the honest form and it also has a shelf life, so the scope is a re-measurement owed,
  not a sentence licensed to age quietly into a false one.

- DC-035: **A guard that gains a tier silently falsifies the prose that inventoried the old one.**
  `845bb75` gave `doc-facts.sh` a legitimate warn branch for the disclosed `AMH_PROSE_VERSION`
  split, and left `docs/HARNESS_LOCAL.md` asserting "All eight of ours fail closed" and, three
  sentences later, that `doc-facts.sh` "stays fail-closed anyway" — a claim the same commit made
  false, in the file whose whole job is recording how this repo differs from stock. It landed
  because that commit shipped WITHOUT its DA-005 review: two fresh-context attempts died in the
  session environment and `codex` was absent, so it was parked in the Owner queue rather than
  self-certified, which was the correct call and is why the defect survived to be found rather than
  buried. The owed review, run here over `4e22273..HEAD`, returned NOT CLEAN and caught it as
  prose/guard lockstep drift plus enforcement asymmetry, along with two lower findings in this
  unit's own work — an "only doc in the list" claim contradicted by `docs/RUNBOOK.md`, and an owner
  decision cited to DC-034, a row that records a different thing. The durable half: the inventory
  sentence, not the guard, is the fragile artifact — any prose that counts or classifies guards is
  a lockstep obligation of every future guard edit, and the tripwire only fires on the files
  `RULE_FILES` names, which is why `docs/HARNESS_LOCAL.md` was added to it in this same unit.

- DC-036: **The owed AMH seed prose landed, and the biggest thing missing was a section that had
  never existed here at all.** 9.2.0 relocated the working-memory rules out of `docs/STATE.md` into a
  RUNBOOK **Working-memory compression** section, and this tree skipped that release, so for four
  MAJORs the rules kept spending the very budget they exist to protect and every later rewrite of
  them — 11.0.0's fold-by-lifecycle, 12.0.0's ban on counter-only rewrites, 13.0.0's threshold
  vocabulary, 14.0.0's tree-relative content rule — had no destination to land in. Applying the
  final 14.0.0 wording per section rather than replaying six versions of each is what made the unit
  tractable, since the later MAJORs supersede the earlier ones outright. The rest was smaller and
  the same shape: the ledger preambles still promised "trust the code and correct the entry" that
  10.0.0 replaced with immutable rows plus `Corrected by`/`Superseded by` pointers and the `[cited]`
  marker carve-out, the constitution had no ledger exception to its own ground-truth rule, and the
  branch clause never said that 10.1.0 made it the enforcement rather than the push rail. The
  durable half: a skipped MINOR is not a smaller debt than a skipped MAJOR — 9.2.0 moved where a
  rule lives, and everything downstream assumed the move had happened.

- DC-037 [cited]: **A gate taken before a suspending read is a gate taken against a stale world.**
  `handleOverride` re-checked `canPause` after its settle `delay`, then read settings from DataStore
  — a suspension of unbounded length — and committed the pause on the snapshot from before it, so a
  wake landing mid-read armed the settle window and got paused anyway, and the queued
  reinitialization then skipped its initial brightness because the pipeline was paused. The fix is
  ordering, not a new check: the settings read moved above the snapshot so the existing gate is the
  last thing between the suspension and the commit. The class generalizes past this call — DB-082
  already learned it for observe→post→consume, and every `suspend` boundary inside a decision path
  invalidates whatever was read before it.

- DC-038 [cited]: **A disposition that several paths can produce cannot also carry the reason.**
  DC-009 put the mode reclaim before the drift branch, which is correct, but the drift branch then
  returns `DISMISSED_DRIFT` whether the reclaim succeeded, failed, or was never attempted — so a
  device left in AUTOMATIC after `forceManualMode()` returned false looked exactly like a healthy
  one-step drift on the card. `OverrideDiagnostic` now carries `modeRecovered`, three-valued
  (null = the mode was already MANUAL, so nothing was attempted), and the card renders the row only
  when a reclaim actually happened. Found by an adversarial reviewer reading the diff, not by a
  test: no assertion existed that could tell the two events apart.

- DC-039 [cited]: **A record captured with an event is worthless if the view reads the live one
  instead.** The Brightness Writes card showed `lastBrightnessWrite` — the continuous record, which
  the next cycle overwrites — beside an override diagnostic that had captured its OWN write at
  detection time, so by the time anyone read the card the write that explained the disposition was
  gone and a newer unrelated one sat in its place. The captured field had no reader at all, which is
  the tell: a field written and never read is either dead or a bug, and this one was the second.
  The card now renders both, the event's write inside the event's block.

- DC-040 [cited]: **A ratchet only sees the sinks it enumerates, and a wrapper composable is a
  sink.** `HardcodedStringCheckTest` matched literals passed to `Text(`, `toast(` and
  `contentDescription`, so a whole new card's title and eleven labels landed hardcoded through this
  repo's own `DiagnosticCard(` and `Metric(` wrappers without the i18n gate noticing — the check was
  green because the literals had moved one call deeper, not because they had been extracted. A
  second ratchet now covers the wrapper sinks and the `Text(if …)` shape, frozen at the 29
  pre-existing diagnostic-card labels it surfaced, with the original zero-ceiling check untouched so
  D-131's zero is not quietly renegotiated. The glue reviewer then found the widened check still
  line-based, which made wrapping a call an escape from it, so the wrapper scan spans line breaks
  while the original stays per-line — moving BOTH would have redefined what that measured zero
  means, and the three multiline `Text(` templates it turns up are interpolation glue, not labels.

- DC-041 [cited]: **An animation that lands frames and then refuses keeps the PREVIOUS baseline —
  ruled, then pinned.** DC-008 made the baseline follow the last frame of ANY status so the rule
  matches its siblings; the consequence, found by review, is that acknowledged mid-sweep frames are
  discarded when the tail is REFUSED, leaving `lastAppliedBrightness` describing a screen state that
  is two writes old. The owner ruled DC-008 stands (2026-09-06): the alternative baseline tracks
  frames the tail contradicts, and no device round has ever produced the mixed-status sequence. What
  changed is the evidence, not the code — a test now pins the behaviour as chosen rather than
  leaving it as an untested consequence, so the next reader meets a decision instead of a surprise.

- DC-042 [cited]: **A detector that outlives the thing it detects against will fire on the
  framework.** `hibernate()` stopped the sensor and cleared the runtime state but left the prof755
  override collector running, and the gate it consults carries no screen operand — so with the
  display off `serviceOn` was still true, `autoRunning` had been cleared by the cycle's own exit,
  and the gate passed. DC-008 nulls `lastAppliedBrightness` across a sleep, which removes the one
  operand that could have dismissed the write as drift, so a framework brightness change during
  sleep committed a pause the user never asked for and met on wake. task585 already said so: it
  disables **Allow Override** alongside Monitor Ambient Light. The collector is now started and
  stopped with the display, and the wake half is tested too — a lifecycle fix that only stops
  something is one sleep away from disabling the feature permanently.

- DC-043 [cited]: **A mitigation guarded by a condition its sibling path already satisfies is not
  a mitigation.** D-163 clears the foreground-app snapshot when the rule-gated poll stops, so a
  package cannot match a rule re-added later; the clear sat behind `if (appJob == null) return`.
  `onScreenOff()` nulls that same job while deliberately KEEPING the snapshot — a legitimate
  difference, since the display being off does not make the last app wrong. The two combine into a
  hole: sleep, delete the last app rule, re-add it while still asleep, and the stale package
  matches, because with no poll running nothing will ever refresh it. The early return conflated
  "no poll is running" with "there is nothing to clean up". Reaching for a cheap guard on a cleanup
  path is the shape to distrust — enumerate who else can satisfy it first (the D-142 sibling rule,
  applied to the guard rather than to the gate).

- DC-044 [cited]: **Publish-then-book is a race whenever the consumer is someone else.** The
  admission gate sent the event onto the channel and only then incremented `pending` and set
  `lastType`; the consumer decrements and clears on dequeue. Producers here are binder threads, so
  the consumer could dequeue and release a claim before the producer had made it, leaving a drained
  queue marked with a pending type — after which the duplicate filter suppressed every further
  event of that type, silently. The capacity check was check-then-act for the same reason and could
  admit past its own bound. Both are now increment-then-check with rollback on a failed send: book
  first, publish second, undo if publication fails. **The interleaving is argued from the code, not
  pinned by a test** — a single-threaded test cannot observe it; what the new test pins is the cap
  boundary the rewrite touches, which is where an off-by-one would land.

- DC-045 [cited]: **A field consumed before admission does not need to ride along after it.**
  `SensorTick` carried `accuracy` into the pipeline, but the prof760 gate reads accuracy at the
  collector and drops the sample before any tick is constructed, so every reader downstream had a
  value whose only possible answer was "it passed". No consumer ever read it. Removed. DC-039 met
  the same shape from the other side and is the reason to look: a field written and never read is
  either dead or a bug, and the two are told apart by asking whether anything COULD have wanted it.

- DC-046 [cited]: **Stopping a producer does not retract what it already handed over, and adding a
  second caller to a start helper makes it a concurrency question.** Both halves came from the
  mandatory glue review of DC-042, and both are defects in that fix rather than in the code it
  repaired. First: hibernate cancels the override collector, but an event admitted just before the
  queued `ScreenOff` is still in the channel, and `handleOverride` consulted no display state — so
  the pause DC-042 set out to prevent still committed, one event later. The commit gate now carries
  a `hibernated` operand, checked on both sides of the settle delay; cancelling a producer is never
  the whole story while a queue sits between it and the consumer. Second: DC-042 gave
  `startOverrideDetection` a second call site, and check-then-launch-then-assign is unsynchronized —
  `start()` and a queued `ScreenOn` reaching `reinit()` on the consumer dispatcher could both see a
  null job, launch two collectors, and orphan one, which then detects through the sleep that
  cancelled its replacement. Both helpers are `@Synchronized` now, `startSensor` included: it had
  the identical shape and only one caller, which is what "enumerate the siblings" (D-142) means when
  the sibling is a race rather than a gate.

- DC-047: **Ordinary teardown does not join the pipeline consumer before undoing its effects, and
  the owner accepts that (2026-09-07).** `stop()` cancels `consumerJob` and immediately calls
  `dimming.disengage()` and `brightness.restoreMode()`; cancellation is cooperative, so a
  non-suspending segment of a running cycle can reapply dimming or force manual mode after the
  cleanup meant to undo it. That is D-139's class, and the sibling `emergencyStop()` already joins
  for exactly this reason — the asymmetry is real, not an oversight of analysis. It stays because
  the fix has no cheap shape: `AmbientMonitoringService.onDestroy()` is the primary caller, is not
  a suspend context, and `runBlocking` there can hold the main thread for a whole animation, which
  trades a rare stuck-dim screen for an ANR. The owner declined both the partial join and the
  torn-down flag this session. No test pins this: the interleaving is not deterministically
  reproducible in a unit test, so the record IS the evidence, and a later session that rediscovers
  the asymmetry should read this row rather than fix it unasked.

- DC-048 [cited]: **Three identifiers named hardware and none of them held it; the names are now
  what 10d proved (owner, 2026-09-07).** `deviceMax`, `requestedRaw` and `acknowledgedRaw` became
  `settingsApiMax`, `requestedSettingValue` and `readBackSettingValue`, with the Live Debug labels
  becoming "Settings API max" and "Settings value requested". DC-023 identified the misnaming and
  DC-014 is what it already cost — a session read `Device max: 255` as the panel's ceiling on a
  device whose provider range is 0–4095, and reasoned from it. The hold was never doubt about the
  names: §2 10b quoted the old labels verbatim, so renaming mid-check would have invalidated the
  check, and 10b passing released it (DC-027). Behaviour-neutrality was established mechanically
  rather than by reading — reversing the substitution reproduces all five files byte-identically to
  their previous revision — and the string resource KEYS moved with their values, since a key named
  `debug_write_device_max` holding "Settings API max" rebuilds the very confusion being removed.
  The ledger's older rows keep the old identifiers: they are immutable and they are accurate about
  the code that existed when they were written.

- DC-049: **DC-042 shipped — the owner reproduced it on the 1.9.2 release and confirmed the fix on
  1.10.0-debug (2026-09-07).** Sleep the screen, write `screen_brightness` from adb, wake: 1.9.2
  pauses with a manual-override notification, `c550b5f` does not. Three things follow. The defect
  was a real user-facing bug in released code, not a theoretical hole found by reading — anyone on
  1.9.2 whose OEM or another app touches brightness during sleep meets a pause they did not cause.
  What makes it evidence rather than a demo is the CONTROL: an old build failing the same sequence
  rules out the quiet-because-detection-is-broken failure mode 10a warns about, and no amount of
  green CI could have supplied that half. Nothing mechanical pointed at it — no crash, no failing
  test, no red rung — so what found it was an audit reading eight files for rot, and check 10e now
  holds the reproduction.

- DC-050: **AMH 14.1.0's only hand step — the Claude adapter's `"shell": "bash"` hook pin — is owed,
  not applied (2026-09-10).** The release adds the field to every shipped hook so that a host
  without Git Bash cannot route a hook to the Git for Windows file association, where the script
  runs detached under a windowed launcher with a terminal's tty on stdin and the caller reads rc=0
  and zero bytes — a broken hook that is silent where every other one is loud. It is not applied
  here because `.claude/settings.json` is an owner-owned adapter file and this session's auto-mode
  permission classifier refused every edit to it, by the Bash and the Edit tool alike. Nothing
  detects that absence: the upstream changelog says no ladder rung checks the pin, and on this
  Linux container it is inert anyway, so the branch is green with the step undone and only Owner
  queue item 2 carries it. Two bounds on copying it later, both from the 14.1.0 entry: a misspelled
  KEY is stripped with the hook entry left standing, while an invalid VALUE fails the enum and
  drops the entry outright, so the string must be exactly `"bash"`. That the field is understood at
  all was read from the changelog — it names the shipped schema at 2.1.100 and this host runs
  2.1.267 — and not observed here, which is the same evidence tier the release itself claims for
  the loud-failure case nobody has run.
  Superseded by DC-051.

- DC-051: **The 14.1.0 hook shell pin is applied; the owner ran the edit the agent was refused
  (2026-09-10).** All six `"type": "command"` entries in `.claude/settings.json` now carry
  `"shell": "bash"` — the upstream template pins three, and this adapter's session-facts,
  python-edit and comment-budget hooks are the other three, each a `.sh` path that would take the
  same Windows route. Verified by parse and count, not by eye: `json.load` succeeds and six entries
  are pinned out of six, which is the check that distinguishes a good value from a bad one, since an
  invalid VALUE drops the whole hook entry while an unknown KEY is merely stripped. What made this
  a two-party job is worth keeping: `.claude/settings.json` is the file that defines the agent's own
  rails, so this session's auto-mode classifier refused every edit to it by every tool — correctly,
  and the remedy was a shell command the owner ran, not a wider permission. The pin remains
  unobserved where it matters: this host runs bash already, so what is verified is the config's
  shape, never the Windows behaviour it exists for. Supersedes DC-050.

- DC-052: **A namespace-relative class name in the manifest is validated by nothing, so it
  fails first on a device (2026-09-18).** `android:backupAgent` read `.backup.SettingsBackupAgent`
  while the class sits at `.app.backup.SettingsBackupAgent`; AGP expands such a name against the
  `namespace`, never checks that it resolves, and lint does not either, so the branch stayed green
  from `d17387e` (1.8.2/vc20) through v1.9.2 — four releases. The framework loads the declared agent
  by name for backup as well as restore, so the likely blast radius is the whole backup path for
  those builds, not just `onRestoreFinished()` and its sanitizer; that half of it is unconfirmed
  because no device check has run. Every other relative name in that manifest resolves, checked by
  hand. The fix came from a fork (`rolling-beans`, cherry-picked); no test guards it, the owner
  having declined one, so the same typo can return silently.

- DC-053: **OxygenOS does not *ignore* `night_display_color_temperature` — it does not OBSERVE
  it; temperature is accepted only through `ColorDisplayManager` (re-tested 2026-09-19, owner's
  OnePlus 13 / Android 16).** An external write lands and is acknowledged (`SettingsShellCmd:
  putForUser(… key=night_display_color_temperature, value=3000)`, and `settings get` returns
  3000), emits no `ColorDisplay*` log line at all, and leaves `dumpsys color_display` reporting
  its own diverged `Color temp: 3730` — the service, not the key, drives the panel. The Settings
  UI is stock AOSP (`NightDisplaySettings` + `NightDisplayIntensityPreferenceController`), so
  only the observer wiring differs: a Tasker write applies while that screen is foregrounded and
  does nothing otherwise, and write-then-bounce-activation fails because activation re-applies
  service state rather than the key. This rules out every Tideo-side explanation — a circadian
  ticker overwrite, a substituted default anchor, a suppressed `capabilityWrite` — since adb and
  Tasker bypass Tideo entirely and still produce nothing. D-048's disposition is unchanged
  (documented, not branched): `ColorDisplayManager` is `@SystemApi`, absent from the API 35
  `android.jar`, and `cmd color_display` exposes no temperature setter, so no supported path
  exists for a normal app or for shell. Reading the key still returns the true value until
  something writes it externally, so a read-side "resolve device default from the device" fix
  stays correct on this hardware; corrects the mechanism stated in D-155's closing note.
  Corrected by DC-054.

- DC-054: **Shell holds `CONTROL_DISPLAY_COLOR_TRANSFORMS` (`granted=true`), so a Shizuku-proxied
  reflection call to `ColorDisplayManager.setNightDisplayColorTemperature()` is a LIVE route on
  OxygenOS — DC-053's "no supported path exists for a normal app or for shell" overstates the
  closure (2026-09-19, owner's OnePlus 13).** That clause was inferred from `cmd color_display`
  exposing no temperature setter, which proves only that no shell COMMAND exists and never that
  shell lacks the permission; `pm dump com.android.shell` settles it, and since Shizuku runs at
  shell UID the `@SystemApi` absence from the API 35 `android.jar` is a compile-time obstacle that
  reflection passes. The manager is the very path DC-053 showed the Settings UI uses and the panel
  honours, so this would genuinely fix the variance rather than mask its symptom. Unproven
  end-to-end: a permission grant is not a successful call, and this is a modified service whose
  observer wiring already departs from AOSP, so an `app_process` reflection spike at shell UID
  would settle it without touching Tideo. Nothing is implemented and D-048's disposition still
  stands — what changed is its PREMISE, since "documented, not branched" rested on nothing being
  possible, while the costs are unchanged: a vendor-conditional branch, a hidden signature that can
  shift between releases with no compile-time warning, tier-dependent behaviour (root passes checks
  shell may not), and a call outside `SecureDisplayController`'s documented-settings discipline.
  Corrects DC-053.

- DC-055 [cited]: **"Device default" is a policy, not a value, and the read-back was converting one
  into the other (2026-09-21; AAB issue 15).** `withDeviceSnapshot` guarded the temperature
  read-back only while `nightLightCircadianEnabled`, so the instant circadian went off the guard
  opened and the next read-back copied `snapshot.temperatureK` — whatever Kelvin the D-154 ramp had
  last written — into a `nightLightTemperature` the user had deliberately left null; re-enabling
  circadian then took that sample as the night anchor, and each off/on cycle ratcheted it toward
  the 4082 K day endpoint. A null setpoint now never adopts a device number, which is the honest
  reading of the null contract the rest of the app already keeps — D-151's "no temperature opinion,
  leave the device's persistent preference alone", `DisplayTogglesViewModel` writing nothing for
  null, `SettingsDisplay` rendering it "device default" — so a Kelvin changed in Android Settings
  deliberately no longer reaches the draft while the profile delegates. The reporter root-caused
  this themselves; it is milder than it reads, since `readBackDraft` reaches only the DRAFT and the
  capture persists only once the user presses Apply.

- DC-056 [cited]: **The circadian night anchor is the DEVICE's Kelvin, and owning the key is now
  explicit state that outlives the process (2026-09-21; AAB issue 15).** `AppModule` resolved a
  null `nightLightTemperature` to the constant `NIGHT_LIGHT_DEFAULT_K` (2850), so a user sitting
  at 1500 K got a 2850 K night while `readNightLightTemperature()` went uncalled — null meant
  "leave the device alone" everywhere except the one path that most needed to know what the device
  held. The anchor is read once per ownership period and kept in its own `display_prefs` store, not
  an `AabSettings` field, because it is a device fact while `AabSettings` is the per-profile record
  that is exported, Tasker-serialised and context-merged; per-tick reads were never an option,
  since after the first write the device returns the ramp's own sample and the anchor would walk.
  `anchorK != null` IS that ownership, so release puts the displaced value back before surrendering
  it — unconditionally, `deviceTempK` being an assumption at seed rather than a record of a write;
  only once the write succeeds, with the static write suppressed while the key is still ours and an
  unwritable key never mistaken for a restored one, since an anchor that could not be restored is
  the one thing that must not be dropped; bracketing the enable flag on the side that cannot show
  the stale sample; and, acquiring, persisted before the claim, so a cancellation between the two
  loses the claim rather than the record. This revises two clauses whose premise moved: D-154's
  null hand-off left the last ramp sample on the device, and D-155 wrote no temperature on panic —
  both right while Tideo had no record of what it displaced, both now restoring it (owner decided
  the panic half, 2026-09-21). Unverified by
  construction: awaiting the store inside `stop()`'s `runBlocking` adds storage latency to
  `onDestroy`, and no test pins that or a cancellation landing inside the clear.

- DC-057 [cited]: **Night Light Kelvin also goes through the `color_display` binder, but only on a
  build observed to ignore `night_display_color_temperature` (owner, 2026-09-22, the refined option
  (c) of the 2026-09-19 question; revises D-048's "documented, not branched").** Every write still
  lands in the secure setting first; `NightLightTemperatureRoute` adds the service write only after
  a passive probe — settle 750 ms after a Kelvin the app was writing anyway, check the key still
  holds it, read `getNightDisplayColorTemperature()` — mismatches on two distinct Kelvins, a verdict
  persisted with a probe version and `Build.FINGERPRINT`, while HONOURED stays in memory, drops back
  to probing on any mismatch and is re-checked every 30 min (DC-053's open Settings screen makes the
  key observed while it is open). The gate is behaviour, not brand; the call is reflection inside
  the privileged process only — the Shizuku user service bound per operation, or root `app_process`
  running `ColorDisplayCli`, one failed `su` disabling root for the process — chosen by gpt-6-astra
  over a sentinel probe, a ramp-long binding and dropping root. On a NOT_HONOURED build an
  unreachable service FAILS the write and makes the device Kelvin unreadable, so `deviceTempK`
  advances only on a landed write, the DC-056 anchor is neither read from the stale key nor dropped
  unrestored, teardown never probes and bounds root at 3 s, and the screen says Shizuku is needed
  instead of showing an inert slider. Owner-confirmed on the OnePlus 13 (2026-09-22): Tideo now
  moves the panel's Night Light temperature, and `app_process` `get` at shell UID returns the
  service's Kelvin; a false NOT_HONOURED costs only a redundant, harmless service write.
  Corrected by DD-051.
  Per-operation binding superseded by DE-001.

- DC-058: **Shizuku cannot answer inside a main-thread `runBlocking`, and the service-off Apply
  must probe too (2026-09-22, gpt-6-astra PR-time check of DC-057).** Shizuku 13.1.5 posts
  `bindUserService`'s connection callback to the main looper, so DC-057's teardown restore —
  `stop()`'s `runBlocking` inside `onDestroy` — would sit out the 4 s bind timeout and then fail;
  a teardown write on the main thread now skips Shizuku and goes straight to root (3 s), else fails
  fast, which keeps the DC-056 anchor for the next run to restore. Separately, the service-off Apply
  passed `probe = false`, so a user who only ever pressed Apply would never earn the fallback; it
  now probes like the coordinator's writes, `probe = false` being reserved for teardown.

- DC-059: **A pause at `12 / 12 / 15` while the PWM floor holds 15 is a real foreign write that the
  rules judged correctly (owner report, 2026-09-23, OnePlus 13, 1.11.0).** The card read
  `Target 3`, `Requested → acknowledged: 15 → 15 ACKNOWLEDGED`, `PAUSED (OBSERVER)`,
  `Observed / settled / expected: 12 / 12 / 15`, `Mode at commit: Manual`, override seen about 3 s
  after the last cycle's update, repeated on unlock and again after each Resume. Everything Tideo controls is accounted for: 15 over a
  target of 3 is `applyPwmFloor` (PWM-sensitive, threshold 15), so `reduce_bright_colors` is
  engaged; our 15 was stored as asked; 12 is three domain steps off, outside the DC-005 deadband,
  in MANUAL, so `handleOverride` paused as designed and the defect is attribution, not a rule. What
  wrote 12 is not identifiable from the app (DC-007).
  → "Settled" here is a 3 ms re-read and cannot show that the 12 lasted — see DC-061.

- DC-060: **The most likely writer behind DC-059 is the OS reacting to Tideo's OWN Extra Dim
  engage.** The lead is the timing pattern: both triggers are exactly Extra Dim's off→on edge —
  `hibernate()` and the pause both `disengage()`,
  and the first cycle after wake or `resume()`'s `setInitialBrightness` re-engages it — and no
  suppression window covers that engage, whereas DC-009 already found the mode flip to be a
  brightness event on OEM builds. **A hypothesis, not a reading:** the owner's OS unlock restore
  predicts the unlock half as well and not the Resume half, and that half is recalled, not
  captured. No fix is taken on it. A longer settle window is in the rejected set, and at 3 s it
  would not cover the gap anyway. The discriminator is the Owner-queue check: toggle Extra Dim
  from the system tile while Tideo is paused and read `screen_brightness` before and after.
  → Refuted by the owner's check: Extra Dim is ruled out — see DC-061.

- DC-061: **Extra Dim is ruled out, and DC-059's "settled 12" was read 3 ms after the change, so
  it cannot show that the 12 lasted (owner, 2026-09-23).** The owner ran the DC-060 check and
  `screen_brightness` read `241` at every step, which is domain 15 at S = 4095 (DC-026): Tideo's
  own write, with no 12 (about 193) anywhere. `handleOverride` settles for `cycleTimeMs` (DC-005)
  and the card read `Cycle time (ms): 3`, so "settled" is a second read 3 ms after the first, not
  a settling observation, and a dip the OS reverts looks exactly like a lasting change. If Tideo
  was still paused during those reads, nothing of Tideo's could have put 15 back, so the 12 was a
  transient that the pause was taken on; if it had resumed, the 241 is Tideo's own write and says
  nothing about the 12, and which of the two it was is still open. A longer fixed or blanket
  settle window is in the rejected set, so any fix here is the owner's ruling, not an agent's.

- DC-062: **The owner had pressed Resume before the reads, so DC-061's `241` is Tideo's own write
  and says nothing about the 12 (owner, 2026-09-23).** Extra Dim stays ruled out, since the reads
  still spanned the tile toggle. Whether the 12 lasted or was a dip is still open, and so is the
  root cause. The next false pause settles it: read `screen_brightness` from the shell before
  pressing Resume, where about 193 means the 12 stuck and 241 means it was a dip.

- DC-063: **Tasker's dead-band is restored in `BrightnessEngine.evaluate`, and D-039(a)'s premise
  that the engine is the oracle is withdrawn.** The golden vectors test task535, task544's Java
  and task546 separately, so nothing checked the orchestration between them, and it diverged from
  task554 act1 → task544 act10–act35: no act19 stop, a band centred on the previous reading
  (100 → 30 → 100 lx left the screen on 30 lx's brightness), task535 fed this cycle's threshold
  instead of the stored `%AAB_ThreshDynamic`, act35's `par1` taken as the reading, and a first-run
  seed unlike act14's. Each now matches a transcribed oracle, `TaskerReference.lightCycle`, through
  `LightCycleParityTest`, and an act19 stop stores act20's band while writing, mapping and
  publishing nothing. act14 reads `%dynamic_threshold` before act18 sets it and Tasker maths reads
  an unset variable as 0, so a first run seeds 0 % and a zero-width band at the reading. D-039(a)'s
  "both gates use the SAME stored band" no longer describes the code, which has one band, Tasker's.
  The detail, and two related divergences left open (task618's wake path, the proximity damp), are
  in `docs/rebuild/parity_gaps.md` gap-08.
  The proximity damp is closed by DC-064.

- DC-064: **The proximity damp is Tasker's again: it changes only the reported `luxAlpha`, never
  brightness, and D-087's in-EMA port is withdrawn (2026-09-24).** task544 act29 multiplies only
  the global `%LuxAlpha`; act27 has already stored `%SmoothedLux` from the undamped α, and act33
  hands task661 the undamped `%lux_results2`, which its act2 → act24 size the animation from; the
  only other reader of `%AAB_Proximity` is the Debug scene, so in Tasker proximity is a readout.
  D-087 had read "damps LuxAlpha ×0.1" as a damp on smoothing, although the owner asked there for
  parity, so while near a return to the previous level could be act19-stopped (100 → 30 → 100 lx
  smoothed to 95, stopped, then 800 lx to 161). `evaluate` now smooths, maps and animates undamped
  and reports `luxAlpha × 0.1` on a smoothed cycle while near, which the oracle already modelled;
  `LightCycleParityTest` replays it near and `proximityNear_dampsOnlyTheReportedLuxAlpha` replaces
  the pinning test. F-G was queued as an owner decision, the owner asked this session to work it,
  and the parity rule set the direction; keeping the old damp would now be a `parity_gaps.md`
  deviation entry, and the panic gesture's proximity veto (D-116) is untouched. On-device
  behaviour is unverified (`DEVICE_TEST_SCRIPT.md` §4 now expects no slowing).
  Corrected by DD-022.

- DC-065 [cited]: **A start command reaching a running pipeline posts the live notification, not
  an empty one (2026-09-24, Tideo #130).** Every `startForegroundService` runs `onStartCommand`
  (settings saves via `ACTION_REAPPLY`, `MaintenanceWorker` every 15 min, app launch, widget,
  `ControlReceiver`, Resume), which posted "Monitoring ambient light" from an empty model, and the
  distinct-until-changed updater never re-posted an unchanged model, so in steady light the text
  stayed wrong; the worker's "no-op if already running" comment was that false premise. It now
  maps `controller.state` and the active context through the updater's own mapping, keeping the
  paused title and Resume, and posts the empty model only while the pipeline is not running;
  "Monitoring" after a wake with no accepted reading is still true. A lock serialises that post
  with the updater's and the start command reads state inside it, so any stale updater post that
  lands after it is followed by the updater's emission of the newer model. The owner reproduced
  the fault by saving a setting on the OnePlus 13 (2026-09-23), and `AmbientMonitoringServiceTest`
  reproduces it through `ACTION_REAPPLY` and a plain start. This fixes the text only and does not
  show that brightness tracking ever stopped.

- DC-066 [cited]: **Live Debug's Light Sensor card traces every light reading, so one screenshot
  separates no delivery (H1, H2), a dropped reading (F-C) and an unfinished cycle (2026-09-24,
  Tideo #132).** Each reading lands in exactly one counter: `admitted` (it reached
  `engine.evaluate`) or `rejected`, with the first failing reason and the trust setting then in
  effect. There is no "deferred" count until R6's slot, which must re-home MUTEX and COOLDOWN
  drops. The callback record is written on the listener thread and scoped to a registration
  generation, and only the claim that owns the cycle record may count, advance or settle it, so
  neither a stalled collector, a replaced listener's late callback nor a tick queued across a wake
  or restart can fake the evidence (Sol and glue review).
  Corrected by DC-069.

- DC-067 [cited]: **The light sensor registers only after the pipeline's settings have loaded,
  so the first reading after a service start is evaluated (2026-09-24, Tideo #132, F-C's startup
  race).** `start()` used to register before the consumer had read settings, and an on-change
  sensor's registration event then landed on `cachedSettings == null` and was rejected; in steady
  light nothing followed it. The consumer now registers right after the read, as `reinit()` already
  did for WAKE, and holds no early reading (that would be R6's deferred work). Registration moved
  onto the `Dispatchers.Default` consumer, so `startSensor` takes its owning job and refuses one
  already cancelled, under the same lock as a new `stopSensor`, and `stop()`/`emergencyStop()`
  cancel the consumer before the sensor: a `stop()` landing between the read and the registration
  leaves nothing registered (mutation-checked: without the owner check the test fails). With no
  listener before settings load, `SETTINGS_NOT_LOADED` is now unreachable and stays only as the
  null branch's name. Sol found three pre-existing races this does not fix: a tick queued behind a
  ScreenOff still runs after hibernate (R6's invalidation contract), concurrent `start()`/`stop()`
  are unserialised, and a cancelled listener is not joined before a WAKE re-registers.
- DC-068 [cited]: **Live runtime state is cleared by service-instance ownership, not by publish
  recency, so a running service in steady light no longer shows as stopped (2026-09-24, Tideo
  #130/#132, F-D's watchdog).** `onTaskRemoved` used to arm the S12.9d watchdog, which reset
  `LiveRuntimeState` 5 s later unless something had published since, and steady light publishes
  nothing, so the dashboard, tile and widget could show a live service as stopped. Now
  `ensureRunning` claims the state for its instance, `onDestroy` releases it and arms the 5 s grace
  with the release's generation, and the grace resets only if no instance owns the state and no
  newer claim has happened since; `onTaskRemoved` arms nothing, since the instance is still alive.
  The generation came from Sol, since without it a predecessor's timer cut a successor's grace
  short (mutation-checked), and a destroyed instance's own late publish no longer cancels its
  reset either. Left as found, both pre-existing (Sol) and outside the STALE banner redesign this
  train defers: `tearDownDisabled`'s reset on `Dispatchers.Default` can be overwritten by the
  collector's last publish until the grace reset (`publish` always sets `serviceRunning`), and a
  fresh instance shows stopped until its first publish.

- DC-069 [cited]: **A light reading that arrives while a cycle or its cooldown holds the prof760
  mutex now waits in one pending slot instead of being dropped, so the last reading of a change is
  evaluated with no further callback (2026-09-24, Tideo #132, F-C; owner, Q1 (b)).**
  This departs from Tasker, amending D-027(d) and D-039(c) through the rule review, and
  `AGENTS.md` states the invariant: a newer held reading replaces the older one, gated on accuracy
  only with the dead band applied when it is reconsidered (so a return into the band cancels a held
  excursion), the consumer reconsiders it after every event and one timer at the cooldown's end,
  a tick takes it only if it arrived before any control event queued behind that tick, and
  screen-off, pause, override, stop and a new sensor session discard it. The owner's no-ghosts
  condition is tested structurally: one slot, no cycle inside the cooldown, the newest reading
  taken, nothing superseded run, and over a 30 s flicker the final reading evaluated within one
  cycle plus one cooldown (the fence and the unbanded hold are mutation-checked). The Light Sensor
  card adds deferred (each hold) and replaced, MUTEX and COOLDOWN stop being rejections, and
  SCREEN_OFF or SERVICE_DISABLED counts a held reading lost to sleep or stop, so every reading
  still ends admitted, rejected or replaced. Sol's review added the session check that stops a
  replaced registration's late callback displacing the live reading, the count for a reading held
  at stop, and a zero-throttle timer spin fix (a wall clock behind the cooldown anchor counts as no
  cooldown), the rule review (Astra) moved the dead-band check from the drain, which ran mid-cycle
  against the old band, to the cycle's start, and a tick queued behind a ScreenOff no longer runs
  after hibernate (DC-067's first race). Ending on the final light's target needs the deferred settling path, which no test
  asserts.
  Settling path added by DC-070.

- DC-070 [cited]: **A light transition the adaptive α leaves short now settles into the dead band
  around the reading, with or without further callbacks (2026-09-25, Tideo #132, F-B; owner, Q2
  with its endpoint revised from the exact target to smoothed lux inside the stored band).**
  Repeating the reading cannot get there: task535's α reaches 0 at `S* = (R + p)/(1 − p)`, above a
  drop's band by about `d(1 + Rd)/(1 − d)` (below a rise's when `Rd < 1`), so at the default
  `DeltaFactor` 204 of 352 grid transitions stranded, 42 → 0 lx at 0.43; a settling step (an
  unchanged reading while smoothed lux is outside the band) that ends outside without moving
  strictly closer, or the 20th, lands on the nearest edge of that step's band stretched to hold the
  reading (`settlingPlacement`, `settledRange`, outcome `SETTLED`), and every progressing step stays
  Tasker's. The runtime bypasses prof760's dead band while unsettled, and after each event with
  R6's slot empty offers the latest reading its sensor session admitted as a marked continuation
  that a real reading replaces, which pause, override, screen-off and stop clear, and which counts
  only as "settling" on the Light Sensor card; between cycles `drain` refuses a held reading the
  current band refuses rather than arming a cooldown, so no timer outlives completion. Completion
  is judged on smoothed lux, so the PWM floor and super dimming settle on the perceived target
  (D-050, D-109), and 20 steps (each at most a cycle plus a cooldown) bound it where the stall rule
  alone took up to 287 at `DeltaFactor` 0.1. Sol's design review added the stretched range (0.15 lx
  gets task546's `0`–`0.1`), the drain refusal and the session scope; each protection is
  mutation-checked, and the `AGENTS.md` invariant records the departure.
- DC-071: **Tasker has no settling path: AAB stalls on prof760 exactly as Tideo did before DC-070
  (2026-09-25, XML check for Q2).** task546 centres both calls on `%AAB_LastRawLux`, act20 and act35
  passing the reading and the new smoothed lux as `par1`, which pick only the `< 0.2` case and the
  rounding; prof760 refuses an in-band repeat before task554 runs, and task90's call of task544
  with `par1 = %SmoothedLux` (prof758, L41222) cannot move smoothed lux. The only other writer is
  task618, which snaps smoothed lux to a fresh sensor read on wake, the QS toggle, the three Save
  buttons, Resume, the dimming toggle, a profile load and a context profile switch, where Tideo's
  non-wake equivalents re-map the stored value instead (parity_gaps gap-08's open task618 item).
  Why AAB seemed unaffected is unverified: those snaps, `MinBright` 10 hiding a residual under
  4 lx, or sensor jitter escaping a zero-width band at 0 lx.
