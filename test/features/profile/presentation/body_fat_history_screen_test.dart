import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/body_fat_log_repository.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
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

/// Holds the target, which is stored with the settings.
class _MemoryConfig extends Fake implements ConfigRepository {
  double? target;
  bool failsToWrite = false;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    bodyFatTargetPercent: target,
  );

  @override
  Future<void> setConfigBodyFatTargetPercent(double? percent) async {
    if (failsToWrite) throw const FileSystemException('disk full');
    target = percent;
  }
}

DateTime _daysAgo(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days);
}

void main() {
  late _MemoryRepository log;
  late _MemoryConfig config;
  late ReloadRecorder reloads;

  setUp(() {
    log = _MemoryRepository();
    config = _MemoryConfig();
    reloads = ReloadRecorder()..register();
    locator
      ..registerSingleton(GetBodyFatLogUsecase(log))
      ..registerSingleton(AddBodyFatLogUsecase(log))
      ..registerSingleton(DeleteBodyFatLogUsecase(log))
      ..registerSingleton(GetConfigUsecase(config))
      ..registerSingleton(AddConfigUsecase(config));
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

    await tester.tap(find.text(l10nEn.undoLabel));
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

    expect(find.text(l10nEn.undoLabel), findsNothing);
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
    expect(find.text(l10nEn.undoLabel), findsNothing);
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
    expect(find.text(l10nEn.undoLabel), findsNothing);
    expect(find.widgetWithText(ListTile, '22.5%'), findsOneWidget);
  });

  testWidgets('a failed Undo is reported', (tester) async {
    log.readings[_daysAgo(0)] = 22.5;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    log.failsToWrite = true;
    await tester.tap(find.text(l10nEn.undoLabel));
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

  group('the target', () {
    Finder targetButton() => find.bySemanticsIdentifier('body-fat-target');
    final clear = find.text(l10nEn.profileTargetWeightClearAction);

    LineChartData chart(WidgetTester tester) =>
        tester.widget<LineChart>(find.byType(LineChart)).data;

    Future<void> openTarget(WidgetTester tester) async {
      await tester.tap(targetButton());
      await tester.pumpAndSettle();
    }

    testWidgets('is not mentioned until there is one, and the dialog '
        'suggests none', (tester) async {
      log.readings.addAll({_daysAgo(0): 22.5, _daysAgo(9): 23});
      await pump(tester);

      expect(find.textContaining('Target'), findsNothing);
      expect(find.text(l10nEn.bodyFatLatestReading('22.5%')), findsNothing);
      expect(chart(tester).extraLinesData.horizontalLines, isEmpty);

      await openTarget(tester);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(clear, findsNothing);
    });

    testWidgets('typed with a decimal comma shows next to the latest reading '
        'and as a line', (tester) async {
      log.readings.addAll({_daysAgo(9): 23, _daysAgo(0): 22.5});
      await pump(tester);
      await openTarget(tester);
      await tester.enterText(field, '18,5');
      await tester.tap(ok);
      await tester.pumpAndSettle();

      expect(config.target, 18.5);
      expect(find.text('Latest reading: 22.5%'), findsOneWidget);
      expect(find.text('Target: 18.5%'), findsOneWidget);
      expect(chart(tester).extraLinesData.horizontalLines.single.y, 18.5);
      expect(reloads.trendsReloaded, isTrue);
      // No goal depends on it.
      expect(reloads.diaryReloaded, isFalse);
      expect(reloads.calendarDayReloaded, isFalse);
      // The readings are as they were.
      expect(log.readings, {_daysAgo(9): 23.0, _daysAgo(0): 22.5});
    });

    testWidgets('can be set and removed without any reading', (tester) async {
      await pump(tester);
      await openTarget(tester);
      await tester.enterText(field, '20');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('Target: 20%'), findsOneWidget);
      expect(find.textContaining('Latest'), findsNothing);
      expect(find.text(l10nEn.bodyFatNoEntries), findsOneWidget);

      await openTarget(tester);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(config.target, isNull);
      expect(find.textContaining('Target'), findsNothing);
    });

    testWidgets('with one reading is text only, as there is no chart', (
      tester,
    ) async {
      log.readings[_daysAgo(0)] = 22;
      config.target = 18;
      await pump(tester);
      expect(find.byType(LineChart), findsNothing);
      expect(find.text('Latest reading: 22%'), findsOneWidget);
      expect(find.text('Target: 18%'), findsOneWidget);
    });

    testWidgets('can be changed, and is prefilled in the language\'s decimal '
        'mark', (tester) async {
      config.target = 18.5;
      await pump(tester, locale: const Locale('de'));
      await openTarget(tester);
      expect(tester.widget<TextField>(field).controller!.text, '18,5');
      await tester.enterText(field, '17');
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(config.target, 17);
      expect(find.text('Ziel: 17\u00a0%'), findsOneWidget);
    });

    testWidgets('stays as it is when the dialog is cancelled or dismissed', (
      tester,
    ) async {
      config.target = 18;
      await pump(tester);
      await openTarget(tester);
      await tester.enterText(field, '30');
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
      await openTarget(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(config.target, 18);
      expect(reloads.trendsReloaded, isFalse);
    });

    testWidgets('removed takes its line and its text away', (tester) async {
      log.readings.addAll({_daysAgo(0): 22.5, _daysAgo(9): 23});
      config.target = 10;
      await pump(tester);
      await openTarget(tester);
      await tester.tap(clear);
      await tester.pumpAndSettle();

      expect(config.target, isNull);
      expect(find.textContaining('Target'), findsNothing);
      expect(chart(tester).extraLinesData.horizontalLines, isEmpty);
      // The axis is back on the readings.
      expect(chart(tester).minY, 22);
    });

    for (final input in ['', ',', '2.9', '75.1', '225', '0']) {
      testWidgets('"$input" is not saved', (tester) async {
        config.target = 18;
        await pump(tester);
        await openTarget(tester);
        await tester.enterText(field, input);
        await tester.tap(ok);
        await tester.pumpAndSettle();

        // An empty field is not a way to remove it by accident.
        expect(find.text(l10nEn.bodyFatRangeError(3, 75)), findsOneWidget);
        expect(config.target, 18);

        await tester.enterText(field, '19');
        await tester.pump();
        expect(find.text(l10nEn.bodyFatRangeError(3, 75)), findsNothing);
      });
    }

    for (final (target, readings) in [
      (3.0, [70.0, 75.0]),
      (75.0, [3.0, 3.0]),
      (22.0, [22.0, 22.0]),
    ]) {
      testWidgets('$target stays inside the chart with readings of '
          '$readings', (tester) async {
        log.readings.addAll({
          _daysAgo(0): readings[0],
          _daysAgo(1): readings[1],
        });
        config.target = target;
        await pump(tester);

        final data = chart(tester);
        expect(data.extraLinesData.horizontalLines.single.y, target);
        for (final value in [target, ...readings]) {
          expect(value, inExclusiveRange(data.minY, data.maxY));
        }
        final interval = data.titlesData.leftTitles.sideTitles.interval!;
        expect((data.maxY - data.minY) / interval, lessThanOrEqualTo(7));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('next to a reading dated ahead of today is compared with the '
        'latest one that is not', (tester) async {
      log.readings.addAll({_daysAgo(-2): 30, _daysAgo(1): 22});
      config.target = 18;
      await pump(tester);
      expect(find.text('Latest reading: 22%'), findsOneWidget);
    });

    testWidgets('that cannot be saved or removed is reported and the old one '
        'stays', (tester) async {
      config
        ..target = 18
        ..failsToWrite = true;
      await pump(tester);

      await openTarget(tester);
      await tester.enterText(field, '17');
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.infoEntryNotChangedLabel), findsOneWidget);
      expect(find.text('Target: 18%'), findsOneWidget);

      await openTarget(tester);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.infoEntryNotChangedLabel), findsOneWidget);
      expect(find.text('Target: 18%'), findsOneWidget);
      expect(reloads.trendsReloaded, isFalse);
    });

    testWidgets('has names a screen reader can say', (tester) async {
      final handle = tester.ensureSemantics();
      log.readings.addAll({_daysAgo(0): 22.5, _daysAgo(9): 23});
      config.target = 18;
      await pump(tester);

      expect(targetButton(), findsOneWidget);
      expect(
        tester.getSemantics(find.byIcon(Icons.flag_outlined)),
        isSemantics(
          tooltip: l10nEn.bodyFatTargetLabel,
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      // Read as one, apart from the chart's axis labels.
      expect(
        find.bySemanticsLabel('Latest reading: 22.5%\nTarget: 18%'),
        findsOneWidget,
      );

      await openTarget(tester);
      expect(
        find.bySemanticsIdentifier('body-fat-target-input'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsIdentifier('body-fat-target-clear'),
        findsOneWidget,
      );
      handle.dispose();
    });

    for (final readings in [0, 2]) {
      testWidgets('fits a narrow phone at a large font with $readings '
          'readings', (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (var i = 0; i < readings; i++) {
          log.readings[_daysAgo(i * 9)] = 22.5;
        }
        config.target = 18.5;
        await pump(tester, locale: const Locale('de'), textScale: 2);
        expect(tester.takeException(), isNull);

        final target = find.textContaining('Ziel:');
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);

        await openTarget(tester);
        await tester.enterText(field, '');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
