# Export bundle format

This document describes the structure of the data export that **Settings →
Export / Import App Data → Export** produces. The Diary's **Period summary**
produces the same format for a range of days, see
[Exporting a period](#exporting-a-period). It exists for the same reason
issue #40 asked for it: people who want to keep their nutrition history in a
plaintext format they can sync via Syncthing, open in a spreadsheet, or feed
into other tooling deserve a stable schema they can read against. Issue #132
asked specifically for CSV export so the import / export round trip would be
symmetric. CSV is a second bundle format rather than an addition to the JSON one.

## Zip layout

The export is a single `.zip` file (default filename
`opennutritracker-export.zip`).

**You pick one format, and the bundle carries only that one.** Settings → Export
offers a JSON / CSV toggle, and the bundle contains either the JSON files or the
CSV files — never both side by side. A tool that unzips expecting a JSON file
next to its CSV counterpart will not find one.

**JSON bundle**

| File                             | Notes                                                    |
| -------------------------------- | -------------------------------------------------------- |
| `user_intake.json`               | Canonical format the app re-imports from.                |
| `user_activity.json`             | Canonical format the app re-imports from.                |
| `user_tracked_day.json`          | Canonical format the app re-imports from.                |
| `user_recipes.json`              | Recipes only. Nested-ingredient shape, no CSV counterpart. |
| `user_custom_meals.json`         | The saved custom meals. See [below](#user_custom_mealsjson). |
| `weight_log.json`                | Weight history. See [below](#weight_logjson).            |
| `waist_log.json`                 | Waist history. See [below](#waist_logjson).              |
| `body_fat_log.json`              | Body fat history. See [below](#body_fat_logjson).        |
| `custom_activity_templates.json` | Saved custom activities — name and typical kcal.         |
| `goal_settings.json`             | The profile's goal settings. See [below](#goal_settingsjson). |
| `user_favourites.json`           | The starred foods and meals, each with a meal snapshot. See [below](#user_favouritesjson). |
| `custom_trackers.json`           | The user's own trackers. See [below](#custom_trackersjson-and-custom_tracker_eventsjson). |
| `custom_tracker_events.json`     | What was logged on them. See [below](#custom_trackersjson-and-custom_tracker_eventsjson). |
| `health_deletions.json`          | The health-store records you deleted, so the health import does not bring them back. Only present when there are any. See [below](#health_deletionsjson). |
| `tracked_day_boundary.json`      | The day boundary the tracked days are keyed by. See [below](#tracked_day_boundaryjson--tracked_day_boundarycsv). |

**CSV bundle**

| File                    | Notes                                                        |
| ----------------------- | ------------------------------------------------------------ |
| `user_intake.csv`       | Same rows as the JSON, with the meal and its nutriments flattened. |
| `user_activity.csv`     | Flat activities.                                             |
| `user_tracked_day.csv`  | Flat tracked days — **lossy, see [Round-trip guarantee](#round-trip-guarantee)**. |
| `tracked_day_boundary.csv` | The day boundary the tracked days are keyed by. See [below](#tracked_day_boundaryjson--tracked_day_boundarycsv). |

**Photos travel with the JSON bundle only.** User-attached photos are added under
`recipe_images/` and `meal_images/` when you export as JSON, gathered from recipes, saved custom
meals, favourites, and **the diary entries themselves**. The diary entries are not redundant — a
custom meal logged with *Save for next time* off keeps its photo on the entry without leaving a
saved meal behind, so gathering only from recipes and saved meals put the filename in the JSON and
left the bytes out of the zip ([#1061](https://github.com/simonoppowa/OpenNutriTracker/issues/1061)). A
photo reachable from any of them is in the bundle exactly once.

A CSV export carries none, and the CSV importer does not restore them — another reason to use
JSON for anything you intend to restore from.

The **profile box** — height, birthday, PAL, goal — is intentionally not
included; see `lib/core/data/data_source/user_data_source.dart`. Note this is the
profile only: your logged **weight history** *is* exported, as `weight_log.json`,
and so are the **goal settings** you set under Settings → Calculations, as
`goal_settings.json` ([#1363](https://github.com/simonoppowa/OpenNutriTracker/issues/1363)),
along with the weekly weight goal and the calorie taper from the Profile page
([#1395](https://github.com/simonoppowa/OpenNutriTracker/issues/1395)).
The JSON bundle also shows the **weight goal** (lose, maintain or gain) each
tracked day was logged under, as `weightGoal` in `user_tracked_day.json`
([#548](https://github.com/simonoppowa/OpenNutriTracker/issues/548)); the latest
day usually has the profile's current one.

Barcodes kept under **Look up later** are not included either: they are not
diary entries until they are logged
([#1692](https://github.com/simonoppowa/OpenNutriTracker/issues/1692)).

**Prepared food** (Recipes → Prepared) is not included either. The portions
already eaten are ordinary diary entries and are exported as such, but the list
of what is left stays on the device
([#745](https://github.com/simonoppowa/OpenNutriTracker/issues/745)). Importing a
bundle leaves the list on the device in place; an imported entry that was logged
from it counts as eaten again.

The user can re-import the same zip via **Settings → Import**, in either format.
On a fresh install the first onboarding page also offers **Restore from backup**
([#1355](https://github.com/simonoppowa/OpenNutriTracker/issues/1355)). It runs the
same JSON import, then asks only for the body profile the backup leaves out.
Import merges into what is on the device: an intake, activity or recipe whose
`id` is already stored is replaced by the imported row, as is a Custom activity
template with the same name, a saved custom meal with the same `code` (see
[`user_custom_meals.json`](#user_custom_mealsjson)), a favourite for the same
food (see [`user_favourites.json`](#user_favouritesjson)), a custom tracker or
one of its entries with the same `id` (see
[`custom_trackers.json`](#custom_trackersjson-and-custom_tracker_eventsjson)),
and tracked days and
weight-log, body-fat and waist-log points replace by day. Entries the zip does not carry are kept, and importing the same zip twice
changes nothing. Where the zip holds one `id` (or template name) more than
once — an install hit by #1357 exports two copies — the copy edited before
the fix wins: the first row for intakes, the last row for activities and
templates, matching where those older builds wrote an edit. An edit on a
current build rewrites every copy, so the copies agree. A row with a blank
(empty or whitespace-only) `id` is given one derived from a fixed set of its
fields — for an intake its time, meal slot, amount, unit and the food's
source, code, name and brands; for an activity its date, activity code and
name, duration and kcal — so importing the same zip twice still changes
nothing, on this build or a later one, and two identical rows both stay. Those
fields are compared trimmed, with an empty one the same as a missing one, so a
row's JSON and CSV copies get the same id; and a derived id never repeats an
`id` another row in the same file already has. The
goal settings in `goal_settings.json`, when the zip has one, replace the active
profile's, except that a weekly weight goal or calorie taper missing from the
file stays as it is on the device, and its `extraMeals` are only added to the
list there. After
any import, today's kcal and macro goals are worked out again from the
profile and goal settings now on the device, as Home shows them. This applies
to today's row whether it was already on the device or came in the zip. Past
days keep the goals they were logged with. A zip missing a required file, or
with any file that does not parse, is rejected before anything on the device
changes; in a CSV file, a number written as `Infinity` or `NaN` counts as not
parsing, and in a JSON file a date that does not exist, such as `2026-02-30`,
does too. The deletions in `health_deletions.json` are
[merged](#health_deletionsjson) with the ones on the device.
The CSV files also exist so a spreadsheet, a Syncthing-style backup, or external
tooling can read the same data without going through Hive.

## Exporting a period

**Diary → Period summary → Export** saves the same zip for up to 366 days
([#694](https://github.com/simonoppowa/OpenNutriTracker/issues/694)), named
after them: `opennutritracker-export-2026-10-04-to-2026-10-10.zip`. The files
have the schemas described here, with fewer rows and fewer files:

- `user_intake` and `user_activity` hold the entries the Diary lists on those
  days, so the day boundary counts: with a day starting at 04:00, a food logged
  at 02:00 belongs to the day before.
- `user_tracked_day` holds the rows of the days with an entry or an activity.
  A day without a row was not logged. A row whose `caloriesTracked` is `0`
  belongs to a day with only an activity, or only foods without calories.
- `tracked_day_boundary` is there as in a full export.
- The JSON bundle carries the photos on those entries. It leaves out what
  belongs to the profile and not to a day: recipes, saved custom meals,
  favourites, the weight log, activity templates, goal settings and the
  deleted health records.

The figures are in kcal and grams, whatever units the app shows. The zip
imports like any other and leaves other days alone, but it is not a backup.

## Automatic export (Android)

**Settings → Automatic export** keeps one JSON bundle, in exactly the format
described here, in a folder the user picks
([#1356](https://github.com/simonoppowa/OpenNutriTracker/issues/1356)). It is off by default.

- **Not encrypted.** Like every export, and unlike the data in the app. Anyone who can read the
  folder, or a copy of it, can read the file.
- **One way.** The app writes the file and never reads it back. It is not a sync: restoring it on
  another device is a normal import there.
- **One file per profile**, `opennutritracker-export-<8 hex digits>.zip`. The digits are random and
  made once per profile and install, so two devices that share a folder write two files.
- **When.** 15 seconds after the last change, or as soon as the app leaves the foreground. Only the
  active profile is exported. An export with the same content as the last one is not written, unless
  the user taps **Export now**.
- **Helper files.** A new export is written to `<name>.part` first. The current file then moves to
  `<name>.old`, the new one takes its name, and `.old` is deleted. A `.part` or `.old` file that
  stays behind means the last step was interrupted or failed; the next export cleans it up. A tool that
  copies the folder can ignore both.

## JSON schema

The JSON files are direct serializations of the Hive DBO classes via
`json_serializable`, so the source of truth lives in
`lib/core/data/dbo/`. The shapes below are summaries — fields may be added in
future versions, and unknown fields are ignored on import.

### `user_intake.json`

Array of intake records:

```jsonc
[
  {
    "id": "uuid-string",
    "unit": "g",                     // or "ml", "serving", ...
    "amount": 120.0,                 // numeric amount in `unit`
    "type": "breakfast",             // breakfast | lunch | dinner | snack
    "extraMeal": "Supper",           // only in an extra meal, see below
    "dateTime": "2026-05-13T08:15:00.000",
    "loggedUtcOffsetMinutes": 120,   // see "Entry times" below
    "meal": {
      "code": "1234567890123",       // barcode or null
      "name": "Whole Milk",
      "brands": "Acme Dairy",
      "thumbnailImageUrl": null,
      "mainImageUrl": null,
      "url": null,                   // an http(s) URL or null (#1476)
      "mealQuantity": "100",         // decimal point, never a comma
      "mealUnit": "g",
      "servingQuantity": 250.0,
      "servingUnit": "ml",
      "servingSize": "250 ml",
      "source": "off",               // unknown | custom | off | fdc | recipe
      // "aiEstimate": true,         // only on an AI estimate, see below
      "nutriments": {
        "energyKcal100": 61.0,
        "carbohydrates100": 4.8,
        "fat100": 3.3,
        "proteins100": 3.2,
        "sugars100": 5.1,
        "saturatedFat100": 1.9,
        "fiber100": 0.0,
        // Optional extended fields (#237):
        "monounsaturatedFat100": null,
        "polyunsaturatedFat100": null,
        "transFat100": null,
        "cholesterol100": null,
        "sodium100": null,
        "potassium100": null,
        "magnesium100": null,
        "calcium100": null,
        "iron100": null,
        "zinc100": null,
        "phosphorus100": null,
        "vitaminA100": null,
        "vitaminC100": null,
        "vitaminD100": null,
        "vitaminB6100": null,
        "vitaminB12100": null,
        "niacin100": null,
        // Added after 2.7.0 (#1624), see "Micronutrient units" below:
        "thiamin100": null,
        "riboflavin100": null,
        "pantothenicAcid100": null,
        "folateTotal100": null,
        "vitaminE100": null,
        "vitaminK100": null,
        "copper100": null,
        "manganese100": null,
        "selenium100": null
      },
      "detailed": true,               // see "Where a food comes from" below
      "backendSource": null,          // e.g. "bls", with source "fdc"
      "machineTranslatedName": false,
      "dataVersion": 1,               // see "Micronutrient units" below
      "fixedTotals": null             // true only on a Quick Add without a weight; see below
    }
  }
]
```

#### AI estimates

A food no database has can be logged with the calories and macros an AI model
estimated for it
([#1640](https://github.com/simonoppowa/OpenNutriTracker/issues/1640)). Such a
meal has `"source": "unknown"` and `"aiEstimate": true`; the key is absent on
every other meal. It is a key of its own because builds from before it refuse
the whole file over a `source` they do not know, and ignore an unknown key. They
import the entry and its numbers without the mark. In the CSV the mark is
`aiEstimate` in `meal_source`, which those builds read as `unknown`.

Only energy, carbohydrates, fat and protein are ever set on an estimate. The
other nutriments are `null`, meaning unknown. An estimate of a food the user
only counted has `servingQuantity` `100` and `servingUnit` `gml` as placeholders
for one serving of unknown weight: its `*100` values are per serving, and
`amount` is 100 per serving.

#### Custom foods without a weight

A custom food saved without the weight of one serving
([#1751](https://github.com/simonoppowa/OpenNutriTracker/issues/1751)) has
`servingUnit` `"serving"`, `servingQuantity` `100` and `mealUnit` `"g/ml"`.
Its `*100` nutriments are the totals of **one serving**, and an entry's
`amount` is 100 per serving: `200` is two servings, not 200 g. An entry of a
recipe with such an ingredient and no weight of its own is stored the same way. The CSV carries
the same values in `meal_serving_unit`, `meal_serving_quantity` and
`meal_unit`.

#### Where a food comes from

- `detailed` is `true` on an Open Food Facts product with its full record, and
  on one the user corrected. Opening an `off` product without it loads the
  original record, whose values replace the logged ones.
- `backendSource` is the food database behind a food with `source` `fdc`, such
  as `bls` or `fdc_sr_legacy`. Without it the app credits FoodData Central. A
  code the app does not know is kept.
- `machineTranslatedName` is `true` when the name is an unreviewed machine
  translation, which the app marks.

The CSV has them as `meal_detailed`, `meal_backend_source` and
`meal_machine_translated_name`. Builds up to 2.7.0 neither write these columns
nor read them, so a CSV from one of those builds does not bring the values back.

#### Extra meals

`extraMeal` (and the `extra_meal` column in the CSV) is the name of the meal
the user added under Settings → Extra meals
([#1562](https://github.com/simonoppowa/OpenNutriTracker/issues/1562)). The key
is left out for an entry in one of the four usual meals. `type` is `snack` on
every such entry the app writes, so a build that predates extra meals ignores
the name and lists the entry under Snack. Exporting from that older build loses
the name; the entry stays. Importing such an export does not move an entry that
is still in its extra meal on the device: a `snack` row without a name keeps the
name stored under the same `id`. A row with another `type`, or another name,
replaces it as usual.

The name is the meal's identity: it is compared without regard to case and
repeated spaces, and a blank one is the same as none. An entry whose meal is not
in the list on the device is still shown, in a section of that name.

#### Micronutrient units on Open Food Facts rows

The `*100` micronutrient fields are stored in the app's units: micrograms for
vitamins A, D, B12 and K, folate and selenium, milligrams for the others
(cholesterol, the other minerals and vitamins). `null` or a missing key means
unknown, never 0.

The nine fields from `thiamin100` to `selenium100`
([#1624](https://github.com/simonoppowa/OpenNutriTracker/issues/1624)) came
after 2.7.0. A file from an older build doesn't have them, so they are unknown
after an import; an older build ignores them and drops them from what it stores.
`folateTotal100` is total folate as a label states it, not dietary folate
equivalents (DFE), and `vitaminK100` is K1 and K2 together. Don't fill either
with a DFE or a K1 value: those mean something else.

Builds up to 2.3.0 wrote Open Food Facts rows with
those fields in the raw grams the API sends — a thousand times too small for
the milligram fields, a million for the microgram ones
([#775](https://github.com/simonoppowa/OpenNutriTracker/pull/775)).

`dataVersion` on the meal (and the `meal_data_version` column in the CSV) is
how the importer tells the two apart
([#1152](https://github.com/simonoppowa/OpenNutriTracker/issues/1152)): a
row whose `source` is `off` and whose version is absent or below `1` is
scaled into app units on import; a row at `1` or above is taken as-is. Rows
from every other source are never scaled, and neither are the nine newer
fields, which no build ever wrote in grams. Tooling that writes `off` rows in
app units should set the version to `1`, or the importer will scale them a
second time. The same repair runs once over the on-device data on the first
launch after the upgrade — the diary, the Open Food Facts cache, the saved
custom meals and the recipe library. The app itself never saves an `off`
product for reuse, so the saved custom meals are covered, on the device and on
import, for completeness rather than for a known row.

#### Quick Add without a weight

A Quick Add entry saved without a weight
([#705](https://github.com/simonoppowa/OpenNutriTracker/issues/705)) holds
the totals the user typed as per-100 values, logged at `amount: 100`, and
its meal carries `"fixedTotals": true` (`meal_fixed_totals` = `true` in the
CSV). The app then shows it without a weight and does not let its amount
be changed. The field is absent or `null` everywhere else, including on
Quick Add entries saved before it existed, which keep showing 100 g/ml. A
Quick Add saved with a weight is an ordinary entry: per-100 values and the
real weight as its `amount`.

#### Foods from a pasted JSON import

Builds up to 2.7.0 stored a food from Settings → Import in the unit it was
pasted in. For `"unit": "oz"` the `*100` nutriments are per 100 oz and the
entry's `amount` is in oz. Such a `custom` food has the pasted unit in both
`mealUnit` and `servingUnit`, and its `servingSize` is the `mealQuantity` or
the `servingQuantity` followed by that unit (`"4.0 oz"`). The importer, and
the app once at launch, converts these intakes, saved custom meals and
favourites to g or ml, or to a food without a weight (above) for a unit such
as `piece`. The energy of an entry does not change. Recipe ingredients are
left as they are, and so is a food in a unit the app does not know: it may be
a spelling of gram, which was read correctly.

### `user_activity.json`

Array of logged physical-activity records:

```jsonc
[
  {
    "id": "uuid-string",
    "duration": 45.0,                // minutes
    "burnedKcal": 320.0,
    "date": "2026-05-13T18:00:00.000",
    "loggedUtcOffsetMinutes": 120,   // see "Entry times" below
    "physicalActivityDBO": {
      "code": "01010",               // 2024 Adult Compendium code
      "specificActivity": "Running, 8 km/h",
      "description": "Running, 8 km/h (7.5 min/km)",
      "mets": 8.3,
      "tags": ["cardio", "outdoor"],
      "type": "running"              // bicycling | conditioningExercise | dancing | running | sport | waterActivities | winterActivities
    }
  }
]
```

Records also carry the optional `userKcal` (set once the user edits an
activity's calories, `null` before that), plus `externalId` (the health-store
record an imported workout came from, which is what stops a re-import
duplicating it) and `sourceReportedKcal` (the energy the device reported before
the workout calorie credit); the latter two are `null` on manually logged
activities, and all three round-trip on import/export.

<a id="entry-times"></a>**Entry times.** An intake's `dateTime`, an activity's
`date` and a weight reading's `date` are written as the clock showed where the entry was logged, without an
offset. `loggedUtcOffsetMinutes` beside it is that place's UTC offset in minutes
(`-180` for UTC−3), so an import restores both the clock and the exact moment. It
is `null` for an entry with a day but no time, whose time is midnight with a `Z`.
An import reads a time without a usable offset, like every one written by a build
up to 2.7.0, in the device's time zone at the time of the import. An offset in
the time itself (`2026-05-13T08:15:00.000-03:00`) wins over both. The CSV columns
`date_time` and `date`, with `logged_utc_offset_minutes`, follow the same rule.

A backup from a build up to 2.7.0 does not say which zone it was made in, and
that cannot be recovered. Restored in another zone, its entries keep their date
and time of day, but the exact moment moves by the difference between the zones.
A workout from Health Connect or Apple Health can then be imported a second time.

Builds up to 2.7.0 ignore the offset and read the clock in the device's zone, as
they always did. Tooling that writes files for them should keep the offset out of
the time itself: they read such a time as UTC and list the entry by UTC's date.

### `user_tracked_day.json`

Array of per-day calorie/macro totals:

```jsonc
[
  {
    "day": "2026-05-13T00:00:00.000",
    "calorieGoal": 2200.0,
    "caloriesTracked": 1850.0,
    "carbsGoal": 330.0,
    "carbsTracked": 270.0,
    "fatGoal": 61.0,
    "fatTracked": 55.0,
    "proteinGoal": 110.0,
    "proteinTracked": 95.0,
    "macroGoalsInGrams": false,
    "weightGoal": "gainWeight"
  }
]
```

`macroGoalsInGrams`
([#642](https://github.com/simonoppowa/OpenNutriTracker/issues/642)) says
whether the day's three macro goals were set in grams. An activity raises
`calorieGoal` either way, but raises the macro goals only when this is not
`true`, so the importer needs it to move an activity to another day. `null` or
a missing key, as in older exports, means the percentage split.

`weightGoal` is the weight goal the day was tracked under: `loseWeight`,
`maintainWeight` or `gainWeight`. It decides how far over or under the calorie
goal the day may end, so a restored past day keeps its rating; today's row
takes the goal of the profile it is imported into. It is `null` or missing on
days from builds that did not store it, and an unknown value reads as `null`.
Such a row keeps the weight goal already stored for its day on the device, or
else uses the limits of the other two goals. Importing never changes the goal
in the profile.

A `calorieGoal` of 0 with no macro goals means that no goal is known for the
day. Past days that were [imported from MyFitnessPal](diary-import.md) are
stored like this, and the app does not rate them.

### `weight_log.json`

Array of weight readings, at most one per day:

```jsonc
[
  {
    "date": "2026-05-13T00:00:00.000", // midnight of the day it is for
    "weightKg": 71.4,
    "note": "morning",                 // or null
    "loggedUtcOffsetMinutes": 120      // see "Entry times" above
  }
]
```

`date` and `loggedUtcOffsetMinutes` follow the rule of [Entry times](#entry-times),
so a reading restored in another time zone replaces the one of its own day. A
reading always has an offset, although its time carries no meaning.

A reading stored by a build up to 2.7.0 has no recorded offset and is exported as
the current zone reads it. After a change of time zone `date` can be a few hours
off midnight, and so name the day before.

### `goal_settings.json`

A single object holding the active profile's goal settings. Zips from builds
that predate it have no such file and import as they always did: the device
keeps its own goals. Those older builds ignore the file when they meet it.

```jsonc
{
  "version": 1,                     // format version, see below
  "kcalAdjustment": -300.0,         // kcal added to the daily goal, -1000..1000
  "fixedKcalGoal": 1800.0,          // fixed daily goal in kcal, 500..10000;
                                    //   replaces the calculated goal (#671)
  "energyEquation": "iom2005",      // or "mifflinStJeor"; the TDEE equation (#1311)
  "carbGoalPct": 0.4,               // macro split as fractions of the kcal goal:
  "proteinGoalPct": 0.3,            //   all three set and adding up to 1
  "fatGoalPct": 0.3,                //   (± 0.05), or all three null
  "mealKcalSharesPct": {            // per-meal share of the kcal goal in percent:
    "breakfast": 25,                //   all four meals, adding up to 100 (± 2)
    "lunch": 35,
    "dinner": 30,
    "snack": 10
  },
  "dailyWaterGoalMl": 2600,         // 100..10000
  "macroGoalsInGrams": true,        // the gram goals below replace the split
  "carbGoalGrams": 20.0,            // macro goals in grams, 0..1000 each:
  "proteinGoalGrams": 120.0,        //   all three set or all three null, and
  "fatGoalGrams": 140.0,            //   not all 0 when macroGoalsInGrams is true
  "weeklyWeightGoalKg": -0.5,       // weekly weight goal in kg, -1..1; null = none
  "caloriesTaperEnabled": true,     // ease the calorie change near the target weight
  "nutrientGoals": {                // the Nutrient goals new days start with:
    "iron": 30.0,                   //   amounts of 0 or more, in the unit the
    "fibre": 40.0                   //   screen shows; a nutrient left out has
  },                                //   no goal of its own
  "weekdayKcalTargets": {           // kcal target of chosen weekdays, 1 = Monday
    "1": 2400,                      //   to 7 = Sunday, 500..10000; a weekday that
    "6": 2800                       //   is not listed uses the normal goal
  },
  "extraMeals": ["Supper"]          // names of the extra meals, only when there are any
}
```

The gram goals ([#642](https://github.com/simonoppowa/OpenNutriTracker/issues/642))
came without a version bump: an older build ignores the four keys and restores
the split. The grams are exported while the split is in use too
(`macroGoalsInGrams` null), so a switch back to grams after a restore finds
them, as on the device.

`null`, or a missing key, means the app default — no kcal adjustment, the
IOM 2005 equation, calculated daily goal rather than a fixed one, the 60 / 15 / 25 carbs /
protein / fat split, no gram goals, the 30 / 40 / 20 / 10 meal shares, the
water goal seeded from the profile, the reference value for each nutrient,
no weekday targets — and importing it puts that goal back to the default. A file with a value
outside the ranges above, or a number that is not finite, is rejected, and
the whole zip with it, before anything on the device changes.
The tolerances
allow for rounding in older builds. `extraMeals` is an exception: its names are
added to the ones on the device, and a missing key changes nothing, so a restore
never takes a meal off the list. Extra meals have no share of the kcal goal; the
four shares above still add up to 100 without them. `version` goes up only for a change an
older build would misread; a build that meets a newer version skips this file
and imports the rest. Unknown keys are ignored.

`fixedKcalGoal` came after version 1 without a bump: a build that predates it
ignores the key and restores the calculated goal with `kcalAdjustment`, and a
file from such a build has no key, so importing it switches a fixed goal back
to the calculated one. While a fixed goal is set, `kcalAdjustment` is kept but
not applied, so switching back in Settings restores it.

`energyEquation` came after version 1 without a bump: a build that predates it
ignores the key and calculates with IOM 2005, the only equation it has. A file
from such a build has no key, so importing it switches back to IOM 2005, the
equation its goals were calculated with. Any other name is rejected like an
out-of-range number, so a third equation would need a new `version`.

`weeklyWeightGoalKg` and `caloriesTaperEnabled`
([#1395](https://github.com/simonoppowa/OpenNutriTracker/issues/1395)) came
without a version bump, and a missing key means something else for them: a file
from an older build doesn't have them, so the device keeps its own values. A
`null` still restores the default, which is no weekly goal and the taper off.
Both are stored with the body profile, so importing into a profile that has
none yet skips them, and exporting such a profile leaves the keys out.

Only goals that belong to a profile are in the file:

- **Per-nutrient goals** (fibre, sodium, the vitamins …) are in two places.
  `nutrientGoals` holds the ones set under Settings → Nutrient goals, which
  every day created afterwards starts with
  ([#1316](https://github.com/simonoppowa/OpenNutriTracker/issues/1316)).
  Each day also keeps the goals it was created with, as columns in
  `user_tracked_day.json`, so importing this file does not change past days.
  The keys are `fibre`, `satFat`, `sugars`, `sodium`, `calcium`, `iron`,
  `potassium`, `vitaminD`, `vitaminB12` and `magnesium`; one this build does
  not know is ignored. An empty object means the user cleared their goals;
  `null` means they never saved any. New days get the defaults either way,
  but after a `null` the Nutrient goals screen offers the goals of the
  latest day that has one, for the user to save. Files from builds before
  #1316 have no `nutrientGoals`, so, like any missing key, importing one
  puts the nutrient goals back to the defaults, as a `null` does. After an
  import, today's row takes the goals now stored, if any were ever saved.
- **Device-wide preferences** — theme, accent colour, language, units, kJ /
  kcal, reminders, the diary day boundary, view toggles (including the one
  that hides the per-meal calorie targets), food sources — are shared by
  every profile on the device, so a restore into one profile should
  not change them for the others. Reminders also need the system's permission
  on the new device, and the privacy consents must be given there, not
  carried over in a file. They survive a profile reset; after a reinstall they
  are set once by hand.
- **Workout import** settings from Health Connect / Apple Health are left out:
  switching it on needs the system's permission on the new device, and the
  multiplier is suggested again when it is. The workouts you deleted do travel,
  in [`health_deletions.json`](#health_deletionsjson).

### `health_deletions.json`

The imported workouts the active profile deleted
([#1422](https://github.com/simonoppowa/OpenNutriTracker/issues/1422)). The
workout import skips these records. Without them, switching it back on after a
restore would file every workout deleted in the last month again.

```jsonc
{
  "version": 1,                     // format version, as in goal_settings.json
  "deletions": {
    // health-store record id: when the workout started, in UTC
    "0b7c…": "2026-12-20T17:30:00.000Z"
  }
}
```

The date is the workout's start, not the moment it was deleted, because that is
what the import window is compared with. A record is left out, on export and on
import, once it is older than any window a workout import can still ask for: 31
days, or a day before the last import when that is longer ago. A date more than
two days ahead is capped at two days, so a wrong clock cannot make a record
permanent.

The key is opaque text of up to 512 characters. Another import from the health
store can keep its deletions here under keys of its own; a build that does not
know such a key keeps it and matches it against nothing.

Importing merges:

- A deletion only the device has stays. A deletion only the zip has is added.
  Where both have the key, the later date is kept.
- Deletions only steer the health import. They never remove a workout that is in
  the diary or in the zip's `user_activity.json`.
- A workout that is in the zip but was deleted on the device since comes back,
  like any other deleted entry in a zip. The device keeps its deletion record, so
  the health import does not add the workout a second time.

A file that does not parse, a missing version, a value that is not a date, a
blank or longer key, or more than 10,000 records rejects the whole zip before
anything on the device changes. A file with a newer `version` is skipped and the
rest is imported. Unknown keys next to `deletions` are ignored. Zips from builds
that predate the file don't have one, and older builds ignore it.

### `tracked_day_boundary.json` / `tracked_day_boundary.csv`

The "Day starts at" boundary, in minutes after midnight, that the bundle's
tracked days are keyed by
([#1317](https://github.com/simonoppowa/OpenNutriTracker/issues/1317)). A
tracked day sits on the day its entries are listed under, and an entry logged
before the boundary is listed under the day before, so the same history is keyed
differently under another boundary. On import, the rows from the bundle are moved
from this boundary to the device's, and so is the energy an activity added to a
day's goal. The device's own rows are not touched.

Export serializes the entries, tracked days and boundary record under the same
lock, so a boundary change or profile switch cannot split the snapshot. Photo
file reads and the save dialog run after that lock is released.

```jsonc
{
  "version": 1,                     // format version, as in goal_settings.json
  "dayStartOffsetMinutes": 240      // 0..1439; 240 is a day starting at 04:00
}
```

The CSV bundle carries the same value as a header and one row:

```csv
day_start_offset_minutes
240
```

A value outside 0..1439 rejects the whole zip before anything on the device
changes. A JSON file with a newer `version` is treated as missing. Zips from
builds that predate the file don't have one. Those builds keyed each day by the
wall-clock date of the entry that created it, or by the logical day for an
imported workout, and the import reads them that way. Older builds ignore the
file.

### `user_recipes.json`

Array of recipe records, each holding an `ingredients` list referencing
external food items by code. The nested-ingredient shape makes CSV a poor fit
here, so recipes ship as JSON only. See `lib/core/data/dbo/recipe_dbo.dart`
for the precise field list.

### `user_custom_meals.json`

Array of the saved custom meals, each the same `MealDBO` shape as an intake's
`meal` ([#1752](https://github.com/simonoppowa/OpenNutriTracker/issues/1752)).
The list is shared by every profile on the device, like the recipes, so an
export from any profile carries all of it.

The file is optional on import: zips from before it existed still restore, and
older builds ignore it. A meal is known by its `code`, or by its `name` when it
has none. An imported meal replaces the saved one it matches, so importing the
same zip twice changes nothing; saved meals the zip does not carry stay. Like
every other file, it is parsed in full before anything on the device changes.

### `body_fat_log.json`

Array of the active profile's body fat readings
([#1287](https://github.com/simonoppowa/OpenNutriTracker/issues/1287)), one per
day at most:

```jsonc
[
  {
    "day": "2026-05-13",  // calendar day, no time or zone
    "percent": 22.5       // 0–100 scale, not a fraction
  }
]
```

The file is optional on import, so zips from before the log existed still
restore, and an app version without the log ignores it. It goes into the
profile that is active when you import. An imported reading replaces the one
already stored for that day; readings on other days stay. A `day` that is not
a real date, or a `percent` outside the 3 to 75 the app accepts by hand, makes
the file unreadable, so the zip is rejected before anything on the device
changes. The readings are a record only: no goal is worked out from them.

### `waist_log.json`

Array of the active profile's waist measurements
([#1629](https://github.com/simonoppowa/OpenNutriTracker/issues/1629)), one per
day at most:

```jsonc
[
  {
    "day": "2026-05-13",  // calendar day, no time or zone
    "waistCm": 82.5       // always cm, also when the app shows inches
  }
]
```

The file is optional on import, so zips from before the log existed still
restore, and an app version without the log ignores it. It goes into the
profile that is active when you import. An imported measurement replaces the
one already stored for that day; measurements on other days stay. A `day` that
is not a real date, or a `waistCm` outside the 40 to 300 the app accepts by
hand, makes the file unreadable, so the zip is rejected before anything on the
device changes. The waist-to-height ratio is not in the bundle: the app works
it out from the latest measurement and the profile's height.

### `user_favourites.json`

Array of the active profile's favourites
([#1307](https://github.com/simonoppowa/OpenNutriTracker/issues/1307)), each a
`meal` — the same `MealDBO` shape as an intake's — and the `addedAt` timestamp
that orders the list. `addedAt` is written in UTC, with a trailing `Z`; a value
without an offset, as older builds wrote it, is read as local time. See
`lib/core/data/dbo/favourite_meal_dbo.dart`.

```jsonc
[
  {
    "meal": { "code": "1234567890123", "name": "Whole Milk", "source": "off", /* … as in user_intake.json */ },
    "addedAt": "2026-05-13T06:15:00.000Z"
  }
]
```

The file is optional on import, so zips from before the list existed still
restore, and it goes into the profile that is active when you import. A
favourite has no `id`: its identity is the food's, the meal's `source` plus
its `code` — or its `name` when it has no code, as for a custom meal saved by
an older build — the same key the star in the app uses. Giving a saved custom
meal a barcode changes its `code`, and the app moves its favourite to the new
key, so an export taken afterwards carries it once. An imported favourite
replaces the one already on the list for that food, `addedAt` included, so
importing the same zip twice leaves one entry per food; favourites the zip
does not carry stay on the list. Where the file lists one food more than once
(only a hand-edited file can), the last entry wins. Like every other file, it
is parsed in full before anything on the device changes.

### `custom_trackers.json` and `custom_tracker_events.json`

The active profile's custom trackers and one row for every time one was tapped
([#1304](https://github.com/simonoppowa/OpenNutriTracker/issues/1304)). Both are
in the JSON bundle whether or not custom trackers are switched on, and the CSV
bundle has neither. See `lib/core/data/dbo/custom_tracker_dbo.dart` and
`lib/core/data/dbo/custom_tracker_event_dbo.dart`.

```jsonc
// custom_trackers.json
[
  {
    "id": "5b0c…",                             // not blank
    "name": "Tea",                             // not blank
    "icon": "cup",                             // an unknown one shows as a star
    "createdAt": "2026-06-01T08:00:00.000Z"    // orders the list
  }
]

// custom_tracker_events.json
[
  {
    "id": "c41e…",                             // not blank
    "trackerId": "5b0c…",                      // a tracker in custom_trackers.json
    "dateTime": "2026-06-10T22:30:15.000",     // no "Z" and no offset
    "loggedUtcOffsetMinutes": -180
  }
]
```

`dateTime` and `loggedUtcOffsetMinutes` follow the rules of
[`user_intake.json`](#user_intakejson): the time is the one the clock showed
where the entry was logged.

Both files are optional on import, so older zips still restore and leave the
trackers on the device alone. A row replaces the stored one with its `id`. A
tracker with a new `id` but a name already in use (ignoring case and spaces
around it) is not added: its entries join the stored tracker. Nothing is
removed, and importing the same zip twice changes nothing. The import does not
change the switch in Settings, so restored trackers stay hidden until it is on.

A blank `id` or name, a `dateTime` that is not a date with a time of day, or an
entry whose tracker is not in `custom_trackers.json` rejects the whole zip
before anything on the device changes.

## CSV schema

All CSV files use UTF-8, comma as the field separator, `\n` as the line
terminator, and the same minimal quoting rules as the existing CSV importer
(`lib/core/utils/csv_row_parser.dart`):

- A cell is wrapped in double quotes when it contains `,`, `"`, `\n`, or `\r`,
  or has spaces around it.
- Embedded double quotes inside a quoted cell are escaped by doubling: `""`.
- A quoted cell is read exactly as written, line breaks included. Spaces around
  an unquoted one are dropped. Builds up to 2.7.0 cannot read a file with a line
  break in a cell.
- A row whose quotes do not pair up counts as not parsing, so the zip is rejected.
- Empty cells represent `null` for nullable columns.
- Flags are written as `1` or `0`; `true` and `false` are read too.
- Numeric cells accept `.` or `,` as the decimal mark; the exporter always
  writes `.`.
  `NaN`, or a number too large to store such as `1e999`, rejects the zip. The
  exact words `Infinity` and `-Infinity` do not: builds up to 2.4.0 wrote them
  for a value they had stored that way, so they are read as an empty cell.
- Date/time cells are ISO-8601 strings (`DateTime.toIso8601String()`). A date
  that does not exist, such as `2026-02-30`, rejects the zip.

Column **order** in the exported CSV matches the table below, but the parser
is **header-driven**, so external tooling can re-order columns freely.
Header lookup is case-insensitive.

### `user_intake.csv`

| Column                          | Type   | Required | Notes                                          |
| ------------------------------- | ------ | -------- | ---------------------------------------------- |
| `id`                            | string | yes      | Intake UUID.                                   |
| `date_time`                     | string | yes      | ISO-8601 timestamp, see [Entry times](#entry-times). |
| `type`                          | enum   | yes      | `breakfast` / `lunch` / `dinner` / `snack`.    |
| `amount`                        | number | yes      | Quantity logged.                               |
| `unit`                          | string | yes      | e.g. `g`, `ml`, `serving`.                     |
| `meal_code`                     | string | no       | Barcode / FDC ID; empty for custom foods.      |
| `meal_name`                     | string | no       |                                                |
| `meal_brands`                   | string | no       |                                                |
| `meal_source`                   | enum   | no       | `unknown` / `custom` / `off` / `fdc` / `recipe` / `aiEstimate` ([AI estimates](#ai-estimates)). |
| `meal_quantity`                 | string | no       | e.g. `100`. Written with a decimal point, never a comma (#1476). |
| `meal_unit`                     | string | no       | e.g. `g`.                                      |
| `meal_serving_quantity`         | number | no       |                                                |
| `meal_serving_unit`             | string | no       |                                                |
| `meal_serving_size`             | string | no       | Human-readable size.                           |
| `meal_thumbnail_url`            | string | no       |                                                |
| `meal_main_image_url`           | string | no       |                                                |
| `meal_url`                      | string | no       | An http(s) URL; anything else is written empty (#1476). |
| `kcal_per_100g`                 | number | no       | All `*_per_100g` columns are nutriment values per 100 g of the food, not per logged portion. |
| `carbs_per_100g`                | number | no       |                                                |
| `fat_per_100g`                  | number | no       |                                                |
| `protein_per_100g`              | number | no       |                                                |
| `sugars_per_100g`               | number | no       |                                                |
| `saturated_fat_per_100g`        | number | no       |                                                |
| `fiber_per_100g`                | number | no       |                                                |
| `monounsaturated_fat_per_100g`  | number | no       | Extended lipid profile (#237).                 |
| `polyunsaturated_fat_per_100g`  | number | no       |                                                |
| `trans_fat_per_100g`            | number | no       |                                                |
| `cholesterol_per_100g`          | number | no       | mg.                                            |
| `sodium_per_100g`               | number | no       | mg.                                            |
| `potassium_per_100g`            | number | no       | mg.                                            |
| `magnesium_per_100g`            | number | no       | mg.                                            |
| `calcium_per_100g`              | number | no       | mg.                                            |
| `iron_per_100g`                 | number | no       | mg.                                            |
| `zinc_per_100g`                 | number | no       | mg.                                            |
| `phosphorus_per_100g`           | number | no       | mg.                                            |
| `vitamin_a_per_100g`            | number | no       | µg RAE.                                        |
| `vitamin_c_per_100g`            | number | no       | mg.                                            |
| `vitamin_d_per_100g`            | number | no       | µg.                                            |
| `vitamin_b6_per_100g`           | number | no       | mg.                                            |
| `vitamin_b12_per_100g`          | number | no       | µg.                                            |
| `niacin_per_100g`               | number | no       | mg (B3).                                       |
| `meal_data_version`             | number | no       | See [Micronutrient units](#micronutrient-units-on-open-food-facts-rows). |
| `logged_utc_offset_minutes`     | number | no       | UTC offset of `date_time`, see [Entry times](#entry-times). |
| `meal_detailed`                 | flag   | no       | `detailed` in the JSON. See [Where a food comes from](#where-a-food-comes-from). |
| `meal_backend_source`           | string | no       | `backendSource` in the JSON, e.g. `bls`.       |
| `meal_machine_translated_name`  | flag   | no       | `machineTranslatedName` in the JSON.           |
| `extra_meal`                    | string | no       | Empty for the four usual meals. See [Extra meals](#extra-meals). |
| `meal_fixed_totals`             | string | no       | `true` on a Quick Add saved without a weight, empty otherwise. See [Quick Add without a weight](#quick-add-without-a-weight). |
| `thiamin_per_100g`              | number | no       | mg (B1). This and the rows below came after 2.7.0. |
| `riboflavin_per_100g`           | number | no       | mg (B2).                                       |
| `pantothenic_acid_per_100g`     | number | no       | mg (B5).                                       |
| `folate_total_per_100g`         | number | no       | µg of total folate, not DFE.                   |
| `vitamin_e_per_100g`            | number | no       | mg.                                            |
| `vitamin_k_per_100g`            | number | no       | µg, K1 and K2 together.                        |
| `copper_per_100g`               | number | no       | mg.                                            |
| `manganese_per_100g`            | number | no       | mg.                                            |
| `selenium_per_100g`             | number | no       | µg.                                            |

### `user_activity.csv`

| Column              | Type   | Required | Notes                                                                  |
| ------------------- | ------ | -------- | ---------------------------------------------------------------------- |
| `id`                | string | yes      | UUID.                                                                  |
| `date`              | string | yes      | ISO-8601 timestamp, see [Entry times](#entry-times).                   |
| `duration`          | number | yes      | Minutes.                                                               |
| `burned_kcal`       | number | yes      |                                                                        |
| `activity_code`     | string | yes      | 2024 Adult Compendium code.                                            |
| `specific_activity` | string | yes      | Human-readable activity name.                                          |
| `description`       | string | yes      |                                                                        |
| `mets`              | number | yes      | MET value.                                                             |
| `tags`              | string | no       | Pipe-separated (`outdoor|cardio`) so the cell stays single-field.      |
| `type`              | enum   | yes      | `bicycling` / `conditioningExercise` / `dancing` / `running` / `sport` / `waterActivities` / `winterActivities`. |
| `user_kcal`            | number | no       | Set when the kcal figure is the user's own or a device's rather than the MET formula's. |
| `external_id`          | string | no       | Health Connect / Apple Health record id for an imported workout; empty for a manually logged one. |
| `source_reported_kcal` | number | no       | What the device reported for an imported workout, before the calorie-credit multiplier. |
| `logged_utc_offset_minutes` | number | no  | UTC offset of `date`, see [Entry times](#entry-times).                 |

### `user_tracked_day.csv`

| Column              | Type   | Required | Notes                                |
| ------------------- | ------ | -------- | ------------------------------------ |
| `day`               | string | yes      | ISO-8601 date (start of day).        |
| `calorie_goal`      | number | yes      | 0 = no goal is known for the day.    |
| `calories_tracked`  | number | yes      |                                      |
| `carbs_goal`        | number | no       | g.                                   |
| `carbs_tracked`     | number | no       | g.                                   |
| `fat_goal`          | number | no       | g.                                   |
| `fat_tracked`       | number | no       | g.                                   |
| `protein_goal`      | number | no       | g.                                   |
| `protein_tracked`   | number | no       | g.                                   |
| `macro_goals_in_grams` | number | no    | `1` when the day's macro goals were set in grams, `0` for the percentage split. `true` / `false` are read too. Empty or missing, as in older exports, means the split. |

## Opening a file from another app (Android)

OpenNutriTracker is offered under "Open with" for `.zip` and `.json` files. It
shows the import dialog for that file, and nothing is imported before you
confirm. A `.zip` is treated as an export bundle; a `.json` is a
[meals](../lib/core/utils/json_meal_importer.dart) or
[recipes](../lib/core/utils/json_recipe_importer.dart) file, and you choose which.

Android goes by the type the other app reports, so the app is offered for every
zip and JSON file, not only for its own. When an app reports a generic type
(`application/octet-stream` or `text/plain`), OpenNutriTracker is offered only
if the file's address ends in `.zip` or `.json`, which many download lists do not
include.

OpenNutriTracker is also offered under "Share" for text and `.json` files. Shared
text has to be the JSON itself, without words around it, and gets the same dialog;
anything else is refused.

Files up to 100 MB can be opened this way (10 MB for `.json`), and a `.zip` may
unpack to at most 200 MB. Larger ones can still be imported from Settings.

## Round-trip guarantee

Intakes and activities round-trip cleanly through
`lib/core/utils/csv_data_exporter.dart` — exporting a list of DBOs and parsing
the resulting CSV yields structurally equal DBOs (modulo
empty-string-vs-null normalisation on nullable fields). The one exception is a
food's `localImagePath`: the CSV bundle has no photos to point to. The unit tests
`test/unit_test/csv_data_exporter_test.dart` and
`test/unit_test/csv_food_source_round_trip_test.dart` pin this behaviour.

**Tracked days do not round-trip.** `trackedDayColumns` carries ten columns
while `TrackedDayDBO` has twenty-one fields: the ten per-nutrient goals — fibre,
saturated fat, sugars, sodium, calcium, iron, potassium, magnesium, vitamin B12
and vitamin D — and `weightGoal` have no column and are lost on a CSV export.
The JSON bundle keeps them. Use JSON if you intend to restore from the bundle
rather than read it in a spreadsheet. A CSV import over a day the device already
has keeps that day's `weightGoal`.

**CSV import works.** `ImportDataUsecase.importDataCsv` reads `user_intake.csv`,
`user_activity.csv` and `user_tracked_day.csv`, and Settings → Import uses the
same format toggle as the export. External tooling can therefore write either
shape — subject to the tracked-day loss above.

## Syncthing-friendly notes

The export is deliberately plain UTF-8 inside a normal zip — no binary
encoding, no app-specific framing — so it is safe to leave a copy in a
Syncthing folder and let the same bundle move between devices. The JSON
files re-import losslessly; the CSV files are stable across versions
(columns can be added at the end, never reordered or removed without a
schema bump).
