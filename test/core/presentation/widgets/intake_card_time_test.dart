import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/json_meal_importer.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

const _longName =
    'Wholegrain sourdough bread with sunflower seeds and a very long name';

IntakeEntity _intake(
  DateTime dateTime, {
  String? name = 'Oats',
  double amount = 150,
}) => IntakeEntity(
  id: 'test',
  unit: 'g',
  amount: amount,
  type: IntakeTypeEntity.breakfast,
  dateTime: dateTime,
  meal: MealEntity(
    code: 'meal',
    name: name,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: '100 g',
    nutriments: const MealNutrimentsEntity(
      energyKcal100: 200,
      carbohydrates100: 20,
      fat100: 10,
      proteins100: 5,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
);

Widget _card(
  IntakeEntity intake, {
  bool use24Hour = false,
  Locale locale = const Locale('en'),
  double scale = 1,
  double width = 320,
  DiarySortType? sort,
}) => ChangeNotifierProvider<EnergyUnitProvider>(
  create: (_) => EnergyUnitProvider(),
  child: MaterialApp(
    theme: buildAppTheme(AppPalette.light),
    locale: locale,
    localizationsDelegates: const [
      S.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: S.supportedLocales,
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 640),
          textScaler: TextScaler.linear(scale),
          alwaysUse24HourFormat: use24Hour,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: IntakeCard(
              key: const ValueKey('card'),
              intake: intake,
              firstListElement: false,
              usesImperialUnits: false,
              sortType: sort,
              onShare: () {},
            ),
          ),
        ),
      ),
    ),
  ),
);

/// 10:20 UTC on a phone in Tokyo. CI runs in UTC, where a real UTC time and
/// its local one read the same.
class _UtcSeenInTokyo extends DateTime {
  _UtcSeenInTokyo() : super.utc(2026, 5, 13, 10, 20);

  @override
  DateTime toLocal() => DateTime(2026, 5, 13, 19, 20);
}

/// Every text on the row that reads like a clock time.
final _anyTime = find.textContaining(RegExp(r'\d{1,2}:\d{2}'));

/// `TimeOfDay.format` puts a narrow no-break space before AM and PM.
String _shownTime(WidgetTester tester) =>
    tester.widget<Text>(_anyTime).data!.replaceAll('\u202f', ' ');

