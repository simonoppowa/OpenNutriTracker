import 'dart:convert';
import 'dart:math';

import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/features/trends/presentation/trends_calc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The streak on one day. [counted] says whether that day itself is on
/// track, so the widget never presents an open day as done.
typedef StreakWidgetDay = ({int streak, bool counted});

/// The calorie streak for the Android streak widget (#533).
///
/// The rules stay where Trends has them: [StreakHistory] counts the run and
/// [TrackedDayEntity.isOnTrack] rates a day. The provider
/// (`StreakWidgetProvider.kt`) knows neither, so [days] holds their answer
/// for the snapshot's day and, while nothing more is logged, for the two
/// days after it. Food is only logged in the app, and opening the app
/// rewrites this. Food logged ahead for a day is left out on that day on
/// purpose: it would make a day that has just started look done. Without food
/// logged ahead, no later day can differ from the last one: a streak needs the
/// day itself or the day before.
///
/// With rest days on, there is one more day for each that can be saved, and
/// food logged ahead decides about its day once that day is over. Without it,
/// a day with food would use a rest day here and not on Trends.
class StreakWidgetSnapshot {
  static const storageKey = 'ont_streak_snapshot';

  /// The texts that depend only on the language. A wipe keeps them, so the
  /// placeholder it leads to stays translated.
  static const labelsStorageKey = 'ont_streak_labels';

  /// The fully qualified class name, for the reason given at
  /// [CalorieWidgetSnapshot.androidWidgetQualifiedName].
  static const androidWidgetQualifiedName =
      'com.opennutritracker.ont.opennutritracker.StreakWidgetProvider';

  /// How many days ahead food logged ahead is looked at with rest days on.
  /// Food planned later than that is left out: if the app stays closed until
  /// then, the widget can differ from Trends until it is opened.
  static const _plannedDays = 14;

  /// The last day whose tracked days [StreakWidgetSnapshot.fromTrackedDays]
  /// needs.
  static DateTime lastDayNeeded(
    DateTime logicalDay, {
    required bool restDays,
  }) => DateTime(
    logicalDay.year,
    logicalDay.month,
    logicalDay.day + (restDays ? _plannedDays : 0),
  );

  final String dayId;
  final int offsetMinutes;
  final List<StreakWidgetDay> days;

  /// True while the user hides calories, carbs and fat (#1312). The streak
  /// counts days on the calorie goal, so none is stored then.
  final bool hidden;

  const StreakWidgetSnapshot({
    required this.dayId,
    required this.offsetMinutes,
    required this.days,
  }) : hidden = false;

  const StreakWidgetSnapshot.hidden()
    : dayId = '',
      offsetMinutes = 0,
      days = const [],
      hidden = true;

  /// [logicalDay] is the day the load started on, not the one it finishes
  /// in. [restDays] is the profile's setting.
  factory StreakWidgetSnapshot.fromTrackedDays(
    Iterable<TrackedDayEntity> trackedDays, {
    required DateTime logicalDay,
    required int offsetMinutes,
    required bool restDays,
  }) {
    final end = lastDayNeeded(logicalDay, restDays: restDays);
    final days = [
      for (final d in trackedDays)
        if (CalendarDayCalc.daysBetween(d.day, end) >= 0) d,
    ];
    final history = StreakHistory(days, restDays: restDays);
    StreakWidgetDay on(int daysAhead) {
      final day = DateTime(
        logicalDay.year,
        logicalDay.month,
        logicalDay.day + daysAhead,
      );
      return (
        streak: history.on(day, asOpen: daysAhead > 0).current,
        counted: daysAhead == 0 && history.isOnTrack(day),
      );
    }

    // A streak can go on from the last day logged ahead.
    final lastLogged = days
        .where((d) => d.isOnTrack)
        .map((d) => CalendarDayCalc.daysBetween(logicalDay, d.day))
        .fold(0, max);
    final daysHeld = lastLogged + 3 + (restDays ? maxSavedRestDays : 0);

    return StreakWidgetSnapshot(
      dayId: CalorieWidgetSnapshot.formatDayId(logicalDay),
      offsetMinutes: CalorieWidgetSnapshot.sanitiseOffsetMinutes(offsetMinutes),
      days: [for (var i = 0; i < daysHeld; i++) on(i)],
    );
  }

  /// Reads what [encode] wrote. Null for anything else.
  static StreakWidgetSnapshot? decode(String? value) {
    if (value == null) return null;
    final Object? json;
    try {
      json = jsonDecode(value);
    } on FormatException {
      return null;
    }
    if (json case {
      'day': final String day,
      'offsetMinutes': final int offsetMinutes,
      'days': [_, ...] && final List<Object?> stored,
    }) {
      final days = [
        for (final entry in stored)
          if (entry case {
            'streak': final int streak,
            'counted': final bool counted,
          })
            (streak: streak, counted: counted),
      ];
      if (days.length != stored.length) return null;
      return StreakWidgetSnapshot(
        dayId: day,
        offsetMinutes: offsetMinutes,
        days: days,
      );
    }
    return null;
  }

  /// The value under [storageKey]. One value is one platform write, so the
  /// provider never reads a number beside another number's texts.
  String encode(S s) => jsonEncode({
    'day': dayId,
    'offsetMinutes': offsetMinutes,
    'days': [
      for (final day in days)
        {
          'streak': day.streak,
          'counted': day.counted,
          'hint': day.counted ? '' : s.trendsStreakTodayOpenLabel,
          'accessibility': [
            s.streakWidgetAccessibilityLabel(day.streak),
            if (!day.counted) s.trendsStreakTodayOpenLabel,
          ].join(', '),
        },
    ],
  });

  /// With [hidden] the placeholder says why it is one. The flag is stored
  /// too, so a later language change still knows it.
  static String encodeLabels(S s, {bool hidden = false}) => jsonEncode({
    'title': s.trendsDayStreakLabel,
    'openApp': hidden ? s.calorieWidgetHiddenHint : s.calorieWidgetOpenAppHint,
    if (hidden) 'hidden': true,
  });

  /// Whether [value], which [encodeLabels] wrote, was written while hidden.
  static bool labelsAreHidden(String? value) {
    if (value == null) return false;
    try {
      return switch (jsonDecode(value)) {
        {'hidden': true} => true,
        _ => false,
      };
    } on FormatException {
      return false;
    }
  }
}
