# AGENTS.md

This file provides guidance to coding agents working in this repository.

## Purpose

Stride is a fully native iOS running coach app built with Swift and SwiftUI. It tracks running and strength workouts, imports/syncs HealthKit workouts, generates adaptive training plans, records weather, and creates route options for:

- Maintain Fitness
- 5K
- 10K
- Half Marathon
- Marathon
- A custom distance

## Key Commands

```bash
# Generate Xcode project from project.yml (required after editing project.yml)
xcodegen generate

# Run unit and UI tests from the generated scheme
xcodebuild test -scheme Stride -destination 'platform=iOS Simulator,name=iPhone 17'

# Run only unit tests
xcodebuild test -scheme Stride -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:StrideTests

# Run a single Swift Testing test class
xcodebuild test -scheme Stride -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:StrideTests/PaceCalculatorTests

# Run UI tests
xcodebuild test -scheme Stride -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:StrideUITests

# Run the StrideCore package's tests: no simulator, no app build (seconds, not minutes)
swift test --package-path Packages/StrideCore

# Build for release/archive
xcodebuild archive -scheme Stride -archivePath build/Stride.xcarchive

# Compile the shipping configuration without archiving — what CI's `build-release`
# job runs, and the fastest way to catch a Debug-only declaration read by Release code
xcodebuild build -scheme Stride -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
```

GPS, HealthKit, WeatherKit, CloudKit, and background delivery behavior require device entitlements and may need a physical device. The simulator is suitable for pure logic tests and most UI flow checks.

## Project Configuration

The Xcode project is generated from `project.yml` using XcodeGen. Edit `project.yml` to add targets, files, capabilities, packages, or build settings. Do not hand-edit the generated `.xcodeproj`.

