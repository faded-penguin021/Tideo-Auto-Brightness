# DEVIATIONS & DISCOVERIES LEDGER E — permanent registry (DE-001…)

> **Append-only registry — NEVER archived, compressed, or truncated.** The continuation of
> `LEDGER_D.md`, which closed at its 1000-line cap (D-153 mechanism, DA-001 line-based
> cap). Code comments and docs cite entries as bare `DE-0NN` and must always resolve here, so no
> entry may ever be deleted or summarized away. **Append new maintenance deviations as DE-001,
> DE-002, … at the bottom** — one continuous sequence, never restart numbering. Code + golden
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
> **`LEDGER_F.md`** with this same header discipline and start numbering at **DF-001**.
> The suffix advances as an odometer over A–Z without limit (`_Z` → `_AA`, `_AZ` → `_BA`,
> `_ZZ` → `_AAA`). The volumes form a chain walked from `LEDGER.md`; a volume after a missing
> link is unreachable and is not a volume, however well its name is shaped. The ladder computes
> and prints the next reachable volume name when rollover is due.
> Existing rows are never moved, renumbered, or rewritten by a rollover.

- DE-001 [cited]: **Shizuku's helper now stays bound while Tideo's process lives, so two back-to-back
  calls no longer cost a 4 s bind timeout (owner report and adb capture, 2026-10-26: on return
  from a Night-Light-off profile, 4082 K showed for ~5 s before 7308 K).** Each call unbound with
  `remove = true`, which leaves Shizuku 13.1.5's cached client connection in place; the next bind
  joined it and the old helper's death cleared it, so `onServiceConnected` never came (read from
  the bytecode). A thrown or timed-out call, a dead binder or Shizuku turning unusable releases
  with `remove = true`; a null or -1 answer keeps the helper, since it answered and a release
  would re-arm the race. The helper is `daemon(false)`, and the first call after a helper death
  can still time out once (accepted). JVM-tested against a fake that loses the bind as 13.1.5 does; on-device unverified.
  Device-verified by DE-003. Liveness check amended by DE-004.
- DE-002: **1.15.1's Night Light fix shipped as device-verified, but only the debug install
  was checked, and it did not take the release install's path, so the release still showed the
  wrong Kelvin first (owner, 2026-10-26).** DD-093 passed DD-090 on 1.15.1-debug vc31; that install
  had never learned the DC-057 verdict, so it made one Shizuku call on return, while the release
  install, holding the verdict, made two and hit DE-001's 4 s bind hang. Learned device facts
  (the DC-057 verdict, DD-077's calibration) live per install in `display_prefs`; a device check
  that depends on one first makes the debug install hold the same fact as the release install.
  Step 38b's DE-001 case does this with the app's own probe.
- DE-003: **DE-001 is device-verified: on the owner's OnePlus 13, 1.15.2-debug vc32 holding the
  DC-057 verdict from the app's own probe (owner, 2026-10-26), context-rule returns from Photos
  landed 7308 K with Night Light on in one ~0.1 s adb sample, never 4082 K or a 4 s pause, and one
  `:aab_shell` PID stayed up across them.** After a Shizuku restart a new helper bound and the
  switches still landed 7308 K; leaving the circadian profile restored 2596 K (DC-056), and a
  force-stop of Tideo ended the helper (`daemon(false)`).
- DE-004 [cited]: **The held helper's liveness check is `isBinderAlive`, a local read, never
  `pingBinder` (Astra, PR #155).** `pingBinder` is a blocking IPC that DE-001 ran on the caller's
  thread under the `serial` lock, outside the cancellable worker, so a helper that stayed alive but
  stopped answering would hang every later Shizuku call. A helper that died before its death notice
  arrives now costs that one call a null answer; the next call binds again. Not re-checked on device.
  Shizuku's own server ping in `isUsable` and the bind and unbind still run on the caller's
  thread, as before DE-001; a hung Shizuku server stays out of scope (Sol).
- DE-005: **On a Pixel the display calibration (DD-079) cannot pass, because manual brightness
  stops at the panel's High Brightness Mode transition point, so the sweep's top levels read one
  value; the failure then blames the DUMP grant (a reporter's `dumpsys display`, relayed by the
  owner, 2026-10-26).** The dump's brightness event log holds the sweep: `screen_brightness` 1 to
  150 gave 0.0 to 0.5866142 on the 0–1 float scale, `(level − 1) / 254`, while 175 and 200 both
  gave 0.63 with `unclampedBrt` 0.685 and 0.783 under `hbmMax=0.63` (`mHbmData` transition 0.63,
  `minLux` 10000), and the restore came 3.3 s after 200 was written, as the 3 s window expired.
  The sweep accepts a point only on a stable reading, so its ten points show a read source
  answered; every failure stores AAB's one `error` (DD-078), which the flash and the card both
  word as a missing DUMP grant. Any setting above about 161 shows 0.63 on this panel, Tideo's own
  curve included, and only Adaptive Brightness at 10 000 lx or more may pass it
  (`mIsHbmAllowed=false` in manual); below that, Adaptive is capped at 0.377495 under 1000 lx and
  0.5353106 under 6000 lx. The dump names neither the model nor the build, so it is not shown to
  be DD-087's crDroid Pixel 9 Pro.
- DE-006: **On DE-005's Pixel, `screen_brightness` is linear in light while Android's slider is
  perceptual, so Tideo's lowest step skips the dark range: setting 1 is 0 % of the slider at
  2 nits and setting 2 is already 14 % at about 8 nits (owner, 2026-10-26, from
  AdvancedAutoBrightness issue 26, whose body was not read here).** The dump's manual events give
  the float as `(setting − 1) / 254` and nits as about 2 + 1584 × float, and their slider
  percentages match AOSP's HLG gamma curve from 0 to the 0.63 ceiling at every logged point
  (setting 4 at 24 %, 5 at 27 %, 15 at 51 %, 100 at 91 %, 150 at 99 %). From that curve, settings
  2, 3 and 14 sit at 14, 19 and 49 % and 161 at 100 %, so half the slider lies between settings 1
  and 14, and 162 to 255 add nothing. Under Adaptive Brightness the slider's top falls to
  0.377495 below 1000 lx, so a float shows higher there: 0.010567754 is 22 % in manual, 29 % in
  auto. No integer setting reaches between 2 and 8 nits; only a float write can.
- DE-007: **In sunlight on the owner's OnePlus, `cmd display get-brightness 0`, `screen_brightness`
  and `mCachedBrightnessInfo.brightness` stop at 4095 while `mScreenBrightness` passes it, so
  neither `get-brightness` nor BrightnessInfo reads High Brightness Mode there and `dumpsys
  display` stays the readout's source (owner's 2 s probe, 2026-10-28).** Over 20 s all four rose
  together from 1734.0 to 3019.0, `get` reporting the setting's 0–4095 value; from the fourth
  sample the three held 4095.0 while `mScreenBrightness` climbed from 4111.0 to 4174.0, within
  DD-083's 4674 range maximum. So the setting tracks Adaptive Brightness (DD-083) only up to the
  normal maximum, and `get-brightness` returns that setting, as AOSP's `getBrightness` does. The
  mode and the build were not logged; whatever drove the panel past 4095, the other three did not
  follow it. This adds no unit to the Pixel calibration plan, and gates the faster-Shizuku plan's
  BrightnessInfo source on a sunlight re-measurement under ColorOS 17, since on this build it
  would cap the readout at 255 and DD-081's flash would never fire.
  Its mode, AUTOMATIC under Tideo's hand-off: DE-008.
  → Re-measured on ColorOS 17: BrightnessInfo's other field, `adjustedBrightness`, does pass 4095, see DF-033.
- DE-008: **DE-007's probe ran with Tideo running and handed off to Adaptive Brightness above
  65 000 lx (owner, 2026-10-28), so Android was in AUTOMATIC under the hand-off (DD-073), the
  state in which the HBM readout runs (DD-077).** The setting that followed the panel up to 4095
  was therefore OPlus's auto value (DD-083), and `get-brightness` and BrightnessInfo stop at 4095
  exactly where the readout needs them. The build was still not logged.
- DE-009 [cited]: **All nine workflows move from `ubuntu-24.04` to `ubuntu-26.04`, still an exact
  image and never `ubuntu-latest`, on 2026-10-28 while GitHub's `latest` rollout still runs (owner's
  queue answer (a), timed by the owner; DD-068).** The change is the twelve `runs-on` labels and
  `build.yml`'s pin comment, nothing else in the workflows, and its acceptance is RUNBOOK §8's: full
  CI green on the PR on 26.04 (`Build`, CodeQL, Release preflight and the four `F-Droid
  compatibility` jobs), the reproducibility job above all. `release.yml`, `release-signing.yml`,
  `clean-dist.yml` and `translation-badges.yml` run only on a tag, a dispatch or `main`, and
  `redirect-external-prs.yml` runs the base branch's copy, so no PR runs them on the new image; of
  the preinstalled tools they lean on, `gh` and the SDK's `apksigner` (`release.yml`), `apksigner`
  (`release-signing.yml`) and `python3` (`translation-badges.yml`) first run there after the merge,
  while `fdroid-compat.yml`'s `pipx`, `docker`, `sudo` and apt run on the PR. The reproducibility
  job compares entry contents, not zip framing, which is where a host image would differ, so the
  first release's F-Droid verification is the full proof.
- DE-010 [cited]: **Astra High reviewed the codemap plan before any code (relayed by the owner,
  2026-10-29): two blockers and seven should-fixes, all accepted.** The blockers: brace depth 0
  does not find top-level Kotlin declarations, since `DynamicScaleInput`'s constructor properties
  sit at depth 0 inside its header's parentheses, so the scanner counts nesting across `()`, `[]`
  and `{}`; and its answers are lexical reference candidates, never semantic usage, so an empty
  one means none were found in the scanned scope, not that nothing uses a symbol. The
  should-fixes add a byte-level determinism contract, a symbol identity of package plus name with
  ambiguity failing closed, loud failure on malformed input, `write` and `check` built before
  they are measured, a reproducible first-parent churn replay that reports its exclusions, ledger
  joins that name their citing files, a probe baseline isolated from the plan, and the keyword
  heuristic as a query first. The harness-fit finding was widened: `AGENTS.md`'s Harness section
  already requires a new repo-local script to be named in `RULE_FILES` and the HARNESS_LOCAL split
  table in the commit that adds it, so the scanner's first unit carries that under rule review
  and wires its tests into `verify.sh`, which puts code units on the full ladder. Astra's D1–D4
  recommendations match the plan's, with D3 now the query-only option, and went to the Owner
  queue as recommendations, not decisions.
