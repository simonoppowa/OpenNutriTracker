# Active energy instead of the activity level

Issue [#1756](https://github.com/simonoppowa/OpenNutriTracker/issues/1756),
step 2. iOS only: Google refused this app's further health permissions
([#1123](https://github.com/simonoppowa/OpenNutriTracker/issues/1123)).

**Status:** built, off by default, per profile. The switch is under Settings →
Health sync on iOS. [Before a release](#before-a-release-with-the-switch) lists
what has to happen outside this repository first.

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

The goal is then the one by activity level, logged activities included, and
`ActiveEnergyGoal.fallback` holds the reason for the screen to show.

| Case | Reason |
| --- | --- |
| Android, desktop | `unavailable` |
| Permission refused, or taken away later | `noData` |
| No watch and nothing recorded for a week | `noData` |
| HealthKit answers with an error or not within 30 seconds, and no value was read earlier that day | `readFailed` |
| Negative, not finite, or above 10,000 kcal | `implausible` |

After a failed read, a value read earlier the same day stays in use: an error
says nothing about it, and the goal would jump.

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

## How it is connected

- **One rule** says whether active energy decides a day's goal:
  `ConfigEntity.activeEnergyFor`. The switch is on, the day is the current
  logical day, and no fixed goal or weekday target applies to it. The
  goal (`GetKcalGoalUsecase`), the page that explains it and the marker below
  all ask there.
- **The setting and the last value read** are in `ConfigDBO`, per profile. The
  value is kept with its day and the "Day starts at" it was read for, and is not
  used for any other. Neither is in a backup: the permission belongs to the
  device.
- **Reading:** `RefreshActiveEnergyUsecase`, each time Home has loaded. That is
  at the start, on a resume, after a profile switch, on a new day and after a
  change. Apple Health is asked outside the tracked-day lock, and the answer is
  dropped if the profile, the day, "Day starts at", the switch or the user's own
  goal changed meanwhile.
- **Until the first read of a day** the goal is the one by activity level.
- **The marker** `TrackedDayDBO.goalFromActiveEnergy` is set on a day's row
  together with its goal. Adding, changing or deleting an activity leaves the
  goals of a marked row alone, and so does moving "Day starts at". It is part of
  the backup ([format](export-format.md#user_tracked_dayjson)); rows from older
  backups have none and keep moving with their activities.
- **Past days** keep the goal of the last time the app was open that day. They
  are not read again. A past day that gets its first entry later goes by the
  activity level.
- **Switching off** gives today the goal by activity level again and deletes the
  stored value.
- **Nothing is sent.** The daily totals a user can send to their own server
  leave such a goal out ([format](daily-totals-format.md)). A backup file the
  user makes holds the day's goal, but not the active energy.

## Before a release with the switch

`NSHealthShareUsageDescription` and the README name active energy already.

1. **Privacy policy** (hosted, all languages). The copies in
   `docs/privacy-policy/` are snapshots of it and follow by themselves. Proposed
   text for the section on health data, after the list of what is read:

   > On iOS, this Application can also set your daily calorie goal from your
   > active energy. This is off until you switch it on in Settings → Health
   > sync, and only then does iOS ask for access. When enabled, this Application
   > reads the active energy Apple Health holds for the current day and, to tell
   > a quiet morning from missing access, for the seven days before it. It is
   > used only to calculate your calorie goal. It stays on your device.

   > Unter iOS kann diese Anwendung außerdem Ihr tägliches Kalorienziel aus
   > Ihrer Aktivitätsenergie bestimmen. Die Funktion ist deaktiviert, bis Sie
   > sie unter Einstellungen → Gesundheitsdaten-Sync einschalten; erst dann
   > fragt iOS nach dem Zugriff. Wenn sie aktiviert ist, liest diese Anwendung
   > die Aktivitätsenergie, die Apple Health für den aktuellen Tag enthält, und
   > für die sieben Tage davor, um einen ruhigen Morgen von fehlendem Zugriff zu
   > unterscheiden. Sie wird nur verwendet, um Ihr Kalorienziel zu berechnen,
   > und bleibt auf Ihrem Gerät.

2. **App Store Connect**: check the app's privacy details and mention the new
   type in the review notes. The value does not leave the device.
3. **A real iPhone with a real Apple Watch**, see above.
