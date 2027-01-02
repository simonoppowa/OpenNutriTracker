import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/hip_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_hip_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_hip_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_hip_log_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/hip_history_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/test_l10n.dart';

/// One measurement per day, as the real log keeps them.
class _MemoryRepository extends Fake implements HipLogRepository {
  final Map<DateTime, double> measurements = {};
  bool failsToWrite = false;

  void _checkWrite() {
    if (failsToWrite) throw const FileSystemException('disk full');
  }

  @override
  Future<void> addEntry(HipLogEntity entry) async {
    _checkWrite();
    measurements[entry.day] = entry.hipCm;
  }

  @override
  Future<List<HipLogEntity>> getAllEntries() async => [
    for (final MapEntry(key: day, value: hipCm) in measurements.entries)
      HipLogEntity(day: day, hipCm: hipCm),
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

/// The hip log (#1629). It shares its screen with the waist log, whose test
/// covers that screen in full; this one covers what is wired to the hips.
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
      ..registerSingleton(GetHipLogUsecase(log))
      ..registerSingleton(AddHipLogUsecase(log))
      ..registerSingleton(DeleteHipLogUsecase(log));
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
        home: const HipHistoryScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  final field = find.byType(TextField);

  Future<void> add(WidgetTester tester, String text) async {
    await tester.tap(find.bySemanticsIdentifier('hip-history-add'));
    await tester.pumpAndSettle();
    await tester.enterText(field, text);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
  }

  testWidgets('an empty log says so, and when the ratio appears', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text(l10nEn.hipHistoryTitle), findsOneWidget);
    expect(find.text(l10nEn.hipNoEntries), findsOneWidget);
    expect(find.text(l10nEn.hipRatioNote), findsOneWidget);
    expect(find.byType(LineChart), findsNothing);
  });

  testWidgets('a value typed with a decimal comma is saved for today, and '
      'the profile reloads for its ratio', (tester) async {
    await pump(tester);
    await add(tester, '98,5');

    expect(log.measurements, {_daysAgo(0): 98.5});
    expect(find.text('98.5 cm'), findsOneWidget);
    // Still said: one measurement alone gives no ratio.
    expect(find.text(l10nEn.hipRatioNote), findsOneWidget);
    expect(profile.reloads, 1);
  });

  testWidgets('a second measurement for a day replaces the first', (
    tester,
  ) async {
    log.measurements[_daysAgo(0)] = 99;
    await pump(tester);
    await add(tester, '98');
    expect(log.measurements, {_daysAgo(0): 98.0});
  });

  testWidgets('in inches, a value is typed and shown in inches and stored in '
      'cm, and the limits are named in inches', (tester) async {
    config.imperial = true;
    await pump(tester);
    for (final rejected in ['19', '119', '385']) {
      await add(tester, rejected);
      expect(
        find.text(l10nEn.waistRangeError(20, 118, 'in')),
        findsOneWidget,
        reason: rejected,
      );
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
    }
    expect(log.measurements, isEmpty);

    for (final (limit, cm) in [('20', 50.8), ('118', 299.72)]) {
      await add(tester, limit);
      expect(log.measurements, {_daysAgo(0): cm});
    }

    await add(tester, '38.5');
    expect(log.measurements, {_daysAgo(0): 97.79});
    expect(find.text('38.5 in'), findsOneWidget);
  });

  // "42" is a usual hip size in inches, typed while the app shows cm.
  for (final input in ['', ',', '49.9', '300.1', '985', '9.8', '42', '0']) {
    testWidgets('"$input" is not saved and the dialog says what is', (
      tester,
    ) async {
      await pump(tester);
      await add(tester, input);

      expect(find.text(l10nEn.waistRangeError(50, 300, 'cm')), findsOneWidget);
      expect(log.measurements, isEmpty);
      expect(profile.reloads, 0);
    });
  }

  for (final (limit, value) in [('50', 50.0), ('300', 300.0)]) {
    testWidgets('the limit $limit itself is accepted', (tester) async {
      await pump(tester);
      await add(tester, limit);
      expect(log.measurements.values, [value]);
    });
  }

  testWidgets('tapping a measurement edits it and keeps its day', (
    tester,
  ) async {
    log.measurements.addAll({_daysAgo(3): 100, _daysAgo(0): 98});
    await pump(tester);
    await tester.tap(find.widgetWithText(ListTile, '100 cm'));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.hipLabel), findsOneWidget);
    expect(find.bySemanticsIdentifier('hip-input'), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('hip-date'));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsNothing);

    await tester.enterText(field, '99.4');
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(log.measurements, {_daysAgo(3): 99.4, _daysAgo(0): 98.0});
  });

  testWidgets('Undo brings a deleted measurement back', (tester) async {
    log.measurements[_daysAgo(5)] = 98.5;
    await pump(tester);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(log.measurements, isEmpty);
    expect(profile.reloads, 1);

    await tester.tap(find.text(l10nEn.undoLabel));
    await tester.pumpAndSettle();
    expect(log.measurements, {_daysAgo(5): 98.5});
    expect(profile.reloads, 2);
  });

  testWidgets('the chart plots the measurements', (tester) async {
    log.measurements.addAll({_daysAgo(0): 98, _daysAgo(9): 100});
    await pump(tester);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.lineBarsData.single.spots.map((s) => s.y), [100, 98]);
  });

  testWidgets('a write that fails is reported, and nothing is lost', (
    tester,
  ) async {
    log.measurements[_daysAgo(0)] = 98.5;
    log.failsToWrite = true;
    await pump(tester);

    await add(tester, '97');
    expect(find.text(l10nEn.waistSaveError), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.waistSaveError), findsOneWidget);
    expect(find.text(l10nEn.undoLabel), findsNothing);
    expect(find.widgetWithText(ListTile, '98.5 cm'), findsOneWidget);
    expect(profile.reloads, 0);
  });

  for (final measured in [false, true]) {
    testWidgets('fits a narrow phone at a large font, '
        '${measured ? 'with' : 'without'} measurements', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      if (measured) {
        log.measurements.addAll({_daysAgo(0): 98.5, _daysAgo(9): 99});
      }
      await pump(tester, locale: const Locale('de'), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  }
}