- DE-011: **A second review of the revised codemap plan, by ChatGPT (relayed by the owner,
  2026-10-29), found no blockers and three residual gaps, each taken as an amendment rather than
  new machinery.** The map relates files only through anchors and references, so two readers of
  one `AabSettings` field look unrelated; the plan had deferred a settings-field scan until its
  seed-and-measure unit showed such a coupling, but no unit measured it, so that unit now does.
  Two solar symbols were too easy a real-tree check, so the reference unit's corpus adds a
  callable reference (`::hourToHhmm`, same package, no import), an extension call, a nested-type
  import and `ThresholdConfig`'s two packages as expected non-matches, and identifiers after `.`
  or `::` stay candidates because an extension call looks like member access. A feature nobody
  registers stays invisible, since the guard proves only that declared anchors exist; that
  residual is disclosed in the plan and left unguarded, as the review advised.
- DE-012: **The owner decided the codemap plan's four questions by taking every recommendation
  (2026-10-30), which were also Astra's.** The author regenerates the map and CI only checks it
  (D1 (a)); the feature-level map is committed (D2 (a)), provisionally, since the plan's replay
  can still turn it to anchors-only; the keyword heuristic is a query only (D3 (b)); and the plan
  adds its own `AGENTS.md` sentence (D4 (a)).
- DE-013: **Codemap Unit 5 seeded five features and measured them (2026-10-30): the map changes
  in few merged snapshots, so D2 stays (a), and keyword leads are mostly noise, so D3 stays (b).**
  The plan's 14 seed anchors missed owners, since an anchor is a symbol and a file reached only
  through a co-declared type, a lambda wired in `AppModule` or an owner's own dependency stays
  outside; the registry now holds 45 anchors (42 symbols, none qualified), circadian, contexts,
  handoff, night-light, privilege and super-dimming have 29, 29, 23, 18, 19 and 21 member files,
  100 in all, and `AppModule` is in all six (4, 2, 2, 6, 1 and 1 anchors), `AmbientMonitoringService`
  in four. Four names are declared in two packages, and the tree holds 0 ambiguous candidates.
  `suspects` gave 205 leads on the seed (contexts 80, mostly through `override`, a Kotlin
  modifier) and 82 on the final registry (20, 5, 16, 14, 6 and 21): 1 second implementation
  (`circadianDimMultiplier`, light-refactor finding 6), 6 missing anchors or edges and 75 noise,
  while findings 1, 3 and 5 sit inside a feature or in a consumer, where it never looks. Over 30
  first-parent snapshots back from `origin/main` at `282c95f` (not shallow), 6 of 29 pairs changed
  an eligible feature, 8 of 99 eligible feature-pairs (privilege 4, super-dimming 3, night-light
  1), with 75 excluded where an anchor did not exist yet (circadian 19, contexts 19, handoff 22,
  night-light 15). Owners read 0–11 `AabSettings` fields and 7 of their 83 outside readers are
  couplings a `feature` answer misses, only finding 6's sharing logic, now that `ProfileApplier`
  (finding 4, a list overlapping `mergeProfile`'s) is anchored, so the settings-field scan stays
  deferred; `check` and `--anchors-only` each take ~1.3 s.
- DE-014: **On a POCO F4 (HyperOS, Android 14) `config_screenBrightnessSettingMaximum` reads 4095
  while Android reads `screen_brightness` on 0–255, so Tideo writes every level about 16 times too
  high (a reporter's fork, commit `1957d5e`, and their replies in its comments, relayed by the
  owner, 2026-10-31).** At 0 lx Tideo's domain 3, 2 and 1 went out as 48, 32 and 16, and
  `dumpsys display` showed 0.18503937, 0.122047246 and 0.05905512, which are 47/254, 31/254 and
  15/254, AOSP's `(setting − 1) / 254`, where a 0–4095 reading of 16 would show about 0.0039. The
  panel's spline (2, 500 and 900 nits at 9.7704E-4, 0.49975574 and 1.0) puts that floor at about
  60 nits instead of 2, and from domain 16 up every write reaches 256 or more, so at about 3 800 lx
  the dashboard's 49 went out as 787 and the screen sat near full. Tideo reads back on the same
  wrong scale, so Live Debug's write card stays `ACKNOWLEDGED` and only `Settings API max: 4095`
  shows it. The reporter's build with the scale forced to 255 shows `Settings API max: 255` and
  10 → 10 with the screen following the dashboard over a few hours, while its display calibration
  still fails, even with longer `dumpsys` and stable-read limits, for a reason not yet found. This
  is the hardware DC-026 called nobody's, but the reverse of DC-019's case, since the config
  overstates the scale and `context.resources` would return the same 4095.
- DE-015: **A plan review relayed by the owner (2026-10-31), read against `c687a84`, found that a
  plateau at the top of the display-calibration sweep proves saturation, not the High Brightness
  Mode threshold, and both calibration plans now take all six of its findings.** A plateau above
  level 128 that holds at 255 cannot tell an HBM transition from a device-configured thermal cap
  or a stuck reading, and DE-005's Pixel throttling near level 98 bounds only that Pixel, so a
  plateau becomes the threshold only when the dump shows a transition point equal to it and no
  other cap in force. Accepting a ceiling before persisting it would let one release store ceiling
  records that later builds read as legacy, extrapolating to about 1150 until each user
  recalibrates, so the boundary is stored with the ceiling and its readout ships in the same
  release. The HBM flag is set from the rounded readout, after an early return while that readout
  is unchanged, so a raw of 0.6301 over a 0.63 boundary still shows 255 and never sets it; a
  stored boundary must be compared with raw. A failed first level with no reading is not a
  permission failure, since timeouts and missing or unparseable fields produce it too, so
  permission advice needs every source shown unavailable, and readings lost midway are their own
  cause. The Pixel plan became the shared calibration plan; the HyperOS findings are DE-016.
- DE-016: **DE-015's review found two errors in the HyperOS scale plan, both now fixed there: its
  scale checks contradicted its own ceiling hypothesis, and its timing argument excluded a cause
  without measurements.** Under H1 the POCO F4's panel holds about 0.49976 from setting 128 up, so
  a correctly scaled request of 200 fails a check expecting `(requested − 1) / 254` from
  `mScreenBrightness`, and `mScreenBrightness × 254 + 1` cannot rebuild a setting above the clamp;
  the scale is now judged at 25, 50 and 100, saturation separately, and above a ceiling the
  app-facing setting is compared with the request, apart from the applied panel value. That the
  fork's 12 s window and 15 s dump limit still failed does not clear a slow read, because nothing
  was timed and one app read may fall through DUMP, root and Shizuku, each with its own limit,
  which a shell `time dumpsys display` does not measure. H1 and H2 are hypotheses, not the list of
  causes; the corrected build's trace of each read's source, field, raw and elapsed time settles
  which, and no limit is raised without it. The review backed D1 (a), 0–255 for the app-facing
  setting, as Tideo's supported contract and Android's documented range rather than proof that
  every OEM build conforms.
- DE-017 [cited]: **The POCO F4 reporter filed the HyperOS scale report as issue #157 (2026-10-31, relayed
  by the owner); it confirms DE-014 and adds four facts.** At 0 lx in manual mode its dump shows
  `mCachedBrightnessInfo.brightnessMax=0.49975574`, equal to `hbmTransitionPoint` and to
  `mHbmData`'s transition with HBM from 6001 lx, the cap DE-005's Pixel shows at 0.63, while the
  excerpt carries no `brightnessMaxReason` and no sweep has shown a plateau. `adb shell settings
  get system screen_brightness` returned 16, the value Tideo wrote, so on this phone the shell and
  the app share one scale, unlike DC-025's OnePlus. Calibration failed on 1.15.0 with DUMP granted,
  which proves nothing about reading, since every sweep level from 25 up is written as 401 or more
  and the readings stop rising by level 50, while the fork's failure with 12 s and 15 s limits
  fits a plateau from level 128, which fails at level 150 at any window length. Shizuku 13.5 ran
  with Tideo unauthorised, because Tideo asks only from onboarding's elevated step and Privileged
  Display's grant card, both hidden at ELEVATED (`OnboardingScreen.kt:368`,
  `PrivilegedDisplayScreen.kt:154`), so an adb-elevated user never gets a Shizuku runtime use and
  the dump's Shizuku leg returns without binding; the owner routed that gap to the faster-Shizuku
  plan's one-tap-grants unit. The issue's proposals are a settings-scale choice, the HyperOS plan's
  D1 (b), and comparing the dump against both scales, which is learning the scale from the device,
  declined by DC-026.