- Targets: `Stride` (app), `StrideWidgets` (widget extension — the run's Live Activity plus
  the Home Screen / Lock Screen widgets), `StrideWatch` (the Apple Watch app — see "Watch
  app" below), `StrideTests`, `StrideUITests`. The app embeds the extension and the watch
  app via target dependencies.
- `StrideWidgets` compiles `Stride/Core/Models/RunActivityAttributes.swift` and
  `Stride/Resources/Assets.xcassets` from the app's tree: ActivityKit matches the two sides on
  the attributes *type*, and a widget bundle cannot read the app's asset catalog. Keep the
  Swift file free of app-only dependencies or the extension stops building. The snapshot the
  app publishes for the widgets (`WidgetSnapshot`) comes from the StrideCore package.
- **StrideCore** (`Packages/StrideCore`, a local Swift package linked by the app, the widgets
  and the watch) holds the Foundation-only models and services they share: `WidgetSnapshot`,
  `WatchContext`, `WatchRunSession`, `WorkoutStructure`, `GuidedWorkoutEngine`,
  `HeartRateZoneService`, the spoken cues, `UnitPreference`, `Double` formatting and
  `LocationQualityFilter`; and, in `Models/`, `Services/` and `Extensions/`, the shared enums
  (`Enums.swift`), the value types (`ValueTypes.swift`: `Split`, `Lap`, `Coordinate`,
  `WorkoutWeather`, the strength types) and every pure service that needs no SwiftData model, and the coach insight types a run stores
  (pace calculator, training load, best efforts, route heatmap and privacy, splits and laps,
  the strength library and progression, custom workouts, training breaks, trend and volume
  series, coach prompt helpers). What stays in the app reads `RunWorkout`, `ScheduledWorkout`,
  `TrainingPlan`, `UserProfile` or another app type, or a framework other than Foundation;
  `Coordinate`'s CoreLocation conversions are an app extension
  (`Stride/Core/Models/Coordinate+CoreLocation.swift`). It exists to cut build time: it is its own module, so an app change
  does not recompile it, and its tests run with
  `swift test --package-path Packages/StrideCore` on a Mac (or the Linux toolchain) with no
  simulator. Each target re-exports it (`StrideCoreExports.swift`), so no file needs
  `import StrideCore`. Rules: Foundation only; anything another target reads is `public`; a
  public struct the app builds needs an explicit `public init`; public types state `Sendable`.
  A test that touches only StrideCore types belongs in `Packages/StrideCore/Tests`, not
  `StrideTests`.
- **StrideData** (`Packages/StrideCore/Sources/StrideData`, a second target of the same
  package, linked by the iPhone app only) holds the SwiftData `@Model` classes: `RunWorkout`,
  `StrengthWorkout`, `ScheduledWorkout`, `TrainingPlan`, `TrainingWeek`, `UserProfile`,
  `SavedRoute`, `SavedWorkout`, `DeletedWorkout` and `Shoe`, and in `Services/` the
  Foundation-only services that read them (`TrainingPlanService`, `ProgressStatsService`,
  `StreakGoalService`, `WorkoutAnalyticsService`, `YearInRunning`, the backfills...). Their
  tests are in `Packages/StrideCore/Tests/StrideDataTests` and run with the same
  `swift test` on a Mac. `StrideSchema` (the model list,
  store URL and CloudKit container) stays in the app. Same rules as StrideCore, except it
  imports SwiftData; it is left out of the package on Linux. SwiftData names an entity after
  the bare class name, so the module move did not rename any entity or CloudKit record type.
  When you add a stored property, still add the field to `cloudkit/Stride.ckdb`.
- App Group `group.com.running.stride` is the only channel between the app and the extension —
  a widget runs in its own process with its own container. Both targets declare it; see
  "Widget data flow" below.
- iOS deployment target: 27.0
- Xcode version in config: 27.0
- Swift: 6.0 with `SWIFT_STRICT_CONCURRENCY: complete`
- App target: iPhone only
- Bundle ID: `com.running.stride`
- CloudKit container: `iCloud.com.running.stride`
- Swift package dependency: Pulse (`Pulse`, `PulseProxy`, `PulseUI`) for diagnostics/log inspection
- Apple frameworks/capabilities include SwiftUI, SwiftData, HealthKit, CloudKit, WeatherKit, CoreLocation, background location, Sign in with Apple, App Intents, and local notifications

Route generation needs no API key: by default `RouteGeniusService` builds loops and
out-and-backs from Apple Maps walking directions (`MapKitWalkingDirections`, behind the
`WalkingDirectionsProvider` protocol so tests can fake it). An optional OpenRouteService
key switches it to ORS. That key is entered at runtime
in **Settings → Route Genius API key** and stored in the Keychain via
`KeychainStore` (`AfterFirstUnlockThisDeviceOnly`) — never in `UserDefaults` and
never synced through iCloud KVS. No code reads `Stride/Resources/Secrets.plist`;
that path and its `.example` template are leftovers from an earlier design.

## Architecture

The app follows MVVM plus repository/service boundaries:

```text
View (SwiftUI)
  -> ViewModel or view-local state (@Observable where used)
      -> Repository protocol
          -> SwiftData store
          -> HealthKit store
      -> Service (pure Swift where possible, injected from AppContainer)
```

`AppContainer` (`Stride/App/AppContainer.swift`) is the dependency-injection root. It is created once at launch and injected through SwiftUI environment as `.appContainer`. It owns the `ModelContainer`, repositories, and long-lived services.

Business logic belongs in services or repositories, not directly in SwiftUI views. Keep plan generation, pace math, route generation, workout sync, analytics, and migration behavior unit-testable.

## Key Directories

| Path | Contents |
| --- | --- |
| `Stride/App/` | `@main` app entry point, `AppContainer`, UI testing support |
| `Stride/Core/Models/` | `StrideSchema`, app settings, release notes, Live Activity attributes (the `@Model` classes are in StrideData) |
| `Stride/Core/Repositories/` | SwiftData and HealthKit CRUD behind protocols |
| `Stride/Core/Services/` | Plan generation, pace math, workout tracking/sync, notifications, analytics, routes, weather, AI coach, migration, logging |
| `Stride/Features/` | SwiftUI feature modules: Dashboard, Training, ActiveRun, ActiveStrength, History, Progress, Settings, Onboarding, AppIntents |
| `Stride/Shared/` | Reusable components, extensions, icons, theme primitives |
| `StrideWidgets/` | Widget extension target — the run's Live Activity (Lock Screen + Dynamic Island) and the Home Screen / Lock Screen widgets |
| `StrideWatch/` | watchOS app target (B3) — today's session with a Start button, the week, the race |
| `Packages/StrideCore/` | Local Swift package: Foundation-only models and services shared by the app, widgets and watch, with their own tests (`swift test`) |
| `StrideTests/` | Unit tests using Swift Testing (`@Test`, `#expect`) |
| `StrideUITests/` | UI tests using XCTest and `XCUIApplication` |
| `ci_scripts/` | Xcode Cloud helper scripts |

## Core Domain Types

`Packages/StrideCore/Sources/StrideCore/Models/Enums.swift` contains shared enums:

- `RaceType`: `.maintainFitness`, `.fiveK`, `.tenK`, `.halfMarathon`, `.marathon`, `.custom`.
  `allCases` order is the goal-step order. A custom distance trains in the style of the nearest
  of the four races (`trainingStyle(forDistanceMeters:)`: under 8 km 5K, under 15 km 10K, under
  32 km half, then marathon). An unknown raw value decodes as `.fiveK`, so 1.0 shows a 10K goal
  as 5K; add a case knowing an older build sharing iCloud data will read it that way.
- `PlanKind`: `.standard`, `.pregnancy`, `.startRunning` — *which generator built the plan*, a
  separate axis from `RaceType`, which is *what the runner is training for*. See "Pregnancy
  plans" and "Start Running plans" below.
- `FitnessLevel`: `.beginner`, `.intermediate`, `.advanced`
- `WorkoutType`: `.easy`, `.tempo`, `.interval`, `.longRun`, `.race`, `.rest`, `.crossTraining`,
  `.strength`, `.walk` — the last of which no generator ever prescribes; see "Walking workouts" below
- `TrainingPhase`: `.base`, `.build`, `.peak`, `.taper`
- `RouteType`: `.loop`, `.outAndBack`
- `WorkoutLocation`: `.outdoor`, `.indoor`
- `UnitPreference`: `.metric`, `.imperial`
- `AIProvider`: `.appleOnDevice`, `.applePrivateCloud` (Apple Foundation Models only — no third-party providers or API keys).
  `.applePrivateCloud` is the **default** for new installs; see "AI coaching models" below
- `StrengthEquipment` and `StrengthFocus`

`Packages/StrideCore/Sources/StrideCore/Models/ValueTypes.swift` contains codable/sendable value types used inside SwiftData models:

- `Coordinate`: `CLLocationCoordinate2D` storage wrapper
- `Split`: one bucket per kilometre or per mile, closed automatically by `SplitBucketing`
- `Lap`: a boundary the runner marked by hand mid-run (A2). Deliberately *not* a `Split`:
  splits close on distance whether or not anyone asked, laps close where the runner said —
  the top of a rep, a turnaround, a track's lap line. `LapRecorder` builds them, and a run
  that was never lapped stores none rather than one lap restating the whole run
- `WorkoutSegment`, `WorkoutSet`, `WorkoutStructure`: structured run workout representation stored as JSON in `ScheduledWorkout`
- `WorkoutWeather`: weather snapshot attached to completed runs
- `RouteStep`, `GeneratedRoute`: route-generation results
- `StrengthExercise`, `StrengthWorkoutPlan`, `CompletedStrengthSet`: strength workout representation

`Packages/StrideCore/Sources/StrideCore/Models/RunFeel.swift` is the runner's post-run "how did that feel?" answer, five
steps stored on `RunWorkout.feelRaw` (raw values are persisted — never renumber them).
`RunFeelSignal` is the one place that judges a rating against the session's intended type
(an easy run rated hard is a fatigue signal; a tempo rated easy means soft paces); the coach
read, the coach chat and both plan-adaptation prompts all read it through that type.

`Packages/StrideCore/Sources/StrideCore/Models/PregnancyPlanTypes.swift` holds the pregnancy vocabulary: `GestationalAge`
(weeks+days from the due date — a pregnancy plan's clock, the way `raceDate` is a race plan's),
`PregnancyTrimester`, `PregnancyEffort` (talk test + Borg range, the only intensity prescription
a pregnancy plan makes), `PregnancyRedFlag`, and `PregnancyContraindication`.

## Training Plan Logic

`TrainingPlanService` generates periodized plans:

1. VDOT-based paces derived from the user's estimated 5K time via `PaceCalculatorService`.
2. Phases progress through Base, Build, Peak, and Taper, scaled to week count.
3. Weekly volume uses progressive overload with regular cutback weeks.
4. Plans balance easy/long running with quality work such as tempo and intervals.
5. Adaptation has two paths. Smart Adapt (`AppContainer.adaptedWorkouts`, the AI coach) rewrites
   sessions the runner picks. After every run, `TrainingPlanService.refreshPaces` re-paces
   every future session from the current VDOT and trend: `ActiveRunView` for a run recorded in
   Stride, `PlanLifecycleService.refreshPlanAfterImport` for one imported from Apple Health (the
   Watch, the Workout app, another app). The refresh re-reads its own output each time, so it
   must only ever re-pace: an adaptation that changes reps or distance, or steps from the stored
   pace, compounds run after run (P1.1). It skips sessions the runner changed on purpose in the
   last 7 days (`AdaptedSessions`, device-local in `UserDefaults`): `applyAdaptation(from:)` and
   `HeatAdaptationPolicy.apply` record them. A new way to edit a session on purpose must record
   it too, or the next run undoes the edit.

### Pregnancy plans

`PregnancyPlanService` is a **sibling** of `TrainingPlanService`, not a mode of it. A race plan
periodises upward toward a fixed date and prescribes by VDOT-derived pace; a pregnancy plan
tapers downward toward an estimated due date, prescribes by effort and duration, and has no
goal race, no intervals, and no race week. They share only the SwiftData models, which is what
lets the Plan tab, the widgets, history, and HealthKit sync handle a pregnancy plan without
knowing it is one.

Rules a change here has to keep — all of them sourced in
[`docs/PREGNANCY_RUNNING_EVIDENCE.md`](docs/PREGNANCY_RUNNING_EVIDENCE.md), which is the file
to read *before* touching any number in `PregnancyRunningPolicy`:

- **Every number carries its source.** `PregnancyRunningPolicy` is deliberately a wall of
  constants with citations attached rather than logic scattered through the generator. A
  prescription in a health feature with no source behind it is what that arrangement exists to
  prevent.
- **`TrainingPlan.planKind` is the discriminator**, not `RaceType`. A pregnancy plan carries
  `.maintainFitness` as its race type because it genuinely has no goal race.
- **No pace targets, ever.** Pregnancy moves the pace–effort relationship week by week, so
  every generated session leaves `targetPaceLowerBound`/`targetPaceUpperBound` nil and
  prescribes minutes plus a talk-test effort. `PregnancyPlanServiceTests` asserts this.
- **Three things must never touch a pregnancy plan**: `TrainingPlanService.refreshPaces` (would
  write VDOT bands over it), `AdaptableWorkoutSelector` (gates both Smart Adapt and
  apply-coach-feedback, and returns no candidates for one), and anything that adds a race. Each
  guard is a one-line check of `plan.prescribesByTime` or `plan.planKind.hasGoalRace` (so it
  covers Start Running plans too) and each is tested. The heat advisory skips such plans as well.
- **The screening gate is load-bearing.** `generatePlan` throws unless
  `UserProfile.pregnancyClearedAt` is set, so a future caller cannot route around
  `PregnancyPlanSetupView`. The contraindication and red-flag lists are reproduced in full and
  must not be summarised for a smaller screen — an abridged red-flag list reads as complete.
- Stride is not a clinician, and the copy says so on the plan, in setup, and in the doc.

Two entry points, and they must stay in step: **onboarding** (a "Specialized" section on the
goal step; picking it re-points steps 2 and 4 and the summary screen — see
`OBPregnancySubviews.swift`) and the **Plan tab's New Plan menu** (`PregnancyPlanSetupView`).
Both collect the same four inputs — due date, screening confirmation, pre-pregnancy weekly
minutes, habitual vigorous running — and both write them to `UserProfile` before calling the
generator. Onboarding also computes the plan's week span itself, to promise a number before
the plan exists; `weekCountBoundaries` in `PregnancyPlanServiceTests` is what keeps that
promise honest.

### Start Running plans

`StartRunningPlanService` is a third sibling: run/walk sessions for a new or returning runner,
ten one-week stages from 8 × (1 min run, 1:30 walk) to 30 minutes without stopping. Every
number is in `StartRunningProgram`; why each one is what it is, and what it was checked against
(NHS Couch to 5K), is in [`docs/START_RUNNING_PROGRAM.md`](docs/START_RUNNING_PROGRAM.md).
Update that doc in the same change as the table.

- **Same exclusions as a pregnancy plan, by the same guards.** `PlanKind.prescribesByTime` keeps
  `refreshPaces`, `AdaptableWorkoutSelector` and the heat advisory off it; `PlanKind.hasGoalRace`
  keeps race surfaces away. A new guard asks those, never a specific kind.
- **No pace targets.** Sessions are `.easy`, prescribed in minutes at talk pace; the distance is
  an estimate. The coach prompts say so (`AICoachService.timePrescribedNote`) and the run read
  compares time, not distance.
- **The stage is read back, not stored.** `StartRunningProgram.stage(matching:)` matches a
  session's structure against the table; `StartRunningPlanService.stage(of:)` does it for a week.
  A stored stage would be a new `@Model` field and so a CloudKit schema deployment.
- **Rebuild resumes, never skips.** `PlanLifecycleService.rebuildPlan` regenerates a Start Running
  plan from `resumeStage(for:)`, the last stage with a completed run (and a pregnancy plan through
  `PregnancyPlanService`). Before this switch both kinds were rebuilt as VDOT race plans.
- Weeks run Monday to Sunday so the runner's weekdays land right; a start after the week's last
  run day begins the next Monday.
- Two entry points, kept in step like the pregnancy plan's: **onboarding** (a card in the goal
  step's "Specialized" section, plus a "Switch to Start Running" hint when someone picks "New
  to running" for a race or fitness plan; it re-points step 4 to "How long can you run without
  stopping?" and the summary to `OBStartRunningReady`, see `OBStartRunningSubviews.swift`) and
  the **Plan tab's New Plan menu** (`StartRunningPlanSetupView`). Both ask the same question
  (`StartRunningProgram.StartingPoint`) and pass its `firstStage` to the generator.
- **The guided run calls it as run/walk.** `ActiveRunPresentation.cueStyle(for:)` gives
  `GuidedCueStyle.runWalk` to any run from a `prescribesByTime` plan, and
  `GuidedStepAnnouncement` then says "Run 3 of 8", "Walk", "Get ready to run", and the
  warm-up and cool-down by their segment labels, instead of "Rep", "Recover", "Main set done".
- **No recovery after the last rep, anywhere.** `GuidedWorkoutState.flatten` and the WorkoutKit
  builder (`HealthKitRepository.makeCustomWorkout`, which puts the last rep in a block of its
  own) both go from the final rep of the final set straight to the cool-down, matching
  `WorkoutSet.totalRecoverySeconds` and the playlist planner.
- **Repeat this week.** `StartRunningPlanService.repeatWeek(in:profile:now:)` inserts a copy of
  the current week and moves every later week, its sessions and the plan's end back seven days;
  `canRepeatWeek(in:now:)` refuses on the last week, outside the plan, or past a completed later
  session. `PlanLifecycleService.repeatStartRunningWeek` saves it and re-files the Watch
  schedule and morning reminders. The guidance card's "next week" line reads the following
  week's stage, so a repeat needs no stored flag.
- **Graduation.** `WeekGuidance.isFinished` turns the card into "Start Running complete" with a
  "Start a 5K plan" button, which opens `NewPlanOnboardingView(startsAfterStartRunning: true)`
  set to a 5K at "New to running".

### Training breaks ("not feeling your best" and holiday mode)

The runner tells the plan they're ill, injured or travelling (Plan tab, `TrainingBreakCard`
→ `TrainingBreakSheet`). The plan eases off (short easy runs) or pauses (rest days), then
eases them back in. Rules and numbers: [`docs/TRAINING_BREAKS.md`](docs/TRAINING_BREAKS.md);
update it in the same change as `TrainingBreakPolicy`.

- **Proposed, shown, then written.** `TrainingBreakPlanner` (pure) lists every change from
  `PlanChangeApplier.snapshot(of:)`; the sheet shows that list; `TrainingBreakApplier` writes
  the same proposal. Runs are rebuilt by `adaptWorkout` from a stub, like the coach's plan changes.
- **Never the race.** A break over race day is refused; the ramp stops the day before.
- **Undo is exact and polite.** `TrainingBreak` keeps each session as it was; undo and "I'm
  back" put back only sessions still the way the break left them.
- **Device-local record** in `UserDefaults` (`TrainingBreakStore`), so no CloudKit schema
  change. While a break is live, `refreshPaces` leaves its sessions alone
  (`TrainingBreakStore.protectedIDs`), alongside `AdaptedSessions`.
