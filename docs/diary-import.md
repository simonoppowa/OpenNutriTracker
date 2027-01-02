# Importing a diary from MyFitnessPal

Settings → Import from MyFitnessPal reads the nutrition file of a MyFitnessPal
data export and adds its meals to the diary (#1641). Code:
`lib/features/diary_import/`.

> **Not tested with an export of our own.** The format below was put together
> from public sources in December 2026. The test files are written by hand.
> [What a real export must confirm](#what-a-real-export-must-confirm) lists the
> open points.

## The file

MyFitnessPal mails a zip with three CSV files: nutrition, exercise and
progress. The app reads the nutrition file only, from the zip or by itself. It
has one line per meal of a day, not per food.

| Fact | Source |
| ---- | ------ |
| Premium feature; three CSV files in one zip; nutrition is summed up by meal, with timestamps and food notes. | [MyFitnessPal help](https://support.myfitnesspal.com/hc/en-us/articles/360032273352) (names no columns, units or date format) |
| File names `File-Export-<from>-to-<to>.zip` and `Nutrition-Summary-<from>-to-<to>.csv`. | Format notes in [mhudack/autome](https://github.com/mhudack/autome) |
| The 21 columns `Date`, `Meal`, `Time`, `Calories`, `Fat (g)`, `Saturated Fat`, `Polyunsaturated Fat`, `Monounsaturated Fat`, `Trans Fat`, `Cholesterol`, `Sodium (mg)`, `Potassium`, `Carbohydrates (g)`, `Fiber`, `Sugar`, `Protein (g)`, `Vitamin A`, `Vitamin C`, `Calcium`, `Iron`, `Note`. `Time`, `Trans Fat` and `Note` are missing in some files. | Files of 2011 to 2025 that people have published, and the parsers [mtmk/mfp_nut_csv_parser](https://github.com/mtmk/mfp_nut_csv_parser) and [matteo-pacini/metron](https://github.com/matteo-pacini/metron) |
| Dates as `2024-03-04`, times as `9:05 AM`, numbers with a decimal point, UTF-8 with or without a byte order mark, commas between cells. | The same files |
| `Breakfast`, `Lunch`, `Dinner` and `Snacks`, plus names people chose. One meal can have several lines on a day. | The same files |
| A note is repeated on each line of its day, and some files write it without quotes. | Format notes in mhudack/autome, test file of matteo-pacini/metron |
| `Calories` are kcal: they match 4/4/9 kcal per gram of the macros. | Worked out from the published files |
| The fats, fibre and sugar are grams: the parts fit into `Fat (g)` and `Carbohydrates (g)`. Cholesterol and potassium are milligrams. | Worked out from the published files |
| Vitamin A, vitamin C, calcium and iron look like percentages of a daily value. | Worked out from the published files; not stated anywhere official |

## What the app does with it

- **Columns** are found by name. `Date`, `Meal`, `Calories`, `Fat (g)`,
  `Carbohydrates (g)` and `Protein (g)` must be there once. A file with other
  headers is refused, also an older kind that says `Energy` without a unit.
- **Each line becomes a Quick add entry** with the file's own values and the
  original meal name. An empty cell is unknown, a 0 stays 0. Vitamins, calcium,
  iron, times and notes are left out.
- **Lines that are unclear are listed and left out**: a date such as
  `03/04/2024`, a day that does not exist, `1,234`, a negative number, no
  calories, or too few or too many cells. If no date can be read, the file is
  refused. So is one with a quotation mark that is never closed, or with an
  entry inside quotation marks: the end of a note cannot be told there.
- **Meals** go to the extra meal of the same name if the user has one, else
  MyFitnessPal's own names go to the matching usual meal. The user chooses for
  any other name, and can change each choice before importing.
- **Days that have entries are skipped**, so a second import adds nothing.
  Entries get an id made from their line. A day that holds only a part of the
  file (an import was stopped, or an entry was deleted) is filled up only if
  the user switches that on.
- **Past days get no goal.** The file does not say what the goal was, and
  today's goal would rate old days wrongly. Such a day is stored with
  `calorieGoal` 0, shows what was eaten and is not rated against a calorie or
  macro goal in the Diary or in Trends. A day that has a goal in the app keeps
  it. The nutrient panel compares every day with its reference values, also
  these.
- **Days are written in groups of 60.** If one fails, that group is taken back
  and the import stops. Choosing the file again adds the rest.
- **Limits:** 20 MB, also unpacked, and 100,000 lines.
- Imported meals are not offered under Recent.

Weight and exercise are not imported.

## What a real export must confirm

1. The columns and file names of today's export, and that the zip needs no
   password.
2. What an account in another language writes: headers, meal names, decimal
   marks and dates.
3. What `Calories` holds for an account set to kilojoules. The preview shows
   the average per day and warns if the values look like kilojoules.
4. That vitamin A, vitamin C, calcium and iron are percentages.
5. What a quoted or multi-line note looks like today.
