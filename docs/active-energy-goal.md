# Active energy instead of the activity level

Issue [#1756](https://github.com/simonoppowa/OpenNutriTracker/issues/1756),
step 2. iOS only: Google refused this app's further health permissions
([#1123](https://github.com/simonoppowa/OpenNutriTracker/issues/1123)).

**Status:** the calculation and the read from Apple Health exist and are
tested. Nothing in the app calls them yet: no switch, no permission request, no
changed goal. [What is left](#what-is-left-to-connect) says why and what to do.

## The calculation

Today, `CalorieGoalCalc.getTotalKcalGoal`:

```
IOM 2005 daily total for the activity level + weight goal + manual adjustment + logged activities
```

With active energy, `ActiveEnergyGoalCalc.getGoal`:

```
resting energy + active energy so far + weight goal + manual adjustment
```

- **The whole IOM total is replaced, not a part of it.** The IOM equation has no
  separate resting part, and its lowest level already holds everyday movement.
- **Resting energy is calculated** (Mifflin-St Jeor 1990) for the full day.
  Apple's own resting energy would be another permission, and it is also only
  complete at the end of the day.
- **Logged activities are not added**, imported or typed in. A workout is part
  of the active energy already. The app cannot tell whether a typed-in activity
  is too, so it is left out; someone whose watch missed it can add it in Apple
  Health.

### Example

Man, 30 years, 180 cm, 80 kg, low active, wants to lose weight (−500 kcal). He
runs in the afternoon (300 kcal, already part of the 650).

| Time | Active energy | With active energy | Today's goal |
| --- | --- | --- | --- |
| 08:00 | 40 | 1780 + 40 − 500 = 1320, held at **1500** | 2359 |
| 14:00 | 350 | 1780 + 350 − 500 = **1630** | 2359 |
| 22:00 | 650 | 1780 + 650 − 500 = **1930** | 2659 (with the run) |

**The new goal is lower for most people.** Sedentary gives him 2114 today
without any workout, still more than 1930 with a run. Two reasons:

1. IOM's lowest level is already about 1.47 times his resting energy.
2. Resting plus active energy leaves out the energy digestion takes, commonly
   put at about 10 % of the day. Dividing by 0.9 would add 270 kcal here. It is
   left out because it raises the goal on an assumption nobody measured.

## During the day

The goal starts low and grows with the movement. It does not go below the
recommended daily minimum (1500 / 1200 kcal) because the day is young or quiet.
Without that, the example would show 1320 kcal and the low-calorie warning every
morning.

The exception is someone whose own settings already give less than the minimum
with the activity level. The goal then stops at that lower value, so the warning
still appears.

## When there is no usable value

The goal is then exactly today's, logged activities included, and
`ActiveEnergyGoal.fallback` holds the reason for the screen to show.

| Case | Reason |
| --- | --- |
| Android, desktop | `unavailable` |
| Permission refused, or taken away later | `noData` |
| No watch and nothing recorded for a week | `noData` |
| Never asked, or HealthKit answers with an error | `readFailed` |
| Negative, not finite, or above 10,000 kcal | `implausible` |
| No weight, height, age, gender, activity or goal entered yet | `noBodyData` |

iOS never says that a read was refused; it answers with nothing. A new day has
nothing either, so `HealthActiveEnergyReader` looks at the seven days before it.
If they hold energy, today is 0 so far.

## Which energy belongs to which day

`DayBoundaryCalc.logicalDayWindow` gives the start and end of a day for a "Day
starts at" setting. A day begins at the first moment the clock shows that time
or a later one, and ends where the next begins, so energy is never in two days
or in none. That is the day the Diary lists an entry on, with one exception
below. For "Day starts at" 02:30 in Berlin, on the nights the clocks change:

- **Spring:** 02:30 is skipped, so the day begins at 03:00.
- **Autumn:** 02:30 comes twice, and the day begins the first time. The Diary
  lists the repeated 02:00 to 02:29 on the day before again; their energy stays
  in the day that has begun. One window can't follow the Diary here. Starting
  at the second 02:30 instead would leave "today" with nothing to read for half
  an hour after the first 02:30.

The autumn exception is shorter than the repeated hour, happens one night a
year, and needs a start time inside that hour.

After a flight, the current day is read in the new time zone. Days already
stored are not read again.

## iPhone and Apple Watch

The `health` package (13.3.2) can return the total Apple Health merges itself,
through `getHealthIntervalDataFromTypes`. `getHealthDataFromTypes` returns the
single samples, which count a shared minute twice.

Checked on the iOS 27 simulator with two apps writing the same three samples:

| | Result |
| --- | --- |
| Merged total | 160 kcal |
| The samples added up | 420 kcal (one of them was written twice by one app) |
| One app alone, with one of its samples written twice | 260 kcal: Apple Health only merges different sources |
| A sample that crosses the start or end of the window | only its share counts |
| After "Don't Allow" | the request reports success, the read is empty |

Not checked: a real iPhone with a real Apple Watch.

## What is left to connect

The rest changes code that open PRs change too. Connect it after them.

1. **Goal by day**, after #1790. It adds `getKcalGoal(day:)` where a day's row
   is created. Only the current day may use active energy; a past day without a
   row uses the activity level.
2. **A marker on the day's row**, after #1555, next to its `macroGoalsInGrams`.
   A row does not say what its goal was made from, and adding, editing or
   deleting an activity changes the goal of that day. On a day whose goal came
   from active energy it must not. That covers `TrackedDayDataSource`,
   `tracked_day_reconciler.dart` and the export format.
3. **A setting per profile**, off by default, and the last value read with its
   day, so the goal does not wait for Apple Health. The value is read on start,
   on resume and when Home loads; `RefreshTodayGoalsUsecase` then writes the
   row. Past rows keep the goal of the last time the app was open that day.
4. **The switch**, on the Health sync screen on iOS. It explains that the
   activity level is replaced and that logged activities no longer add to the
   goal, then asks for the permission. "How your calorie goal is calculated"
   shows the new parts or the reason for the fallback.
5. **Other goal settings.** A fixed goal (#1553) or a weekday target (#1790)
   wins, and active energy is not used. With #1773, `getGoal` has to pass the
   chosen equation to both `getTotalKcalGoal` and `getTdee`.

## Before a release with the switch

Not needed as long as nothing calls the reader.

1. **`NSHealthShareUsageDescription`**: add this before the last sentence. It
   fits the text on `develop` and the one in #1825:

   > If you turn it on, your active energy is read to set your daily calorie
   > goal in place of your activity level.

2. **`NSHealthUpdateUsageDescription`**: on `develop` it says the app only reads
   workouts and body fat, which would no longer be true. #1825 replaces that
   text, and its version needs no change.
3. **Privacy policy** (hosted, all languages; copies in `docs/privacy-policy/`):
   add active energy to the Apple Health data that is read, what it is used for,
   and that it stays on the device.
4. **App Store Connect**: check the app's privacy details and mention the new
   type in the review notes. The value does not leave the device.
5. **README**: its permissions paragraph names the health data that is read.