- Time-prescribed plans can pause but not ease off, and get no ramp.
- **The coach knows.** Its plan context and post-run read carry `TrainingBreak.coachNote(on:)`;
  the chat's plan changes can't add or harden a run on a break day; Smart Adapt skips break sessions.

## Persistence and Sync

- SwiftData is the local persistence layer.
- CloudKit is used for private iCloud sync when enabled and available.
- `AppContainer` falls back from CloudKit to local storage and then emergency in-memory storage if needed.
- `WorkoutSyncService` imports HealthKit workouts — runs, walks, and strength sessions — and can surface pending review workouts through `AppContainer.pendingReviewWorkout`. See "Walking workouts" below for the rules the walk half carries.
- **Stride reads its own Health exports back.** Every exported workout carries
  `HealthKitRepository.strideWorkoutIDMetadataKey` (the model's `id`), and the importer
  keeps it as the imported run's `id`. `WorkoutSyncService.withoutOwnExports` then links
  the stored run instead of importing a copy, because the observer fires on Stride's own
  save before `persistFinishedRun` has stored the HealthKit id. Any new import path
  (the Settings import uses it too) must go through the same filter.
- **A run in progress is checkpointed to disk.** `WorkoutTrackerService` writes a
  `RunCheckpoint` to Application Support on start, on pause and every 30 s of recording,
  and clears it in `finishWorkout`. On launch, `AppContainer.recoverInterruptedRun` saves a
  leftover one as a run and opens it for review, so a killed app loses at most 30 s (P1.2).
  `finishWorkout` builds its run with `RunCheckpoint.makeWorkout()` too: a new field the
  finished run carries goes in the checkpoint, or recovered runs silently lack it.
- **An indoor run holds an iPhone workout session.** Outdoors the location session keeps
  the app running with the phone locked; indoors `IndoorRunWorkoutSession` starts an
  `HKWorkoutSession` (iOS 26+) on start and ends it in `finishWorkout` (P2.1). Its builder
  never collects, so it writes nothing to Health: the run is still saved once, by
  `HealthKitRepository.save(_:)`. Don't begin collection on that builder, or Health gets
  a second workout. A session left by a crash is ended at launch.
- **A full `RunWorkout` fetch reads every blob.** Route, splits, distance series and
  samples are plain `Data` attributes, not external storage, so fetching a run loads them
  all. A check that only compares ids uses `RunWorkout.identityDescriptor` (ids only); a
  screen bounds its `@Query` by date (`runsOnlyDescriptor(since:)`) or by count. Leave a
  query unbounded only when its answer is all-time (achievements, shoe mileage), and say
  so in a comment (P3).
- Simulator builds disable CloudKit in `AppContainer.shouldUseCloudKit` — not because
  Simulator can't sync (Apple says it can) but because the unit-test suite runs there and
  builds real file-backed containers, which would otherwise write into the team's
  development container.
- **Every `ModelConfiguration` must name `cloudKitDatabase:`, including the ones that
  don't sync.** The parameter defaults to `.automatic`, which Apple documents as "enables
  managed CloudKit sync using the primary ubiquity container from the app's entitlements" —
  and `Stride.entitlements` names one. A configuration that omits the argument therefore
  syncs whatever it is called: this is how the local-only path, the tier-1 fallback, the
  simulator carve-out, `IntentDataProvider`, and the test fixtures all came to mirror to
  iCloud while Settings reported `Local Only`. Store opens in the app go through
  `AppContainer.makeConfiguration`, which decides this in one place; anything else says
  `.none` explicitly. See
  [`docs/CLOUDKIT_ANALYSIS_2026-07-28.md`](docs/CLOUDKIT_ANALYSIS_2026-07-28.md) §3 F1.
- **Changing the schema means redeploying it.** Adding a model type or a stored property —
  even an optional one — needs its field added to `cloudkit/Stride.ckdb` (the
  `CloudKitSchemaFileTests` failure lists the lines) and a **Deploy Schema Changes** in
  CloudKit Console before the build ships, because App Store builds see only the
  production environment. The `CloudKit schema` workflow imports the file into Development
  on merge; see [`cloudkit/README.md`](cloudkit/README.md). The release gate is in
  [`docs/CLOUDKIT_VALIDATION.md`](docs/CLOUDKIT_VALIDATION.md); deployment is additive-only
  and cannot be undone.

## Walking workouts

Walking workouts recorded in Apple Health are imported alongside runs (N38). They are
stored as `RunWorkout` rows carrying `WorkoutType.walk` — the same model, which is what
gives a walk the history row, the map, the splits and the heart-rate charts without a
second copy of any of it — and the whole feature rests on one invariant:

> **A walk is history, never training.**

The rules a change here has to keep:

- **`Sequence.runsOnly` and `RunWorkout.runsOnlyDescriptor()` are the two forms of that
  invariant**, in memory and in the fetch. Anything that means *running* — weekly volume,
  average pace, VDOT and the fitness trend, personal records, the streak, the coach's read
  on recent load, the widgets' week, the plan's pace refresh, Siri's totals — goes through
  one of them. Anything that means *what the runner recorded* — the History list, a
  deletion, the HealthKit dedup set — takes everything. Use the **descriptor** whenever the
  fetch is bounded: filtering a `fetchLimit`-ed result afterwards silently shortens the page.
- **`WorkoutType.countsAsRunning` is the predicate behind both**, and it is a different
  question from `isRunType`. `isRunType` asks "can an imported run complete a day scheduled
  as this?"; `countsAsRunning` is asked of recorded history. `.walk` is the case that makes
  the distinction earn its keep.
- **A walk never completes a plan day.** `WorkoutSyncService.linkToScheduledWorkouts` filters
  them out, the walk pass never calls it, and the run summary hides its link-to-plan button
  for a walk. `WalkImportTests` pins all three.
- **Walks import quietly**: no synced-run notification, no review sheet, no weather fetch.
  A banner per walk is what makes people turn notifications off.
- **The floor is `RunEffortPolicy.isRealWalk`, not `isRealRun`.** Runs are started on
  purpose so almost anything recorded is real; a walking workout is as readily the walk to
  the shop, so the floor is 400 m and five minutes.
- Import is on by default and switchable in **Settings → Data → Import walks**
  (`AppSettings.walkImportEnabled`, read during background sync via
  `AppSettings.syncedWalkImportEnabled()`). Turning it off stops future imports and leaves
  the walks already imported alone.
- Only `HKWorkoutActivityType.walking` is read — not `.hiking`, and not passive step
  tracking. Adding `.walk` needed no CloudKit schema change: it is a new raw value in an
  existing `String` field.

## Cross-training workouts

Rides, swims, rows, elliptical and stair sessions, and Watch "cross training" or "mixed
cardio" workouts, are imported from Apple Health as `RunWorkout` rows carrying
`WorkoutType.crossTraining` (B8) — the walk design above, with one difference: a
cross-training session **completes the plan's cross-training day**.

- **`WorkoutType.countsAsRunning` is false for `.crossTraining`**, so every `runsOnly` /
  `runsOnlyDescriptor()` reader drops it. The store predicates that spell the rule out by
  raw value (`WorkoutRepository.fetch`, `IntentDataProvider`, `ProgressView`,
  `RaceInsightsView`) exclude both raw values; a new one has to as well.
- **Reads through `ScheduledWorkout.completedWorkout` must take `runsOnly`** when they mean
  running: a cross-training day links its session through that same relationship.
  `TrainingWeek.completedDistanceKm`, `PlanSummaryService` and the plan tab's VDOT card do.
- **Linking is one-way per kind.** `WorkoutSyncService.linkCrossTrainingToScheduledWorkouts`
  considers only `.crossTraining` days; the run linker's `runsOnly` guard keeps a ride off a
  run day. `CrossTrainingSyncTests` pins both directions.
- **No walking/running samples.** `HealthKitRepository.ImportKind.readsFootSamples` is false
  for cross-training, so the importer takes distance only as the workout reports it and
  reads no distance series, splits or cadence. The activity list and the floor (ten
  minutes, no distance) live in `CrossTrainingImportPolicy`.
- Imports quietly, like walks: no banner, no review sheet, no weather. There is no settings
  toggle, and the Settings → Import from Health screen does not import cross-training yet;
  the background sync and History's refresh do.
- The run summary hides pace, the coach and the link-to-plan button for a session, and
  leads with its time when it has no distance. The activity (bike vs pool) is not stored:
  that would be a new `RunWorkout` property and so a CloudKit schema deployment.

## Strength workouts from Apple Health

Traditional strength, functional strength and core workouts recorded on the Watch or by
another app (Fitbod, Strong...) are imported as `StrengthWorkout` rows with no sets, by the
background sync and by Settings → Import from Apple Health. They count on the Progress
strength card, in the coach's strength block and in History, and complete a planned
strength day the way a Stride session does.

- **One session, however many recordings.** Stride exports every session it logs, and a
  runner who also starts the Workout app puts a second recording of the same hour in
  Health. `StrengthImportMerge` decides per workout: Stride's own export (its
  `StrideWorkoutID` metadata becomes the imported row's `id`) links to its session; a
  workout overlapping a stored session by half the shorter one links to it when it has no
  HealthKit id yet, and is tombstoned (`DeletedWorkout`) as a duplicate when it has one; of
  two imports at the same time the longer is kept. Both import paths go through
  `WorkoutSyncService.mergeStrengthImports`.
- **No sets means "from Health".** Stride never saves a session without sets, so the
  History row, the summary and `StrengthCoachContext` read an empty `completedSets` as an
  imported session. A HealthKit id alone does not mean that: every exported Stride session
  has one.
- **Details are read live, not stored.** The summary reads the activity, the recording app
  and average heart rate from Health when it opens
  (`fetchImportedWorkoutDetails(forWorkoutID:)` → `ImportedWorkoutDetails`). Storing any of
  it would be a new `StrengthWorkout` property and so a CloudKit schema deployment. Active
  energy is left out: Stride does not ask to read it.

## Weather-tuned workouts

Stride reads tomorrow's forecast where the runner actually runs, and asks — the evening
before — whether a session that falls in the heat should change (N39). The split of
responsibilities is the point of the feature and is what a change here has to keep:

```text
WeatherKit  →  WeatherService.hourlyForecast  →  [ForecastHour]
                                                       ↓
                              HeatAdvisoryService (plumbing: which session, whose
                              location, what to persist, when to notify)
                                                       ↓
                              HeatAdaptationPolicy (every judgement, every number — pure)
                                                       ↓
                    HeatAdvisory  →  UserDefaults  →  HeatAdvisoryCard / HeatAdaptationSheet
                                  →  NotificationService.scheduleHeatAdvisory (18:00, day before)
```

- **Weather on screen needs the Apple Weather credit.** Any view that shows WeatherKit
  data (a recorded run's conditions included) carries `AppleWeatherAttribution`: the
   Weather mark plus the legal-sources link. App Review rejected 1.0 under guideline
  5.2.5 without it. Lists credit once at the foot, not per row.
- **Every number carries its source.** `HeatAdaptationPolicy` is a wall of constants with
  citations attached, and [`docs/HEAT_ADAPTATION_EVIDENCE.md`](docs/HEAT_ADAPTATION_EVIDENCE.md)
  is the file to read *before* touching any of them — the same arrangement, and the same
  reason, as `PregnancyRunningPolicy`. Update the doc's row in the same change.
- **The tier is the worst of three scales**, never an average: temperature + dew point
  (°F sum), dew point alone, and apparent temperature. No single one covers both a dry
  38 °C afternoon and a saturated 24 °C dawn, and both change what a session should be.
  `SmartCoachCards.heatCard` takes `max` of two urgencies for the same reason.
- **Dew point, not relative humidity.** `WorkoutWeather.dewPointCelsius` is optional
  because it is newer than the type; rows without it fall back to the Magnus derivation in
  `HeatAdaptationPolicy.dewPointCelsius(for:)`. It cost no CloudKit schema change —
  `WorkoutWeather` is JSON inside `RunWorkout.weatherData`, not a stored property.
- **The prompt threshold depends on the session.** Quality and long runs prompt from
  `.moderate`, easy runs from `.high`, and a race never prompts at all — the same
  fixed-point rule `AdaptableWorkoutSelector` and `MissedWorkoutShift` follow. Pregnancy
  plans are excluded outright: their sessions are prescribed by effort, which already
  self-corrects in heat.
- **The advisory is derived data and lives in `UserDefaults`, not SwiftData.** It is
  rebuilt from the plan and the forecast whenever the app runs, it is worthless once the
  session is behind the runner, and it describes a forecast rather than something that
  happened. A `@Model` for it would mean a schema deployment and rows syncing between
  devices that will each re-derive it more accurately from their own location.
- **Dismissals are keyed by session *and* tier.** Answering a `.moderate` advisory settles
  the moderate one; a forecast that worsens to `.severe` overnight is new information about
  a materially different day and gets to ask again.
- **Location comes from the last recorded run's start**, not from a live location request.
  No new permission, and it answers the question that matters — where this person will be
  running tomorrow, not where the phone is tonight.
- **The banner fires at 18:00 the day before** (`NotificationService.heatAdvisoryDelivery`),
  delivers immediately if the app is opened later that same evening, and sends nothing once
  the session's own day has begun — a warning the runner can no longer plan around is the
  thing the feature exists to avoid. From then on the dashboard card is the surface.
- **An unanswered advisory is a decision, not a notice.** It sits at the very top of the
  Home tab, above the week summary, and `HeatAdaptationSheet` presents itself over Home the
  moment one exists — with no Close button and `interactiveDismissDisabled(true)`, so the
  only exits are "Apply to tomorrow's workout" and "Run it as planned". Both count as an
  answer and both clear the card; nothing else does, including a relaunch. Auto-presentation
  is held back in UI tests (a modal over Home would block every flow starting there) and
  while the strength `fullScreenCover` is up (a sheet raised over a cover from the same
  presenter silently fails to appear), retrying when that closes.
- Applying an adaptation goes through `HeatAdaptationPolicy.apply`, which touches the
  prescription and nothing else, and clears `healthKitPlanID` because the workout already
  on the Watch describes the old one. The structured form's per-segment paces move with the
  band, or the structure is cleared — leaving it would have the guided-run engine calling
  out the pace the runner just agreed to back off from. `HeatAdaptationSheet` then re-files
  the session with `syncWorkoutPlan(for:unitPreference:)` and replaces its morning reminder;
  clearing the id alone left the Watch on the old prescription until the next cold launch
  (P2.4). Any in-place edit to a session already in the Workout app needs the same re-file —
  the post-run pace refresh does it through `PlanLifecycleService.refileRepacedSessions`.
- On by default, switchable in **Settings → App → Heat adaptation**
  (`AppSettings.heatAdaptationEnabled`).

## Training nudges (A9)

Three evening notifications beyond the 8 AM workout reminder: the **streak nudge**, the
**missed-workout push** and the Sunday **weekly recap**. Same split as the heat advisory —
`TrainingNudgePolicy` is pure and holds every decision, `NotificationService` holds the
copy and the `UNUserNotificationCenter` calls, and `ContentView.refreshTrainingNudges`
does the plumbing on every foreground and on every plan change. All of it is gated by
`AppSettings.trainingNudgesEnabled` (**Settings → App → Training nudges**, on by default).

Rules a change here has to keep:

- **The 18:00 slot holds one push.** Streak or missed-workout, never both, and the streak
  wins because it is the one that cannot be said tomorrow. The recap keeps a Sunday 19:00
  slot of its own so a readout is never crowded out by a prod.
- **A missed slot is decided, not assumed away.** The app gets no background wake, so
  `TrainingNudgeDelivery` resolves `.scheduled` / `.immediate` / `.skip` the way
  `NotificationService.HeatAdvisoryDelivery` does. Everything past the kind's cutoff hour
  is dropped rather than delivered too late to act on, and `TrainingNudgeLog` is what
  keeps an `.immediate` delivery from repeating when the app is opened twice the same
  evening. A *scheduled* request needs no such guard — it carries a stable identifier, so
  re-arming replaces it.
- **The push and the card share one dismissal.** The missed-workout push reads
  `MissedWorkoutDetector.promptFlaggedDateKey`, the same once-a-week flag
  `MissedWorkoutsRecoveryCard` writes. Two spellings of that key is how the Lock Screen
  ends up asking a question the runner already answered on the dashboard.
- **Nothing to say means nothing is sent.** A week with no runs gets no recap, a streak
  under `minimumStreakToProtect` is not worth protecting, and the refresh cancels a
  pending nudge whose reason has gone away.

`triggerTrainingNudgeTestNotifications` fires one of each with sample numbers, for reading
the copy on a real Lock Screen.

## Shoe tracking

Runners add their pairs in **Settings → Shoes**; each run can name the pair it was run in,
and Home nudges when a pair in rotation is nearly worn out. `ShoeWearPolicy` holds every
judgement (pure, tested in `ShoeTrackingTests`), `ShoeAssignment` the few writes.

- **Mileage is derived, never stored**: `startingDistanceMeters` plus the runs whose
  `RunWorkout.shoeID` names the pair. Runs point at a shoe by UUID, not a relationship,
  for the same out-of-order-sync reason as `linkedScheduledWorkoutID`. Views fetch through
  `RunWorkout.shoeMileageDescriptor`, which loads only `shoeID` and `distanceMeters`.
- **The default pair is put on new runs only from its `startDate` on**, so a retroactive
  HealthKit import never credits old runs to new shoes. Walks are never auto-assigned.
  The three insert paths that call `ShoeAssignment.assignDefaultShoe` are the run-finish
  path, the background HealthKit sync and the manual import.
- **The 800 km / 500 mi default is convention, not evidence**, and the code says so. Each
  pair carries its own `replacementDistanceMeters`.
- **The nudge's dismissals are keyed by pair and wear level** (`ShoeNudgeDismissals`, in
  `UserDefaults`), so "not yet" at nearly done does not silence a pair once it is worn out.
- Adding `Shoe` and `RunWorkout.shoeID` is a CloudKit schema change: run
  `--init-cloudkit-schema` and deploy before shipping (see "Persistence and Sync").

## Sharing and route privacy

Anything that sends a route out of the app goes through `RoutePrivacy`
(`Packages/StrideCore/Sources/StrideCore/Services/RoutePrivacy.swift`): it hides the first and last stretch of every run
(200 m by default) and any private place the runner adds in Settings → Route privacy, and
splits what is left into pieces so no line is drawn across a hidden stretch. The run card
(`ShareCardModel`, `RouteSnapshotService.routeSnapshot(segments:)`) and a single run's GPX
file (`GPXExport.document(for:privacy:)`) apply it. The full-data export does not: it is the
runner's own backup. A new sharing surface (a recap card with a map, a replay video) must
apply it too. Settings live in `UserDefaults` per device, so a home location never reaches
iCloud key-value storage.

The route replay video (`RouteReplay` for timing and geometry, `RouteReplayVideo` to render
it) draws the share card's already-trimmed `routeSegments`, so it inherits route privacy
rather than applying it again. It is rendered on the tap from the share studio, never ahead.

## Run playlists

Stride builds a playlist shaped like the session and saves it into the runner's Apple
Music library (N40). The split of responsibilities mirrors the heat feature, and the two
boundaries at the top are what a change here has to keep:

```text
ScheduledWorkout  →  RunPlaylistPlanner  →  RunPlaylistPlan   (pure, tested)
                          ↑                       ↓
                  MusicEnergyPolicy        RunPlaylistService  (MusicKit: auth, tracks, write)
                  (every number)                  ↓
                                          MusicLibrary.shared  →  a real library playlist
                                                  ↓
                                          RunPlaylistLink  →  UserDefaults (RunPlaylistStore)
                                                  ↓
                                  RunPlaylistCard (Plan → workout detail)
                                  RunPlaylistSettingsView (access + per-tier overrides)
```

- **Stride writes a playlist; it never plays one.** The result is a real Apple Music
  playlist, so it syncs to the Watch, opens in the Music app and outlives Stride, and the
  runner presses play themselves. The app does not become a music player and it never
  touches the audio session — `RunVoiceCoach` owns that, and it exists to *duck* whatever
  the runner chose rather than to replace it. `ApplicationMusicPlayer` appears nowhere.
- **No claim is ever made about tempo.** The Apple Music catalogue publishes no BPM —
  `Songs.Attributes` carries genre, duration and artwork and nothing about the beat — so
  cadence-matched playlists are not buildable from Apple's data and nothing in the UI
  pretends otherwise. Genre is the only signal Apple gives, so genre is what the tiers are
  built from, and the Settings screen says so in as many words. Adding real BPM means
  adding a third-party audio-analysis source, which is a network dependency and a second
  API key, not a tweak.
- **`MusicEnergyPolicy` is editorial, not evidence, and says so at the top.** It is shaped
  like `HeatAdaptationPolicy` and `PregnancyRunningPolicy` — one wall of constants rather
  than judgements scattered through a generator — but it carries no citations because there
  are none to carry. Do not add scientific-sounding sourcing to a genre table; that is the
  same failure as an unsourced health prescription, pointing the other way.
- **A pregnancy session is capped at the `steady` tier**, and the cap is asked of
  `TrainingPlan.planKind` via `Session.isPregnancyPlan`, never inferred from the session. A
  pregnancy plan carries its moderate day as `WorkoutType.tempo`, so mapping by type alone
  scores it `hard` — exactly the reading those plans are designed to avoid. Its effort
  ceiling is "talk but not sing"; the music's ceiling matches. Nothing here reads or writes
  a pace, so the no-pace-targets rule is untouched.
- **`RunPlaylistPlanner.WorkingBlock` tracks what each block is made of**, and that is
  load-bearing rather than incidental. Smoothing by "merge into the longer neighbour" reads
  fine until you trace 10 × 400 m: the first rep's long neighbour is the 15-minute warm-up,
  so the interval body gets eaten a rep at a time and the session comes out as one calm
  block. Two rules fix it and both are tested — a **short** neighbour is preferred to a long
  one, and a merged block is named for the energy that contributed the most seconds.
- **The link lives in `UserDefaults`, not on `ScheduledWorkout`.** A new stored property on
  a `@Model` means a `--init-cloudkit-schema` run and a **Deploy Schema Changes** before the
  build can ship, and this feature does not need that gate: the thing worth syncing — the
  playlist — already syncs through the runner's Apple Music account. What stays device-local
  is Stride's note of which playlist belongs to which session, so a second device offers to
  build rather than to open. `AppContainer.resetAllData` clears the links for the same reason
  it clears the widget snapshot; it deliberately does **not** delete the playlists, which are
  in the runner's library and not Stride's.
- **Rebuilding replaces the same playlist's contents** (`MusicLibrary.edit`), so a runner who
  rebuilds three times has one playlist and not three. `edit` throws for a playlist another
  app created — and the runner may simply have deleted it — so both cases fall back to
  creating a fresh one and re-pointing the link. Pools are shuffled per build, which is what
  makes a rebuild worth doing.
- **The Music app URL is bare `music://`. Do not give it a path.** Every path tried on device
  was rejected, each time with Music opening and then showing an error, and the published
  advice was wrong about the second one:
  1. `music://music.apple.com/library/playlist/<id>` — *"item not available"*. iOS deep links
     reach **catalogue** playlists only, and a playlist Stride created in somebody's library is
     private by definition.
  2. `music://music.apple.com/library` — widely documented as working, including on Apple's own
     forums. It is not: Music opens and still errors. The library root is no more linkable than
     the playlist.
  3. Bare `music://` — no path, nothing to reject.

  So the button launches Music and cannot land on the playlist, which is why it is the
  secondary action and is labelled `Open Apple Music` rather than `Open in Music` — the
  earlier label promised a destination and is what made the feature read as broken. The
  playlist's name is on the card, to be found by eye.
- **Playback queues the `MPMediaPlaylist`, not a play-parameters descriptor.** `play(_:)` looks
  the playlist up by name through `MPMediaQuery.playlists()` and hands it to
  `MPMusicPlayerController.systemMusicPlayer` — the same player the Music app drives, so Now
  Playing, the Lock Screen and Control Center all show Music and Stride's audio session is
  still never touched. `ApplicationMusicPlayer` would make Stride the player and is the thing
  being avoided.

  The first attempt built an `MPMusicPlayerPlayParametersQueueDescriptor` from the *playlist's*
  play parameters and always failed with "couldn't start this playlist". The mistake was
  structural, not a matter of tuning: that descriptor takes a queue of **item** parameters — the
  songs — so a playlist's own parameters are not something it can represent. `MPMediaPlaylist`
  is an `MPMediaItemCollection`, which `setQueue(with:)` takes directly, so the whole playlist
  queues with no per-track bookkeeping and no bridging between frameworks. Matching is by name,
  which is why the name is on the link: MusicKit's playlist ID and MediaPlayer's `persistentID`
  are different identifier spaces. A runner who renames the playlist breaks the match and is
  told to rebuild.
- **Stride is the only place the playlist can be read, so the track list is stored, not
  fetched.** Because no URL opens a private library playlist, `RunPlaylistDetailView` is the
  one surface where a runner can see what they are about to run to — and a screen standing in
  for something that already failed on device should not itself need authorization, a library
  round trip and a network to render. `RunPlaylistLink.tracks` is written at build time and the
  screen groups it back into blocks via `RunPlaylistTrackSection.sections(from:)`, which works
  only because the planner guarantees no two neighbouring blocks share an energy. The cost is
  that it shows the playlist *as Stride built it* and does not follow edits made in Apple
  Music, which the screen says in a line rather than implying a freshness it lacks.
- **A track list per session is why links are pruned.** A name and an ID would have been
  negligible forever; twenty tracks per session in `UserDefaults` — read into memory whole — is
  not, so `RunPlaylistStore.prune` drops links past `retention` after each build. Pruning a
  link never touches the playlist.
- **A missing subscription is a supported path, not a blocked one.** `MusicSubscription`
  decides whether tracks come from the catalogue or the runner's own library; a
  non-subscriber gets a playlist either way and is told afterwards where it came from. There
  is no upsell: a feature that answers "build me a playlist" with a subscription offer is not
  answering the question.
- Two registrations, and both fail the way a missing App Group does — silently locally, then
  fatally at export. `NSAppleMusicUsageDescription` is in `project.yml`'s `info:` block
  (without it the prompt never appears and authorization returns `.denied`), and the
  **MusicKit** service must be enabled on the `com.running.stride` App ID at
  [developer.apple.com → Identifiers](https://developer.apple.com/account/resources/identifiers).
  Automatic signing can look that service up but never create it.
- Entry point is the **Plan tab → workout detail** card, on any run that is not yet
  completed. Access and the per-tier overrides live in **Settings → Run playlists**.

## AI coaching models

AI coaching runs entirely on Apple's Foundation Models framework. There are no third-party
providers, no API keys and no per-token cost. Two models sit behind one API, chosen by
`AIProvider` in **Settings → AI Coach → Model**:

| | `.appleOnDevice` | `.applePrivateCloud` (default) |
| --- | --- | --- |
| Type | `SystemLanguageModel.default` | `PrivateCloudComputeLanguageModel` (iOS 27+) |
| Context | ~8K tokens | 32K tokens |
| Network | none | required |
| Entitlement | none | `com.apple.developer.private-cloud-compute` |

Both conform to `LanguageModel`, so `LanguageModelSession`, the `@Generable` schemas in
`FoundationModelsCoachTypes.swift`, the instructions and every downstream mapping are shared.
`FoundationModelsCoachBackend.withServerFallback` is the only place the two differ.

- **Private Cloud Compute is the default for new installs** (`AppSettings`). It is safe as a
  default because it *degrades* rather than fails: every server request is gated on
  `PrivateCloudComputeLanguageModel.availability`, and a `.networkFailure` or
  `.serviceUnavailable` is retried on the on-device model, which is what Apple's guidance
  asks for. A runner who explicitly picked on-device keeps that choice — the default only
  applies when the key has never been written (the same M15 no-clobber rule as every other
  setting).
- **The daily quota is the one failure that is not silently downgraded.** PCC gives each
  person a daily request allowance (raisable via iCloud+), and Apple asks apps to keep that
  status *visible* rather than spring it in a dismissible alert. So
  `.quotaLimitReached` becomes `OnDeviceCoachError.serverQuotaExceeded(resetDate:)`,
  **Settings → AI Coach** renders `ServerModelStatus` with the "Show options" upgrade button
  (`QuotaUsage.limitIncreaseSuggestion.show()`), and the chat view names the real cause
  instead of telling the runner to go and enable Apple Intelligence. The run read is the
  exception: it starts by itself when a run is opened, so on `.serverQuotaExceeded` it is
  written on-device (as the Coach Tips are) rather than dropping to the local summary.
- **Reasoning level** is set per task through `ContextOptions(reasoningLevel:)` and only on
  the server path: `.light` for chat (a runner is waiting on it), `.moderate` for run
  insights and single-workout adaptation, `.deep` for whole-plan adaptation. When passing
  `contextOptions` to the guided-generation overload, keep `includeSchemaInPrompt: true` —
  that overload drops the standalone argument and its default is `true`, so omitting it
  loses the schema bias.
- **The Home tab's Coach Tips are worded by the on-device model, not chosen by it.**
  `SmartCoachCards` still picks the cards, scores them and computes every amount; the
  model only rewrites each card's title and message (`CoachTipRewriter`,
  `AICoachService.writeCoachTips`). A rewrite is dropped unless its digit-written numbers
  match the card's exactly, and it is bound to the card text it was written from, so the
  hard-coded copy is what shows while the model writes, on devices without Apple
  Intelligence, and wherever a rewrite fails the check. Runs on the runner's `AIProvider`
  (PCC by default); on `.serverQuotaExceeded` it retries on-device instead of surfacing
  the quota, since nobody asked for the tips. `glance` (widget, Siri) and `derivation`
  are never rewritten.
- **A tempo or interval session's planned pace is for the work, not the whole run.** The
  run read judges a run as the session it fulfilled (`AICoachService.readBasis`: the
  planned type, else `intendedWorkoutType`) and never holds the whole run's average pace —
  warm-up, recoveries and cool-down included — against a work pace.
  `CoachRunComparison.PlannedPaceScope` says which a target is; for a tempo block between a
  warm-up and a cool-down, `CoachRunComparison.blockPace` reads the block off the splits.
  Pace fade and heart-rate drift are only read for a run meant to be one effort
  (`RunWorkout.splitsAreOneEffort`), and the "usual" a run is compared with is the same
  intended type's.
- **The coach words its replies for the runner's experience.** `CoachVoice` turns the
  profile's `FitnessLevel` into a closing paragraph on the chat, run read and both
  adaptation instructions (`AICoachService.chatInstructions(for:)` and friends): no jargon
  for a new runner, terms explained once for a recreational one (also the voice with no
  profile), terms used freely and exact figures for an experienced or competitive one.
  Only the wording moves; what the coach judges is the same for every level, so keep
  judging rules in the shared text and wording rules in `CoachVoice`, and keep the
  `@Guide` descriptions level-neutral (they are static). The paragraph goes right after
  the instructions' opening role line, not at the end, where the on-device model gave it
  little weight. The model copies the app's own prompt lines nearly word for word, so
  for a plain voice (`CoachVoice.usesPlainFacts`: new and recreational) those lines are
  written plainly too (zones by feel, "a hard effort" not "threshold"), and
  `CoachVoice.tileText` swaps "spm" and "threshold" in the short tile text.
- `AICoachService` never imports `FoundationModels`. It talks to `OnDeviceCoachGenerating`,
  and PCC state reaches the UI as `ServerModelStatus`, a plain value type. That is what keeps
  the coach testable with a fake backend — see `StrideTests/FoundationModelsCoachServiceTests.swift`.

The entitlement is **managed**: Apple assigns it to the developer account on request (App
Store Small Business Program, under 2M first-time downloads), and unlike App Groups or
HealthKit it cannot be self-served in the developer portal. Until it is granted, automatic
signing cannot issue a matching profile and signed builds fail at export. An unentitled
build still runs — `availability` reports unavailable and every request goes on-device.

Reference: [Adding server-side intelligence with Private Cloud Compute](https://developer.apple.com/documentation/foundationmodels/adding-server-side-intelligence-with-private-cloud-compute).

### Home (customizable)

Everyone's Home since 2026-12-11 (Jacob: "make this layout the default and get rid of the
old"); the classic Home and the Settings → Home layout switch were removed. Header debug and
the ladybug stay TestFlight/Debug only. The runner arranges the `HomeCardKind` catalog, each card
drawn by `DashboardView.homeCard`. A new card is a new case, an `availableHomeCards` check
and a `homeCard` branch. (An AI-arranged Home was tried from PR #599 and removed on
2026-12-11; `HomeRetiredSettings.remove` clears its keys and the old switch's.)

- **Pure layout in StrideCore** (`CustomHomeLayout`): order, add/remove, reorder (Home's
  Move up/down step over cards that are skipped today), four presets, a starter that is
  the classic Home's order. Saved device-local by `CustomHomeStore`; a card a newer build
  added is dropped on load, not the layout.
- **Pinned**: today's session, its Start button and the alert slot stay
  on top. A placed card with nothing to show today is skipped (the editor says when it shows).
- **Editing**: "Edit Home" in Home's toolbar and footer opens `CustomHomeEditorSheet` at
  half height so Home's cards move behind it; a long press on a card offers Move up,
  Move down, Remove, Edit Home.
- **Saved layouts** (`SavedHomeLayouts`, device-local `SavedHomeLayoutsStore`): "Save as…"
  in Edit Home's *Start from* row keeps the current cards under a name (up to six, one per
  name, case-insensitive). A tap applies one; a long press updates, renames or deletes it.
  Applying copies the cards: later edits to Home don't change the saved layout.
- **Living header** (`LivingHeaderView`, `LivingHeaderScene`): the top of the customizable
  Home, replacing the week calendar card there. A painted sky (time of day, WeatherKit
  conditions, hills) with today's route (dashed before the run, drawn once in the route
  gradient after it, the start pin riding it), the greeting and one coach line, and the week
  strip (`WeekCalendarView(onScene: true)`) on the dark ground band. The sun/moon and the
  loop keep to a trailing column so they never cross the text. It is the design system's one
  written exception to "nothing loops": only clouds, rain, snow, stars and the pin move, and
  they stop under Reduce Motion, in Low Power Mode, off screen and in the background. Don't
  add looping motion elsewhere. Not a button: no tap-to-cycle (removed 2026-12-11).
- **Coach voice** (`HomeVoice`, `HomeVoicePicker`, device-local `HomeVoiceStore.key`):
  Calm / Warm (default) / Cheeky. With the AI Coach on, Apple Intelligence writes the line in
  that voice (`HomeVoiceLine`: prompt, checks, cache; `AICoachService.writeHomeVoiceLine`,
  `HomeVoiceLineModel`), with `HomeGreeting`'s rule line as its brief and fallback. Checks:
  ≤110 characters, one line, no emoji or `!`, numbers only from the facts, and a Cheeky word
  list (body, weight, pace, missed runs). It writes the headline too (in place of "Good
  morning": ≤4 words, ≤24 characters, same checks; a failed headline falls back to the rules'
  greeting and keeps the line). Cached per time of day/moment/voice/situation/day; failures wait
  30 minutes. Pull to refresh syncs Health, readings and weather, ends the spinner, then bumps
  `pullRefreshCount`, whose task asks for the tip and the line from the next redraw (which holds
  the synced runs). While a request is due or running the header shows still placeholder
  bars, not the rules' words (`HomeVoiceLine.display`); a line from today for the same moment
  stays up meanwhile; the rules' words after a failure, a throttle, or 8 s. Health warnings stay
  in the alert slot, always Calm.
  Not the AI Coach's `CoachVoice`, which follows fitness level.
- **Today, Start a run, sizes** (2026-12-11): `HomeCardKind.today`/`.startRun` are catalog cards
  (Today is fixed since the zones below); Up next never folds into Today. `CustomHomeLayout.small` + `rows(for:)` put
  two small cards (`canBeSmall`) side by side; a lone small card is full width. Layout JSON has
  `version` 2: older layouts get Today + Start a run prepended on load.
- **Chart cards** (`HomeChartCards.swift`, numbers in StrideCore `HomeTrends`): Weekly
  distance (8 weeks of bars), Run days (4-week dot grid), Easy pace (weekly easy-run pace
  line, faster is higher). No axes; tap opens Progress. They read Home's newest 60 runs, so
  each takes `coversFrom` and hides rather than drawing weeks it can't see.
- **Full-screen graphs** (`HomeMetricDetailView`, numbers in StrideCore `HomeMetricSeries`):
  Weekly distance, Run days, Easy pace, This month and Streak cards push their own graph
  (range chips remembered per graph in `homeGraphRange.<metric>`, scrub to select, three stats).
  It queries every run with `allRunsSummaryDescriptor`, not Home's newest 60.
- **Fixed and movable zones** (2026-12-11, Jacob): Today is fixed (`HomeCardKind.isFixed`,
  always `cards[0]`, never moved or removed; it follows the day picked on the week strip).
  Race countdown, Training break and Year in running are occasional (`isOccasional`): added or
  removed, never moved; awake ones show in catalog order. Both live inside the living header
  under the week strip with the alert slot (`customHomeFixed`); `layout.ordered` is the
  runner's movable cards below it.
- **Full-bleed header**: `LivingHeaderView` runs edge to edge, its sky's top colour carries on
  up behind the title bar (the bar shows no title there: inline mode with an empty principal item), and the page
  (`surfacePrimary`) rises over two sky-toned hills as the ground, so the week strip and fixed
  cards sit on Home's own background in the app's appearance.
- **Header life** (`LivingHeaderScene.drawRunner`): flat-illustration hills (back, far, near)
  with lit rims and our own running props (`LivingHeaderProps`: bushes, route flag, trail
  marker, tufts, specks; never CARROT's art). An illustrated runner (`RunnerFigure`, ~48pt on the
  near hill) with planted feet: it moves exactly `RunnerFigure.strideLength` per stride, steps
  land on the hill under the stance foot (`HillCurve.y(atX:)`), it leans into climbs, cadence
  1.35 strides/s (snow 1.0, shorter stride). Headlamp at night, footprints in snow, faded in fog,
  dressed by `HomeSky.outfit` (`RunnerOutfit`). Weather on the ground (`LivingHeaderGround`):
  rain puddles with drop rings and footstrike splashes, snow caps on the hills and bushes, all
  derived from `time` (no Canvas state). All still under Reduce Motion / Low Power.
- **Runner moments** (StrideCore `RunnerMoment`/`RunnerMotion`, `RunnerPose` in `RunnerFigure.swift`): each
  crossing picks stride-out, butt kicks, watch check, wave, quad stretch or reach up, weighted by
  today's workout (`RunnerMoment.Day`). Speed changes go only through cadence; `travel` (its exact
  integral) moves body and stride, so feet stay planted. In-place moments (`sit`, `stretch`, `RunnerStill`,
  `LivingHeaderScene+InPlace.swift`) fade in on the hill instead of crossing; on rest days the runner
  only sits (breathing, an occasional sip), never runs. TestFlight "Header debug" (ladybug on Home, or
  Edit Home; `LivingHeaderDebug`, key `debugLivingHeader`) is a short see-through sheet of chip rows
  with Home live behind it; it forces time, weather, temperature, scenery, day, indoors, moment, loop.
