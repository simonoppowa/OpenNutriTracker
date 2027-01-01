import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

// The Week view averages the selected day and the six calendar days before
// it. Stepping back 24 hours at a time skipped the day the clocks go forward
// and counted an eighth day in its place.
//
// Those are the days of the Diary, so an entry logged before the configured
// day start counts on the day before its calendar date.
//
// The zone comes from `TZ`, so the clock-change tests skip in UTC;
// `just test_dst` runs them under Europe/Berlin and Africa/Cairo.

class _FakeRecipeRepository extends Fake implements RecipeRepository {}

/// The first day of 2026 that lasts [hours] in the process zone.
DateTime? _dayLasting(int hours) => [
  for (var i = 1; i <= 365; i++) DateTime(2026, 1, i),
].where((day) => _day(day, 1).difference(day).inHours == hours).firstOrNull;

final DateTime? _springForward = _dayLasting(23);
final DateTime? _fallBack = _dayLasting(25);

String? _skipUnless(DateTime? change, String what) => change == null
    ? 'no $what in 2026 in zone ${DateTime.now().timeZoneName}; '
          'run `just test_dst` (TZ=Europe/Berlin, TZ=Africa/Cairo)'
    : null;

DateTime _day(DateTime day, int offset) =>
    DateTime(day.year, day.month, day.day + offset);

