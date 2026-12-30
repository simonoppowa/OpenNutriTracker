# AGENTS.md

Guidance for AI coding agents working in this repository. This is the **canonical** agent instruction file. `CLAUDE.md` and `.github/copilot-instructions.md` only point here.

## Project Overview

OpenNutriTracker is a Flutter mobile app (iOS/Android) for nutritional tracking. It uses Open Food Facts and a multi-source Supabase food backend (USDA FoodData Central, German BLS, and more — see the [OpenNutriTracker-Backend](https://github.com/simonoppowa/OpenNutriTracker-Backend) repo) as food databases, with all user data stored locally in an AES-encrypted Hive database.

Flutter version: **3.50.4** (managed via FVM; see `.fvmrc`)

## Code Review Rules

Reviews are advisory and cannot block a merge. Most PRs come from outside contributors, often their first — write for that person. Cite `file:line`, phrase findings as observations, and raise at most five. Silence is a valid review.

Never assert a count, or an "every locale" claim, you have not computed from this PR's own diff — not from the PR description, which has been wrong before. Don't restate what CI already failed on: `linux-checks` runs `just check_agents_md`, `just check_l10n`, `just build`, `flutter analyze`, `just test` — it deliberately does **not** run the format check. Don't comment on the target branch; a maintainer repoints those.

When a diff edits prose that already existed, separate what it introduced from what it inherited, and say which. Never ask for a fix to text the PR did not touch — on a documentation-correction PR that is the whole difference between useful feedback and asking someone to repair another person's mistake.

### 1. Localization in a code PR: `intl_en.arb` only

Translations come from Weblate as their own pull requests (`CONTRIBUTING.md`, "Translating"); the `Merge Weblate pull requests` workflow merges them with a merge commit once CI is green, and a Weblate PR must never be squashed — that locks the component (recovery: Weblate's *Reset and reapply*). A code PR that adds or changes a string edits `lib/l10n/intl_en.arb` alone; the other languages show English until Weblate fills them, and `just check_l10n` does not fail on that. Report a code PR that hand-edits another `intl_*.arb` — it collides with Weblate's next rebase — unless the PR is Weblate's own, or ships a language (a line in `lib/core/l10n/shipped_locales.dart` plus `dart run tool/check_locales.dart --fix`; `just test` checks that the platform lists agree). Never ask a contributor to translate, and never audit keys the PR did not touch.

Before approving a new key, search the ARBs for one that already says the same thing — this app has shipped a while and often does. A second phrasing for one action is worse than a late translation: name the existing key.

### 2. Never report an ARB key-count difference

Locale ARBs legitimately lag the template — Weblate fills them over time — and carry differing amounts of `@key` metadata, so counts differ between any two files. Say nothing about counts, and nothing about a key missing from a locale.

### 3. Semantics identifiers

New interactive widgets take `Semantics(identifier: 'kebab-case')`, locale-independent. Exempt: children of a `ListView`/`GridView.builder` (the parent surface is labelled instead), and OK/Cancel inside a Material dialog. Don't ask for `button:`/`textField:` when the child already publishes that role — unless `excludeSemantics: true` is set, where the flag is required.

`container: true` is **conditional**: needed only when the immediate parent is layout-greedy (`Expanded`, a filling `Container`). Under a `Wrap`, or any parent sized by its content, its absence is correct — do not ask for it. `Align` is the documented alternative to the flag, not a trigger for it. Bounds are a device fact (`uiautomator dump`), not a diff fact: ask, never assert.

### 4. Everything else, in one line each

- Row titles: `Expanded` on the title plus `maxLines` + ellipsis, `AutoSizeText` for prominent headers. Never `Flexible(title)` beside a `Spacer()` — that starves the title. Wrapping body copy, and Rows sized by their content, are exempt.
- `lib/generated/` and `env.g.dart` are gitignored — their absence from a diff is correct, never ask for them. Every other `*.g.dart` is committed: a changed `@HiveType` / `@HiveField` / `@JsonSerializable` without its regenerated file is a real finding.
- `locator<T>()` on a `registerFactory` type returns a **fresh** instance in its initial state, not the screen's — reading `.state` off one is a bug `flutter analyze` cannot see.
- The same constructor call with the same arguments at three or more sites: point at it once.
- Reformatted lines the change did not need: mention once, ask for those hunks back. The cause is pinned-SDK format drift plus the `just format` that `CONTRIBUTING.md` tells contributors to run — never blame the contributor, never suggest a repo-wide reformat.
- If you can read the linked issue, name any state it asked for that no test covers. If you cannot, do not characterise what it asked for.

## Commits

- Use [conventional commits](https://www.conventionalcommits.org/) (e.g. `feat:`, `fix:`, `chore:`, `docs:`).
- **Never** add Copilot or any AI assistant as a commit co-author.
- Do **not** include trailers such as:
  - `Co-authored-by: Copilot App <223556219+Copilot@users.noreply.github.com>`
  - any other `Co-authored-by:` line naming Copilot / Copilot CLI / similar agents
- Do not put the assistant's name in the commit subject or body.

## Commands

All common tasks are in the `justfile`:

```sh
just install       # flutter pub get
just build         # dart run build_runner build --delete-conflicting-outputs
just format        # dart format ./lib/core ./lib/features ./lib/l10n ./test
just test          # flutter test
just gen_l10n      # regenerate lib/generated/ from the ARBs (gitignored output)
just ci            # full CI: install, format check, gen_l10n, build, analyze, test
just dev           # fvm flutter run --flavor develop
just dev_seed      # same, but wipes the active profile and seeds a year of demo data — see below
```

See [`docs/demo-data.md`](docs/demo-data.md) for the demo seeder and the shipped
"try it" onboarding flow that share `lib/core/utils/demo/`.


Run a single test file:

```sh
flutter test test/unit_test/tdee_calc_test.dart
```

Run static analysis:

```sh
flutter analyze
```

## Environment Setup

Copy `.env.example` to `.env` and fill in real values before running:

```sh
cp .env.example .env
```

The template carries placeholders that have no real-world effect — they exist so `envied`'s codegen finds every key on a fresh clone. Replace them:

```
SENTRY_DNS="DNS_URL"
SUPABASE_PROJECT_URL="PROJECT_URL"
SUPABASE_PROJECT_ANON_KEY="ANON_KEY"
```

`.env` is gitignored (`.gitignore` matches `*.env`), so your real secrets won't be committed accidentally. After editing it, run `just build` to regenerate `lib/core/utils/env.g.dart` (also gitignored). The `envied` package obfuscates all secret values at compile time.

## Code Generation

Run `just build` (i.e. `dart run build_runner build`) whenever you add or modify any of the source files listed below. Every generated file starts with `// GENERATED CODE - DO NOT MODIFY BY HAND` or an equivalent header — never edit them directly.

If `build_runner` fails with `PackageNotFoundException: hive` after pulling from an older checkout, the build cache is stale from the pre-`hive_ce` days. Fix it with:

```sh
rm -rf .dart_tool/build
dart run build_runner build
```

### What gets generated and when

| Trigger                            | Generated file(s)                                                                                         | Tool                |
| ---------------------------------- | --------------------------------------------------------------------------------------------------------- | ------------------- |
| Any `@HiveType` / `@HiveField` DBO | `<dbo_file>.g.dart` alongside the source                                                                  | `hive_ce_generator` |
| Any new DBO added anywhere         | `lib/hive_registrar.g.dart` — the `HiveRegistrar` extension that calls `registerAdapter()` for every type | `hive_ce_generator` |
| Any `@JsonSerializable` DTO        | `<dto_file>.g.dart` alongside the source                                                                  | `json_serializable` |
| `.env` file edited                 | `lib/core/utils/env.g.dart` (**gitignored** — must regenerate after every clone)                          | `envied_generator`  |

**DBO files** live in `lib/core/data/dbo/` and `lib/core/data/data_source/` (one `.g.dart` per file). Whenever you add a `@HiveField` or change a field's type, regenerate — otherwise the binary reader/writer will be out of sync.

**`lib/hive_registrar.g.dart`** is checked in to version control (it has no machine-specific content). Regenerate it any time you add or remove a DBO type. The `HiveDBProvider` registers adapters by calling `Hive.registerAdapters()` which delegates to this file.

**DTO files** live under `lib/features/add_meal/data/dto/` (OFF, FDC, and Supabase `sp` subfolders). Regenerate when you add or change API response fields.

**`lib/core/utils/env.g.dart`** is the only generated file that is gitignored. After a fresh clone, run `just build` with a valid `.env` file before the app will compile.

## Localization

Source strings live in `lib/l10n/intl_en.arb`. The other `lib/l10n/intl_<code>.arb` files belong to Weblate: it lands them while they are still being translated, so their presence does not mean the language ships. `lib/generated/l10n.dart` plus one `l10n_<locale>.dart` per locale are produced by `flutter gen-l10n`, configured in `l10n.yaml`.

The generated files are **gitignored — never edit them by hand**. Add a key to `intl_en.arb` only, with its `"@key": {"placeholders": ...}` metadata, and run `just gen_l10n`; a missing translation falls back to English and is not a CI failure. `just check_l10n` fails only on an ARB gen-l10n rejects or an empty (or whitespace-only) `""` value.

Shipped languages are the map in `lib/core/l10n/shipped_locales.dart` — resolution, the Settings picker, `Info.plist` and `locales_config.xml` all derive from it (`tool/check_locales.dart`, run by `just test`). The recipe is in that file's header.

Note: the `SupportedLanguage` enum maps device locales to `food_translation` locales via `SPConst.translationLocaleOf` (`en` reads `food_summary.name` directly; `de`, `pl`, `zh`, `cs`, `it`, `sk`, `tr`, `uk` query translations, falling back to English; `hu` and `es` are in the enum for Open Food Facts names but map to `null` until the backend carries their rows). It is about food names from the backend, not UI languages, and is deliberately separate. A search also looks past that language: English matches follow on a page it leaves short (not for the AI resolver), and when nothing is found the other languages in the query's script are tried (`SPConst.translationLocalesOf`).

## Code Style

`just format` runs `dart format` with no `--line-length`, so the width `just ci` enforces is the formatter's own default of **80 characters**. Nothing configures a different one: `analysis_options.yaml` sets no width, `pubspec.yaml` has no formatter section, and there is no `.editorconfig`. About 1.7% of lines do run past 80 — those are the ones `dart format` will not break, such as long string literals, URLs and comments. The `just format` command targets only `./lib/core ./lib/features ./lib/l10n ./test` — it deliberately excludes `lib/generated/`. Do not run `dart format` on `lib/generated/` files.

## Accessibility identifiers for interactive widgets

Every new interactive widget gets a `Semantics(identifier: 'kebab-case-id')` wrapper so that automated UI drivers (ADB uiautomator on Android, Appium / XCUITest on iOS) can find it by a stable handle and tap by coordinate. The `identifier` parameter is never spoken by TalkBack or VoiceOver — it carries no user-facing label, only a test handle — and on iOS it maps to `accessibilityIdentifier`, so this works cross-platform.

The minimal pattern:

```dart
Semantics(
  identifier: 'feature-action',
  child: <interactive widget>,
)
```

### What's in scope

| In scope (must label) | Out of scope (don't bother) |
|---|---|
| `ListTile` / `InkWell` / `GestureDetector` with an `onTap` | Pure display — `Text`, `Icon`, `Image`, `Divider`, charts |
| Buttons — `ElevatedButton`, `TextButton`, `IconButton`, `FloatingActionButton`, `FilledButton` (when they have `onPressed`) | Layout — `Container` without `onTap`, `Padding`, `SizedBox`, `Row`, `Column` |
| Input — `TextField`, `TextFormField`, `Slider`, `Switch`, `SwitchListTile`, `Checkbox` (the actual checkbox, not its label) | Generated code (`*.g.dart`, `l10n.dart`, `l10n_<locale>.dart`) |
| Selection — `ChoiceChip`, `FilterChip`, `RadioListTile`, `SegmentedButton`, `DropdownButton` | Theming, transitions, decorative wrappers |
| Bottom sheets, dialog action buttons (Save/Cancel/OK) | Items inside `ListView.builder` / `GridView.builder` (see below) |

### Naming convention

- `<surface>-<element>` for static screen widgets — `profile-weight`, `nav-home`, `settings-units`, `onboarding-button`.
- `<feature>-<action>` for feature-specific actions — `weight-history-add`, `paste-json-submit`, `recipe-builder-save`.
- `<surface>-<element>-<variant>` for variants — `onboarding-gender-female`, `onboarding-activity-active`, `onboarding-goal-maintain`.

Keep the identifier locale-independent — never include translatable strings in the id.

### Dynamic lists

For widgets built inside a `ListView.builder` / `GridView.builder` (intake cards, meal results, weight log entries, etc.), label the **parent surface** (e.g. `home-meals-breakfast-list`) — not every child. Verifiers scope into the list via the parent identifier, then find the specific item by visible text or `content-desc` via the `_tap_text` helper. This avoids identifier churn when item counts change.

### Dialog action buttons inside system dialogs

Material's `DatePicker`, `AlertDialog`, etc. expose their OK / Cancel buttons via the platform's own accessibility tree — those buttons do not need `Semantics(identifier:)` wrappers. Find them with the existing `_tap_text` helper which checks both `text` and `content-desc` attributes.

### Don't double-up roles

Skip `button: true`, `textField: true`, etc. when the child widget already publishes that role. `ChoiceChip`, `FloatingActionButton`, `TextFormField`, `ElevatedButton`, and `SegmentedButton` all provide their own role semantics — stacking the flag risks TalkBack announcing the role twice ("button, button"). The rule is: `Semantics(identifier: '...', child: widget)` and nothing else, unless one specific gotcha applies (see below).

### The `container: true` gotcha

When the immediate parent of `Semantics(identifier:)` is `Expanded`, a flexible `Container` filling its parent, or any other layout-greedy widget, the Semantics node inherits the parent's bounds rather than the child's render box. `adb shell uiautomator dump` will then report the widget at the entire parent area, and coordinate-based taps land mid-screen instead of on the button.

Symptom: a button you can clearly see at the bottom of the screen reports `bounds=[0,145][1440,3036]` (full screen) in uiautomator. Tapping its computed centre lands in the body of the screen.

Fix:

```dart
Semantics(
  identifier: 'foo',
  container: true,  // <- creates a separate semantic node with tight bounds
  child: widget,
),
```

Or — if `container: true` causes other TalkBack issues — restructure the layout so the Semantics descendant has tight constraints (e.g. wrap the child in `Align(alignment: ...)`).

Always verify with `adb shell uiautomator dump /sdcard/d.xml && adb pull /sdcard/d.xml /tmp/d.xml && grep your-id /tmp/d.xml` after adding a label inside a flex container. Reasonable bounds are tens to a few hundred pixels on each side, not screen-sized.

See [`tools/adb/README.md`](tools/adb/README.md) for the ADB driver scripts, the
`content-desc` gotcha, and the form-field helpers that re-dump before every tap.

### Enforcement

Convention, not lint. Reviewers call it out on PRs that touch interactive widgets. New widgets without identifiers aren't a merge blocker — but the per-branch feature verifier that lives alongside each branch's work won't be able to drive them, so the forcing function is downstream rather than upstream.

## Row titles must not overflow

Any title or label placed inside a `Row` has to survive a long localized string (German "Frühstück"/"Abendessen" run much wider than the English "Breakfast") and a large system font setting without wrapping to an extra line or triggering the `RenderFlex` overflow stripes. A short label such as a meal-type header quietly wrapping to two lines looks unpolished, so we guard against the whole class rather than fixing it one screenshot at a time.

Three rules cover it:

1. **Flex-constrain the title.** Wrap it in `Expanded` (or `Flexible`) so it can never overflow its `Row`, and don't let it share flex with a competing `Spacer()`. A `Flexible(title)` + `Spacer()` + `Flexible(value)` arrangement splits the width three ways and starves the title — give the title an `Expanded` and place a fixed `SizedBox` before a trailing value instead.
2. **Bound the lines.** Set `maxLines` (usually `1` for a title) and `overflow: TextOverflow.ellipsis` so it can never silently wrap.
3. **Let prominent titles shrink to fit.** For section headers and user-content names, use `AutoSizeText` (already a dependency, `auto_size_text`) with a sensible `minFontSize` rather than a plain `Text`, so a long label scales down to stay on one line and only ellipsizes in the extreme. Plain `Text` with `maxLines` + `ellipsis` is fine for short, secondary numeric labels.

Genuine multi-line body or description copy (disclaimers, helper text) is meant to wrap and is exempt. Like the accessibility-identifier rule above, this is convention rather than lint — reviewers point at it on PRs that add or restructure row-based headers and cards.

## Architecture

The project follows **Clean Architecture** with a feature-based module structure.

### App startup sequence

`main()` → `initLocator()` → Hive DB init (AES key from `flutter_secure_storage`) → Supabase init → check `UserDataSource.hasUserData()` → route to `onboarding` (first run) or `main` (returning user). Sentry is only enabled in **release mode** and only if the user consented to anonymous data collection during onboarding.

### Directory structure

```
lib/
  core/           # Shared across all features
    data/
      data_source/  # Hive box wrappers (local DB access)
      dbo/          # Hive-annotated database objects (suffixed DBO)
      repository/   # Core repositories (user, intake, config, etc.)
    domain/
      entity/       # Plain domain models (suffixed Entity)
      usecase/      # Business logic operations
    presentation/
      main_screen.dart  # Bottom nav shell (Home / Diary / Profile)
      widgets/          # Shared UI components
    styles/       # Color schemes, typography
    utils/        # locator.dart (DI), hive_db_provider.dart, env.dart, calc/, etc.
      demo/       # Shared demo-data engine (seeder + content + Unsplash
                  # attribution) — used by both lib/dev/ and the shipped
                  # onboarding "try it" flow, see "Demo data" above
  features/       # One folder per screen/flow
    home/         # Dashboard with daily kcal/macro summary, water chip, fasting chip
    diary/        # Calendar-based food diary, micronutrient panel, sort controls
    diary_import/ # Diary history from a MyFitnessPal export
    profile/      # User stats, BMI, goals, weight history chart
    add_meal/     # Food search (text + barcode) and meal logging
    meal_detail/  # Nutritional detail view for a food item, with daily kcal banner
    edit_meal/    # Edit a logged intake entry, custom meal create / template
    scanner/      # Barcode camera scanner (with manual entry fallback); the F-Droid
                  # build swaps mobile_scanner for packages/mobile_scanner_zxing
    add_activity/ # Log physical activity, including custom kcal templates
    activity_detail/ # View logged activity
    fasting/      # Intermittent-fasting timer with content-warning gate
    custom_trackers/ # Opt-in counters in the Diary; they feed no calculation
    kept_barcodes/ # "Look up later" list of scanned barcodes
    recipes/      # Reusable recipes with photo, brand, ingredient picker
    settings/     # App settings, data export/import, day-start, theme picker
    onboarding/   # First-run user setup flow
  dev/            # Dev-only main_dev.dart entry point (never shipped) — see "Demo data" above
  generated/      # gen-l10n output — gitignored, never edited by hand (see Localization above)
  l10n/           # Source ARB translation files
```

Each feature follows the same three-layer structure:

- `data/` — DTOs and remote/local data sources
- `domain/` — feature-specific entities and use cases
- `presentation/` — BLoC + screen widgets

### Navigation

Named routes are defined in `NavigationOptions` and registered in `main.dart`. The three main tabs (Home / Diary / Profile) share a single `MainScreen` shell with `NavigationBar`; all other screens are pushed onto the route stack.

### State management

**flutter_bloc** is used throughout. Every screen has a corresponding `*Bloc` with `*Event` and `*State` files.

### Dependency injection

**GetIt** is the service locator. All registrations happen in `lib/core/utils/locator.dart` (`initLocator()`), called once at startup. Registration order matters — data sources first, then repositories, then use cases, then BLoCs.

- **`registerLazySingleton`** — screen-persistent BLoCs (Home, Diary, CalendarDay, Profile, Settings, Onboarding). `HomeBloc` and `DiaryBloc` cross-reference each other via the locator at runtime.
- **`registerFactory`** — per-navigation BLoCs (MealDetail, Scanner, EditMeal, AddMeal, Products, Food, Activities, ActivityDetail, ExportImport, PeriodSummary, KeptBarcodes). A fresh instance is created each navigation.

### Local database

**hive_ce** (the actively maintained community fork of Hive) is used for all persistent local storage, AES-256 encrypted. The boxes opened by `HiveDBProvider`:

| Box | DBO type / payload | Purpose |
| --- | --- | --- |
| `ConfigBox` | `ConfigDBO` | App settings: theme, units, kcal adjustment, per-macro % goals |
| `IntakeBox` | `IntakeDBO` | Meal log entries (links to `MealDBO`, typed by `IntakeTypeDBO`) |
| `UserActivityBox` | `UserActivityDBO` | Logged physical activities |
| `UserBox` | `UserDBO` | User profile: height, weight, birthday, gender, PAL, goal |
| `TrackedDayBox` | `TrackedDayDBO` | Per-day calorie/macro running totals for diary calendar |
| `CustomMealBox` | `MealDBO` | User-saved custom meals (search index for the food picker) |
| `RecipeBox` | `RecipeDBO` | User-saved recipes with photo, brand, ingredients |
| `CachedOffMealBox` | `MealDBO` | Open Food Facts response cache for offline / slow-connection use |
| `CachedOffMealTimestampsBox` | `int` | Cache freshness timestamps for the OFF cache |
| `CustomActivityTemplateBox` | `CustomActivityTemplateDBO` | Reusable templates for custom-kcal activities |
| `WeightLogBox` | `WeightLogDBO` | Weight history points for the profile trend chart |
| `BodyFatLogBox` | `BodyFatLogDBO` | Optional body fat readings, one per day |
| `WaistLogBox` | `WaistLogDBO` | Optional waist measurements, one per day |
| `WaterIntakeBox` | `WaterIntakeDBO` | Water log entries powering the home chip |
| `FastingBox` | `FastingSessionDBO` | Fasting sessions (current and historical) for the timer |
| `FavouriteMealBox` | `FavouriteMealDBO` | Starred foods and meals for the add-food Favourites tab |
| `PreparedFoodBox` | `PreparedFoodDBO` | Food cooked ahead, eaten in portions; not in the export |
| `KeptBarcodeBox` | `KeptBarcodeDBO` | Scanned barcodes kept to look up later |
| `CustomTrackerBox` | `CustomTrackerDBO` | The user's own trackers: name and icon |
| `CustomTrackerEventBox` | `CustomTrackerEventDBO` | One entry per tap on a custom tracker |

When adding a new `@HiveType`, assign a unique `typeId`. Check all existing DBOs to avoid collisions — IDs are currently scattered across 0–42.

### Food data sources

`ProductsRepository` aggregates two remote sources via `SearchProductsUseCase`:

| Source           | Class              | Notes                                                                               |
| ---------------- | ------------------ | ----------------------------------------------------------------------------------- |
| Open Food Facts  | `OFFDataSource`    | REST API — text search + barcode lookup                                             |
| Supabase backend | `SpFoodDataSource` | Full-text search on `food_summary` + `food_translation` (multi-source: FDC, BLS, …) |

The app makes no requests to USDA. `SearchProductsUseCase.searchFDCFoodByString` uses the **Supabase** source — "FDC" throughout the search stack names the data corpus, not the host. A direct `FDCDataSource` HTTP client existed but was never called from anywhere; it and its `FDC_API_KEY` were removed. The backend schema and import pipeline live in the [OpenNutriTracker-Backend](https://github.com/simonoppowa/OpenNutriTracker-Backend) repo; users choose which backend sources to search in Settings → Food databases (`SPConst.settingsSelectableFoodSources`).

### Calorie and macro calculations

Calculation utilities live in `lib/core/utils/calc/`:

- **TDEE** — `TDEECalc.getTDEEKcal()`: IOM 2005 by default, or Mifflin-St Jeor 1990 × an EFSA activity level if chosen in Settings (`ConfigDBO.energyEquation`; [sources](docs/tdee-mifflin-st-jeor-verification.md)).
- **Calorie goal** — TDEE + weight-goal adjustment (±500 kcal) + optional user kcal offset + today's burned activity kcal. A fixed goal set in Settings (`ConfigDBO.userFixedKcalGoal`, 500–10000 kcal) replaces the first three terms; activity kcal is still added.
- **Macro defaults** — 60% carbs / 25% fat / 15% protein of total kcal goal. Per-macro overrides stored in `ConfigEntity`. Gram goals (`MacroGramGoals`, #642) replace the split when set: they ignore the kcal goal, and activities add no macros to them. Each `TrackedDayDBO` records which mode its macro goals were set in (`macroGoalsInGrams`); activity credit follows the row, not the current setting.
- **Weekday targets** — `ConfigEntity.weekdayKcalTargets` (kcal per ISO weekday) replaces that day's goal, a fixed one too; activities still add. Unless the day is now, pass it to `getKcalGoal(day:)`.
- **MET** — `MetCalc` converts MET × weight × hours to burned kcal for activities.

### Data export / import

The Diary's Period summary exports the same formats limited to a range of days (#694); such a zip is not a backup.

Settings screen exports to a `.zip` in one format, never both: JSON (canonical, re-importable) or CSV (flat, for spreadsheets; only intakes, activities, tracked days and the day boundary). User profile data (height, birthday, PAL, goal) and device-wide preferences are intentionally **not** included; each tracked day in the JSON does carry the weight goal it was tracked under, which decides how it is rated. Import rejects the whole zip before writing anything if a required file is missing or a file does not parse, and importing the same zip twice changes nothing. [`docs/export-format.md`](docs/export-format.md) lists every file and field, what is left out, and the merge rules. Settings → Import also supports a pasted JSON blob for ad-hoc meal imports.

Settings → Import from MyFitnessPal (`lib/features/diary_import/`) adds the meals of another app's export to the diary. [`docs/diary-import.md`](docs/diary-import.md) holds the file format, the source of each fact about it and the rules.

A tracked day with `calorieGoal` 0 has **no goal**: its past day was imported, or lies beside an imported one, and nobody knows what the goal was. Check `TrackedDayDBO.hasNoGoal` / `TrackedDayEntity.hasGoal` before you rate a day or change its goal.

## GitHub issue and PR templates

Issue forms and the PR template live under `.github/`:

| Path | Purpose |
| ---- | ------- |
| `.github/ISSUE_TEMPLATE/bug_report.yml` | Structured bug reports (repro steps, platform, app/OS version, feature area, logs) |
| `.github/ISSUE_TEMPLATE/feature_request.yml` | Feature proposals (problem, solution, alternatives, area/platform) |
| `.github/ISSUE_TEMPLATE/question.yml` | Usage / contributor questions |
| `.github/ISSUE_TEMPLATE/config.yml` | Disables blank issues; contact links (privacy, Open Food Facts, Discussions) |
| `.github/PULL_REQUEST_TEMPLATE.md` | PR checklist: summary, type, test plan, semantics IDs, l10n, codegen, no secrets |

When filing issues or opening PRs, prefer these templates. Product/food-database data errors belong on Open Food Facts (or the backend repo), not app bug reports — the forms call this out in their checklists.

Blank issues are disabled (`blank_issues_enabled: false`). Add or edit YAML forms in `.github/ISSUE_TEMPLATE/`; keep labels (`bug`, `enhancement`, `question`) aligned with any repo label setup.

### `Fixes #N` does not close the issue here

Feature work targets **`develop`**, but the default branch is **`main`**. GitHub only acts on a closing keyword when the referencing commit reaches the *default* branch, so a `Fixes #123` in a PR merged into `develop` **leaves the issue open** — often for weeks, until a release merge carries it to `main`.

Write the reference anyway: it links the PR to the issue and closes it when the release lands. But **close the issue by hand once the PR merges**, with a comment saying where the fix is. Three issues sat open for exactly this reason on 2026-08-29 alone.

The exception is a PR that targets `main` directly — a release PR or a hotfix — where the keyword behaves as expected.

## Naming Conventions

| Suffix                     | Meaning                                                       |
| -------------------------- | ------------------------------------------------------------- |
| `DBO`                      | Database Object — Hive-annotated local storage model          |
| `DTO`                      | Data Transfer Object — JSON-deserialized API response model   |
| `Entity`                   | Domain model — plain Dart class used in business logic and UI |
| `Bloc` / `Event` / `State` | BLoC pattern state management files                           |
| `Usecase`                  | Single-responsibility business logic class                    |
| `Repository`               | Mediates between data sources and use cases                   |
| `DataSource`               | Direct access to one data store (Hive box or HTTP API)        |
