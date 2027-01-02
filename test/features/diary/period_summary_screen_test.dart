import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/diary/domain/entity/period_summary_entity.dart';
import 'package:opennutritracker/features/diary/domain/usecase/get_period_summary_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/period_summary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/period_summary_screen.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';

class _Summaries extends Fake implements GetPeriodSummaryUsecase {
  final List<DayRange> asked = [];
  Future<PeriodSummaryEntity> Function(DayRange range) answer = (range) async =>
      _summaryOf(range, const {});

  @override
  Future<PeriodSummaryEntity> getSummary(DayRange range) {
    asked.add(range);
    return answer(range);
  }
}

class _ExportBloc extends Fake implements ExportImportBloc {
  final events = <ExportImportEvent>[];
  final _states = StreamController<ExportImportState>.broadcast();
  bool closed = false;

  @override
  ExportImportState state = ExportImportInitial();

  @override
  Stream<ExportImportState> get stream => _states.stream;

  @override
  void add(ExportImportEvent event) => events.add(event);

  void show(ExportImportState next) => _states.add(state = next);

  @override
  Future<void> close() async => closed = true;
}

/// [eaten] by day of the month; every day has a goal of 2000 kcal.
PeriodSummaryEntity _summaryOf(
  DayRange range,
  Map<int, PeriodFiguresEntity> eaten,
) => PeriodSummaryEntity(
  range: range,
  days: [
    for (final day in range.days)
      PeriodDayEntity(day: day, eaten: eaten[day.day], kcalGoal: 2000),
  ],
);