- **Sky follows the real sun** (`HomeSky.SunTimes.on`, NOAA equations, from `HomeFactsModel.runLocation`):
  dawn and dusk are 15% of daylight each and night starts at sunset, when an iPhone on automatic
  appearance turns dark. Without a location: 6:00/20:00. In-place moments stand at 0.46 of the
  width, clear of every scenery's props.
- **Christmas** (Dec 24–25, `HomeSky.isChristmas`, `sky.christmas`): Santa hat (`RunnerOutfit.Head.santa`,
  only the hat changes) and every 45 s a sleigh with three reindeer crosses low over the hills
  (`LivingHeaderScene+Christmas.swift`). Header debug → Season forces it.
- **Strength days**: `RunnerMoment.strength` (in place, `RunnerStill.squat/lunge/raise`): no running;
  squats, lunges and calf raises on a coral mat on the near hill in a 24 s loop (`drawMat`).
  Strength stays outdoors even when its location is Indoor.
- **Indoor runs** (`LivingHeaderScene+Indoor.swift`): when today's scheduled workout is Indoor
  (`workoutLocation`), the weather stays outside and the runner is on a treadmill in a lit gym
  on the near hill, seen through its window. The belt moves one stride length per stride, so feet
  stay planted; after the run the belt stops and the runner sits on the deck. Rest days win.