- DE-018: **The owner decided the HyperOS scale plan's D1 (a) and D2 (b) (2026-10-31): Tideo will
  treat `Settings.System.SCREEN_BRIGHTNESS` as 0–255 on every device, and override points saved
  under the 16-fold bug stay.** D1 (a), "Yes d1a sounds good", takes the recommendation, so the
  scale unit drops the `config_screenBrightnessSettingMaximum` lookup that DC-026 kept, as
  Tideo's supported contract rather than proof that every OEM build conforms (DE-016). D2 (b)
  overrides the recommendation to clear those points once on the fixed build's first start: "the
  override points can be removed or naturally roll out the 50 fifo window". Read at `465f7bf`,
  `OverridePointStore` keeps the newest 50 (`MAX_POINTS`, task561's cap) and the curve chart
  deletes one point per tap, so a HyperOS user's points about a sixteenth too low feed the curve
  wizard and the chart's overlay until new overrides or taps remove them, and the unit carries no
  migration or marker.
  Amended by DE-065.
- DE-019: **If a device is shown to read the app-facing `SCREEN_BRIGHTNESS` on 0–4095, as its
  `config_screenBrightnessSettingMaximum` says, the fix is the HyperOS scale plan's D1 (b), a
  scale choice shaped as below; the owner asked for this row (2026-11-01) so that report needs no
  fresh decision, and D1 (a) stands until one arrives (DE-018).** A shell `settings get` reading
  4095 is not that evidence, since DC-025's OnePlus reads 4095 there while its app reads 0–255;
  the evidence is Tideo's own requests of 25, 50 and 100 showing about n/4095 in `dumpsys display`
  instead of AOSP's (n − 1)/254, the inverse of DE-014's table. The choice cannot be automatic:
  the F4 reports the same 4095 config and reads 0–255 (DE-014), learning the scale stays declined
  (DC-026), and a model check needs a release per device and turns silently wrong once an OEM
  update fixes the framework. Its shape is a default of 255, the other option being the device's
  config shown with its number, offered only where that config is not 255, kept out of
  `SettingsBackupAgent` because a 4095 choice restored onto an F4 recreates DE-014, with override
  points saved before a switch left to roll out as D2 (b) ruled. Applying it amends DE-018's D1 to
  (a) plus (b) in a row of its own; DisplayManager is not the fix (DE-020).
- DE-020: **DisplayManager's `setBrightness`, public from API 36.1, is not the fix for DE-019's
  device, read at `45c266c` against the faster-Shizuku plan's record of that API.** Its gate
  misses every device below Android 16 QPR2, the Android 14 F4 among them, so the scale choice
  would be needed anyway. It fixes writes only, while `read()`, which the uncalibrated hand-off
  readout also uses, `BrightnessObserver`'s override check and the self-write echo matching
  (DC-002…DC-008, DB-082) all read the int setting, which on such a device still needs the scale.
  The only unit that plan records, `BRIGHTNESS_UNIT_PERCENTAGE`, is the slider's perceptual scale
  over the current range, where Tasker's domain is a linear 0–255 int write (task696/698), so
  converting would mean modelling an OEM-variable gamma curve. The API stays with that plan's
  optional finer-steps unit, which reopens DC-026 on its own terms; on API 36.1 and up its
  permission-free `getBrightness` could at most help a user pick DE-019's choice as a Live Debug
  readout that never feeds the conversion.
  Corrected by DE-035.
- DE-021 [cited]: **Codemap Unit 6 wired `scripts/guards/codemap.sh` into the ladder, fail-closed,
  running `codemap.py check` against a committed `codemap/map.json` (D2 (a)); D3 stays (b), so the
  map carries no `unanchored` list (2026-11-01).** Every non-zero status from the tool becomes
  exit 1, so none can read as the ladder's WARN tier, and the map is pinned LF in
  `.gitattributes` because the comparison is byte for byte. Its holes (a deleted anchor, an
  unregistered feature, an unstaged file) are left to review.
- DE-022: **Codemap Unit 8 probe, one run each and an anecdote, not a measure (2026-11-01): with
  the map, a fresh Opus 5.5 subagent ran `features` and `feature` unprompted and met four of five
  criteria, as the baseline at `282c95f` did without it; the plan is closed.** The task was to
  plan moving Night Light's evening ramp from sunset to civil dusk. Both changed only
  `CircadianWindowProvider` among `SolarCalculator`'s three callers, kept the context rules'
  sunrise and sunset, and added no solar computation. The probe newly named DD-061's acquisition
  rules as unchanged, but read `ContextSolarTimes` only by grep and never opened `CircadianChart`,
  which the `feature` answer listed, so it failed the read-all-three-callers criterion that the
  baseline met. Because the queries were found unaided, no session-start feature list or edit-time
  hint was added, and the settings-field scan stays deferred (DE-013). The plan's other exclusions
  stand with it: no parser dependency (SCIP, tree-sitter, Kotlin PSI), no CI commit of the map, no
  committed symbol-level graph, and no LLM audit in the ladder.
- DE-023 [cited]: **Tideo treats `Settings.System.SCREEN_BRIGHTNESS` as 0–255 on every device and no
  longer reads `config_screenBrightnessSettingMaximum`, overruling DC-026's "the lookup stays"
  (HyperOS scale Unit 1, 1.15.3 / vc33, 2026-11-01; D1 (a), DE-018).** It starts from the
  reporter's fork commit `1957d5e`, cherry-picked with `bnoeu` as author and only its
  `settingsApiMaxOverride = 255` line kept; the unit's second commit dropped that seam and the lookup, so
  writes and reads clamp to 0–255 and Live Debug's `Settings API max` reads 255 everywhere. A
  device whose config said 255 gets the same writes; DE-019 holds the fix for a device shown to read
  a wider scale.
  Amended by DE-065.
- DE-024: **The owner trimmed the HyperOS scale plan's Unit 2 to the reporter's days-of-use report
  and one slider check (2026-11-02), since the reporter's evidence already covers the rest.** On
  the F4, Unit 1's build (DE-023) writes and reads as the reporter's fork build did: with a
  maximum of 255 the old conversion was already the 0–255 clamp Unit 1 applies on every device,
  and the fork's two other changes touch only calibration's dump reads. The scale needs no
  re-test, because the release build's floats are exactly 15/254, 31/254 and 47/254 (DE-014), and
  the floor follows from it. Nothing shown covers the read side, that HyperOS's slider writes the
  0–255 scale, so the reporter drags the slider low and compares `settings get` with
  `mScreenBrightness × 254 + 1`, which is safe on the F4 because its shell returned the 16 Tideo
  wrote (DE-017), unlike DC-025's OnePlus. The F4's calibration trace and failed-run dump check
  calibration rather than the scale, so the calibration plan's device checks ask for them instead.
- DE-025: **RUNBOOK playbook 9 on 1.15.3-debug vc33 (2fefbbe, owner's CPH2653, 2026-11-01..02):
  17 of 20 auto rows pass or skip by rule, s02_10b is open on timing, and the wake pair was not
  run; no Tideo defect found.** The first run failed six rows while the owner used the phone and
  a crowded shade pushed Tideo's actions off screen; reruns untouched passed five, one failing
  once on a uiautomator2 HTTP 500 first. s02_10b failed twice when the ambient light moved Tideo's
  target mid-step (expected 33 against a settled 29); it needs steady light the owner could not
  give. Step 7 found context rules, a baseline, daltonizer 13 → 11 and Night Light 4082 → 1133
  from a day of the owner's use after the run, so the closing preflight skips 18 rows until
  `contexts` is confirmed.
- DE-026: **RUNBOOK playbook 8 gains step 5: a bumped action line in a workflow no PR runs
  automatically is covered at PR time only by a step using the same SHA that ran, not skipped,
  in a job the PR's checks list, and a pin no PR-run workflow carries goes to the Owner queue
  with the check that settles its first run (owner, 2026-11-03).** Running the playbook on
  Dependabot's #159 found that "full CI green on the PR" never executed its bumped lines in
  `release.yml` and `release-signing.yml`; the same three SHAs had run in `build` and
  `fdroid-compat` steps, so the step records which job covered each line rather than calling the
  file validated. The fresh-context rule review added that a dispatch runs the file at the ref it
  is dispatched on, so `release-signing.yml`, which only signs and uploads an artifact, can be run
  on the PR branch, while `release.yml` attaches to a real release and `redirect-external-prs.yml`
  waits for an outside contributor's PR. The step's commands run on the PR's head tree and match
  only a two-space `pull_request:` line, so a filter or `if:` that skipped a PR is settled against
  its checks by hand; `actions/github-script` and `softprops/action-gh-release` were the two pins
  they listed on 2026-11-03.
- DE-027 [cited]: **Calibration D2 (a), D3 (a) and D4 (a) are decided (owner, 2026-11-04): above a
  verified boundary the readout keeps AAB's slope, each failure cause gets its own message, and a
  plateau the dump does not corroborate fails the run.** D2 (a) was chosen over the recommended
  (b) on purpose, so the calibration plan's Unit 3 keeps only the raw-based HBM flag. The F4
  reporter's manual sweep on #157 holds 0.49975574 from setting 128 up, its dump's transition
  point, with `brightnessMaxReason =0`, so the F4 is a confirmed ceiling case. That dump ran under
  battery saver, where every reading is 0.9 times the normal one (`screenLowPowerBrightnessFactor`)
  and the plateau no longer equals the printed transition point.
- DE-028: **Display calibration refuses to start while battery saver is on, with a message that
  says why (owner, 2026-11-04).** Battery saver scales every reading (DE-027), so a sweep under it
  would store points 10 % low or fail an honest ceiling's corroboration. The check runs once,
  before the first write; switching battery saver on mid-sweep or during a later readout is
  accepted, not checked.
- DE-029: **A display calibration logs what it saw under logcat tag `TideoCalibration`: one line per
  level with each read's source, status, field, raw and elapsed ms, the answering dump's ceiling
  lines, and a summary (calibration plan Unit 1, 2026-11-04).** Sources now report unavailable,
  failed, no field or a sample, so a later unit can tell a missing grant from a slow or empty
  read; reads, sources, windows and outcomes are unchanged. The filter keeps up to 8 ceiling
  lines apart from the 32 brightness lines, so the Shizuku helper's version moved from 4 to 5.
  Shizuku turning unusable still releases the held helper (DE-001).
- DE-030 [cited]: **A display calibration whose readings hold on the previous point for a whole
  window, at level 128 or above, writes 255 for one more window and stores `255:<plateau>` with
  `display_calibration_hbm` only when the dump corroborates it; otherwise it fails (calibration
  plan Unit 2, D1, D4 (a), 2026-11-04).** This departs from `_CalibrateDisplayRange`, which fails
  every plateau (DD-078). Corroboration needs at least one printed transition point
  (`hbmTransitionPoint`, or `mHbmData`'s `transition:`) and every printed one equal to the
  plateau, while `brightnessMax` and `brightnessMaxReason`, spaced `=` included, are checked only
  where the dump prints them, so the Pixel's unchecked dump cannot block it. A plateau first seen
  at 255 still gets its own window at 255 (Sol).
- DE-031 [cited]: **With a stored `display_calibration_hbm` boundary, the hand-off's HBM flag follows
  `raw > boundary` on every read, even when the rounded readout is unchanged; a record without it
  keeps AAB's `level > 255` (calibration plan Unit 3, D2 (a), 2026-11-04).** AAB's slope rounds raw
  just past a 0.63 boundary to 255, so the rounded test would never fire there (DE-015). The readout
  formula is unchanged, so this Pixel's 1.0 reads about 1150; Units 2 and 3 ship in one release.
- DE-032 [cited]: **A failed display calibration stores and shows its cause, one message each,
  with DUMP, root and Shizuku advice only when every source was unavailable at the first level;
  battery saver refuses the run before anything is written (calibration plan Unit 4, D3 (a),
  DE-028, 2026-11-04).** `display_calibration` keeps AAB's `error` (DD-078), and the new
  `display_calibration_error` holds the cause; an `error` stored without one reads as the neutral
  `NO_READING`, since its cause was never established. The battery-saver refusal also skips the
  Set Initial Brightness that follows a run (Sol).
- DE-033: **Android 17 QPR2 (API 37.2, Pixel first, 2026-11-10) lets the Quick Settings slider
  move brightness while an app holds a window brightness override, which earlier builds refused
  as "controlled by the top app"; whether the drag writes `screen_brightness` is unconfirmed
  (2026-11-11).** Tideo sees a manual change only through `BrightnessObserver`'s watch on that
  setting, so a temporary override, which the announcement's "normal brightness behavior
  automatically resumes" suggests, goes unseen, while a persisted one would pause auto mode and
  show the Resume card like any manual write. Neither Google's QPR2 release notes nor the
  37.1→37.2 API diff mention the slider; the diff adds only `screenBrightnessUnit`, defaulting to
  RAW, to `LayoutParams` and `BRIGHTNESS_UNIT_RAW` to `DisplayManager`. The Tools power-draw sweep
  drives its own dialog window's `screenBrightness`, so on QPR2 a slider drag over that dialog
  spoils the measurement instead of being refused. It settles on a QPR2 Pixel, which the owner
  does not have (DD-087): with an app forcing brightness, drag the slider, compare
  `adb shell settings get system screen_brightness` before and after, and look for the Resume
  card; no code changes until then.
- DE-034: **Android 17 QPR2's colour-correction change reaches Privileged Display's daltonizer
  toggle only in how it renders: the protan matrix is fixed and the modes are renamed in
  Settings, with no change to the keys Tideo writes (2026-11-11).** The 37.1→37.2 API diff lists
  no `Settings.Secure` change, so `accessibility_display_daltonizer` and its `_enabled` key, with
  modes 0, 11, 12 and 13, still mean what `SecureDisplayController` writes. On a QPR2 build mode 11
  (`pd_daltonizer_protan`, "Protanomaly (red–green)") shows reds less brown or grey than before,
  and that label may no longer match the new Settings wording, which no source quoted. The rest
  of the release touches Tideo only at the edges: Developer options cannot be switched on during
  a call with an unknown number, which stalls ELEVATED setup over adb in that case alone, and an
  installer without "install apps" now gets a one-time-or-always dialog, which eases installing a
  GitHub APK. Tideo targets SDK 36 and QPR2 promises no behaviour change, so nothing here needs
  code.
- DE-035: **DE-020's "only unit" is no longer the whole picture: API 37.2 adds
  `DisplayManager.BRIGHTNESS_UNIT_RAW`, "the system range [0.0f, 1.0f]", device-dependent and
  possibly unlike the slider's percentage (2026-11-11).** A raw unit would spare a finer-steps
  write from modelling the slider's gamma, but whether `setBrightness` accepts it is unconfirmed,
  and it exists only from 37.2, which is Pixel first and absent on ColorOS 17 and the F4. DE-020's
  conclusion stands: the read side, the override check and the echo matching all read the int
  setting, so DisplayManager is still not the fix for DE-019's device. The faster-Shizuku plan's
  finer-steps unit carries the option behind its device gate.
- DE-036: **A re-read of the light-refactor plan against `2ccac7e`, three weeks after it was
  written, found its seven findings still true and three of its statements wrong; the owner
  accepted the corrections (2026-11-11).** It called the brightness conversion path frozen and
  cited DC-011, an unrelated row: the freeze was DC-019's, it ended with DC-026's ruling, and
  DE-023 has since overruled part of that ruling, so its Decided non-items entry would have
  declined what DE-019 already authorises and now says only that the three brightness APIs keep
  separate contracts. Its hand-off unit proposed a new helper where
  `HandoffRules.effectiveThreshold` already sat in `:domain`, tested and with no production
  caller, and its shared global-fields helper was listed as no behaviour change although manual
  load and import take `setupTitle` and `schemaVersion` from the incoming profile where a context
  swap keeps the current ones. Two design changes came with it: the dimming coordinator publishes
  its own readout, because `PanicHandler` holds no pipeline state and eight call sites would each
  have had to zero it, and it takes the dim multiplier as its input so the engine-sourced unit
  changes no signature. A spec-only plan's retained-decision list is a claim about the ledger on
  the day it was written, so re-read it against the tree and the rows it cites before its first
  unit runs.
- DE-037: **The Pixel reporter confirmed on AdvancedAutoBrightness issue 26 that calibration
  completes with no error on the 1.15.3 / vc33 debug build (2026-11-05); High Brightness Mode is
  still unseen there, because no day has been sunny enough.** The calibration plan's first Pixel
  check is only partly met, since no trace, timing or `sdk_full` was sent, and its direct-sun
  check stays open with that reporter. The F4 reporter has not
  answered the trace request on #157 since 2026-11-05, so the HyperOS plan's Unit 2 and the F4
  checks have no new evidence. On 2026-11-12 the owner wrote on #157 that, with no reply, they
  will merge this train, close #157 and release around 2026-11-14/15, and the reporter may reopen
  it. The open reporter checks therefore do not block the release.
- DE-038 [cited]: **Live Debug gains the Night Light card the owner added to AAB's debug page
  (owner, 2026-11-14).** It shows Night Light on or off, circadian adjustment on or off, and the
  colour temperature of the active mode — with circadian off the effective setpoint
  (`%AAB_NightLightTemp`, "Device default" when unset), with it on the Kelvin the ramp last landed
  (`%AAB_NightLightTempCirc`, "Waiting for the next update" until one lands), and a dash while
  Night Light is off, as AAB shows nothing — reading the settings from the live store, which is the
  effective truth (D-170). After each circadian write attempt `DisplayTogglesCoordinator` publishes
  `deviceTempK` to `LiveRuntimeState.nightLightRampKelvin` if the write succeeded, the coordinator
  is still started and the device has Night Light, and null otherwise; it publishes null when
  tracking ends (below ELEVATED too), on stop and on panic, `reset()` clears it, and a swap whose
  ramp equals a `deviceTempK` the seed assumed rather than wrote shows it unverified until the
  recheck tick 5 s later reads the device. Like `setCalibrating`, the setter is not owner-gated
  (DD-055), because `stop()` and `panicReset()` clear `scope` before taking the mutex and the
  publish refuses a value once it is cleared. Two departures from AAB: the card says Tideo is not
  applying Night Light while the service is stopped or below ELEVATED, because the setting alone
  would read as applied; and the temperature shows the setpoint as set, not clamped to the device's
  range, as AAB shows the variable. A fresh-context review (Fable 5.2) found the published Kelvin
  could outlive a failed write and appear on a device with no Night Light, both now fixed with
  tests, and noted outside this card that `stop()` cancels the effective-flow collector without
  joining it, so an emission already resumed could still write after the restore (the D-139
  class), not reproduced and left for its own unit.
- DE-039 [cited]: **Every version bump re-checks `MATH_EXPLAINED.md`: re-pin its intro version and §15
  links, and fix each section changed since its pinned release (owner, 2026-11-16; RUNBOOK
  playbook 6).** The guide stayed pinned to 1.15.0 through releases 1.15.1–1.15.3, so §10 still
  described calibration failures as a DUMP-permission problem after DE-032 gave each cause its own
  message. The diff starts from the guide's own pin, not the latest tag, so a skipped bump cannot
  hide a release; the PR template's Release impact comment asks for the outcome, re-pin included.
  Prose-only by choice: no guard yet compares the guide's version with `versionName`.
- DE-040: **Issue #161 asks to stop Tideo's flashes appearing over other apps; the owner asked for a
  plan, `docs/plans/FLASH_VISIBILITY_TOGGLE.md`, and waived the README's AAB-first rule for it
  (owner, #161, 2026-11-17).** Whether a background flash shows is decided by whether Android has
  destroyed Tideo's activity, not by any choice: `AabFlashHost` registers for its composition, so a
  stopped activity swallows every flash in an invisible pill and a destroyed one lets D-093's plain
  toast draw over other apps — read from the code, unconfirmed on a device. Live Debug's
  Accessibility check compares setting entries as strings with the long component form, so a
  short-form entry would read Off with the service on, as the owner saw; the cause awaits the
  owner's `settings get secure enabled_accessibility_services`. Defaulting flashes to inside-Tideo
  only is not a cleanup: AAB flashes everywhere (G2R-F50) and D-093 chose the background toast,
  though the card's "Off (foreground only)" label and D-058's wording say otherwise. The plan
  leaves that default (D1), the toggle's scope (D2), its place (D3) and the context-load flash's
  untranslated text (D5) to the owner, and stores the toggle outside `AabSettings` (D4, as D-157).
  → D1–D5 decided: DE-041.
- DE-041: **#161's flash decisions (owner, 2026-11-17): one global setting with three states —
  On (the default: over other apps, as AAB and D-093), Off (outside Tideo) and Off (everywhere) —
  on Live Debug's flash card, in its own Preferences store rather than `AabSettings` (as D-157).**
  The state governs every flash through `AabFlash`, the in-app confirmations through `Toaster`
  included, so Off (everywhere) also silences the message a button press shows; the manual override
  keeps its heads-up notification, and a debug category picked under it shows a note instead of
  being overridden. The context-load flash's text moves into `strings.xml` as a translatable
  `flash_context_loaded`, and `HardcodedStringCheckTest` scans `AabFlash.show("`. Until the store's
  first value arrives, `AabFlash` behaves as Off (outside Tideo), so neither off state can leak a
  cold-start toast over another app. `docs/plans/FLASH_VISIBILITY_TOGGLE.md` Units 2 and 3 carry it.
- DE-042: **AMH 15.1.0 -> 17.0.0 (2026-11-19): the six binding sections moved VERBATIM from our
  runbook into `docs/PROTOCOLS.md`, not from the seed, so every local edit arrived by
  construction; the seed's new items 10–12 and review sentences were then added with "adversarial
  pass" read as our glue-review pass.** The owner declined Claude Code's sandbox here, as sessions
  already run in a Docker container (no `sandbox` block, no `bwrap socat` in `REQUIRED_TOOLS`). Every `amh-init.sh` run writes `ci.yml` again, and
  it was deleted again, as `docs/HARNESS_LOCAL.md` records. The machine-mode guard installed on
  2026-11-09 matched no release tag (measured: `sha256sum` against amh-v16.1.0, 16.1.1 and 17.0.0;
  `diff` 13 lines from 16.1.1), so a copy's version cannot be read from its install date.
- DE-043: **The light refactor is pre-approved to run hands-off from the plan-runner (owner,
  2026-11-20): Units 1–8 need no go-ahead and no phone, and Unit 9, the owner's phone check, is
  last.** Units may raise a module's comment budget by what they add, under `codex.sh rules`,
  because every module sat exactly at its budget. The train runs this plan before the flash plan,
  and the flash plan's Unit 1 makes the train's one bump. A Sol re-read against `0244923` found
  all seven findings still true, and added the notification to finding 2 and a 5% bound to finding 6.
- DE-044 [cited]: **One `DimmingPlan` feeds the Extra Dim write and its readout, and the coordinator
  publishes the readout itself: the plan's when engaged, zeros when not, and zeros first in every
  `disengage` (light refactor Unit 1, D1).** Pause, override pause, screen off, panic, calibration,
  hand-off and stop no longer leave a stale Dashboard value or "Now" marker, a reapply publishes,
  and below ELEVATED or after a failed level or activation write the readout is 0. The callback is
  bound at construction through a `lateinit` controller in `AppModule`; `stop()` and panic publish
  off the consumer as one atomic state update, as `stop()` already did.
- DE-045 [cited]: **`PipelineState` alone defines the two brightness readouts — perceived
  `shownBrightness`, hardware `currentBrightness` — and a chart's "Now" marker,
  `liveMarkerBrightness` (light refactor Unit 2, D2).** The Dashboard, notification, Live Debug and
  the Curve, Taper and dimming charts read them, so Live Debug's "Perceived" line shows Android's
  value while handed off, and a missing target falls back to the applied baseline. Labels say
  "Perceived" or "Hardware (written)"; the circadian and dimming card lines keep Tideo's applied baseline,
  "—" once a hand-off lands, because Android's value means nothing beside Tideo's scale and dim level.
- DE-046 [cited]: **In PWM-sensitive mode the Super Dimming chart plots the runtime's task700 Extra Dim
  level (`finalDimLevel`, `isElevated = true`, unrounded) over Tasker's x-range, departing from
  `dimming_graph.md` (light refactor Unit 3, D3).** The "Now" line at the live target crosses that
  curve; draft settings and the runtime's rounding to an integer level keep it a preview. Ordinary
  mode stays Tasker's graph, without the circadian multiplier.
- DE-047 [cited]: **Context swap, manual load, import and reset keep one global set,
  `AabSettings.keepGlobalsFrom` (light refactor Unit 4).** Load, import and reset now also keep
  `setupTitle` and `schemaVersion`; load and import took them from the incoming profile and reset took
  the defaults. Each path states its extras at the call site: the context lock, import's secure-display
  fields. The draft's rebase and `apply` stay separate, because the draft edits `detectOverrides`.
  A non-factory title, which only a legacy Tasker import wrote, now persists and stops DD-031's
  built-in match; it has no readout, so this is noted, not fixed.
  → The built-in match is fixed: DE-053.
- DE-048 [cited]: **Extra Dim takes task90's `%AAB_DimDynamic` from `BrightnessEngine.evaluate`, which
  is null with `%AAB_ScalingUse` off (light refactor Unit 6, D5; revisits D-072(2)).** The pipeline
  rebuilt it from the 3-decimal scale divided by `ScaleSpread`, scaling the rounding error by up to
  DimSpread/ScaleSpread: at ScaleSpread 1, DimSpread 100 a multiplier of 1.838 arrived as 1.8, up to
  5% of the dim level. At the defaults the change is at most 0.004; `circadianDimMultiplier` is gone.
- DE-049: **AGENTS.md gains the one-source rule, and Decided non-items keeps eight deliberate
  differences as owner declines (owner, 2026-10-21; light refactor Unit 7).** Rows already hold
  the reasons for the dimming chart (DE-046), the brightness APIs (DE-036), the override tolerances
  (D-054's task696 ±2 sweep band, DC-005's one-unit commit deadband), the animation defaults
  (DD-030), `round3`/`bigScale3` (D-031) and Night Light (DD-059, DD-092). The rest are distinct
  contracts: the alpha chart is task557's preview; the curve chart plots the base mapping with the
  perceived output as its "Now" marker (D4); the wizard's `evalCurve` keeps inclusive bounds and
  `safePowDelta`, and the wizard floors its `form3a` candidates; `calculatedBrightness`, the golden
  `calculated.csv` unit, skips `evaluate`'s final integer round; and the Dashboard shows whole lux
  where Live Debug shows the stored value to up to three decimals. D4's "labelled as the base curve" is
  not landed: the legend still says "Curve". The entry is their record, so the code gains no
  citation; no guard backs the rule, since a duplication detector would be noisy or gamed (DA-004).
  → The owner dropped D4's base-curve label as a nit (2026-11-21); the legend keeps "Curve".
- DE-050: **Two light-refactor findings are deferred scope, not declines: the settings schema
  rewrite, as not light, and the settings contract's default strings, audited and all equal to the
  code (light refactor, 2026-10-21).** A later plan may take either up without reopening anything.
- DE-051: **DE-044…DE-046 are device-verified: on the owner's OnePlus 13 (Android 16), the light
  refactor's debug build at `2f3cb75` passed `DEVICE_TEST_SCRIPT.md` §20, steps 67–70, at 0 lx
  with ELEVATED and PWM-sensitive mode (owner, 2026-11-21), so the refactor's Unit 9 is done.**
  Live Debug read Hardware (written) 40 and Perceived 10; the Dashboard, notification and Curve
  card showed 10; the card read 51.4 at 40; the chart's one series, PWM dim level, crossed the Now
  line at 10 near 51.4, and `reduce_bright_colors_level` read 51. An override pause set
  `reduce_bright_colors_activated` to 0 and cleared the Dashboard line, the card and the Now line;
  Discard restored 1 at 51 in under 3 s, as did the first reading after a 10 s screen-off; loading
  Q cleared the readout at once and loading P restored it. Step 67's shell read 642, not the 40 the
  script expected: the script's error, since this OnePlus stores 0–4095 below the Settings API
  (DC-025) and 40 × 4095 / 255 ≈ 642, so the step now names both scales. No other anomaly.
- DE-052: **`AndroidSecureDimmingController` fails a `reduce_bright_colors` write whose
  `Settings.Secure.putInt` returns false (light-refactor follow-up, owner, 2026-11-21).** The
  Boolean was discarded, so a refused level or activation write read as success: the coordinator
  latched `engaged`, published the plan's readout and skipped DB-001's fail-safe clear. Now it
  takes the path a thrown write already took: readout 0, a clear only while `engaged` reads true
  (an UNKNOWN latch waits for the next `disengage`), and a retry on the next pipeline event.
  `SecureDisplayController`'s writes discard the same Boolean and are not changed here.
  → `SecureDisplayController` is fixed: DE-054.
- DE-053 [cited]: **DD-031's built-in match ignores the global set a load keeps anyway
  (`keepGlobalsFrom`), so an untouched built-in saved back with a legacy `setupTitle` or another
  global still keeps the user's Trust and Quick Settings choices (light-refactor follow-up, owner,
  2026-11-21).** The match compared every field but `schemaVersion`, so after DE-047 let a legacy
  title persist, saving an unedited built-in from the live settings made every later load of it
  read as edited. A difference in any profile field still counts as an edit.
- DE-054 [cited]: **`AndroidSecureDisplayController` fails a Night Light, Kelvin, colour
  correction, inversion, Always-on display, stay-awake or HDR write whose `Settings.Secure` or
  `Settings.Global` put returns false (owner, 2026-11-21), as DE-052 did for Extra Dim.** Every
  Boolean was discarded, so a refused write read as landed: the screen's Apply reported no failure,
  the coordinator advanced `deviceTempK` and dropped DD-059's restore record over a Kelvin or
  activation whose key never landed. A refused write now fails like a thrown one, and a refused
  first write of a pair (colour correction's mode before its enable, HDR's two rows) stops the
  second. So `NightLightTemperatureRoute` also reports a refused key write as failed after a
  DC-057 service write showed the Kelvin, which repeats the service write on the next tick and
  keeps the record, and a refused key write while the service holds an out-of-range Kelvin
  (DD-048) skips the service write, as a thrown key write already did. Unchanged: `applyLocked`
  records the desired state before its diff writes and ignores their results, so a refused toggle
  write is not retried until the desired value changes, as a thrown one already was not.
- DE-055 [cited]: **DD-030's one-time factory upgrade ignores the global set a load keeps anyway
  (`keepGlobalsFrom`), as DE-053 made DD-031's built-in match do (owner, 2026-11-21).** It compared
  every field but `schemaVersion` with the revision-0 built-in, so a built-in saved back unedited
  with a legacy `setupTitle`, the context lock or another kept global stayed at the 3.0 midpoint
  for good, since the revision is recorded whatever the outcome. The upgraded profile takes the
  factory's profile fields and `schemaVersion` and keeps the globals it held, which no load reads
  (DE-047). A difference in any profile field still keeps the profile as the user left it.
- DE-056: **`AGENTS.md` is rebuilt around 30 numbered binding rules, each tagged with the artifact
  that holds it, and section prose restating a rule or its enforcement is deleted (owner,
  2026-11-22, approving the move).** Measured with `wc -c AGENTS.md`: 33,362 bytes before, 29,137
  after; a first attempt that added the index beside the old prose measured 39,303 and the owner
  rejected the growth. Removed history and adapter notes stay held elsewhere: the 15.1.0 -> 17.0.0
  narrative in DE-042 and `docs/HARNESS_LOCAL.md`'s `AMH_PROSE_VERSION` row, the Destructive work
  arrival note in DD-066, the push rail's namespace history in DC-036 and, with the PowerShell reader's
  gaps and each rail's refusal list, the `scripts/command-guard.sh` header, the Codex measurements and python-edit marker mechanics in `docs/HARNESS_LOCAL.md`, whose
  "Adapter and CI notes" also gains the `onFailure` version floor and Windows Git Bash requirement. The
  owner also ruled that session branches are `claude/<topic>`, a short kebab-case name as the Claude
  Code CLI uses, binding over a harness-assigned name without the prefix (the cloud harness began
  assigning `ccr-<id>` names).
- DE-057: **No guard for the test-first rule (PROTOCOLS Session discipline 12): proposed, measured,
  and dropped by the owner (2026-11-22).** The ledger, the STATE changelog and `docs/history/` record
  no test written after its fix and no test loosened to make way for one; the rule came in with AMH
  17.0.0 (DE-042), not from an incident here. Measured over all 299 commits of the full history: 9 of
  79 commits whose message matches `\b(fix(es|ed)?|bug|crash(es|ed)?|regression|defect)\b` and touch
  `(app|domain|platform)/src/main/*.kt` changed no `*/src/test/*` file, all dated 2026-06-11..06-28
  and mostly UI work no JVM test reaches, and 56 commits delete lines from an existing test file
  (`git diff --numstat --diff-filter=MD <c>^ <c> -- '*/src/test/**'`), nearly every train's squash
  among them. D-162 would have limited either check to a warning, and one firing on a fifth of all
  commits is warn fatigue, so both halves stay prose until a real incident shows what to check.
- DE-058: **`AGENTS.md` sheds its Invariants section to RUNBOOK "Invariants", moved verbatim and
  still binding through rule 18, and folds Secrets into rules 19–21, Destructive work into one
  paragraph and Architecture into one, whose Shizuku detail `privilege_tiers.md` already held
  (owner, 2026-11-23).** Measured with `wc -c AGENTS.md`: 29,137 bytes before, 24,088 after. No
  rule was repealed or weakened; each removed sentence is restated in a rule, in the kept
  paragraph, or in the document the pointer names.
- DE-059 [cited]: **#161's two bugs are fixed (flash-visibility Unit 1, 1.16.0 / vc34): `AabFlashHost`
  registers between `ON_START` and `ON_STOP`, and Live Debug's overlay status compares
  `ComponentName`s.** A stopped activity had kept the in-app pill registered, so background
  flashes vanished until Android destroyed it. On 2026-11-30 `e2e/run.sh --preflight` on the owner's
  OnePlus 13 (SDK 37) read the release build's entry in the **short** form, which the old string
  compare missed; the card also reads "Listed but not running" when the service is not bound.
- DE-060 [cited]: **`AGENTS.md` stays within 24,000 bytes, Antigravity's per-file load limit (owner,
  2026-11-30, from https://antigravity.google/docs/rules/), replacing "There is no byte limit".**
  At 24,088 bytes Neon's copy was cut 186 bytes short, losing the hook paragraph's last sentence;
  rephrasing brought it to 23,816 with no rule changed. The cap counts bytes after expanding
  `@[label](path)` includes, which this file has none of. Prose only until a guard lands.
  Corrected by DE-061.
- DE-061: **`doc-facts.sh` fails when `AGENTS.md` exceeds 24,000 bytes, so DE-060's cap is
  guard-held (owner, 2026-11-30).** Raw bytes on disk, LF-pinned by `.gitattributes`; includes are
  not expanded, so adding one makes it an undercount. `local-guards.sh` fixtures the boundary, and
  removing the check turns the over-cap case red.
- DE-062 [cited]: **#161's three-state flash setting shipped (flash-visibility Unit 2): one gate in
  `AabFlash.show`, fed by a `flash_prefs` store that `AabApplication` follows once per process.**
  Until the store's first value it acts as On, not the plan's Off (outside Tideo), so tests and
  sinks keep their behaviour (owner, 2026-11-30). `AppModule` is built per caller and
  `ControlPrefsStore` is not registered there, so neither owns the store; the context-load flash
  is `flash_context_loaded` (D5), and three reworded strings lost their stale Chinese.
- DE-063: **Flash-visibility Unit 3 scripted §19 (steps 62–66) and rows `s19_62`…`s19_66`, with
  the Log level left to the owner: a Compose dropdown is a focusable pop-up whose window title
  `ui.focus_in_dump` cannot attribute to Tideo, so the harness cannot tap it.** Inside Tideo the
  oracle is the pill or the overlay, since `AabFlash.show` prefers the overlay; the overlay and
  toast parsers are AOSP-shaped until Unit 4's phone sample. Home is its own `home` template, so
  `keyevent` stays SLEEP/WAKEUP under `screen_wake`.
- DE-064: **Flash-visibility Unit 4 on 1.16.0-debug vc34 (a cloud-runner build holding
  c730e44, the train's last `app/` change; owner's CPH2653, 2026-11-30): every `s19_` row passes or
  skips by rule, the journal is empty and step 5 found only DD-086's `saved_brightness_mode`
  churn.** Service off: 4 pass, 0 skip, 0 fail, so the toast oracle matches this phone and no
  sample was needed. Service on (entry listed long): 3 pass, 1 fail, all on the toast branch, as
  uiautomator2's UiAutomation unbinds accessibility services while connected; `s19_65` read
  "Listed but not running", now skips there (rerun: 1 skip), and the owner saw Enabled about 2 s
  after the harness let go. The owner walked steps 62–65 by hand on this build, overlay included;
  step 66 is deferred to them.
- DE-065 [cited]: **DE-019's scale choice shipped in 1.16.0, amending DE-018's D1 to (a) plus (b),
  on #165's Fairphone 6, whose 1.15.2 Live Debug read `Settings API max` 4095 (owner, 2026-12-02).**
  The owner applied it without DE-019's `dumpsys` proof, judging the reporter's 1.15.3 symptom
  enough. Live Debug → Brightness scale shows only where `config_screenBrightnessSettingMaximum`
  is not 255, defaults to 0–255, and switching back restores 1.15.2's rounding; the choice lives in
  the `brightness_scale` SharedPreferences, read on every write, so no profile, export or backup
  carries it. A switch reapplies; calibration and override points are left as they are.
- DE-066 [cited]: **DE-065 follow-up: `BrightnessScalePrefs` carries the pointer `// DE-065:` as its first
  line, and `comment-budget.sh` raises `RAISED_platform` from 8 to 9 for it, so platform's budget is
  339 (owner, 2026-12-02).** The pointer is load-bearing: it keeps the choice out of DataStore
  and backups, since restoring it onto another phone would reopen #157. Neon's rule review passed
  the raise. Its glue review found a switch mid-calibration could store a mixed-scale curve, so the
  card is disabled while one runs; the races with a second tap or an animation frame are left.
- DE-067: **RUNBOOK §8's verdict on a Dependabot PR now says when to merge, "merge now" or "wait
  until <event>", with the reason (owner, 2026-12-02, on PR #166).** A pass/fail verdict left the
  timing to the owner, who merges. The inputs are train overlap, a test merge into the train and
  which release or event first runs a pin no PR check covered. Prose only.
- DE-068 [cited]: **`scripts/guards/redaction-wiring.sh` fails unless both adapters declare
  `redact-tool-output.sh` in one `PostToolUse` entry, under the all-tools matcher, equal key for
  key to the shipped one (owner, 2026-12-02, Owner-queue triage).** The hook fails open, so a deleted one looked
  like clean output (DD-066). It is its own guard, not a `doc-facts.sh` anchor, since DA-015's
  incident-only bar names no drift commit here; it never shows that the host fires the hook.
- DE-069: **AMH 17.0.0 -> 18.0.0 (2026-12-05): 17.1.0's Antigravity adapter is taken and its
  Gemini CLI adapter declined (owner), whose `.gemini/` paths stay in `RULE_FILES`, inert.** The
  seed's 18.0.0 edits to **One consequence** and **What the ladder checks** had nothing to land on,
  since DE-042 moved our sections from the runbook; their facts went into **Acceptance ladder**.
  A new adapter dot-dir must join `release-preflight.yml`'s `classify_path`, which fails closed
  on an unclassified path: the rule review caught `.agents/hooks.json` before any PR did.
- DE-070: **Duplicate English strings with one meaning and one role are `translatable="false"`
  `@string/` aliases of a canonical key (owner, 2026-12-06): 23 keys onto 17 canonical keys.**
  Kept apart: "Off"/"On"/"Status"/"Failed" outside the service-status set, `profiles_active_tag`,
  the two "Dimming curve" keys, `notif_channel_override`, `debug_handoff_android` and
  `chart_brightness`; the zh file already split "Off" (已关闭 vs 关闭) and "Active" (运行中 vs 使用中) by role.
  Each removed zh entry equalled its canonical's, so no zh text changed, and three keys that were
  untranslated now show their canonical's zh. Lint's ExtraTranslation keeps an alias untranslated.
- DE-071: **Compose's `enableAccessibilityChecks()` (contrast, touch-target and label checks
  from Google's Accessibility Test Framework) is wanted in the Robolectric a11y tests, and deferred
  to the next Compose BOM bump made for another reason (owner, 2026-12-06).** Its artifact,
  `ui-test-junit4-accessibility`, starts at Compose 1.8.0 (BOM 2025.04.01); the app is on BOM
  2024.12.01, and a bump for this alone would be a speculative bump (D-135). Until then
  `SemanticsAudit` (D-156) and `TouchTargetsA11yTest` are the gate.
- DE-072 [cited]: **#170: on a MediaTek POCO whose proximity sensor is Elliptic Labs' ultrasonic one,
  Tideo's screen-on `TYPE_PROXIMITY` listener keeps the audio HAL's voice wake-up off, so "Hey
  Google" is dead while the service runs; the owner chose a switch, on by default, in Live Debug
  and outside every profile, AAB first as `%AAB_ProxEnabled` (owner, 2026-12-07).** The tree
  confirms the listener's lifetime, a pause included; the HAL half rests on the reporter's logcat.
  Tasker's override pause does release prof759 (task567 act21 runs task551's OFF path), which
  Tideo never ported: parked, with `stop()` leaving `proximityNear` set, as the plan's two
  findings. Carbon advised a `control_prefs` key and a gate on the sensor flow, since
  `BrightnessPipelineController.kt` sits at its 315-line cap.
- DE-073: **A false Variable Value state in prof759 does not make Tasker release the proximity
  sensor: Tasker 6.8.0-beta kept its listener after `%AAB_ProxEnabled` went Off and registered it
  again at wake (owner's OnePlus CPH2653, Android 17, AAB v3.4.12, 2026-12-09).** The registration
  log in `dumpsys sensorservice` showed no MonitorService release after the switch-off and a new
  registration seconds after the screen came on, while the profile itself did deactivate and its
  exit task set `far`. Tasker's Power Usage page, which says its costliest tier (sensors,
  Proximity among them) is not monitored until a profile's cheaper contexts are active, does not
  hold for this state here, so #170's AAB gate must be something other than a profile context.
  Superseded by DE-074.
- DE-074: **The proximity listener DE-073 saw after the switch-off belonged to another Tasker
  profile, so (a) and (d) said nothing about prof759's gate (owner, 2026-12-09).** The owner's own
  "Chop Motion Flashlight And Others", outside AAB (Shake event, Not Proximity Sensor, Display
  State On, Application Not Maps), kept Tasker's MonitorService registered on the sensor: with it
  and prof759 both disabled the sensor listed no connection, and with only prof759 disabled
  Tasker released and re-registered within a second. Whether a false Variable Value state frees
  the sensor is untested, and a Tasker listener in `dumpsys sensorservice` counts against an
  AAB gate only once every other profile using Proximity Sensor is disabled.
- DE-075: **#170's AAB gate works: a false Variable Value state in prof759 makes Tasker release
  the proximity sensor, so the owner's AAB v3.4.12 holds no listener with the switch off (owner,
  2026-12-09).** Re-run with DE-074's flashlight profile disabled and Tideo stopped, `dumpsys
  sensorservice` listed one connection on the sensor with the switch on and none after it went
  off; the owner reports it stayed free across a screen off and on, as Tasker's Power Usage
  ordering predicts. Tideo's port of the switch therefore follows that context, not the
  Profile Status gates first specified.
- DE-076 [cited]: **A flip of #170's proximity switch re-runs Set Initial Brightness, never while
  paused or stopped, as AAB v3.4.12's `_ToggleProx` does (owner, 2026-12-09).** The switched source
  calls the controller's existing `reapply()` on a flip it sees while sensing, so the controller
  gains no line; the plan's claim that matching AAB needed controller lines was wrong. Unlike
  task618's wake re-init it keeps the smoothing state, and a flip while hibernated runs nothing.
- DE-077: **`SettingsScreensTest.handoff_saysWhenTheThresholdIsRaised` failed once with a
  `ComposeTimeoutException` from `awaitText`'s 10 s `waitUntil` (line 485), in a full ladder run
  on 2026-12-09 whose diff did not touch Hand-off.** It passed alone and in the next full run, so
  it is recorded as a load-timing flake (Robolectric JVMs run under QEMU here). Acted on only if it
  fails again (owner, 2026-12-09).
- DE-078: **Live Debug's longer help opens from ⓘ, and every help line and note on it is
  `bodySmall` in `onSurfaceVariant`, m3_audit §2.3's helper role (owner, 2026-12-09).**
  `DiagnosticCard` takes an optional `help` that puts the ⓘ in its title, used by Panic
  Sensitivity, Flashes and Brightness scale; the proximity and "Only when plugged in" switches use
  `SwitchSettingRow`'s `help`, while the chosen flash option's line, the scale card's
  who-is-it-for note and the debug-muted note stay visible. `HelperText` in `SettingsControls.kt`
  is the one helper style, also behind `SwitchSettingRow`, `IntSliderSettingField` and the
  calibration card's notes, and the scale card's static Info icon went because it read as a second
  ⓘ. The DE-072 screen test now taps ⓘ before it finds "Hey Google", a change to a pre-existing
  test that a fresh-context review approved against the owner's request. That review found gold
  notes unreadable in light theme (1.27:1 on the card), so no note is gold, and noted that the
  scale help's "run it again" and the proximity help's pocket guard are now one tap away.
- DE-079: **In a hosted Claude Code session on 2026-12-09, `scripts/test-ladder-guards.sh` stalled
  twice after its 318th fixture, at "no hashing tool is not fatal", until the 1- and 2-hour
  background limits stopped the ladder.** That session put a stand-in `rm` first on PATH whose
  `run_next_rm` execs the next `rm` on PATH, and under the fixture's `env -i PATH=<shim>` that is
  the shim of itself, which execs the stand-in again: read from its source, since a reproduction
  was refused. The stand-in was not taken off PATH, which would sidestep a session rail; the
  session ran `--guards-only` and `verify.sh`'s other steps by hand and said so in its commit.
- DE-080: **The display calibration plan is retired with its Unit 5 device checks parked by the
  owner, who expects no way to run them (2026-12-09); Units 1–4 shipped (DE-027…DE-032) and the
  Pixel's reporter saw it calibrate on the vc33 debug build (DE-037).** Parked, never run: the
  OnePlus regression checks (a recalibration matching DD-081's line, the `NO_ACCESS` message with
  DUMP revoked, the Adaptive Brightness message), the Pixel's calibration trace, `sdk_full` and
  sunlight High Brightness Mode hand-off, and the POCO F4's trace and failed-run dump, without which
  the ceiling fix is not shown to apply there (DE-027). Reopens when a Pixel or HyperOS user sends
  a calibration trace or reports a failed calibration, or when the owner chooses to run the
  OnePlus checks; a reopened check starts a new plan. What it left alone keeps its rows: DE-005,
  DE-006, DE-016, DE-028, DD-078 and DD-079.
- DE-081: **The HyperOS brightness scale plan is retired with its Unit 2, the #157 reporter's
  device check, parked by the owner (2026-12-09); #157 was seen closed on 2026-12-09, closed
  2026-11-15, and Unit 1 shipped in 1.15.3 (DE-023).** Parked, never reported: days of use with
  the screen never brighter than the dashboard says, and the read-side check that
  `settings get system screen_brightness` is about `mScreenBrightness × 254 + 1` with the system
  slider low (DE-024). Reopens when a HyperOS user reports the screen brighter than the dashboard,
  or override points read on a wider scale than 0–255; that gets a DE row and a new plan. The
  scale decisions stay in DE-018 and DC-026.
- DE-082: **The proximity switch passed `DEVICE_TEST_SCRIPT.md` §22, steps 75–78, on the owner's
  phone with a 1.17.0 debug build (owner, 2026-12-09), so #170 Unit 4 waits only on the reporter's
  "Hey Google" answer and the close-out.** With every other proximity listener disabled,
  `dumpsys sensorservice | grep 'handle=0x00000052'` printed `tcs3720 Proximity Sensor Wakeup
  (handle=0x00000052, connections=1)` while the switch was on and nothing while it was off,
  across the screen-off in step 76 too; the evidence is that one connection, not a package name.
  Near and Far read at the expected moments, and the owner reported the off-while-covered catch-up
  and the re-listen behaving as written. Which commit the build came from was not reported.
- DE-083 [cited]: **The APK's third-party notices are generated by the AboutLibraries Gradle plugin
  (15.3.0, on the Gradle Plugin Portal only) and shown at About → Open-source licenses (owner,
  2026-12-10).** The owner's SBOM question found the shipped Apache-2.0 AndroidX and Kotlin
  libraries, the MIT Shizuku-API client (all four `dev.rikka.shizuku` POMs name it, not the
  Apache-2.0 Shizuku app), the OFL IBM Plex fonts and three copied Material icons credited nowhere
  in the APK, while the e2e Python packages and the workflow actions ship in no artifact, the root
  `LICENSE` covers `e2e/`, and no shipped jar or AAR held a NOTICE file (measured 2026-12-10).
  Google's oss-licenses plugin was passed over because its runtime library is Play services; this
  one runs with `offlineMode` and `includeMetaData = false`, so two clean
  `:app:prepareLibraryDefinitionsRelease` runs gave one SHA-256 (measured, `sha256sum`), and
  `fdroid-compat.yml` is the cross-environment check. `app/aboutlibraries/` holds the texts
  (Apache-2.0, Shizuku-API's MIT notice, the Plex OFL kept equal to `docs/licenses/IBM-Plex-OFL.txt`)
  and the library entries the plugin cannot derive, and since the plugin keeps a POM's text-less
  license beside such an override, `parseOpenSourceNotices` lists a library only under licenses
  with text. `OpenSourceNoticesTest`, over the debug list that holds every release library, fails
  when a library has no text (seen with `shizuku-api.json` removed), when a text-less license has
  no same-SPDX text beside it, or when a non-Apache text sits under its bare SPDX key, crediting
  every library of that license to one holder (seen with a generic `MIT.json` added).
- DE-084: **The owner's seven follow-ups to DE-083 are planned in `docs/plans/HYGIENE_FOLLOWUPS.md`
  (owner, 2026-12-11).** Carbon judged all seven adopt-with-change; two of its premises failed a
  check in the tree, since `:domain` already compiles to Java 21 (major 65), not 1.8, and it
  missed GitHub's 2025 Gradle auto-submission setting, passed over because its action is unpinned
  (DB-038). GitHub's dependency graph listed no Maven package (2026-12-11).
- DE-085: **R8 is deferred and declined in `docs/rebuild/DECIDED_NON_ITEMS.md`, `-dontobfuscate`
  if ever reopened; the copyright holder is "faded-penguin021" everywhere (owner, 2026-12-11).**
  No row decided R8 before: D-137, DA-026 and DA-040 mention unminified builds in
  passing only (searched `R8`, `minif`, `proguard`, `obfusc` in the ledgers, `docs/history/` and
  `docs/rebuild/`). README reads "faded-penguin021 (u/v_uurtjevragen on Reddit)" and the in-app
  licence body names the holder as `LICENSE` does, in both languages; `about_author` stays.
- DE-086 [cited]: **Requests to ipwho.is send `User-Agent: Tideo-Auto-Brightness`, with no version,
  instead of Android's default `Dalvik/2.1.0 (Linux; U; Android N; <model> Build/<id>)`.**
  The value is the same on every install, so it says nothing about the device; a non-blank one
  avoids blocks aimed at blank agents. `GeoIpLocationClient.configureConnection` holds the
  request setup, and a test on an in-memory `HttpURLConnection` covers it.
- DE-087: **DE-077's flake recurred: `SettingsScreensTest.handoff_namesTheMinimumAndTheExit` timed
  out in `awaitText`'s 10 s `waitUntil` (line 485) in a full ladder run on 2026-12-11 whose diff
  touched only `:platform`'s geo-IP client and documents.** It passed alone (97 of 97) and in the
  next full run. DE-077 said to act on a second failure; that is queued for the owner, not done
  in DE-086's unit.
- DE-088: **`docs/rebuild/DECIDED_NON_ITEMS.md` is in `RULE_FILES` (owner, 2026-12-11).** Its
  declines were already legislation, but a change to it raised no rule-file WARN, and
  DE-085's unit found the local rule-review wrapper refusing to review its edit there. `PROTOCOLS.md` and `HARNESS_LOCAL.md`
  now say so.
- DE-089 [cited]: **An app update restarts an enabled service as a boot does, and a cold start with
  the screen off hibernates at once (owner, 2026-12-11).** `BootCompletedReceiver` takes
  `MY_PACKAGE_REPLACED`, exempt from the background-start restriction, with reason
  `package_replaced`. Tasker's prof753 (XML L3) is an event (code 210) that never fires at
  enable, so `ensureRunning`'s first start reads `isInteractive` and queues the screen-off path
  ahead of the pipeline's start, before any sensor tick.
- DE-090 [cited]: **The flash overlay's accessibility service requests no event types
  (owner, 2026-12-11).** It requested `typeWindowStateChanged` while `onAccessibilityEvent` did
  nothing; the attribute is omitted, since an empty value fails AAPT2.
- DE-091: **`test-ladder-guards.sh` case "a new queue item under both caps passes and names no cap"
  can fail at random: its forbidden pattern `CAP|800|bytes` matched the fixture repo's commit hash
  `d708009` in the verdict line (2026-12-11, DE-089's ladder run).** It passed alone twice
  (378 of 378). The script is shipped (rule 27), so the fix is upstream's; rerun the ladder.
- DE-092 [cited]: **`:domain` is pinned to Java 21 bytecode, the major 65 it already shipped
  (owner, 2026-12-11).** Every builder runs JDK 21: CI's `setup-java`, and F-Droid's buildserver
  image of 2026-12-01, Debian trixie, whose `default-jdk-headless` is OpenJDK 21, with a recipe
  that installs no other (read from the image's config and provisioning layer; the run log prints
  no Java version). `javap -v` read major 65 before and after, and one clean `:app:assembleRelease`
  before the pin and two after gave identical `sha256sum` of `classes*.dex`. That a JDK below 21
  now fails the build follows from the target and was not run, as no JDK 17 is installed here.
- DE-093 [cited]: **`dependency-submission.yml` submits `:app`'s release runtime classpath to
  GitHub's dependency graph on each push to `main` (owner, 2026-12-11).** It runs
  `gradle/actions/dependency-submission` at `build.yml`'s wrapper-validation SHA, not GitHub's
  unpinned automatic submission (DB-038), with the action's cache off, since its default is
  Gradle's commercial caching service. It has never run: Unit 5 checks the `sbom` count.
- DE-094: **`SettingsScreensTest`'s `awaitText` waits 30 s, not 10 s, for the Hand-off preview
  (owner, 2026-12-11).** The preview is computed on `Dispatchers.Default`, and under QEMU test
  JVMs it twice overran 10 s in full ladder runs (DE-077, DE-087); no app failure was ever seen.
  A timing flake cannot be made to fail on demand, so the fix was not seen failing first.
- DE-095: **DE-089 and DE-090 passed on the owner's OnePlus 13 on 2026-12-11, with the 1.17.0 /
  vc35 debug build driven over adb: `docs/rebuild/DEVICE_TEST_SCRIPT.md` §3 steps 12a–12b and
  §19's overlay.** An `adb install -r` with the screen on brought the foreground service and its
  light, proximity and panic sensors back within 3 s; with the service off it stayed off; with the
  screen off it returned with no sensor connection, and the sensors came back on unlock. Over the
  launcher a dropped control verb (`LOAD_PROFILE`, Flashes On) drew the overlay, whose service
  `dumpsys accessibility` listed with empty `eventTypes`; that brightness then followed the light
  was not measured.
- DE-096 [cited]: **A Kotlin compiler warning, in main or test code, fails the ladder (owner,
  2026-12-11).** The 1.17.0 blocker, a redundant `lines != null` in `DisplayBrightnessReader.kt`,
  was a compiler warning found in F-Droid's build log, because nothing here failed on one. The root
  `build.gradle.kts` sets `allWarningsAsErrors` on every Kotlin compile from the
  `warningsAsErrors` Gradle property, off by default so F-Droid's rebuild never fails on a warning
  only its toolchain emits; `verify.sh`, `warm-gradle.sh`, both release workflows' Test + lint
  lines and RUNBOOK §3's Acceptance line pass `-PwarningsAsErrors=true` (DB-080), and the gated
  compiles are debug and test ones, equal to release only while there is no release source set.
  Main code compiled clean; test code held five warnings in `AabSettingsMigrationTest` and
  `UserProfileStoreTest`, fixed by hoisting three inline `Json { … }` builders and opting in to
  `ExperimentalSerializationApi`, with no assertion changed. Run once the same day and not added
  by this unit: detekt 1.23.8 (0 real defects in 23 bug-rule findings, 1,553 under defaults),
  actionlint 1.7.12 (0) and ShellCheck 0.11.0 (0).
- DE-097: **RUNBOOK playbook 9 on 1.17.0-debug vc35 (6c97778's app tree, owner's CPH2653 now on
  ColorOS 17 / SDK 37, 2026-12-13): 13 pass, 6 skip by rule, 5 fail; four were a harness defect,
  fixed and rerun green, and s02_10b stays open on light (DE-025).** Each s11 Apply landed on the
  navigation bar: Privileged Display's inline Apply dumped clipped at the scroll's foot, centre
  y 3138 under the bar's 3104–3168, and `Ui._dump` stopped swiping once the node existed. `Ui`
  now swipes an acting target until its centre lies inside its scrollables and refuses one that
  never gets there, while reads stay as they were. The skips were the unattended wake pair, the
  owner's manual brightness mode (s02_10c), the held grant (s06_16), an AOSP daltonizer value
  (s11_32c) and the unbound overlay service (s19_65); the journal ended empty, and step 7 found
  two default-valued stores plus daltonizer 11 → 0, the owner's own change mid-run.
- DE-098: **#170 closes without the reporter's "Hey Google" check (owner, 2026-12-13): the owner
  expects no timely answer and merges the train without it, as their last comment on the issue
  says, so the proximity switch plan retires here.** It delivered AAB v3.4.12's Variable Value
  gate (DE-075), the runtime gate and `control_prefs` key with a reapply on a flip (DE-076), Live
  Debug's Proximity sensor card (DE-072) and `DEVICE_TEST_SCRIPT.md` §22, passed on the owner's
  phone (DE-082). Parked: whether the switch brings "Hey Google" back on the reporter's MediaTek
  POCO; reopens on a report that it does not.
  Corrected by DF-014.
- DE-099: **Parked at #170's close: Tideo holds the proximity sensor through a pause, where
  Tasker releases it (task567 act21 → task551 act10).** Resume re-runs only the initial brightness
  and restarts no sensor, and the panic pocket guard reads the same flag. Reopens on a report with
  the switch on where a paused Tideo is the complaint, or if the owner wants pause parity.
- DE-100: **Parked at #170's close: `stop()` leaves `proximityNear` as it was, while `hibernate()`
  and `emergencyStop()` clear it.** No behaviour a user can see depends on it. Reopens if anything
  reads the flag while the service is stopped.
- DE-101: **Parked at #170's close: a switch-off while covered runs both DD-024's recheck and the
  flip's Set Initial Brightness, as AAB runs task545's exit and `_ToggleProx`'s Perform Task.** The
  second can snap after the recheck's animation, and its 1.5 s settle window would swallow a slider
  move inside it; the owner chose both runs (DE-076). Reopens on a report of a jump or a lost
  override right after switching off.
- DE-102: **Parked at #170's close: `reapplyProfile()` never checks `hibernated`, unlike
  `calibrateDisplayInternal()`, so a reapply queued just before a screen-off runs after
  `hibernate()` with no lux (read from the code, not reproduced).** The switch adds only a flip in
  that instant; the circadian refresh and settings apply already reach it. Reopens on a report of a
  brightness or mode write while the screen is off, or with any change to `reapply()`'s guards.
- DE-103: **DE-087's flake recurred past DE-094's 30 s: `SettingsScreensTest.handoff_namesTheMinimumAndTheExit`
  timed out in `awaitText` after 30 000 ms in a full ladder run on 2026-12-13 (1 of 1047 `:app`
  tests), on a tree whose only changes were `e2e/` and documents.** A third failure after the wait
  was tripled suggests the preview can stall, not only run slow, under QEMU test JVMs; changing the
  test is the owner's call (P21), so it is queued, not done.
- DE-104: **The Hand-off preview's scan takes its coroutine context as a parameter,
  `Dispatchers.Default` in the app and the composition's own test dispatcher in UI tests, which
  ends DE-077/DE-087/DE-103's flake (owner asked for a real fix, 2026-12-13).** The same scan passed
  in 1–5 s in the failing fork, so it stalled rather than ran slow; native CI never failed it, which
  points at `Default` scheduling under qemu, and every outcome a thread dump could show led to this
  fix (Carbon, advisor pass). `handoff_previewNeedsNoFreeDefaultThread_DE104` holds every `Default`
  worker and failed on the unfixed tree; the three Hand-off tests assert directly and `awaitText`
  is gone, judged unweakened against DD-070, DD-071 and DD-076 by a fresh-context pass (P21).
- DE-105: **`release-preflight.yml` classifies `app/aboutlibraries/` as shipping (2026-12-13).**
  It is the AboutLibraries plugin's `configPath`, whose notices the licenses screen bundles into
  the APK (DE-083); the classifier had no case for it, so PR #171's preflight failed closed on
  `app/aboutlibraries/libraries/ibm-plex.json`. A pin line holds the case, and every path the PR
  changes now classifies.
- DE-106: **PR #171's Carbon PR-time review found no blocking defect; its doc, codemap and CI-filter
  gaps are fixed (2026-12-13).** A screen-off cold start (DE-089) registers the sensors in `start()`
  before the queued screen-off hibernates them, a window of one settings load, recorded and not
  fixed: nothing shows it and DE-095 passed on the phone. Declined: the licenses screen's padding,
  which matches `SettingsScaffold`, and future-only cases (a tie in license group order, a clipped
  action target with no resource id).
- DE-107: **The dependency and privacy follow-ups to DE-083 retire with Unit 5's `sbom` check
  (2026-12-14): after #171's squash merge, `dependency-submission.yml` submitted `:app`'s release
  runtime classpath and GitHub's SBOM listed 138 `pkg:maven` packages, up from 0 (DE-093).** The
  first attempt failed while configuring the build, on 101 `429 Too Many Requests` answers from
  Maven Central, with the job's cache off and three other workflows resolving at once; a re-run of
  the failed job passed with no 429. Should the job hit 429 again, the owner approved (2026-12-14)
  a CI-only init script that points it at Google's Maven Central mirror, as the cloud container's
  `~/.gradle/init.d` does, leaving `settings.gradle.kts` and F-Droid's build on Maven Central. The
  plan delivered DE-085, DE-086, DE-089, DE-090, DE-092, DE-093 and DE-095's phone checks and
  raised no findings, so nothing is parked and its file is deleted. The graph's first two alerts
  named Gradle itself (DE-108).
- DE-108: **The Gradle wrapper moves from 8.14.3 to 8.14.4 for GHSA-w78c-w6vf-rw82
  (CVE-2026-22816) and GHSA-mqwm-5m85-gmcv (CVE-2026-22865), both high and both fixed in 8.14.4
  (2026-12-14).** They are the dependency graph's first alerts (DE-107), raised against
  `org.gradle:gradle-core` in `settings.gradle.kts`: Gradle resolving from the next repository
  when one does not answer or its host is unknown, a build-time risk. Dependabot's security update
  failed with `security_update_dependency_not_found`, as the version lives in
  `gradle-wrapper.properties`, which those updates do not edit, so the bump is by hand under
  D-135's advisory-driven policy. `./gradlew wrapper` ran twice, the second time under 8.14.4:
  only the distribution URL and its SHA-256 changed, and the unchanged wrapper jar matches the
  SHA-256 services.gradle.org publishes for 8.14.4. It ships as 1.17.1 / vc36, as release
  preflight counts wrapper files as shipping and the owner tagged v1.17.0 first (2026-12-14); no
  source file differs from that tag, and whether the alerts close is the next submission's to show.
- DE-109: **The harness self-test's no-hasher fixture loops forever in a hosted Claude Code
  session (2026-12-14): its PATH shim runs the session's `rm` stand-in, which runs the shim again,
  so a full ladder run here stalls until that process is ended.** It happened in both full runs
  that day; ending the one process by hand, with the owner's approval the second time, let the
  suite finish 372 passed, 0 failed. AMH 18.0.1 fixes it in `test-ladder-guards.sh` by chaining
  each shim to the next real copy of its tool, but on 2026-12-14 that sat on AMH's unmerged
  `session/dd169-replay` branch with no `amh-v18.0.1` tag. The script is upstream's (rule 27), so
  this repository takes the fix with the 18.0.1 upgrade; the "800" flake of DE-091 is unchanged
  there.
- DE-110: **`AndroidContextSignalSourceTest.batteryFlow_mapsPluggedAndPercent_DD025` failed once
  in a full ladder run (2026-12-14) with `UncaughtExceptionsBeforeTest`, an exception leaked from
  an earlier Robolectric test in the same JVM.** Its suppressed causes were a
  `NullPointerException` on a null `ActivityThread` and Robolectric's warning that the main looper
  held unexecuted runnables, so an earlier test left work that ran after its teardown. The class
  passed alone, and the full `:app` suite passed 1048 of 1048 on a rerun; which test leaks was not
  identified. Changing a test is the owner's call (P21), so it is queued.
- DE-111: **The owner chose to wait for a second failure before hunting the Robolectric test that
  leaked work into `AndroidContextSignalSourceTest` (DE-110's option b, owner, 2026-12-14).** One
  `UncaughtExceptionsBeforeTest` does not justify changing tests; if it recurs, record the run and
  re-queue option (a), finding and fixing the leaking test, under P21's fresh-context pass.