void main() {
  final locator = GetIt.instance;
  late _Summaries summaries;
  late _ExportBloc exportBloc;

  setUp(() {
    summaries = _Summaries();
    exportBloc = _ExportBloc();
    locator
      ..registerFactory(() => PeriodSummaryBloc(summaries))
      ..registerFactory<ExportImportBloc>(() => exportBloc);
  });

  tearDown(locator.reset);

  Future<void> open(
    WidgetTester tester, {
    DateTime? selectedDay,
    bool usesKilojoules = false,
    double textScale = 1,
    bool settle = true,
    bool showsEnergy = true,
    ShownNutrients? nutrients,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => EnergyUnitProvider(usesKilojoules: usesKilojoules),
          ),
          ChangeNotifierProvider(
            create: (_) => EnergyMacrosVisibilityProvider.of(
              nutrients ?? ShownNutrients.ofSwitch(showsEnergy),
            ),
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: RouteSettings(
              arguments: PeriodSummaryScreenArguments(
                today: DateTime(2026, 10, 10),
                selectedDay: selectedDay ?? DateTime(2026, 10, 10),
              ),
            ),
            builder: (_) => const PeriodSummaryScreen(),
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  /// Types [from] and [to] into the range picker and saves.
  Future<void> pick(WidgetTester tester, String from, String to) async {
    await tester.tap(find.byIcon(Icons.date_range_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), from);
    await tester.enterText(find.byType(TextField).at(1), to);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('names the year of each day in a period across two years', (
    tester,
  ) async {
    await open(tester, selectedDay: DateTime(2026, 1, 3));
    expect(find.text('Sat, Jan 3, 2026'), findsOneWidget);
    expect(find.text('Wed, Dec 31, 2025'), findsOneWidget);

    await pick(tester, '10/01/2026', '10/02/2026');
    expect(find.text('Thu, Oct 1'), findsOneWidget);
  });

  testWidgets('shows protein only while calories and macros are hidden '
      '(#1312)', (tester) async {
    summaries.answer = (range) async => _summaryOf(range, const {
      10: PeriodFiguresEntity(kcal: 1701, carbs: 201, fat: 61, protein: 91),
    });
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    await open(tester, showsEnergy: false);

    // The total, the average and the day.
    expect(find.text('91 g protein'), findsNWidgets(3));
    for (final hidden in ['1701', '2000', '201', '61 g']) {
      expect(find.textContaining(hidden), findsNothing, reason: hidden);
    }
    // A logged day does not read as one without food.
    expect(find.text(l10nEn.periodSummaryNotLoggedLabel), findsNWidgets(6));
  });

  for (final (shown, line) in [
    (const ShownNutrients(protein: false), '201 g carbs · 61 g fat'),
    (const ShownNutrients(fat: false), '201 g carbs · 91 g protein'),
    (const ShownNutrients(carbs: false, fat: false, protein: false), null),
  ]) {
    testWidgets('shows the calories and ${line ?? 'no macros'} when only those '
        'are chosen (#1312)', (tester) async {
      summaries.answer = (range) async => _summaryOf(range, const {
        10: PeriodFiguresEntity(kcal: 1701, carbs: 201, fat: 61, protein: 91),
      });
      tester.view.physicalSize = const Size(1200, 4000);
      addTearDown(tester.view.reset);
      await open(tester, nutrients: shown);

      expect(find.textContaining('1701'), findsWidgets);
      if (line != null) expect(find.text(line), findsNWidgets(3));
      for (final (isShown, figure) in [
        (shown.carbs, '201'),
        (shown.fat, '61 g'),
        (shown.protein, '91'),
      ]) {
        expect(
          find.textContaining(figure),
          isShown ? findsNWidgets(3) : findsNothing,
          reason: figure,
        );
      }
      expect(find.text(''), findsNothing);
    });
  }

  testWidgets('starts with the week that ends on the selected day', (
    tester,
  ) async {
    await open(tester, selectedDay: DateTime.utc(2026, 10, 3));

    expect(summaries.asked, [
      DayRange(DateTime(2026, 9, 27), DateTime(2026, 10, 3)),
    ]);
    expect(find.text('Sep 27, 2026 – Oct 3, 2026'), findsOneWidget);
  });

  testWidgets('a future selected day starts with the week up to today', (
    tester,
  ) async {
    await open(tester, selectedDay: DateTime.utc(2026, 11, 20));

    expect(summaries.asked.single.endKey, '2026-10-10');
  });

  testWidgets('lists each day, says which are not logged, and adds up', (
    tester,
  ) async {
    summaries.answer = (range) async => _summaryOf(range, const {
      9: PeriodFiguresEntity(
        kcal: 1500.4,
        carbs: 100.4,
        fat: 50.4,
        protein: 80.4,
      ),
      10: PeriodFiguresEntity(
        kcal: 1700.4,
        carbs: 200.4,
        fat: 60.4,
        protein: 90.4,
      ),
    });
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);

    await open(tester);

    expect(find.text('Fri, Oct 9'), findsOneWidget);
    expect(find.text('1500/2000 kcal'), findsOneWidget);
    expect(find.text('100 g carbs · 50 g fat · 80 g protein'), findsOneWidget);
    expect(find.text(l10nEn.periodSummaryNotLoggedLabel), findsNWidgets(5));
    expect(find.textContaining('0/2000 kcal'), findsNWidgets(2));
    // The rows' own figures added up, so 3200 and not 3201.
    expect(find.text('3200 kcal'), findsOneWidget);
    expect(
      find.text('300 g carbs · 110 g fat · 170 g protein'),
      findsOneWidget,
    );
    expect(find.text('1600 kcal'), findsOneWidget);
    expect(find.textContaining('2 of 7 days logged'), findsOneWidget);
    expect(
      find.textContaining(l10nEn.periodSummaryAverageNote),
      findsOneWidget,
    );
  });

  testWidgets('shows kilojoules when they are the chosen unit', (tester) async {
    summaries.answer = (range) async =>
        _summaryOf(range, const {4: PeriodFiguresEntity(kcal: 1000)});

    await open(tester, usesKilojoules: true);

    expect(find.text('4184/8368 kJ'), findsOneWidget);
    expect(find.text('4184 kJ'), findsNWidgets(2));
  });

  testWidgets('without a logged day has no total and nothing to export', (
    tester,
  ) async {
    await open(tester);

    expect(find.textContaining('0 of 7 days logged'), findsOneWidget);
    expect(find.text(l10nEn.sharedMealTotalLabel), findsNothing);
    expect(find.text(l10nEn.trendsDailyAverageLabel), findsNothing);
    expect(find.text('CSV'), findsNothing);
  });

  testWidgets('a failed load can be tried again', (tester) async {
    summaries.answer = (_) async => throw StateError('box closed');
    await open(tester);
    expect(find.text(l10nEn.periodSummaryLoadErrorLabel), findsOneWidget);

    summaries.answer = (range) async =>
        _summaryOf(range, const {4: PeriodFiguresEntity(kcal: 1000)});
    await tester.tap(find.text(l10nEn.retryLabel));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.periodSummaryLoadErrorLabel), findsNothing);
    expect(find.text('1000/2000 kcal'), findsOneWidget);
    expect(summaries.asked.toSet(), hasLength(1));
  });

  testWidgets('a single day can be picked', (tester) async {
    await open(tester);

    await pick(tester, '10/02/2026', '10/02/2026');

    expect(summaries.asked.last.length, 1);
    expect(find.text('Oct 2, 2026'), findsOneWidget);
    expect(find.textContaining('0 of 1 day logged'), findsOneWidget);
  });

  testWidgets('a day after today cannot be picked', (tester) async {
    await open(tester);

    await pick(tester, '10/02/2026', '10/11/2026');

    // The picker stays open on its own error.
    expect(find.text('Out of range.'), findsOneWidget);
    expect(summaries.asked, hasLength(1));
  });

  testWidgets('a longer period keeps its last 366 days and says so', (
    tester,
  ) async {
    await open(tester);

    await pick(tester, '01/01/2024', '10/10/2026');

    expect(
      summaries.asked.last,
      DayRange(DateTime(2025, 10, 10), DateTime(2026, 10, 10)),
    );
    expect(
      find.text(l10nEn.periodSummaryShortenedLabel(366, 'Oct 10, 2025')),
      findsOneWidget,
    );
  });

  test(
    'a slow earlier period does not replace the one asked for last',
    () async {
      final slow = Completer<PeriodSummaryEntity>();
      final first = DayRange(DateTime(2026, 10, 1), DateTime(2026, 10, 2));
      final second = DayRange(DateTime(2026, 10, 3), DateTime(2026, 10, 4));
      summaries.answer = (range) => range == first
          ? slow.future
          : Future.value(_summaryOf(range, const {}));
      final bloc = PeriodSummaryBloc(summaries)
        ..add(LoadPeriodSummaryEvent(first))
        ..add(LoadPeriodSummaryEvent(second));
      addTearDown(bloc.close);
      await pumpEventQueue();

      slow.complete(_summaryOf(first, const {}));
      await pumpEventQueue();

      expect(
        bloc.state,
        isA<PeriodSummaryLoaded>().having(
          (s) => s.summary.range,
          'range',
          second,
        ),
      );
    },
  );

  testWidgets('exports the days shown, in the format tapped', (tester) async {
    summaries.answer = (range) async =>
        _summaryOf(range, const {4: PeriodFiguresEntity(kcal: 1000)});
    await open(tester);
    final range = summaries.asked.single;

    await tester.tap(find.text('CSV'));
    await tester.tap(find.text('JSON'));

    expect(exportBloc.events, [
      ExportDataEvent(format: ExportFormat.csv, range: range),
      ExportDataEvent(format: ExportFormat.json, range: range),
    ]);

    exportBloc.show(ExportImportLoadingState());
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('CSV'));
    expect(exportBloc.events, hasLength(2), reason: 'busy');

    exportBloc.show(
      const ExportImportError(ExportImportFailureReason.writeFailed),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.exportImportErrorWriteFailedLabel), findsOneWidget);

    exportBloc.show(ExportImportSuccess());
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.exportImportSuccessLabel), findsOneWidget);
    await tester.tap(find.text('CSV'));
    expect(exportBloc.events, hasLength(3), reason: 'ready again');
  });

  testWidgets('names the saved file, which the phone may have renamed', (
    tester,
  ) async {
    summaries.answer = (range) async =>
        _summaryOf(range, const {4: PeriodFiguresEntity(kcal: 1000)});
    await open(tester);

    exportBloc.show(const ExportImportSuccess(savedFileName: 'week (1).zip'));
    await tester.pumpAndSettle();

    expect(
      find.text(l10nEn.exportSavedAsLabel('week (1).zip')),
      findsOneWidget,
    );
  });

  testWidgets('fits a narrow phone at a very large font', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    summaries.answer = (range) async => _summaryOf(range, const {
      4: PeriodFiguresEntity(kcal: 12000, carbs: 1234, fat: 567, protein: 890),
    });

    await open(tester, usesKilojoules: true, textScale: 3);
    await tester.drag(find.byType(ListView), const Offset(0, -2500));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('closes its export bloc with the page', (tester) async {
    await open(tester);
    await tester.pumpWidget(const SizedBox());

    expect(exportBloc.closed, isTrue);
  });
}