void main() {
  tearDown(() => DayBoundaryCalc.clock = DateTime.now);

  group('entries with a time', () {
    testWidgets('a food logged now shows the time', (tester) async {
      DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 14, 5, 9, 12, 345);
      await tester.pumpWidget(_card(_intake(DayBoundaryCalc.clock())));
      await tester.pump();
      expect(_shownTime(tester), '2:05 PM');
      expect(find.text('300 kcal'), findsOneWidget);
    });

    testWidgets('a device on the 24-hour clock shows 14:05', (tester) async {
      await tester.pumpWidget(
        _card(_intake(DateTime(2026, 5, 13, 14, 5)), use24Hour: true),
      );
      await tester.pump();
      expect(_shownTime(tester), '14:05');
    });

    testWidgets('a 24-hour language needs no device switch', (tester) async {
      await tester.pumpWidget(
        _card(
          _intake(DateTime(2026, 5, 13, 14, 5)),
          locale: const Locale('de'),
        ),
      );
      await tester.pump();
      expect(_shownTime(tester), '14:05');
    });

    testWidgets('a snack after midnight keeps its own time under the day '
        'before', (tester) async {
      final snack = DateTime(2026, 5, 14, 1, 30);
      // With "Day starts at" 04:00 the Diary lists it on the 13th.
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          DateTime(2026, 5, 13),
          snack,
          4 * 60,
        ),
        isTrue,
      );
      await tester.pumpWidget(_card(_intake(snack)));
      await tester.pump();
      expect(_shownTime(tester), '1:30 AM');
    });

    testWidgets('a second into the day is a time, not a label', (tester) async {
      await tester.pumpWidget(
        _card(_intake(DateTime(2026, 5, 13, 0, 0, 1)), use24Hour: true),
      );
      await tester.pump();
      expect(_shownTime(tester), '00:00');
    });

    testWidgets('an imported UTC time is shown on this device\'s clock', (
      tester,
    ) async {
      await tester.pumpWidget(_card(_intake(_UtcSeenInTokyo())));
      await tester.pump();
      expect(_shownTime(tester), '7:20 PM');
    });
  });

  group('entries without a time show none', () {
    testWidgets('added to a day in the Diary', (tester) async {
      // The calendar hands out UTC midnights, jumping to today a local one.
      for (final day in [DateTime.utc(2026, 5, 13), DateTime(2026, 5, 13)]) {
        await tester.pumpWidget(_card(_intake(day)));
        await tester.pump();
        expect(_anyTime, findsNothing, reason: '$day');
        expect(find.text('300 kcal'), findsOneWidget);
      }
    });

    testWidgets('imported from JSON without a time', (tester) async {
      String entry(String date) =>
          '{"name": "Oats", "mealType": "breakfast", "amount": 100, '
          '"unit": "g", "kcal": 300, "carbs": 1, "fat": 1, "protein": 1$date}';
      final result = JsonMealImporter.parse(
        '[${entry('')}, ${entry(', "date": "2026-05-13"')}, '
        '${entry(', "date": "2026-05-13T07:45:00"')}]',
      );
      expect(result.errors, isEmpty);
      expect(result.intakes, hasLength(3));
      for (final intake in result.intakes.take(2)) {
        await tester.pumpWidget(_card(intake));
        await tester.pump();
        expect(_anyTime, findsNothing);
      }
      await tester.pumpWidget(_card(result.intakes.last));
      await tester.pump();
      expect(_shownTime(tester), '7:45 AM');
    });

    testWidgets('and still show none after a CSV or JSON restore', (
      tester,
    ) async {
      final entries = [
        DateTime.utc(2026, 5, 13),
        DateTime(2026, 5, 13),
        DateTime(2026, 5, 13, 7, 45, 3),
      ].map((d) => IntakeDBO.fromIntakeEntity(_intake(d))).toList();
      final fromCsv = CsvDataExporter.parseIntakesFromCsv(
        CsvDataExporter.intakesToCsv(entries),
      );
      final fromJson = [
        for (final entry in entries)
          IntakeDBO.fromJson(
            jsonDecode(jsonEncode(entry.toJson())) as Map<String, dynamic>,
          ),
      ];
      for (final dbos in [fromCsv, fromJson]) {
        final restored = dbos.map(IntakeEntity.fromIntakeDBO).toList();
        expect(restored, hasLength(3));
        for (final label in restored.take(2)) {
          await tester.pumpWidget(_card(label));
          await tester.pump();
          expect(_anyTime, findsNothing);
        }
        await tester.pumpWidget(_card(restored.last));
        await tester.pump();
        expect(_shownTime(tester), '7:45 AM');
      }
    });
  });

  group('layout', () {
    // The app's own font: the test font's square letters fit nothing.
    setUpAll(() async {
      final bytes = File('fonts/Nunito.ttf').readAsBytesSync();
      await (FontLoader(
        'Nunito',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    });

    final timed = DateTime(2026, 5, 13, 12, 30);
    final label = DateTime.utc(2026, 5, 13);

    testWidgets('the time makes no row taller, sorted by a macro or not', (
      tester,
    ) async {
      for (final sort in [null, DiarySortType.protein]) {
        await tester.pumpWidget(_card(_intake(label), sort: sort));
        await tester.pump();
        final without = tester.getSize(find.byType(AppCard)).height;
        await tester.pumpWidget(_card(_intake(timed), sort: sort));
        await tester.pump();
        expect(_anyTime, findsOneWidget);
        expect(tester.getSize(find.byType(AppCard)).height, without);
      }
    });

    testWidgets('at a large font the time takes no width from the name', (
      tester,
    ) async {
      // 45 g is 90 kcal, which leaves the name the most room to lose.
      for (final scale in [1.3, 1.6, 2.0]) {
        await tester.pumpWidget(
          _card(_intake(label, amount: 45), scale: scale),
        );
        await tester.pump();
        final without = tester.getSize(find.byType(Expanded)).width;
        await tester.pumpWidget(
          _card(_intake(timed, amount: 45), scale: scale),
        );
        await tester.pump();
        expect(_anyTime, findsOneWidget);
        expect(
          tester.getSize(find.byType(Expanded)).width,
          moreOrLessEquals(without, epsilon: 1),
          reason: '$scale',
        );
      }
    });

    testWidgets('at the normal font the time is not shrunk', (tester) async {
      await tester.pumpWidget(_card(_intake(timed)));
      await tester.pump();
      expect(
        tester.getRect(_anyTime).width,
        moreOrLessEquals(tester.getSize(_anyTime).width, epsilon: 0.01),
      );
    });

    for (final scale in [1.0, 1.6, 2.0, 3.0]) {
      for (final sort in [null, DiarySortType.carbs]) {
        testWidgets('a long name fits a small phone at $scale× text, '
            'sorted by $sort', (tester) async {
          await tester.pumpWidget(
            _card(
              _intake(timed, name: _longName),
              scale: scale,
              sort: sort,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(_shownTime(tester), '12:30 PM');
          // Whole, inside the row, and never cut to a different time.
          final time = tester.getRect(_anyTime);
          final card = tester.getRect(find.byType(AppCard));
          expect(card.contains(time.topLeft), isTrue);
          expect(card.contains(time.bottomRight), isTrue);
        });
      }
    }

    testWidgets('a food without a name still shows its time', (tester) async {
      await tester.pumpWidget(_card(_intake(timed, name: null)));
      await tester.pump();
      expect(find.text('?'), findsOneWidget);
      expect(_shownTime(tester), '12:30 PM');
    });
  });
}
