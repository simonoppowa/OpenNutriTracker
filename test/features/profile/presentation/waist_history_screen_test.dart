import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_waist_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_waist_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_waist_log_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/waist_history_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/test_l10n.dart';

/// One measurement per day, as the real log keeps them.
class _MemoryRepository extends Fake implements WaistLogRepository {
  final Map<DateTime, double> measurements = {};
  bool failsToWrite = false;

  void _checkWrite() {
    if (failsToWrite) throw const FileSystemException('disk full');
  }

  @override
  Future<void> addEntry(WaistLogEntity entry) async {
    _checkWrite();
    measurements[entry.day] = entry.waistCm;
  }

  @override
  Future<List<WaistLogEntity>> getAllEntries() async => [
    for (final MapEntry(key: day, value: waistCm) in measurements.entries)
      WaistLogEntity(day: day, waistCm: waistCm),
  ];

  @override
  Future<void> deleteEntry(DateTime day) async {
    _checkWrite();
    measurements.remove(day);
  }
}

class _Config extends Fake implements GetConfigUsecase {
  bool imperial = false;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    usesImperialHeightUnits: imperial,
  );
}

class _RecordingProfileBloc extends Fake implements ProfileBloc {
  int reloads = 0;

  @override
  void add(ProfileEvent event) {
    if (event is LoadProfileEvent) reloads++;
  }
}

DateTime _daysAgo(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days);
}