void main() {
  late Box<IntakeDBO> intakes;
  var boxTag = 0;

  setUp(() async {
    registerHiveAdaptersOnce();
    intakes = await Hive.openBox<IntakeDBO>(
      'nutrient_week_${boxTag++}',
      bytes: Uint8List(0),
    );
    locator.registerSingleton<GetIntakeUsecase>(
      GetIntakeUsecase(
        IntakeRepository(
          IntakeDataSource(FakeHiveDBProvider(intakeBox: intakes)),
        ),
        _FakeRecipeRepository(),
        HiddenRecentDataSource(FakeHiveDBProvider()),
      ),
    );
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
    await Hive.close();
  });

  /// Stores [hours]:[minutes] as the day start the user set.
  Future<void> setDayStart(int hours, int minutes) async {
    final box = await Hive.openBox<ConfigDBO>(
      'nutrient_week_config_${boxTag++}',
      bytes: Uint8List(0),
    );
    final source = ConfigDataSource(
      FakeHiveDBProvider(configBox: box, appConfigBox: box),
    );
    await source.initializeConfig();
    await source.setConfigDayStartOffset(hours, minutes);
    locator.registerSingleton<GetConfigUsecase>(
      GetConfigUsecase(ConfigRepository(source)),
    );
  }

  /// The calendar dates whose entry the Week view counts with [selected] open
  /// in the diary, or with no day passed in when [passSelected] is false.
  ///
  /// Each day from eight before [selected] to two after it has one entry at
  /// [at], with 7 g of fibre on the first day and twice the previous day's on
  /// each later one. The shown average is a seventh of the sum, so its bits
  /// name the days that went into it.
  Future<List<String>> countedDays(
    WidgetTester tester,
    DateTime selected, {
    TimeOfDay at = const TimeOfDay(hour: 12, minute: 0),
    bool passSelected = true,
  }) async {
    final days = [for (var i = -8; i <= 2; i++) _day(selected, i)];
    await intakes.clear();
    for (final (i, day) in days.indexed) {
      final loggedAt = DateTime(
        day.year,
        day.month,
        day.day,
        at.hour,
        at.minute,
        30,
      );
      final type = IntakeTypeEntity.values[i % 4];
      await intakes.put(
        '$i',
        IntakeDBO.fromIntakeEntity(
          _entry('$i', loggedAt, type, 7.0 * (1 << i)),
        ),
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: DailyNutrientPanel(
              key: ValueKey(selected),
              intakes: const [],
              // The calendar hands the diary a UTC midnight.
              selectedDay: passSelected
                  ? DateTime.utc(selected.year, selected.month, selected.day)
                  : null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final s = S.of(tester.element(find.byType(DailyNutrientPanel)));
    await tester.tap(find.text(s.diaryNutrientPanelTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.nutrientPanelWeekLabel));
    await tester.pumpAndSettle();

    // Only fibre has a 30 g reference.
    final fibre = tester.widget<Text>(find.textContaining(' / 30g')).data!;
    final bits = double.parse(fibre.split(' / ').first).toInt();
    return [
      for (final (i, day) in days.indexed)
        if (bits & (1 << i) != 0) day.toParsedDay(),
    ];
  }

  List<String> weekEnding(DateTime day) => [
    for (var i = -6; i <= 0; i++) _day(day, i).toParsedDay(),
  ];

  /// Opens the day of the [change] and each of the eight days after it: the
  /// change enters the window on the first and has left it on the last two.
  ///
  /// With [beforeDayStart] the entries are at 03:30 and the day starts at
  /// 04:00, so the week's entries are those of the dates one day later.
  Future<void> expectWholeWeeksAfter(
    WidgetTester tester,
    DateTime change, {
    bool beforeDayStart = false,
  }) async {
    if (beforeDayStart) await setDayStart(4, 0);
    for (var i = 0; i <= 8; i++) {
      final selected = _day(change, i);
      expect(
        await countedDays(
          tester,
          selected,
          at: beforeDayStart
              ? const TimeOfDay(hour: 3, minute: 30)
              : const TimeOfDay(hour: 12, minute: 0),
        ),
        weekEnding(beforeDayStart ? _day(selected, 1) : selected),
        reason: 'week ending ${selected.toParsedDay()}',
      );
    }
  }

  testWidgets('a week without a clock change counts its seven days', (
    tester,
  ) async {
    final selected = DateTime(2026, 6, 15);
    expect(await countedDays(tester, selected), weekEnding(selected));
  });

  group('with a day start of 04:00', () {
    final selected = DateTime(2026, 6, 15);

    setUp(() => setDayStart(4, 0));

    testWidgets('an entry at 02:00 counts on the day before', (tester) async {
      // The one on the first day of the week belongs to the day before the
      // week, the one on the day after the last to the last.
      expect(
        await countedDays(
          tester,
          selected,
          at: const TimeOfDay(hour: 2, minute: 0),
        ),
        weekEnding(_day(selected, 1)),
      );
    });

    testWidgets('an entry after 04:00 counts on its own date', (tester) async {
      expect(
        await countedDays(
          tester,
          selected,
          at: const TimeOfDay(hour: 4, minute: 0),
        ),
        weekEnding(selected),
      );
    });

    testWidgets('after midnight, today is still the day before', (
      tester,
    ) async {
      DayBoundaryCalc.clock = () => DateTime(2026, 6, 16, 2, 30);
      expect(
        await countedDays(tester, selected, passSelected: false),
        weekEnding(selected),
      );
    });
  });

  // The setting takes 00:00 to 23:59, so an evening start is the latest one
  // and there is no negative one.
  for (final (hours, minutes) in const [(0, 45), (4, 30), (20, 15), (23, 59)]) {
    testWidgets('a day start of $hours:$minutes counts to the minute', (
      tester,
    ) async {
      await setDayStart(hours, minutes);
      final selected = DateTime(2026, 6, 15);
      expect(
        await countedDays(
          tester,
          selected,
          at: TimeOfDay(hour: hours, minute: minutes - 1),
        ),
        weekEnding(_day(selected, 1)),
        reason: 'one minute before the day start',
      );
      expect(
        await countedDays(
          tester,
          _day(selected, 1),
          at: TimeOfDay(hour: hours, minute: minutes),
        ),
        weekEnding(_day(selected, 1)),
        reason: 'at the day start',
      );
    });
  }

  group('after the clocks go forward', () {
    testWidgets('every calendar day is counted once', (tester) async {
      await expectWholeWeeksAfter(tester, _springForward!);
    });

    testWidgets('and so is every entry before the day start', (tester) async {
      await expectWholeWeeksAfter(
        tester,
        _springForward!,
        beforeDayStart: true,
      );
    });
  }, skip: _skipUnless(_springForward, 'spring-forward'));

  group('after the clocks go back', () {
    testWidgets('every calendar day is counted once', (tester) async {
      await expectWholeWeeksAfter(tester, _fallBack!);
    });

    testWidgets('and so is every entry before the day start', (tester) async {
      await expectWholeWeeksAfter(tester, _fallBack!, beforeDayStart: true);
    });
  }, skip: _skipUnless(_fallBack, 'fall-back'));
}

IntakeEntity _entry(
  String id,
  DateTime dateTime,
  IntakeTypeEntity type,
  double fibre,
) => IntakeEntity(
  id: id,
  unit: 'g',
  amount: 100,
  type: type,
  dateTime: dateTime,
  meal: MealEntity(
    code: null,
    name: 'Oats',
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: 100,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 200,
      carbohydrates100: 40,
      fat100: 2,
      proteins100: 6,
      sugars100: null,
      saturatedFat100: null,
      fiber100: fibre,
    ),
    source: MealSourceEntity.custom,
  ),
);
