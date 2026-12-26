import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/body_fat_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/body_fat_history_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_reload_blocs.dart';
import '../../../helpers/test_l10n.dart';

/// One reading per day, as the real log keeps them.
class _MemoryRepository extends Fake implements BodyFatLogRepository {
  final Map<DateTime, double> readings = {};
  bool failsToWrite = false;

  void _checkWrite() {
    if (failsToWrite) throw const FileSystemException('disk full');
  }

  @override
  Future<void> addEntry(BodyFatLogEntity entry) async {
    _checkWrite();
    readings[entry.day] = entry.percent;
  }

  @override
  Future<List<BodyFatLogEntity>> getAllEntries() async => [
    for (final MapEntry(key: day, value: percent) in readings.entries)
      BodyFatLogEntity(day: day, percent: percent),
  ];

  @override
  Future<void> deleteEntry(DateTime day) async {
    _checkWrite();
    readings.remove(day);
  }
}

DateTime _daysAgo(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days);
}

void main() {
  late _MemoryRepository log;
  late ReloadRecorder reloads;

  setUp(() {
    log = _MemoryRepository();
    reloads = ReloadRecorder()..register();
    locator
      ..registerSingleton(GetBodyFatLogUsecase(log))
      ..registerSingleton(AddBodyFatLogUsecase(log))
      ..registerSingleton(DeleteBodyFatLogUsecase(log));
  });

  tearDown(() async => locator.reset());

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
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
        home: const BodyFatHistoryScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder add() => find.bySemanticsIdentifier('body-fat-history-add');
  final field = find.byType(TextField);
  final ok = find.text(l10nEn.dialogOKLabel);

  testWidgets('an empty log says so and shows no chart', (tester) async {
    await pump(tester);

    expect(find.text(l10nEn.bodyFatNoEntries), findsOneWidget);
    expect(find.byType(LineChart), findsNothing);
  });

  testWidgets('a value typed with a decimal comma is saved for today', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(add());
    await tester.pumpAndSettle();
    await tester.enterText(field, '22,5');
    await tester.tap(ok);
    await tester.pumpAndSettle();

    expect(log.readings, {_daysAgo(0): 22.5});
    expect(find.text('22.5%'), findsOneWidget);
    expect(reloads.trendsReloaded, isTrue);
    // Nothing else reads body fat.
    expect(reloads.diaryReloaded, isFalse);
  });

  testWidgets('shows and prefills the value in the language\'s decimal mark', (
    tester,
  ) async {
    log.readings[_daysAgo(0)] = 22.5;
    await pump(tester, locale: const Locale('de'));

    expect(find.text('22,5\u00a0%'), findsOneWidget);
    await tester.tap(find.text('22,5\u00a0%'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '22,5');
  });

  for (final input in ['', ',', '2.9', '75.1', '225', '0']) {
    testWidgets('"$input" is not saved and the dialog says what is', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(add());
      await tester.pumpAndSettle();
      await tester.enterText(field, input);
      await tester.tap(ok);
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.bodyFatRangeError(3, 75)), findsOneWidget);
      expect(log.readings, isEmpty);

      // Typing on clears the message, and a good value still goes through.
      await tester.enterText(field, '22');
      await tester.pump();
      expect(find.text(l10nEn.bodyFatRangeError(3, 75)), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(log.readings, {_daysAgo(0): 22.0});
    });
  }

  for (final (limit, value) in [('3', 3.0), ('75', 75.0)]) {
    testWidgets('the limit $limit itself is accepted', (tester) async {
      await pump(tester);
      await tester.tap(add());
      await tester.pumpAndSettle();
      await tester.enterText(field, limit);
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(log.readings.values, [value]);
    });
  }

  testWidgets('a keystroke that does not fit is refused, not the whole '
      'field', (tester) async {
    await pump(tester);
    await tester.tap(add());
    await tester.pumpAndSettle();

    await tester.enterText(field, '22.5');
    for (final rejected in ['22.55', '22.5.', '-22.5', '22.5x']) {
      await tester.enterText(field, rejected);
      expect(
        tester.widget<TextField>(field).controller!.text,
        '22.5',
        reason: rejected,
      );
    }
  });

  testWidgets('a past day can be picked and a future one cannot', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(add());
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('body-fat-date'));
    await tester.pumpAndSettle();

    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(picker.lastDate, _daysAgo(0));

    // The first of last month is always in the past.
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1'));
    await tester.tap(ok.last);
    await tester.pumpAndSettle();
    await tester.enterText(field, '24');
    await tester.tap(ok);
    await tester.pumpAndSettle();

    final now = DateTime.now();
    expect(log.readings, {DateTime(now.year, now.month - 1): 24.0});
  });

  testWidgets('tapping a reading edits it and keeps its day', (tester) async {
    log.readings.addAll({_daysAgo(3): 24, _daysAgo(0): 22});
    await pump(tester);

    await tester.tap(find.widgetWithText(ListTile, '24%'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.editItemDialogTitle), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('body-fat-date'));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsNothing);

    await tester.enterText(field, '23.4');
    await tester.tap(ok);
    await tester.pumpAndSettle();
    expect(log.readings, {_daysAgo(3): 23.4, _daysAgo(0): 22.0});
  });

  testWidgets('cancelling an edit changes nothing', (tester) async {
    log.readings[_daysAgo(0)] = 22;
    await pump(tester);
    await tester.tap(find.text('22%'));
    await tester.pumpAndSettle();
    await tester.enterText(field, '40');
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(log.readings, {_daysAgo(0): 22.0});
  });

  testWidgets('Undo brings a deleted reading back', (tester) async {
    log.readings[_daysAgo(5)] = 22.5;
    await pump(tester);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(log.readings, isEmpty);
    expect(find.text(l10nEn.itemDeletedSnackbar), findsOneWidget);

    await tester.tap(find.text(l10nEn.bodyFatUndoLabel));
    await tester.pumpAndSettle();
    expect(log.readings, {_daysAgo(5): 22.5});
    expect(find.text('22.5%'), findsOneWidget);
  });

  testWidgets('Undo is gone once a new reading is being entered, so it '
      'cannot overwrite it', (tester) async {
    log.readings[_daysAgo(0)] = 22.5;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    await tester.tap(add());
    await tester.pumpAndSettle();
    await tester.enterText(field, '20');
    await tester.tap(ok);
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.bodyFatUndoLabel), findsNothing);
    expect(log.readings, {_daysAgo(0): 20.0});
  });

  testWidgets('Undo does not outlive the screen, where another profile '
      'could be active', (tester) async {
    log.readings[_daysAgo(0)] = 22.5;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushReplacement(MaterialPageRoute(builder: (_) => const Scaffold()))
        .ignore();
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.bodyFatUndoLabel), findsNothing);
  });

  testWidgets('the chart shows the whole history first, and a range with '
      'too few readings does not ask for more', (tester) async {
    log.readings.addAll({
      _daysAgo(0): 22,
      _daysAgo(100): 25,
      _daysAgo(500): 28,
    });
    await pump(tester);

    LineChartData chart() =>
        tester.widget<LineChart>(find.byType(LineChart)).data;
    expect(chart().lineBarsData.single.spots, const [
      FlSpot(0, 28),
      FlSpot(400, 25),
      FlSpot(500, 22),
    ]);
    // Readings only: nothing that rates them.
    expect(chart().extraLinesData.horizontalLines, isEmpty);
    expect(chart().rangeAnnotations.horizontalRangeAnnotations, isEmpty);

    await tester.tap(find.text('180d'));
    await tester.pumpAndSettle();
    expect(chart().lineBarsData.single.spots, hasLength(2));

    await tester.tap(find.text('30d'));
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsNothing);
    expect(find.text(l10nEn.bodyFatChartRangeEmptyState), findsOneWidget);
  });

  testWidgets('one reading asks for a second', (tester) async {
    log.readings[_daysAgo(0)] = 22;
    await pump(tester);
    expect(find.text(l10nEn.weightHistoryChartEmptyState), findsOneWidget);
  });

  testWidgets('equal readings still draw a chart', (tester) async {
    log.readings.addAll({_daysAgo(0): 3, _daysAgo(1): 3});
    await pump(tester);
    expect(find.byType(LineChart), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a reading dated ahead of today, as from a phone whose clock '
      'was wrong, is listed but not drawn', (tester) async {
    log.readings.addAll({_daysAgo(-2): 30, _daysAgo(0): 22, _daysAgo(1): 23});
    await pump(tester);
    expect(tester.takeException(), isNull);
    expect(
      tester
          .widget<LineChart>(find.byType(LineChart))
          .data
          .lineBarsData
          .single
          .spots,
      hasLength(2),
    );
    expect(find.text('30%'), findsOneWidget);
  });

  testWidgets('a reading that cannot be saved is reported, not dropped '
      'silently', (tester) async {
    log.failsToWrite = true;
    await pump(tester);
    await tester.tap(add());
    await tester.pumpAndSettle();
    await tester.enterText(field, '22.5');
    await tester.tap(ok);
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.bodyFatSaveError), findsOneWidget);
    expect(reloads.trendsReloaded, isFalse);
  });

  testWidgets('a failed delete keeps the reading and offers no Undo', (
    tester,
  ) async {
    log.readings[_daysAgo(0)] = 22.5;
    log.failsToWrite = true;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.bodyFatSaveError), findsOneWidget);
    expect(find.text(l10nEn.bodyFatUndoLabel), findsNothing);
    expect(find.widgetWithText(ListTile, '22.5%'), findsOneWidget);
  });

  testWidgets('a failed Undo is reported', (tester) async {
    log.readings[_daysAgo(0)] = 22.5;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    log.failsToWrite = true;
    await tester.tap(find.text(l10nEn.bodyFatUndoLabel));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.bodyFatSaveError), findsOneWidget);
    expect(log.readings, isEmpty);
  });

  testWidgets('a large font does not cut off the chart\'s values', (
    tester,
  ) async {
    log.readings.addAll({_daysAgo(0): 22.5, _daysAgo(9): 23.5});
    await pump(tester, textScale: 2);

    final labels = tester.renderObjectList<RenderParagraph>(
      find.descendant(
        of: find.descendant(
          of: find.byType(LineChart),
          matching: find.textContaining('%'),
        ),
        matching: find.byType(RichText),
      ),
    );
    expect(labels, isNotEmpty);
    for (final label in labels) {
      expect(
        label.size.width,
        greaterThanOrEqualTo(label.getMaxIntrinsicWidth(double.infinity)),
      );
    }
  });

  testWidgets('fits a narrow phone at a large font', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    log.readings.addAll({_daysAgo(0): 22.5, _daysAgo(9): 23});
    await pump(tester, locale: const Locale('de'), textScale: 2);
    await tester.tap(add());
    await tester.pumpAndSettle();
    await tester.enterText(field, '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