void main() {
  late _MemoryRepository log;
  late _Config config;
  late _RecordingProfileBloc profile;

  setUp(() {
    log = _MemoryRepository();
    config = _Config();
    profile = _RecordingProfileBloc();
    locator
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerSingleton<ProfileBloc>(profile)
      ..registerSingleton(GetWaistLogUsecase(log))
      ..registerSingleton(AddWaistLogUsecase(log))
      ..registerSingleton(DeleteWaistLogUsecase(log));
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
        home: const WaistHistoryScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  final field = find.byType(TextField);
  final ok = find.text(l10nEn.dialogOKLabel);

  Future<void> openAdd(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('waist-history-add'));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(field, text);
    await tester.tap(ok);
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester) =>
      tester.widget<TextField>(field).controller!.text;

  testWidgets('an empty log says so and shows no chart', (tester) async {
    await pump(tester);

    expect(find.text(l10nEn.waistNoEntries), findsOneWidget);
    expect(find.text(l10nEn.hipRatioNote), findsNothing);
    expect(find.byType(LineChart), findsNothing);
  });

  testWidgets('a value typed with a decimal comma is saved for today, and '
      'the profile reloads for its ratio', (tester) async {
    await pump(tester);
    await openAdd(tester);
    await submit(tester, '82,5');

    expect(log.measurements, {_daysAgo(0): 82.5});
    expect(find.text('82.5 cm'), findsOneWidget);
    expect(profile.reloads, 1);
  });

  testWidgets('a second measurement for a day replaces the first', (
    tester,
  ) async {
    log.measurements[_daysAgo(0)] = 90;
    await pump(tester);
    await openAdd(tester);
    await submit(tester, '89');

    expect(log.measurements, {_daysAgo(0): 89.0});
    expect(find.byType(ListTile), findsOneWidget);
  });

  testWidgets('shows and prefills the value in the language\'s decimal mark', (
    tester,
  ) async {
    log.measurements[_daysAgo(0)] = 82.5;
    await pump(tester, locale: const Locale('de'));

    await tester.tap(find.text('82,5 cm'));
    await tester.pumpAndSettle();
    expect(fieldText(tester), '82,5');
  });

  group('in inches', () {
    setUp(() => config.imperial = true);

    testWidgets('a value is typed and shown in inches and stored in cm', (
      tester,
    ) async {
      await pump(tester);
      await openAdd(tester);
      await submit(tester, '32.5');

      expect(log.measurements, {_daysAgo(0): 82.55});
      expect(find.text('32.5 in'), findsOneWidget);
    });

    testWidgets('saving an edit without a change keeps the exact value', (
      tester,
    ) async {
      // 32.28 in, shown as 32.3, which would come back as 82.04 cm.
      log.measurements[_daysAgo(0)] = 82;
      await pump(tester);
      await tester.tap(find.text('32.3 in'));
      await tester.pumpAndSettle();
      expect(fieldText(tester), '32.3');
      await tester.tap(ok);
      await tester.pumpAndSettle();

      expect(log.measurements, {_daysAgo(0): 82.0});
    });

    testWidgets('the limits are named in inches, and both are accepted', (
      tester,
    ) async {
      await pump(tester);
      for (final rejected in ['', '15', '119', '325']) {
        await openAdd(tester);
        await submit(tester, rejected);
        expect(
          find.text(l10nEn.waistRangeError(16, 118, 'in')),
          findsOneWidget,
          reason: rejected,
        );
        await tester.tap(find.text(l10nEn.dialogCancelLabel));
        await tester.pumpAndSettle();
      }
      expect(log.measurements, isEmpty);

      for (final (limit, cm) in [('16', 40.64), ('118', 299.72)]) {
        await openAdd(tester);
        await submit(tester, limit);
        expect(log.measurements, {_daysAgo(0): cm});
      }
    });

    testWidgets('the chart plots inches', (tester) async {
      log.measurements.addAll({_daysAgo(0): 76.2, _daysAgo(9): 81.28});
      await pump(tester);
      final spots = tester
          .widget<LineChart>(find.byType(LineChart))
          .data
          .lineBarsData
          .single
          .spots;
      expect(spots.map((s) => s.y), [closeTo(32, 1e-9), closeTo(30, 1e-9)]);
    });
  });

  for (final input in ['', ',', '39.9', '300.1', '825', '8.2', '32', '0']) {
    testWidgets('"$input" is not saved and the dialog says what is', (
      tester,
    ) async {
      await pump(tester);
      await openAdd(tester);
      await submit(tester, input);

      final error = find.text(l10nEn.waistRangeError(40, 300, 'cm'));
      expect(error, findsOneWidget);
      expect(log.measurements, isEmpty);
      expect(profile.reloads, 0);

      // Typing on clears the message, and a good value still goes through.
      await tester.enterText(field, '82');
      await tester.pump();
      expect(error, findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(log.measurements, {_daysAgo(0): 82.0});
    });
  }

  for (final (limit, value) in [('40', 40.0), ('300', 300.0)]) {
    testWidgets('the limit $limit itself is accepted', (tester) async {
      await pump(tester);
      await openAdd(tester);
      await submit(tester, limit);
      expect(log.measurements.values, [value]);
    });
  }

  testWidgets('a keystroke that does not fit is refused, not the whole '
      'field', (tester) async {
    await pump(tester);
    await openAdd(tester);

    await tester.enterText(field, '82.5');
    for (final rejected in ['82.55', '82.5.', '-82.5', '82.5x']) {
      await tester.enterText(field, rejected);
      expect(fieldText(tester), '82.5', reason: rejected);
    }
  });

  testWidgets('a past day can be picked and a future one cannot', (
    tester,
  ) async {
    await pump(tester);
    await openAdd(tester);
    await tester.tap(find.bySemanticsIdentifier('waist-date'));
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
    await submit(tester, '84');

    final now = DateTime.now();
    expect(log.measurements, {DateTime(now.year, now.month - 1): 84.0});
  });

  testWidgets('tapping a measurement edits it and keeps its day', (
    tester,
  ) async {
    log.measurements.addAll({_daysAgo(3): 84, _daysAgo(0): 82});
    await pump(tester);

    await tester.tap(find.widgetWithText(ListTile, '84 cm'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.editItemDialogTitle), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('waist-date'));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsNothing);

    await submit(tester, '83.4');
    expect(log.measurements, {_daysAgo(3): 83.4, _daysAgo(0): 82.0});
  });

  testWidgets('cancelling an edit changes nothing', (tester) async {
    log.measurements[_daysAgo(0)] = 82;
    await pump(tester);
    await tester.tap(find.text('82 cm'));
    await tester.pumpAndSettle();
    await tester.enterText(field, '99');
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(log.measurements, {_daysAgo(0): 82.0});
    expect(profile.reloads, 0);
  });

  testWidgets('Undo brings a deleted measurement back', (tester) async {
    log.measurements[_daysAgo(5)] = 82.5;
    await pump(tester);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(log.measurements, isEmpty);
    expect(profile.reloads, 1);
    expect(find.text(l10nEn.itemDeletedSnackbar), findsOneWidget);

    await tester.tap(find.text(l10nEn.undoLabel));
    await tester.pumpAndSettle();
    expect(log.measurements, {_daysAgo(5): 82.5});
    expect(profile.reloads, 2);
    expect(find.text('82.5 cm'), findsOneWidget);
  });

  testWidgets('Undo is gone once a new measurement is being entered, so it '
      'cannot overwrite it', (tester) async {
    log.measurements[_daysAgo(0)] = 82.5;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    await openAdd(tester);
    await submit(tester, '80');

    expect(find.text(l10nEn.undoLabel), findsNothing);
    expect(log.measurements, {_daysAgo(0): 80.0});
  });

  testWidgets('Undo does not outlive the screen, where another profile '
      'could be active', (tester) async {
    log.measurements[_daysAgo(0)] = 82.5;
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
      'too few measurements does not ask for more', (tester) async {
    log.measurements.addAll({
      _daysAgo(0): 82,
      _daysAgo(100): 85,
      _daysAgo(500): 88,
    });
    await pump(tester);

    LineChartData chart() =>
        tester.widget<LineChart>(find.byType(LineChart)).data;
    expect(chart().lineBarsData.single.spots, const [
      FlSpot(0, 88),
      FlSpot(400, 85),
      FlSpot(500, 82),
    ]);
    // Measurements only: nothing that rates them.
    expect(chart().extraLinesData.horizontalLines, isEmpty);
    expect(chart().rangeAnnotations.horizontalRangeAnnotations, isEmpty);

    await tester.tap(find.text('180d'));
    await tester.pumpAndSettle();
    expect(chart().lineBarsData.single.spots, hasLength(2));

    await tester.tap(find.text('30d'));
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsNothing);
    expect(find.text(l10nEn.weightHistoryChartRangeEmptyState), findsOneWidget);
  });

  testWidgets('one measurement asks for a second', (tester) async {
    log.measurements[_daysAgo(0)] = 82;
    await pump(tester);
    expect(find.text(l10nEn.weightHistoryChartEmptyState), findsOneWidget);
  });

  testWidgets('equal measurements, and the widest spread, draw a chart', (
    tester,
  ) async {
    log.measurements.addAll({_daysAgo(0): 40, _daysAgo(1): 40});
    await pump(tester);
    expect(find.byType(LineChart), findsOneWidget);

    await openAdd(tester);
    await submit(tester, '300');
    expect(find.byType(LineChart), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a measurement dated ahead of today, as from a phone whose '
      'clock was wrong, is listed but not drawn', (tester) async {
    log.measurements.addAll({
      _daysAgo(-2): 90,
      _daysAgo(0): 82,
      _daysAgo(1): 83,
    });
    await pump(tester);
    expect(tester.takeException(), isNull);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.lineBarsData.single.spots, hasLength(2));
    expect(find.text('90 cm'), findsOneWidget);
  });

  testWidgets('a measurement that cannot be saved is reported, not dropped '
      'silently', (tester) async {
    log.failsToWrite = true;
    await pump(tester);
    await openAdd(tester);
    await submit(tester, '82.5');

    expect(find.text(l10nEn.waistSaveError), findsOneWidget);
    expect(profile.reloads, 0);
  });

  testWidgets('a failed delete keeps the measurement and offers no Undo', (
    tester,
  ) async {
    log.measurements[_daysAgo(0)] = 82.5;
    log.failsToWrite = true;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.waistSaveError), findsOneWidget);
    expect(find.text(l10nEn.undoLabel), findsNothing);
    expect(find.widgetWithText(ListTile, '82.5 cm'), findsOneWidget);
  });

  testWidgets('a failed Undo is reported', (tester) async {
    log.measurements[_daysAgo(0)] = 82.5;
    await pump(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    log.failsToWrite = true;
    await tester.tap(find.text(l10nEn.undoLabel));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.waistSaveError), findsOneWidget);
    expect(log.measurements, isEmpty);
  });

  testWidgets('fits a narrow phone at a large font', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    log.measurements.addAll({_daysAgo(0): 82.5, _daysAgo(9): 83});
    await pump(tester, locale: const Locale('de'), textScale: 2);

    final axis = tester.renderObjectList<RenderParagraph>(
      find.descendant(
        of: find.descendant(
          of: find.byType(LineChart),
          matching: find.byType(FittedBox),
        ),
        matching: find.byType(RichText),
      ),
    );
    expect(axis, isNotEmpty);
    for (final label in axis) {
      expect(
        label.size.width,
        greaterThanOrEqualTo(label.getMaxIntrinsicWidth(double.infinity)),
      );
    }

    await openAdd(tester);
    await tester.enterText(field, '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