- **Header scenery** (`LivingHeaderScenery`, StrideCore `HomeScenery`): the back layer, far hill
  shape, tint and props follow where the runner usually runs (`HomeFactsModel.runLocation`, the
  weather's spot, classified on device by lat/lon/altitude boxes): hills, prairie, mountains,
  desert, coast, forest. Near hill stays the same. Override: Edit Home → Scenery (`homeScenery`).
- **Bar title on the custom Home**: a small "Home" in the principal slot, white over the sky and
  `.primary` once the hills scroll under the bar (`onScrollGeometryChange` against the header's
  reported sky height, `LivingHeaderView.reportingSkyHeight`).
- Home's chart cards and graphs count weeks from Monday (`Calendar.mondayFirst`), like "This week" and the week strip.
- **Visual editor** (`CustomHomeCanvas`, `CustomHomeCanvasParts`): Edit Home is a small picture
  of Home: a locked header block (alerts, day tile, Sometimes rows), then tiles with sketches
  in Home's rows (`CustomHomeLayout.editorRows(available:)`). Drag a tile onto another to move
  it (`move(_:before:)`), tap for the selection bar (size, Move up/down, Remove). The list
  editor and `move(fromOffsets:)` are gone.
- Other motion follows Route Loop: cards fade and rise to new places (`gentle`), Reduce Motion
  cross-fades.

## Widget Data Flow

The widget extension **cannot read the SwiftData store.** It is a separate process with its
own container, so the app publishes a snapshot and the extension renders it:

```text
SwiftData  →  WidgetSnapshotBuilder  →  WidgetSnapshot  →  App Group file
(app)          (pure, tested)            (Codable)          WidgetSnapshotStore
                                                                  ↓
                                             StrideSnapshotProvider  →  the four widgets
                                             (StrideWidgets, read-only)
```

Rules that fall out of it, and that a change here has to keep:

- **The snapshot ships finished strings, not raw metres and seconds** — the same choice
  `RunActivityAttributes.ContentState` makes. The app owns the unit preference and every
  formatter in the repo; the extension owns neither.
- **Except for dates.** Anything whose wording depends on *when it is read* — "Today", a race
  countdown — is stored as a `Date` and resolved at render time (`WidgetRelativeDay`,
  `RaceCountdown.daysRemaining(asOf:)`). The app is not running at midnight to rewrite the
  file, and the provider's timeline crosses each midnight itself.
- **All content decisions live in `WidgetSnapshotBuilder`**, which is pure and takes an
  injectable `now`/`calendar`. The extension does no logic beyond reading the file, so this is
  the whole of the widgets' testable surface (`StrideTests/WidgetSnapshotBuilderTests.swift`).
- **A string in the snapshot must not contain a clock.** This is the sharpest form of the
  date rule above, and the coach tip is where it bites: `SmartCoachCards` runs in the app
  and its dashboard copy says things like "about 30 minutes ago", so the snapshot ships
  `SmartCoachCard.glance` — a short form written to be true whenever it is read — and
  never `message`. Relevance is carried separately by `expiresAt`, which the widget
  resolves against its *entry* date. Both are anchored to the data (a run's finish, a
  race's date) rather than to `now`, because a value derived from `now` differs on every
  write, and a snapshot that differs on every write spends a reload on every foreground.
  `StrideTests/CoachTipSurfacesTests.swift` asserts the no-clock rule over every card kind.
- **`WidgetRefreshService` only reloads WidgetKit when the snapshot actually changed.**
  Reloads are budgeted per widget per day; spending one on every foreground would mean the
  reload right after a run is the one that gets dropped.
- Refresh triggers: launch and active-plan change (`ContentView`), scene phase active and
  background (`ContentView`), and immediately after a run is saved (`ActiveRunView`).
  `AppContainer.resetAllData` clears the snapshot so the Home Screen is not the one place
  deleted data survives.
- A widget's `kind` string (`StrideWidgetKind`) is persistent identity. Changing one orphans
  every already-placed instance of that widget.

## Watch app

`StrideWatch` is a single-target watchOS app embedded in the iPhone app (B3). Like the
widgets it has no store of its own; unlike them it is on another device, so the App Group
cannot reach it:

```text
WidgetRefreshService.refresh  →  WatchSyncService  →  WCSession application context
(app, every widget refresh)      (app, singleton)     WatchContext { WidgetSnapshot,
                                                                     today's WorkoutPlan data }
                                                             ↓
                                              WatchGlanceModel  →  WatchHomeView
                                              (StrideWatch)
```

- **The glance is the widgets' `WidgetSnapshot`, not a watch-shaped copy.** The watch shows
  the same next session, weekly goal, streak and race, so it compiles
  `WidgetSnapshot.swift` and `WatchContext.swift` from the app's tree. Both must stay
  Foundation-only; that is why `StrideWidgetDeepLink` lives in `RunActivityAttributes.swift`
  (watchOS has no ActivityKit).
- **Start hands the run to Apple's Workout app.** `WatchContext.startableWorkout` is today's
  session built by `HealthKitRepository.makeWorkoutPlan`, the same builder that schedules
  the plan in the Workout app, and the watch calls `WorkoutPlan.openInWorkoutApp()`. The run
  comes back through HealthKit and `WorkoutSyncService` links it to the plan by day, which is
  why Start is only offered for *today's* session (`WatchContext.canStart`).
- Recording a run inside Stride's own watch app (`HKWorkoutSession`, live pace and coaching
  on the wrist) is not built yet.
- **A run recorded in Stride's Watch app reaches the phone two ways.** Apple Health syncs
  the saved `HKWorkout`, but only over the pairing link (phone nearby or on the same
  Wi-Fi). So the Watch also writes a `WatchRunRelay` (summary, thinned heart rate and
  distance series, route) to the runner's private CloudKit database, zone `WatchRuns`,
  record type `WatchRun`, as soon as it has Wi-Fi or cellular of its own
  (`WatchRunRelayUploader`, retried from a file outbox on foreground and background
  refresh). `WorkoutSyncService` imports relays on every sync pass and on foreground, keyed
  by the HealthKit UUID, and deletes them from iCloud once stored. When the Health copy
  arrives later with the same UUID, the run is *filled in* from it (cadence, elevation,
  Health's samples), not imported twice: `WatchRunRelayLedger` lets those ids through the
  pass's dedup set for up to 14 days. The Watch needs the iCloud capability (CloudKit,
  `iCloud.com.running.stride`) on its App ID.
- **The plan reaches the Watch two ways too.** `WatchSyncService` sends the `WatchContext`
  over WatchConnectivity (pairing link only) and, when the runner syncs with iCloud, also
  writes it to one record in their private database (`WatchContextRelay`: zone and record
  type `WatchPlan`, record `current`, payload `BYTES`), only when something the Watch shows
  changed. The Watch reads it on foreground (at most once a minute) and from an hourly
  background refresh (`WatchBackgroundRefresh`, which also carries the run upload retry),
  caches it in `UserDefaults`, and shows whichever copy has the later
  `snapshot.generatedAt`. No push: a plan change shows up at the next open or refresh.
- **The watch app targets watchOS 26, not 27.** watchOS 27 drops Series 6/7/8, SE 2 and
  the first Ultra, and those watches stay on 26 while their iPhones run iOS 27. Check any
  new watch API against watchOS 26 (or wrap it in `if #available(watchOS 27, *)`).
- **A run recorded on the iPhone reaches the Watch only as its Live Activity**, in the
  Smart Stack, drawn by `RunActivityWatchView` (the `.small` supplemental family). Without
  that family watchOS falls back to the Dynamic Island's compact glyph and clock.
- `com.running.stride.watchkitapp` needs its own App ID registered before the first
  archive, for the same reason `StrideWidgets` does (see "Implementation Guidance").

## Testing

Unit tests use Swift Testing, not XCTest:

```swift
@Test("Description of what is tested")
func testName() {
    #expect(condition)
    Issue.record("failure message") // for non-fatal failures inside guards
}
```

UI tests use XCTest in `StrideUITests/` and launch with `--uitesting`. `Stride/App/UITestingSupport.swift` contains app-side support for deterministic UI-test behavior.

### Seeing the running app

`StrideUITests/UXCaptureTests` walks the app with demo data (onboarding, every tab, each
Plan tools page, a run summary, Achievements, Settings, the run screen) and screenshots each
screen; `UXCaptureTests+MoreScreens.swift` adds the screens one level further in (workout
detail, route planner, training break, friends group, strength session, year recap, heatmap,
Settings pages) and the empty, Start Running and What's New launches. CI runs it on every iOS
change and uploads the shots as the `app-screenshots` artifact, and runs it again on
simulators set to dark mode (`app-screenshots-dark`) and to a large accessibility text size
(`app-screenshots-large-text`). To look at them, from any machine with `gh` signed in (Linux
works):

```bash
python3 scripts/fetch_app_screenshots.py --pr 123      # or --branch main, --run <id>
python3 scripts/fetch_app_screenshots.py --pr 123 --variant dark   # or large-text
```

Not covered by any of them: iPad and iPhone Duo layouts, the Watch app, widgets and Live
Activities, and Health access denied.

It prints where the PNGs and the contact sheets (`sheet-N.png`, eight screens each) landed.
Open the sheets first, then a full-size shot for detail. When a change adds or moves a
screen, add it to `UXCaptureTests` so the next PR shows it, and check the PR's shots before
calling a UI change done. `scripts/export_screenshots.py` pulls PNGs out of any `.xcresult`.

A test that needs SwiftData goes through `StrideTests/TestStore.swift`, never through
`AppContainer.preview()` or a hand-rolled in-memory `ModelConfiguration` — both share one
store across the host and abort the whole run. It has two entry points, and the choice
matters for suite runtime:

- **`TestStore.makeContext()`** — the default. A bare `ModelContainer` over its own store
  file. Use it whenever a `ModelContext` is all the test needs.
- **`TestStore.makeContainer()`** — only when the test exercises a repository or service the
  `AppContainer` owns. Building one wires the app's entire service graph (audio session,
  notification delegate, CloudKit diagnostics, a long-lived observer task), all retained for
  the rest of the process.

