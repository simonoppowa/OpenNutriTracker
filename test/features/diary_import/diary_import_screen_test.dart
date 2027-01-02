import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_failure.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_plan.dart';
import 'package:opennutritracker/features/diary_import/domain/mfp_nutrition_file.dart';
import 'package:opennutritracker/features/diary_import/domain/usecase/import_diary_history_usecase.dart';
import 'package:opennutritracker/features/diary_import/presentation/diary_import_cubit.dart';
import 'package:opennutritracker/features/diary_import/presentation/diary_import_screen.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/test_l10n.dart';
import 'mfp_test_file.dart';

final class _PickedFile extends PlatformFile {
  @override
  final name = 'export.csv';

  @override
  final uri = Uri.file('/export.csv');

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => null;

  @override
  Future<int> length() => File(path!).length();

  @override
  Future<Uint8List> readAsBytes() => File(path!).readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() => File(path!).openRead().cast();
}

class _FakeUsecase extends Fake implements ImportDiaryHistoryUsecase {
  var logged = <String, Set<String>>{};
  var meals = IntakeTypeEntity.values;

  @override
  Future<List<IntakeTypeEntity>> getMeals() async => meals;

  /// Made on first use, inside the test's fake-async zone.
  late final finish = Completer<DiaryImportResult>();
  List<MfpMealEntry>? imported;
  Map<String, IntakeTypeEntity>? mealTypes;
  bool? completeDays;
  void Function(int, int)? onProgress;

  @override
  Future<DiaryImportPlan> plan(List<MfpMealEntry> entries) async =>
      DiaryImportPlan.of(entries, logged);

