# Demo data — the dev seeder and the shipped "try it" onboarding flow

One seeding engine, two callers — a dev-only fixture and a real,
shipped-in-every-build feature:

- **`just dev_seed`** runs a separate entry point, `lib/dev/main_dev.dart`,
  instead of the normal `lib/main.dart`. On every launch it wipes the active
  profile's Hive boxes and reseeds a full year of realistic data — skips
  onboarding entirely, and lands on Home. This is dev-only: `main_dev.dart`
  throws if built in release mode, and it's never referenced from
  `lib/main.dart`, so it can't leak into a shipped build.
- **The onboarding intro screen's "Try it with sample data" link**
  (`lib/features/onboarding/presentation/onboarding_intro_page_body.dart`)
  is a real, shipped feature — a prospective user can seed the same active
  profile with three weeks of always-on-track sample data and jump straight
  to Home, but only with the privacy-policy checkbox ticked, the same bar as
  Start — tapping it unchecked just explains itself in a snackbar and seeds
  nothing, so no path into the app skips policy acceptance. The checkbox
  that is independent is the data-collection one: starting the demo turns
  crash reporting off, and a demo profile can't turn it on. The choice is
  shared by every profile, so if another profile turns it on, the demo
  profile's Privacy dialog shows it on and lets it be turned off.
  While the active profile holds sample data, a persistent banner
  (`lib/core/presentation/widgets/demo_mode_banner.dart`) shows on every tab
  of `MainScreen`; tapping "Set up your profile" wipes it and returns to
  onboarding (mirrors `SettingsScreen._confirmDeleteAllData`'s
  confirm-then-wipe-then-route pattern). Whether the active profile holds
  sample data is tracked by `ConfigEntity.isDemoData` — stored in the
  per-profile `ConfigBox`, never the shared `AppConfigBox`, so onboarding a
  second profile leaves the first one's banner alone — cleared for free by
  `DeleteAllUserDataUsecase` (which already wipes the whole
  config box) and defensively re-cleared when real onboarding completes
  (`OnboardingBloc.saveOnboardingData`). Older builds kept it in the app box
  and copied it between profiles; `ConfigDataSource.dropStaleDemoFlags`
  cleans that up once, at the first start after the update.
  Next to other profiles, starting or leaving the demo clears only its own
  profile: the AI provider key, the daily reminder and the "you left a tip"
  line are shared, so they stay. On its own, the demo profile is reset in
  full, like "Reset profile data".

Both callers share [`lib/core/utils/demo/`](../lib/core/utils/demo/) — this
is **not** dev-only, since the onboarding flow needs it in every build:

- `demo_seeder.dart` — `seedDemoData(DemoSeedOptions options)`, the
  day-loop/bulk-write engine. `DemoSeedOptions.dev` (365 days, ~10% of days
  deliberately miss the calorie goal, a 15-day guaranteed current streak) vs
  `DemoSeedOptions.onboarding` (21 days, `missedDayProbability: 0.0` so
  every day is on-track by construction — no separate "flattering" content
  needed, just that one dial) is the only thing that differs between the
  exhaustive QA fixture and the public first-impression demo.
- `demo_content.dart` — the food set, activity pool, recipes, and the
  per-day macro-targeting algorithm. Duration-agnostic; reused unchanged by
  both presets.
- `demo_shared_content.dart` — takes the sample recipes and the sample
  activity template back out when the demo is left or seeded again. Those
  libraries belong to every profile, so only a sample nobody changed is
  removed; it is recognised by its content, because samples stored by older
  builds carry no mark. Changing a sample in `demo_content.dart` means adding
  the new version there and keeping the old one.
- `unsplash_attribution.dart` — a small, hand-picked set of Unsplash photo
  ids (not a live search), so seeding needs network access only to fetch
  those fixed URLs (and downloads the profile picture locally); a failed
  lookup just skips that one photo rather than aborting the seed. Also
  carries the photographer-credit lookup and small credit-line widget shown
  on the meal detail screen and the profile editor — see the file's doc
  comment for why hardcoded URLs sidestep Unsplash's stricter API usage
  terms.

Data is generated from a fixed-seed RNG (`demoRng` in `demo_content.dart`),
so re-seeding reproduces the same fixture every time rather than a new
random one.