Current unit coverage includes pace calculations, training plan structure/progression, route generation, AI coach behavior, strength library behavior, persistence graph, restore/deduplication, missed-workout detection, and app-container behavior. Add focused tests when changing shared services, repositories, SwiftData models, or cross-feature workflows.

## What's New and release notes

Every App Store release has an entry in `ReleaseNotes.all` (`Stride/Core/Models/ReleaseNotes.swift`),
newest first, keyed by `major.minor` of `MARKETING_VERSION`. Two surfaces read it:

- **The What's New sheet** (`Stride/Features/WhatsNew/WhatsNewView.swift`): the release's
  headline `features`, one page each with a screenshot. `WhatsNewPolicy` opens it once per
  release after an update (`ContentView.checkWhatsNew()`), never on a launch that showed
  onboarding (a fresh install or a restore), never for an older build than the one seen,
  and stands down for the launch if a run review or another sheet is already up. The release
  seen lives in this device's `UserDefaults` (`whatsNew.lastSeenRelease`). UI tests never see
  it unless launched with `--show-whats-new`.
- **The changelog**: Settings → About → What's new in Stride (`ReleaseHistoryView`), every
  release in full, improvements and fixes included.

The TestFlight card in Settings has "Show What's New" (opens it now) and "Show What's New on
next launch" (forgets it was seen).

