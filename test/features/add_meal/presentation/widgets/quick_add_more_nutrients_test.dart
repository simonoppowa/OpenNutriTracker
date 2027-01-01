import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/edit_meal/util/extra_nutrient.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/fake_reload_blocs.dart';
import '../../../../helpers/hive_test_setup.dart';
import '../../../../helpers/test_l10n.dart';

// #818: Quick Add takes the custom food form's extra nutrients in a section
// that stays closed until asked for. They are optional totals for the entry.

/// What an entry holds for each nutrient. Written out rather than taken from
/// the app, so a value that lands in the wrong slot shows.
Map<ExtraNutrient, double?> _stored(MealNutrimentsEntity n) => {
  ExtraNutrient.fiber: n.fiber100,
  ExtraNutrient.saturatedFat: n.saturatedFat100,
  ExtraNutrient.sugars: n.sugars100,
  ExtraNutrient.sodium: n.sodium100,
  ExtraNutrient.calcium: n.calcium100,
  ExtraNutrient.iron: n.iron100,
  ExtraNutrient.potassium: n.potassium100,
  ExtraNutrient.magnesium: n.magnesium100,
  ExtraNutrient.vitaminD: n.vitaminD100,
  ExtraNutrient.vitaminB12: n.vitaminB12100,
};

/// The diary panel's day total for each nutrient.
Map<ExtraNutrient, double> _dayTotals(List<IntakeEntity> intakes) {
  final t = NutrientPanelTotals.fromIntakes(intakes);
  return {
    ExtraNutrient.fiber: t.fiberG,
    ExtraNutrient.saturatedFat: t.saturatedFatG,
    ExtraNutrient.sugars: t.sugarG,
    ExtraNutrient.sodium: t.sodiumMg,
    ExtraNutrient.calcium: t.calciumMg,
    ExtraNutrient.iron: t.ironMg,
    ExtraNutrient.potassium: t.potassiumMg,
    ExtraNutrient.magnesium: t.magnesiumMg,
    ExtraNutrient.vitaminD: t.vitaminDMcg,
    ExtraNutrient.vitaminB12: t.vitaminB12Mcg,
  };
}

/// A different value for every nutrient: 1.25, 2.25, …
final _typed = {
  for (final nutrient in ExtraNutrient.values) nutrient: nutrient.index + 1.25,
};

void _expectTotals(Map<ExtraNutrient, double> actual, {double factor = 1}) {
  for (final MapEntry(key: nutrient, :value) in _typed.entries) {
    expect(
      actual[nutrient],
      closeTo(value * factor, 1e-9),
      reason: nutrient.name,
    );
  }
}

/// The entry after a trip through the text of the JSON backup.
IntakeDBO _throughJson(IntakeDBO row) =>
    IntakeDBO.fromJson(jsonDecode(jsonEncode(row)) as Map<String, dynamic>);

Finder _field(String id) => find.descendant(
  of: find.bySemanticsIdentifier(id),
  matching: find.byType(TextField),
);

Finder _extraField(ExtraNutrient nutrient) =>
    _field('quick-add-${nutrient.identifier}');

final _header = find.bySemanticsIdentifier('quick-add-more-nutrients');
final _submitButton = find.bySemanticsIdentifier('quick-add-submit');