  @override
  Future<DiaryImportResult> import(
    List<MfpMealEntry> entries, {
    required Map<String, IntakeTypeEntity> mealTypes,
    required ProfileStamp startedOn,
    bool completeDays = false,
    void Function(int done, int total)? onProgress,
  }) {
    imported = entries;
    this.mealTypes = mealTypes;
    this.completeDays = completeDays;
    this.onProgress = onProgress;
    return finish.future;
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  _FakeHomeBloc(this.log);

  final List<String> log;

  @override
  void add(HomeEvent event) => log.add(event.runtimeType.toString());
}

void main() {
  late _FakeUsecase usecase;
  late ReloadRecorder reloads;

  setUp(() {
    usecase = _FakeUsecase();
    reloads = ReloadRecorder()..register();
    locator.registerSingleton<HomeBloc>(_FakeHomeBloc(reloads.log));
  });

  tearDown(() => locator.reset());

  Finder byId(String identifier) =>
      find.bySemanticsIdentifier('diary-import-$identifier');

  Finder inside(String identifier, Type type) =>
      find.descendant(of: byId(identifier), matching: find.byType(type));

  Future<void> open(
    WidgetTester tester, {
    PickDiaryFile? pickFile,
    Locale? locale,
    bool showsEnergy = true,
    required MfpNutritionFile Function() read,
  }) async {
    locator.allowReassignment = true;
    locator.registerFactory(
      () => DiaryImportCubit(
        usecase,
        pickFile: pickFile ?? () async => _PickedFile(),
        readFile: (_) async => read(),
      ),
    );
    tester.view.physicalSize = const Size(1080, 9000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => EnergyUnitProvider()),
          ChangeNotifierProvider(
            create: (_) => EnergyMacrosVisibilityProvider(shown: showsEnergy),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          locale: locale,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DiaryImportScreen(),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(inside('choose-file', FilledButton));
    await tester.pumpAndSettle();
  }

  MfpNutritionFile file(List<String> lines) =>
      MfpNutritionFile.parse(mfpFile(lines));

  FilledButton importButton(WidgetTester tester) =>
      tester.widget(inside('start', FilledButton));

  testWidgets('shows what the file would add before anything is saved', (
    tester,
  ) async {
    final parsed = file([
      mfpLine('2024-03-04', 'Breakfast', kcal: '400.0'),
      mfpLine('2024-03-04', 'Lunch', kcal: '800.0'),
      mfpLine('2024-03-05', 'Lunch', kcal: '600.0'),
      mfpLine('2024-03-06', 'Lunch'),
      mfpLine('04/03/2024', 'Lunch'),
      mfpLine('2024-03-07', 'Lunch', fat: 'lots'),
    ]);
    usecase.logged = {
      '2024-03-06': {'own'},
    };
    await open(tester, read: () => parsed);

    expect(
      find.text(l10nEn.diaryImportDateRangeLabel('Mar 4, 2024', 'Mar 6, 2024')),
      findsOneWidget,
    );
    expect(find.text(l10nEn.diaryImportEntriesLabel(3, 2)), findsOneWidget);
    expect(
      find.text(l10nEn.diaryImportAverageLabel('900 kcal')),
      findsOneWidget,
    );
    expect(find.text(l10nEn.diaryImportSkippedDaysLabel(1)), findsOneWidget);
    expect(find.text(l10nEn.diaryImportNoGoalNote), findsOneWidget);
    expect(find.text(l10nEn.diaryImportKilojoulesWarning), findsNothing);
    await tester.tap(find.text(l10nEn.diaryImportProblemsTitle(2)));
    await tester.pumpAndSettle();
    expect(
      find.text(
        l10nEn.diaryImportProblemLine(
          6,
          l10nEn.diaryImportProblemAmbiguousDate,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        l10nEn.diaryImportProblemLine(
          7,
          l10nEn.diaryImportProblemNumber('Fat (g)'),
        ),
      ),
      findsOneWidget,
    );
    expect(usecase.imported, isNull);
    expect(importButton(tester).onPressed, isNotNull);
  });

  testWidgets('writes the dates in the language of the app', (tester) async {
    await open(
      tester,
      locale: const Locale('de'),
      read: () => file([mfpLine('2024-03-04', 'Lunch')]),
    );
    expect(find.textContaining('4. März 2024'), findsOneWidget);
  });

  testWidgets('asks where an unknown meal name goes', (tester) async {
    await open(
      tester,
      read: () => file([
        mfpLine('2024-03-04', 'breakfast'),
        mfpLine('2024-03-04', 'Snacks'),
        mfpLine('2024-03-04', 'Vor dem Training'),
      ]),
    );
    expect(find.text(l10nEn.diaryImportMealsHint), findsOneWidget);
    expect(importButton(tester).onPressed, isNull);

    await tester.tap(find.text(l10nEn.diaryImportChooseMealLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.lunchLabel).last);
    await tester.pumpAndSettle();
    await tester.tap(inside('start', FilledButton));
    await tester.pump();

    expect(usecase.mealTypes, {
      'breakfast': IntakeTypeEntity.breakfast,
      'Snacks': IntakeTypeEntity.snack,
      'Vor dem Training': IntakeTypeEntity.lunch,
    });
    usecase.finish.complete(
      const DiaryImportResult(entries: 3, days: 1, finished: true),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('offers the extra meals in their place, and fills in one that '
      'is called like in the file', (tester) async {
    final early = IntakeTypeEntity.extra('Early');
    final supper = IntakeTypeEntity.extra('Supper');
    usecase.meals = [
      IntakeTypeEntity.breakfast,
      early,
      ...IntakeTypeEntity.values.skip(1),
      supper,
    ];
    await open(
      tester,
      read: () => file([
        mfpLine('2024-03-04', 'SUPPER'),
        mfpLine('2024-03-04', 'Meal 2'),
      ]),
    );
    final asked = tester
        .widgetList<DropdownButton<IntakeTypeEntity>>(
          find.byType(DropdownButton<IntakeTypeEntity>),
        )
        .last;
    expect(asked.items!.map((item) => item.value), usecase.meals);

    await tester.tap(find.text(l10nEn.diaryImportChooseMealLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Early').last);
    await tester.pumpAndSettle();
    await tester.tap(inside('start', FilledButton));
    await tester.pump();

    expect(usecase.mealTypes, {'SUPPER': supper, 'Meal 2': early});
    usecase.finish.complete(
      const DiaryImportResult(entries: 2, days: 1, finished: true),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a name that only skipped days use needs no meal', (
    tester,
  ) async {
    usecase.logged = {
      '2024-03-04': {'own'},
    };
    await open(
      tester,
      read: () => file([
        mfpLine('2024-03-04', 'Supper'),
        mfpLine('2024-03-05', 'Lunch'),
      ]),
    );
    expect(find.text('Supper'), findsNothing);
    expect(importButton(tester).onPressed, isNotNull);
  });

  testWidgets('hands over whole days when incomplete ones are completed', (
    tester,
  ) async {
    final parsed = file([
      mfpLine('2024-03-04', 'Breakfast'),
      mfpLine('2024-03-04', 'Lunch'),
    ]);
    usecase.logged = {
      '2024-03-04': {parsed.entries.first.id},
    };
    await open(tester, read: () => parsed);
    expect(find.text(l10nEn.diaryImportNothingLabel), findsOneWidget);
    expect(importButton(tester).onPressed, isNull);

    await tester.tap(inside('complete-days', Switch));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.diaryImportEntriesLabel(1, 1)), findsOneWidget);
    await tester.tap(inside('start', FilledButton));
    await tester.pump();
    expect(usecase.completeDays, isTrue);
    expect(usecase.imported, parsed.entries);
    usecase.finish.complete(
      const DiaryImportResult(entries: 1, days: 1, finished: true),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('shows progress, stays open while writing, then reloads', (
    tester,
  ) async {
    await open(tester, read: () => file([mfpLine('2024-03-04', 'Lunch')]));
    await tester.tap(inside('start', FilledButton));
    await tester.pump();
    usecase.onProgress!(1, 4);
    await tester.pump();
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.25,
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text(l10nEn.diaryImportRunningLabel), findsOneWidget);
    expect(reloads.log, isEmpty);

    usecase.finish.complete(
      const DiaryImportResult(entries: 1, days: 1, finished: true),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.diaryImportDoneLabel(1, 1)), findsOneWidget);
    expect(reloads.log, contains('LoadItemsEvent'));
    expect(reloads.diaryReloaded, isTrue);
    expect(reloads.trendsReloaded, isTrue);
  });

  testWidgets('says how far a stopped import came and offers to repeat it', (
    tester,
  ) async {
    await open(tester, read: () => file([mfpLine('2024-03-04', 'Lunch')]));
    await tester.tap(inside('start', FilledButton));
    await tester.pump();
    usecase.finish.complete(
      const DiaryImportResult(entries: 120, days: 60, finished: false),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.diaryImportStoppedLabel(120, 60)), findsOneWidget);
    expect(inside('choose-file', FilledButton), findsOneWidget);
    expect(reloads.diaryReloaded, isTrue);
  });

  testWidgets('warns about energy that looks like kilojoules', (tester) async {
    await open(
      tester,
      read: () => file([mfpLine('2024-03-04', 'Lunch', kcal: '2050.0')]),
    );
    expect(find.text(l10nEn.diaryImportKilojoulesWarning), findsOneWidget);
  });

  testWidgets('with calories hidden, names the average only where the '
      'kilojoule warning asks to check it (#1312)', (tester) async {
    await open(
      tester,
      showsEnergy: false,
      read: () => file([mfpLine('2024-03-04', 'Lunch', kcal: '400.0')]),
    );
    expect(find.text(l10nEn.diaryImportEntriesLabel(1, 1)), findsOneWidget);
    expect(find.textContaining('kcal'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await open(
      tester,
      showsEnergy: false,
      read: () => file([mfpLine('2024-03-04', 'Lunch', kcal: '2050.0')]),
    );
    expect(find.text(l10nEn.diaryImportKilojoulesWarning), findsOneWidget);
    expect(
      find.text(l10nEn.diaryImportAverageLabel('2050 kcal')),
      findsOneWidget,
    );
  });

  testWidgets('says that days before the calendar starts cannot be seen '
      'there', (tester) async {
    await open(
      tester,
      read: () => file([
        mfpLine('2012-03-04', 'Lunch'),
        mfpLine('2012-03-05', 'Lunch'),
      ]),
    );
    expect(find.text(l10nEn.diaryImportOldDaysNote(2)), findsOneWidget);
  });

  testWidgets('says why a file is refused', (tester) async {
    for (final (failure, text) in [
      (
        const DiaryImportFailure(
          DiaryImportFailureReason.wrongColumns,
          columns: ['Meal', 'Calories'],
        ),
        l10nEn.diaryImportErrorColumns('Meal, Calories'),
      ),
      (
        const DiaryImportFailure(
          DiaryImportFailureReason.damagedQuotes,
          line: 12,
        ),
        l10nEn.diaryImportErrorQuotes(12),
      ),
      (
        const DiaryImportFailure(DiaryImportFailureReason.tooLarge),
        l10nEn.diaryImportErrorTooLarge,
      ),
    ]) {
      await open(tester, read: () => throw failure);
      expect(find.text(text), findsOneWidget);
      expect(inside('choose-file', FilledButton), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('an unexpected error reads as an unreadable file', (
    tester,
  ) async {
    await open(tester, read: () => throw StateError('boom'));
    expect(find.text(l10nEn.diaryImportErrorUnreadable), findsOneWidget);
  });

  testWidgets('closing the picker changes nothing', (tester) async {
    await open(
      tester,
      pickFile: () async => null,
      read: () => fail('nothing was picked'),
    );
    expect(find.text(l10nEn.diaryImportIntro), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsNothing);
  });

  testWidgets('long meal names and large text do not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(
      tester,
      read: () => file([mfpLine('2024-03-04', 'A very long meal ' * 6)]),
    );
    expect(tester.takeException(), isNull);
  });
}