When bumping `MARKETING_VERSION` to a new minor version: add the release at the top of
`ReleaseNotes.all` (`WhatsNewPolicyTests.theRunningVersionHasNotes` fails until you do), set
the previous release's `releaseDate`, and mark features with a screenshot `hasScreenshot: true`.
Each such feature needs a capture with the same `id` in `StrideUITests/WhatsNewScreenshotTests.swift`;
the **What's New screenshots** workflow writes `whatsnew-<version>-<id>` image sets into
`Stride/Resources/WhatsNew.xcassets`. It runs by itself on any PR that changes
`ci_scripts/Version.xcconfig` or `ReleaseNotes.swift` (committing to that PR's branch), and
every Monday on main when `Stride/` changed that week, keeping a "Refresh What's New
screenshots" PR (branch `whats-new/refresh`) up to date: merge that PR before submitting a
release so the screenshots match the app. The `whats-new-screenshots` label or the Actions
tab runs it on demand. A feature with no bundled screenshot
shows its icon on the night map instead. That catalog is app-only; don't add it to the widget
or Watch targets.

## Navigation

Primary tab structure:

```text
TabView
├── Home / Dashboard
├── Plan / Training Plan
├── History
├── Progress
└── Settings
```

Active run and active strength experiences are launched from feature flows rather than persistent tabs.

## Swift 6 Concurrency Notes

Strict concurrency is enabled. Key patterns:

- `AppContainer` is `@MainActor final class`.
- Repositories and services should be `Sendable` or actor-isolated where appropriate.
- SwiftData model-context work should stay on the actor/context that owns it.
- Use `nonisolated(unsafe)` only for narrowly scoped static defaults, such as environment-key defaults.
- Be careful when adding closures stored on singleton services; avoid accidentally capturing hidden/test containers.

## Implementation Guidance

- Follow existing SwiftUI, SwiftData, and repository/service patterns.
- Prefer small feature-local views and services over adding large view bodies or unrelated global helpers.
- Keep generated project changes in `project.yml`; run `xcodegen generate` after project config edits.
- `Stride/Resources/Info.plist` and `Stride/Resources/Stride.entitlements` are generated by that command from the `info:` / `entitlements:` blocks in `project.yml`, and are gitignored like `Stride.xcodeproj`. Edit `project.yml`, never those files — direct edits are overwritten on the next generate.
- The app version and build number live in `ci_scripts/Version.xcconfig` (wired in via `configFiles`), not in `project.yml`'s `settings.base` — a project-level build setting would override the xcconfig.
- XcodeGen writes **one** `info:` / `entitlements:` block for every configuration, so anything whose value must differ between Debug and the archive needs a per-config build setting expanded from that block (entitlements go through build-setting expansion at packaging time). `aps-environment` is the live example: it reads `$(APS_ENVIRONMENT)`, which is `development` in Debug and `production` in Release. Hardcoding `development` there fails the Xcode Cloud archive at "Exporting for App Store Distribution", because an App Store profile only ever carries `production`. Info.plist keys can't use that trick, which is why the Pulse local-network keys are removed by a post-build script instead.
- **A new signed bundle needs an App ID registered before it can be exported.** Every target that ships inside the app — today that is the `StrideWidgets` extension and the `StrideWatch` app (`com.running.stride.watchkitapp`) — is signed separately and needs its own identifier at [developer.apple.com → Identifiers](https://developer.apple.com/account/resources/identifiers). Xcode Cloud's signing proxy is read-only, so automatic signing there can find an App ID but never create one: an unregistered identifier archives cleanly and then fails all three "Exporting for … Distribution" steps with `Automatic signing cannot register bundle identifier`. Register the identifier (and enable any capability the target's entitlements ask for) *before* the first archive, and again after any rename.
- **TestFlight "What to Test" is a changelog, and commit subjects are what testers read.** `ci_scripts/ci_post_xcodebuild.sh` turns the commits in each archive into a bulleted list in `TestFlight/WhatToTest.en-US.txt`. Merge commits are dropped (their subject names a branch, not a change) and `WIP`/`fixup!`/`squash!` subjects are filtered, so the line that reaches testers is the subject of a real commit — write it as something a tester could act on. Xcode Cloud exposes no "previous build" commit, so the range is taken from the newest `testflight/*` tag if one exists, else from the pull request HEAD merged, else the last 15 commits; pushing a `testflight/<build>` tag after a release makes the next build's range exact. Preview any build's notes with `CI_XCODEBUILD_ACTION=archive sh ci_scripts/ci_post_xcodebuild.sh`.
- **The App Group is a registration of its own.** `group.com.running.stride` must exist under [Identifiers → App Groups](https://developer.apple.com/account/resources/identifiers) and the **App Groups** capability must be enabled on *both* App IDs (`com.running.stride` and `com.running.stride.StrideWidgets`) before either can be exported. It fails exactly the way an unregistered bundle identifier does, and for the same reason: automatic signing can look a group up but never create one. Locally, a missing group is silent rather than fatal — `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)` returns `nil`, the app skips its write, and the widgets show their "Open Stride to sync" card forever. If widgets are permanently empty on device, check this first.
- **A `#if DEBUG` block is a Release compile error waiting to happen.** Anything declared
  inside one — a `@State` property, a helper view, a method, a whole type — does not exist
  in the configuration that archives, so a single non-debug reference to it compiles clean
  locally and fails the archive with `Cannot find 'x' in scope`. `pccStatus` in
  `SettingsView` was exactly that: a `@State` inside the view's debug block, read by the AI
  Coach card, which ships. When a declaration is used by anything that is not itself inside
  `#if DEBUG`, it belongs outside the block. CI now catches this — the `build-release` job
  in `.github/workflows/ci.yml` compiles `-configuration Release` for
  `generic/platform=iOS` on every PR, alongside the Debug tests — but the check costs a
  full runner, so keep the scoping right rather than relying on it.
- Keep secrets out of git and out of `UserDefaults`/iCloud KVS. Tokens belong in the Keychain via `KeychainStore`, the way the OpenRouteService key is handled.
- **User-facing text is localizable.** `Text("…")`, `Button("…")`, `.navigationTitle("…")`
  and friends take a `LocalizedStringKey`, so a literal written there is extracted into
  `Stride/Resources/Localizable.xcstrings` by the compiler and needs nothing else. A
  string built *outside* a view — a notification body, a spoken accessibility summary,
  alert copy assembled as a `String`, a Siri answer — is invisible to that extraction
  unless it says `String(localized: "…", comment: "…")`. Write it that way.
- Display names for the enums in `Enums.swift` come in two forms: `localizedName` for
  anything a runner reads, and `displayName` for anything a machine reads — AI prompts,
  logs, and the seeded race names in onboarding, which are compared and persisted and so
  must not move with the device language.
- **Lifecycles are enums, not clusters of flags.** When a new `Bool` or optional only
  means something in some values of another (`isLoading` beside `result` beside
  `errorMessage`), write one enum with pure, clock-free transitions in
  `Stride/Core/Services/` (or beside its feature) and a test per transition.
  `RestTimerState`, `CoachReplyStream`, `RunSaveState` and `ExportState` are the pattern;
  [`docs/STATE_MACHINES.md`](docs/STATE_MACHINES.md) lists every one and the few left as
  flags on purpose.
- Do not introduce new third-party packages without an explicit reason and a `project.yml` update.
- For frontend/UI work, match the existing theme primitives in `Stride/Shared/Theme/` and reusable components in `Stride/Shared/Components/`.
  The visual identity is Route Loop (route gradient, start pin, night-map ink); its rules
  and tokens are in [`design/route-loop/README.md`](design/route-loop/README.md).

## Analysis Docs

`docs/` holds the standing reviews. Check them before starting work — a known
issue is usually already written up, with a recommended fix:

| Doc | Covers |
| --- | --- |
| [`docs/UX_ANALYSIS_2026-07-26.md`](docs/UX_ANALYSIS_2026-07-26.md) | UX and SwiftUI platform conformance (third pass): design-token adoption, Dynamic Type, contrast, haptics, iOS 26+ API. Systemic gaps rather than per-screen bugs. **All items closed** — two of them by a documented decision rather than by code, so read those before reopening them. |
| [`docs/APP_ANALYSIS_2026-07-24.md`](docs/APP_ANALYSIS_2026-07-24.md) | Current open bugs, UX issues, and cleanup (second pass). Start here. |
| [`docs/APP_ANALYSIS_2026-07.md`](docs/APP_ANALYSIS_2026-07.md) | First-pass audit; all numbered bugs fixed. Its design (§5) and coverage (§8) sections are still live. |
| [`docs/FEATURE_IMPROVEMENTS_2026-07.md`](docs/FEATURE_IMPROVEMENTS_2026-07.md) | Product/feature roadmap with shipped-status tracking. **The live one** — the two bug audits and the UX audit are closed bar items blocked on CI or a device, so this is where the remaining work is. Its header lists what is genuinely open. |
| [`docs/PREGNANCY_RUNNING_EVIDENCE.md`](docs/PREGNANCY_RUNNING_EVIDENCE.md) | The published guidelines and studies behind every number in `PregnancyRunningPolicy`, with each row mapped to the code rule it drives. **Read before changing any of those numbers** — and update the row in the same change. |
| [`docs/HEAT_ADAPTATION_EVIDENCE.md`](docs/HEAT_ADAPTATION_EVIDENCE.md) | The dew-point, temperature-sum and ACSM sources behind every number in `HeatAdaptationPolicy` — the tier scales, the pace-adjustment bands, what changes about a session, and why heat acclimatisation is deliberately not modelled. **Read before changing any of those numbers** — and update the row in the same change. |
| [`docs/STATE_MACHINES.md`](docs/STATE_MACHINES.md) | Every state machine in the app (lifecycles that were flags moving together, made explicit on 2026-11-09), the rule for new ones, the few left as flags on purpose, and four bugs fixed on the way. **Read before adding a second flag beside an existing one.** |
| [`docs/REPO_ANALYSIS.md`](docs/REPO_ANALYSIS.md) | Operational review: CI, secrets hygiene, test depth. |
| [`docs/CLOUDKIT_VALIDATION.md`](docs/CLOUDKIT_VALIDATION.md) | CloudKit sync validation steps. |
| [`docs/CLOUDKIT_ANALYSIS_2026-07-28.md`](docs/CLOUDKIT_ANALYSIS_2026-07-28.md) | CloudKit setup audited against Apple's published requirements, every claim source-linked. **Read before touching `ModelConfiguration`, the store-fallback tiers, or any `@Model`'s stored properties.** All six findings fixed in code; the §6 device validation is still owed. The reasoning is kept in full because it is what stops F1 returning via the next config that omits an argument. |

When you fix something listed there, mark the item **✅ FIXED** in place with a
one-line note on where the fix landed, rather than deleting it.