Future<void> _openSheet(
  WidgetTester tester, {
  LogTray? tray,
  bool kj = false,
  Size size = const Size(412, 915),
  double textScale = 1,
  Locale? locale,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ChangeNotifierProvider<EnergyUnitProvider>(
      create: (_) => EnergyUnitProvider(usesKilojoules: kj),
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showQuickAddBottomSheet(
                context,
                intakeType: IntakeTypeEntity.lunch,
                day: DateTime(2026, 12, 24),
                logTray: tray,
                addsToListOnly: tray != null,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, Finder field, String text) async {
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _enterRequired(WidgetTester tester) async {
  await _enter(tester, _field('quick-add-title'), 'Canteen lunch');
  await _enter(tester, _field('quick-add-energy'), '640');
}

Future<void> _toggleSection(WidgetTester tester) async {
  await tester.ensureVisible(_header);
  await tester.pumpAndSettle();
  await tester.tap(_header);
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester) async {
  await tester.ensureVisible(_submitButton);
  await tester.pumpAndSettle();
  await tester.tap(_submitButton);
  await tester.pumpAndSettle();
}

/// Fills the sheet with [typed], adds it to a list and returns the entry as
/// the list would log it.
Future<IntakeEntity> _add(
  WidgetTester tester,
  Map<ExtraNutrient, String> typed, {
  bool kj = false,
  bool closeSection = false,
  String? weight,
}) async {
  final tray = LogTray();
  addTearDown(tray.dispose);
  await _openSheet(tester, tray: tray, kj: kj);
  await _enterRequired(tester);
  if (weight != null) await _enter(tester, _field('quick-add-weight'), weight);
  await _toggleSection(tester);
  for (final MapEntry(key: nutrient, value: text) in typed.entries) {
    await _enter(tester, _extraField(nutrient), text);
  }
  if (closeSection) await _toggleSection(tester);
  await _submit(tester);
  final item = tray.items.single;
  return IntakeEntity(
    id: 'entry',
    unit: item.unit,
    amount: item.amount,
    type: IntakeTypeEntity.lunch,
    meal: item.meal,
    dateTime: DateTime(2026, 12, 24),
  );
}

class _NoTotals extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => null;
}

void main() {
  group('the section', () {
    testWidgets('asks before a value typed in it is dropped, also closed', (
      tester,
    ) async {
      await _openSheet(tester);
      await _toggleSection(tester);
      await _enter(tester, _extraField(ExtraNutrient.vitaminB12), '2');
      await _toggleSection(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);
      expect(find.byType(QuickAddBottomSheet), findsOneWidget);
    });

    testWidgets('starts closed, and an entry without it knows no nutrient', (
      tester,
    ) async {
      final tray = LogTray();
      addTearDown(tray.dispose);
      await _openSheet(tester, tray: tray);

      expect(_header, findsOneWidget);
      expect(_field('quick-add-protein'), findsOneWidget);
      for (final nutrient in ExtraNutrient.values) {
        expect(_extraField(nutrient), findsNothing);
      }

      await _enterRequired(tester);
      await _submit(tester);
      final nutriments = tray.items.single.meal.nutriments;
      expect(_stored(nutriments).values, everyElement(isNull));
      expect(nutriments.energyKcal100, 640);
    });

    testWidgets('its header is one labelled control, open and closed', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _openSheet(tester);

      for (final open in [false, true]) {
        if (open) await _toggleSection(tester);
        final control = find.semantics.byPredicate(
          (node) =>
              node.label == l10nEn.quickAddMoreNutrientsLabel &&
              node.getSemanticsData().hasAction(SemanticsAction.tap),
        );
        expect(control, findsOne, reason: 'open: $open');
        // Tight around the header, so a tap in its middle never hits a field.
        expect(tester.getSize(_header).height, inInclusiveRange(48, 64));
      }
      handle.dispose();
    });

    for (final (locale, labels) in [
      (
        const Locale('en'),
        [
          'Fiber (g)',
          'Saturated fat (g)',
          'Sugar (g)',
          'Sodium (mg)',
          'Calcium (mg)',
          'Iron (mg)',
          'Potassium (mg)',
          'Magnesium (mg)',
          'Vitamin D (µg)',
          'Vitamin B12 (µg)',
        ],
      ),
      // Grams read as in the carbs, fat and protein labels above them.
      (const Locale('uk'), ['Клітковина (г)']),
    ]) {
      testWidgets('offers the food form\'s nutrients in its order, labelled '
          'like the fields above ($locale)', (tester) async {
        await _openSheet(tester, locale: locale);
        await _toggleSection(tester);

        final shown = tester
            .widgetList<TextField>(
              find.descendant(
                of: find.byWidgetPredicate(
                  (widget) =>
                      widget is Semantics &&
                      ExtraNutrient.values.any(
                        (nutrient) =>
                            widget.properties.identifier ==
                            'quick-add-${nutrient.identifier}',
                      ),
                ),
                matching: find.byType(TextField),
              ),
            )
            .map((field) => field.decoration!.labelText)
            .toList();
        expect(shown, hasLength(ExtraNutrient.values.length));
        expect(shown.take(labels.length), labels);
      });
    }

    testWidgets('closed again, keeps and saves what was typed', (tester) async {
      final intake = await _add(tester, {
        ExtraNutrient.sugars: '12',
      }, closeSection: true);
      expect(intake.meal.nutriments.sugars100, 12);
    });

    testWidgets('closed and opened again, still shows what was typed', (
      tester,
    ) async {
      await _openSheet(tester);
      await _toggleSection(tester);
      await _enter(tester, _extraField(ExtraNutrient.sodium), '800');
      await _toggleSection(tester);
      expect(_extraField(ExtraNutrient.sodium), findsNothing);
      await _toggleSection(tester);
      expect(find.text('800'), findsOneWidget);
    });
  });

  group('what is typed', () {
    testWidgets('empty stays unknown and 0 stays 0, also in the backup', (
      tester,
    ) async {
      final intake = await _add(tester, {
        ExtraNutrient.sugars: '0',
        ExtraNutrient.fiber: '  ',
      });
      final row = IntakeDBO.fromIntakeEntity(intake);
      final csv = CsvDataExporter.intakesToCsv([row]);
      for (final restored in [
        intake.meal.nutriments,
        IntakeEntity.fromIntakeDBO(_throughJson(row)).meal.nutriments,
        IntakeEntity.fromIntakeDBO(
          CsvDataExporter.parseIntakesFromCsv(csv).single,
        ).meal.nutriments,
      ]) {
        expect(_stored(restored), {
          for (final nutrient in ExtraNutrient.values)
            nutrient: nutrient == ExtraNutrient.sugars ? 0.0 : null,
        });
      }
    });

    for (final (text, stored) in [
      ('2,5', 2.5),
      ('2.5', 2.5),
      (' 3 ', 3.0),
      ('999999', 999999.0),
      ('-5', null),
      ('abc', null),
      ('.', null),
      ('NaN', null),
      ('Infinity', null),
      ('1e999', null),
    ]) {
      testWidgets('"$text" is stored as $stored', (tester) async {
        final intake = await _add(tester, {ExtraNutrient.iron: text});
        expect(intake.meal.nutriments.iron100, stored);
      });
    }

    testWidgets('sugar above carbs and saturated fat above fat are taken, as '
        'in the food form', (tester) async {
      final tray = LogTray();
      addTearDown(tray.dispose);
      await _openSheet(tester, tray: tray);
      await _enterRequired(tester);
      await _enter(tester, _field('quick-add-carbs'), '10');
      await _enter(tester, _field('quick-add-fat'), '5');
      await _toggleSection(tester);
      await _enter(tester, _extraField(ExtraNutrient.sugars), '20');
      await _enter(tester, _extraField(ExtraNutrient.saturatedFat), '8');
      await _submit(tester);

      final nutriments = tray.items.single.meal.nutriments;
      expect(nutriments.carbohydrates100, 10);
      expect(nutriments.sugars100, 20);
      expect(nutriments.fat100, 5);
      expect(nutriments.saturatedFat100, 8);
    });

    testWidgets('kJ converts the energy and leaves the nutrients alone', (
      tester,
    ) async {
      final intake = await _add(tester, {
        ExtraNutrient.sodium: '800',
      }, kj: true);
      expect(intake.totalKcal, closeTo(640 / 4.184, 0.01));
      expect(intake.meal.nutriments.sodium100, 800);
    });
  });

  group('the totals', () {
    testWidgets('typed with a weight are totals for that weight (#705)', (
      tester,
    ) async {
      final intake = await _add(tester, {
        for (final MapEntry(key: nutrient, :value) in _typed.entries)
          nutrient: '$value',
      }, weight: '250');
      expect(intake.amount, 250);
      expect(intake.hasFixedTotals, isFalse);

      // Stored per 100 g of the real 250 g, so the entry adds up to what
      // was typed, and half the weight to half of it.
      final stored = _stored(intake.meal.nutriments);
      for (final MapEntry(key: nutrient, :value) in _typed.entries) {
        expect(stored[nutrient], closeTo(value * 100 / 250, 1e-9));
      }
      _expectTotals(_dayTotals([intake]));
      _expectTotals(
        _dayTotals([
          IntakeEntity(
            id: intake.id,
            unit: intake.unit,
            amount: 125,
            type: intake.type,
            meal: intake.meal,
            dateTime: intake.dateTime,
          ),
        ]),
        factor: 0.5,
      );
    });

    testWidgets('reach the day unchanged through the box and the backup, and '
        'follow a changed amount', (tester) async {
      final intake = await _add(tester, {
        for (final MapEntry(key: nutrient, :value) in _typed.entries)
          nutrient: '$value',
      });
      expect(_stored(intake.meal.nutriments), _typed);
      _expectTotals(_dayTotals([intake]));

      await tester.runAsync(() async {
        registerHiveAdaptersOnce();
        final dir = await Directory.systemTemp.createTemp('quick_add_818_');
        Hive.init(dir.path);
        try {
          await (await Hive.openBox<IntakeDBO>(
            'intake',
          )).add(IntakeDBO.fromIntakeEntity(intake));
          await Hive.close();
          final box = await Hive.openBox<IntakeDBO>('intake');
          final source = IntakeDataSource(FakeHiveDBProvider(intakeBox: box));

          List<IntakeEntity> day(Iterable<IntakeDBO> rows) =>
              rows.map(IntakeEntity.fromIntakeDBO).toList();
          _expectTotals(_dayTotals(day(box.values)));
          final row = box.values.single;
          _expectTotals(_dayTotals(day([_throughJson(row)])));
          _expectTotals(
            _dayTotals(
              day(
                CsvDataExporter.parseIntakesFromCsv(
                  CsvDataExporter.intakesToCsv([row]),
                ),
              ),
            ),
          );

          await source.updateIntake('entry', {'amount': 50.0});
          _expectTotals(_dayTotals(day(box.values)), factor: 0.5);
        } finally {
          await Hive.close();
          await dir.delete(recursive: true);
        }
      });
    });

    testWidgets('are the same when the entry is logged again', (tester) async {
      final tray = LogTray();
      addTearDown(tray.dispose);
      await _openSheet(tester, tray: tray);
      await _enterRequired(tester);
      for (final macro in ['carbs', 'fat', 'protein']) {
        await _enter(tester, _field('quick-add-$macro'), '10');
      }
      await _toggleSection(tester);
      for (final MapEntry(key: nutrient, :value) in _typed.entries) {
        await _enter(tester, _extraField(nutrient), '$value');
      }
      await _submit(tester);

      // The + on its row under Recently.
      final again = defaultLogTrayItem(
        tester.element(find.text('open')),
        tray.items.single.meal,
        usesImperialUnits: false,
        defaultToRawFoodUnits: false,
      )!;
      _expectTotals(
        _dayTotals([
          IntakeEntity(
            id: 'again',
            unit: again.unit,
            amount: again.amount,
            type: IntakeTypeEntity.dinner,
            meal: again.meal,
            dateTime: DateTime(2026, 12, 25),
          ),
        ]),
      );
    });

    testWidgets('of an entry stored before the nutrients existed are unknown', (
      tester,
    ) async {
      final row = IntakeDBO.fromIntakeEntity(
        await _add(tester, {ExtraNutrient.sugars: '5'}),
      );
      final json = jsonDecode(jsonEncode(row)) as Map<String, dynamic>;
      ((json['meal'] as Map)['nutriments'] as Map).removeWhere(
        (key, _) => key != 'energyKcal100',
      );

      final old = IntakeEntity.fromIntakeDBO(IntakeDBO.fromJson(json));
      expect(old.totalKcal, 640);
      expect(_stored(old.meal.nutriments).values, everyElement(isNull));
      expect(_dayTotals([old]).values, everyElement(0));
    });

    testWidgets('are in the entry when it is logged at once', (tester) async {
      final logged = <IntakeEntity>[];
      locator.registerSingleton<AddIntakeUsecase>(_RecordingAddIntake(logged));
      locator.registerSingleton<AddTrackedDayUsecase>(_FakeAddTrackedDay());
      locator.registerSingleton<GetTrackedDayUsecase>(_NoTotals());
      locator.registerSingleton<HomeBloc>(_FakeHomeBloc());
      ReloadRecorder().register();
      addTearDown(locator.reset);

      await _openSheet(tester);
      await _enterRequired(tester);
      await _toggleSection(tester);
      await _enter(tester, _extraField(ExtraNutrient.vitaminB12), '2,4');
      await _submit(tester);

      // Back on the page the sheet was opened from.
      expect(find.byType(QuickAddBottomSheet), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(_stored(logged.single.meal.nutriments), {
        for (final nutrient in ExtraNutrient.values)
          nutrient: nutrient == ExtraNutrient.vitaminB12 ? 2.4 : null,
      });
    });
  });

  // A small phone with the keyboard up leaves about 300 px for the form.
  for (final (textScale, locale) in [
    (1.0, const Locale('en')),
    (2.0, const Locale('de')),
    (3.0, const Locale('en')),
  ]) {
    testWidgets('every field and Add are reachable on a small phone with the '
        'keyboard up (text x$textScale, $locale)', (tester) async {
      const size = Size(320, 568);
      const keyboard = 260.0;
      final tray = LogTray();
      addTearDown(tray.dispose);
      await _openSheet(
        tester,
        tray: tray,
        size: size,
        textScale: textScale,
        locale: locale,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();

      void expectAboveKeyboard(Finder finder) {
        expect(finder.hitTestable(), findsOneWidget);
        expect(tester.getCenter(finder).dy, lessThan(size.height - keyboard));
      }

      await _enterRequired(tester);
      await _toggleSection(tester);
      for (final nutrient in ExtraNutrient.values) {
        final field = _extraField(nutrient);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        expectAboveKeyboard(field);
        await tester.enterText(field, '1');
      }
      // The last field scrolls to its cursor first. With the date between
      // them, it and Add do not both fit.
      await tester.pumpAndSettle();
      await tester.ensureVisible(_submitButton);
      await tester.pumpAndSettle();
      expectAboveKeyboard(_submitButton);
      await tester.tap(_submitButton);
      await tester.pumpAndSettle();
      expect(tray.items, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }
}

class _RecordingAddIntake extends Fake implements AddIntakeUsecase {
  final List<IntakeEntity> logged;

  _RecordingAddIntake(this.logged);

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async =>
      logged.add(intakeEntity);
}

class _FakeAddTrackedDay extends Fake implements AddTrackedDayUsecase {
  @override
  Future<bool> hasTrackedDay(DateTime day) async => true;

  @override
  Future<void> addDayCaloriesTracked(
    DateTime day,
    double caloriesTracked,
  ) async {}

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {}
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}
