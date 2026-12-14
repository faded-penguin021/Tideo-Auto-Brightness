# Dependency and privacy follow-ups to DE-083

## Status

- **Unit 0 is this file, ledger row DE-084 and the STATE entries (2026-12-11).** Unit 1 needs the
  owner's go-ahead (`plan-runner.sh --approve 1`); Units 2–4 then run hands-off, one fresh session
  each; Unit 5 is the owner's.
- **Unit 1 is done (2026-12-11, DE-085):** the R8 decline in `DECIDED_NON_ITEMS.md`, and
  "faded-penguin021" as the copyright holder in README and the in-app licence body.
- **Unit 2 is done (2026-12-11, DE-086):** ipwho.is receives `User-Agent: Tideo-Auto-Brightness`,
  set in `GeoIpLocationClient.configureConnection` and tested first-failing on a null agent.
- **Unit 3 is done (2026-12-11, DE-089, DE-090):** `MY_PACKAGE_REPLACED` restarts an enabled
  service, a first start with the screen off hibernates at once, and the accessibility service
  requests no event types. Its device steps (§3 12a–12b, §19's overlay) are Unit 5's.
- **Unit 4 is done (2026-12-11, DE-092, DE-093):** F-Droid's buildserver runs OpenJDK 21 (Debian
  trixie's default), so `:domain` is pinned to 21, with unchanged dex; `dependency-submission.yml`
  submits `:app`'s release runtime classpath on each push to `main`. Unit 5 is next.
- **Unit 5's phone steps passed (2026-12-11, DE-095):** §3 12a–12b and §19's overlay, driven over
  adb. The `sbom` check after the merge and the close-out remain.
- The owner proposed seven follow-ups after the DE-083 licence audit, each open to scrutiny.
  Carbon (Gemini 4 Carbon, `-e medium`, run `20261211T071017Z-neon-advisor-hygiene-followups`)
  judged all seven adopt-with-change. Two of its premises were wrong and are corrected below; its
  answer is advice, never a gate.
- It ships in 1.17.0 / vc35 if that is still untagged when a unit starts: settle it with
  `git ls-remote --tags --refs origin 'refs/tags/v1.17.0'` (empty means untagged). Never bump
  twice in one train.

## What the tree showed (measured 2026-12-11)

| # | Owner's item | What the tree shows |
|---|---|---|
| 1 | Dependabot cannot see Gradle deps | `gh api repos/faded-penguin021/Tideo-Auto-Brightness/dependency-graph/sbom` lists 11 `pkg:githubactions`, 20 `pkg:pypi`, **0 `pkg:maven`**. GitHub's graph learns Gradle dependencies only through the dependency submission API, so the security-only `gradle` entry in `.github/dependabot.yml` (D-135) has nothing to alert on |
| 2 | Restart after an update | `BootCompletedReceiver` returns on anything but `BOOT_COMPLETED`. After an update the only recovery is `MaintenanceWorker`'s 15-minute job, whose start from the background Android 12+ may refuse. `MY_PACKAGE_REPLACED` is exempt from that restriction, and the FGS type is `specialUse` |
| 3 | ipwho.is sees the phone model | `GeoIpLocationClient.fetchGeoIp` sets no `User-Agent`, so Android sends `Dalvik/2.1.0 (Linux; U; Android N; <model> Build/<id>)`. It is the only HTTP client in `app/` and `platform/` |
| 4 | Lock `:domain`'s Java version | `domain/build.gradle.kts` sets none, so it follows the JDK running Gradle: its classes are major 65 (Java 21) today (`javap -v`). `:app` and `:platform` pin 17. Carbon assumed 1.8; that was wrong |
| 5 | R8 deferred | No ledger row or decline decides it; `LEDGER.md` D-137 mentions "no R8 variance" in passing only |
| 6 | Unused accessibility events | `aab_accessibility_service.xml` requests `typeWindowStateChanged`, its own header says "no event types requested", and `onAccessibilityEvent` is `= Unit` |
| 7 | One copyright name | `LICENSE`: "faded-penguin021"; `README.md:238` and the in-app `about_license_body` (English and zh-Hans): "/u/v_uurtjevragen" |

Constraints every code unit meets: the comment budget has **no spare line** in any module
(`app=2564/2564 domain=463/463 platform=339/339`), so a new comment line costs a removed one;
codemap `impact` before editing a Kotlin source; tests seen failing first (rule 15).

## Decided (owner, 2026-12-11)

1. Make Dependabot see the Gradle dependencies; no speculative version bumps (D-135 stands).
2. An update restarts the service, as a boot does.
3. Requests to ipwho.is carry a generic `User-Agent`, never the phone model or build.
4. `:domain`'s Java version is pinned; the owner leans 21, open to another.
5. **R8 is deferred: the size and speed gain is not worth the risk of breaking things. If it is
   ever adopted, it is with `-dontobfuscate`.**
6. An unused accessibility event subscription is removed.
7. One copyright name across `LICENSE` and README; README reads "faded-penguin021
   (u/v_uurtjevragen on Reddit)".

## Design this plan adopts unless the owner says otherwise

Each line is a recommendation the go-ahead for Unit 1 accepts; strike any of them there.

- **(1) A SHA-pinned workflow, not GitHub's automatic submission toggle.** Since 2025 a repository
  setting can submit Gradle dependencies itself, but it runs GitHub's own unpinned action, against
  DB-038. The workflow runs `gradle/actions/dependency-submission` at the SHA `build.yml` already
  pins for `wrapper-validation` (`8da46b5…`, v6.4.1), after `wrapper-validation`, on push to
  `main` and `workflow_dispatch`, with `contents: write` on its job only. It submits **what ships**,
  the release runtime classpaths, so Robolectric and lint do not raise alerts. `dependabot.yml`'s
  `gradle` entry stays at limit 0: security-update PRs need it.
- **(2) A cold start with the screen off goes straight to its screen-off state.** Updates mostly
  arrive at night, and today a start with the screen off (sticky restart, `MaintenanceWorker`)
  runs the light and proximity listeners until the next wake-and-sleep. `ensureRunning` never
  reads `PowerManager.isInteractive`. Carbon's finding, checked in the tree; strike it to keep
  item 2 to the receiver alone.
- **(3) `User-Agent: Tideo-Auto-Brightness`**, no version: the same on every install, so it says
  nothing about the device, and a non-blank value avoids blocks aimed at blank agents.
- **(4) 21 if every builder runs JDK 21 or later, else 17.** 21 is what ships now, so pinning it
  changes no bytecode, but it fails the build on a JDK 17. Unit 4 settles which JDK F-Droid's
  buildserver image runs; an unsettled answer picks 17, which builds everywhere. No
  `jvmToolchain`, which would ask Gradle to provision a JDK.
- **(5) A decline in `docs/rebuild/DECIDED_NON_ITEMS.md`**, so only the owner reopens it, plus
  the ledger row. That file is legislation: the unit owes a rule review.
- **(7) "faded-penguin021 (u/v_uurtjevragen on Reddit)", without the slash in the owner's
  wording**, which reads oddly before a parenthesis. `LICENSE` keeps "faded-penguin021"; the
  in-app licence body copies `LICENSE` exactly in both languages (the zh-Hans change swaps the
  handle only, so no translation is needed); `about_author` is a credit, not a copyright, and stays.

## Units

Each unit's **Docs** line is part of its acceptance: the commit that changes the behaviour changes
every document describing it. The line numbers were measured 2026-12-11; before committing, grep
the unit's key strings again (named in each line) for any document added since. Every unit also
updates its STATE line and its box here.

- [x] **0 — plan** (this file, DE-084, STATE).
- [x] **1 — R8 decline and the copyright name (items 5, 7).** Before writing the row, search
  `docs/LEDGER*.md`, `docs/history/` and `docs/rebuild/` for `R8`, `minif`, `proguard` and
  `obfusc` (rule 10). A `DECIDED_NON_ITEMS.md` decline: deferred, breakage risk named
  (kotlinx.serialization, the Shizuku binder, manifest entry points, F-Droid reproducibility per
  D-137, readable stack traces in users' logcat), `-dontobfuscate` if ever reopened.
  `about_license_body` in `values/` and `values-b+zh+Hans/`. Full ladder (a resource changed).
  Owes the rule review on the `DECIDED_NON_ITEMS.md` change (`bash .orch/neon.sh rules`, rule 28).
  **Docs:** `docs/LEDGER_E.md` row; `docs/rebuild/DECIDED_NON_ITEMS.md`;
  `docs/rebuild/architecture/permission_audit.md:60` ("builds are not minified") cites the
  decline; `README.md:238`. Re-grep `v_uurtjevragen` (outside `docs/rebuild/extraction/`, which
  quotes Tasker) and `minif`.
- [x] **2 — Geo-IP `User-Agent` (item 3).** Extract `internal fun
  configureConnection(conn: HttpURLConnection)` without changing behaviour; a test passing an
  in-memory `HttpURLConnection` subclass is seen failing on a null `User-Agent`; then set it.
  Remove a restating comment line to stay within `platform=339`. Owes the glue review.
  **Docs:** ledger row; `docs/rebuild/SECURITY_AUDIT_MODEL.md` "Geo-IP network exchange" (L99,
  what the provider receives); `docs/rebuild/SECURITY_REVIEW.md:46` ("disclosure is opt-in and
  minimal"); `permission_audit.md:21` (`INTERNET`); `README.md:151` and
  `fastlane/metadata/android/en-US/full_description.txt:57`, which say what ipwho.is learns, and
  `SECURITY.md:31` if it does; a `changelogs/35.txt` line within the `fdroid-changelog.sh` limit.
  Re-grep `ipwho` and `geo-IP`.
- [x] **3 — update restart, screen-off cold start, accessibility events (items 2, 6).**
  Manifest action and receiver branch, reason `package_replaced`; tests seen failing first for
  enabled-starts and disabled-does-not, which await `AppProcessScope`; the three existing
  receiver tests untouched. Then the screen-off start (design line 2): a failing
  `AmbientMonitoringServiceTest` with `isInteractive` false, the fix in `ensureRunning`'s
  first start; check the Tasker side with `XML_RECIPES.md` before citing it. Drop
  `accessibilityEventTypes` (omit it; an empty value fails AAPT2) and fix the XML header, with a
  test asserting no event types. Run `e2e/run.sh tests/unit`. Owes the glue review.
  **Docs:** ledger row(s); `docs/rebuild/DEVICE_TEST_SCRIPT.md` steps (`adb install -r` with the
  screen on and off; §19's flash overlay over the launcher after the XML change) and their
  `e2e/scenarios.toml` rows; `permission_audit.md:19` (`RECEIVE_BOOT_COMPLETED`: "after boot or
  an app update") and `:23`/`:71` (accessibility metadata); `full_description.txt:33`
  ("boot-start") and `:48` (presentation-only accessibility); `docs/RUNBOOK.md:28` and `:331`
  (boot receiver); `e2e/README.md:137` if the overlay wording moves; the architecture doc that
  owns the service lifecycle, if it describes startup (find it with `codemap.py feature`);
  `changelogs/35.txt`. Re-grep `boot`, `BOOT_COMPLETED`, `accessibility service` and
  `typeWindowStateChanged`.
- [x] **4 — `:domain` JVM pin and dependency submission (items 4, 1).**
  Settle the buildserver JDK from the newest `fdroid-compat.yml` run's log (`gh run list --workflow fdroid-compat.yml`,
  then `gh run view <id> --log` for the Java version) and apply design line 4. Measure for the
  disclosure: `javap -v` major before and after, and `classes*.dex` SHA-256 of
  `:app:assembleRelease` before and after. The gate is that two clean release builds of the new
  commit give one dex hash, plus the ladder; a changed dex is not a failure. Then the workflow
  (design line 1) and its actions in `build.yml`'s Node 24 list.
  **Docs:** ledger row(s); `.github/dependabot.yml` header (Gradle alerts come from the submitted
  graph); `docs/RUNBOOK.md` §8 "Dependabot upgrade / CI action bump" (L374: where Gradle alerts
  come from, what a security PR looks like) and the workflow list at L425; `README.md:182`
  ("the toolchain targets 21", wrong today for `:app` and `:platform`) and `build.yml:57–59`
  ("the app still compiles to 17 bytecode") to state each module's target;
  `docs/RUNBOOK.md:346` and `:517–519` (the JDK lockstep) if the pin adds a constraint;
  `docs/rebuild/FDROID_VALIDATION.md` if the buildserver JDK finding belongs there.
  Re-grep `jvmTarget`, `JDK 21`, `Dependabot` and a sibling workflow's file name.
- [ ] **5 — owner checks and close-out (owner, then a session).**
  On the phone: Unit 3's new steps and §19's overlay. After the train merges: run the submission workflow (or push to
  `main`) and re-run the `sbom` command above; it worked when `pkg:maven` is above 0. Then the
  findings' triage, this file's deletion and its STATE line's removal.
  **Docs:** the device results and the `sbom` count as ledger rows; the STATE changelog line.

Fix class: the default (PROTOCOLS Session discipline 5), not widened.

## Findings

None yet.
