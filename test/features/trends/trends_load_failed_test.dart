import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';

// When Trends could not read its data the page kept its progress circle for
// good. The real bloc and page run here over sources that fail on demand.

class _Config extends Fake implements GetConfigUsecase {
  /// What each load waits for, in order; a load past the end starts at once.
  final gates = <Completer<void>>[];
  bool fails = false;
  int loads = 0;

  @override
  Future<ConfigEntity> getConfig() async {
    final gate = loads < gates.length ? gates[loads] : null;
    loads++;
    await gate?.future;
    if (fails) throw StateError('box closed');
    return const ConfigEntity(true, true, false, AppThemeEntity.system);
  }
}

class _TrackedDays extends Fake implements GetTrackedDayUsecase {
  int onTrackDays = 0;

  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async {
    final now = DateTime.now();
    return [
      for (var i = 0; i < onTrackDays; i++)
        TrackedDayEntity(
          day: DateTime(now.year, now.month, now.day - i),
          calorieGoal: 2000,
          caloriesTracked: 1900,
        ),
    ].where((d) => !d.day.isBefore(start) && !d.day.isAfter(end)).toList();
  }
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _NoWeight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

void main() {
  late _Config config;
  late _TrackedDays tracked;

  setUp(() {
    config = _Config();
    tracked = _TrackedDays();
    // Lazy, so it is created inside the test's fake clock.
    locator.registerLazySingleton<TrendsBloc>(
      () => TrendsBloc(tracked, _NoWeight(), _User(), config, _NoWater()),
    );
  });

  tearDown(() async => locator.reset());

  // Not pumpAndSettle: it never returns while the progress circle turns.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    Key? key,
    Size size = const Size(400, 4000),
    double textScale = 1,
    Locale? locale,
    TextDirection? textDirection,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (context, child) {
            final scaled = MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
            return textDirection == null
                ? scaled
                : Directionality(textDirection: textDirection, child: scaled);
          },
          home: Scaffold(body: TrendsPage(key: key)),
        ),
      ),
    );
    await settle(tester);
  }

  Finder retry() => find.bySemanticsIdentifier('trends-retry');
  final spinner = find.byType(CircularProgressIndicator);
  final rangeSelector = find.byType(SegmentedButton<int>);

  Finder streak(int days) => find.descendant(
    of: find.ancestor(
      of: find.text('day streak'),
      matching: find.byType(Column),
    ),
    matching: find.text('$days'),
  );

  void expectError() {
    expect(find.byType(ErrorDialog), findsOneWidget);
    expect(find.text('Error while loading trends'), findsOneWidget);
    expect(find.textContaining('box closed'), findsNothing);
    expect(retry(), findsOneWidget);
    expect(spinner, findsNothing);
    expect(rangeSelector, findsNothing);
  }

  int selectedRange(WidgetTester tester) =>
      tester.widget<SegmentedButton<int>>(rangeSelector).selected.single;

  testWidgets('a failing first load shows the error instead of a progress '
      'circle that never ends', (tester) async {
    config.fails = true;
    await pumpPage(tester);
    expectError();
  });

  testWidgets('Retry shows progress, then the page once the data can be read', (
    tester,
  ) async {
    config
      ..fails = true
      ..gates.addAll([Completer()..complete(), Completer()]);
    await pumpPage(tester);
    expectError();

    config.fails = false;
    tracked.onTrackDays = 1;
    await tester.tap(retry());
    await settle(tester);
    expect(spinner, findsOneWidget);
    expect(retry(), findsNothing);

    config.gates.last.complete();
    await settle(tester);
    expect(find.byType(ErrorDialog), findsNothing);
    expect(spinner, findsNothing);
    expect(streak(1), findsWidgets);
    expect(selectedRange(tester), 7);
  });

  testWidgets('a Retry that fails again shows the error again, and the next '
      'one still works', (tester) async {
    config.fails = true;
    await pumpPage(tester);

    await tester.tap(retry());
    await settle(tester);
    expect(config.loads, 2);
    expectError();

    config.fails = false;
    await tester.tap(retry());
    await settle(tester);
    expect(find.byType(ErrorDialog), findsNothing);
    expect(rangeSelector, findsOneWidget);
  });

  testWidgets('a failed range change replaces the old charts, and Retry loads '
      'the picked range', (tester) async {
    tracked.onTrackDays = 1;
    await pumpPage(tester);
    expect(streak(1), findsWidgets);

    config.fails = true;
    await tester.tap(find.text('90d'));
    await settle(tester);
    expectError();
    expect(find.text('day streak'), findsNothing);

    config.fails = false;
    await tester.tap(retry());
    await settle(tester);
    expect(selectedRange(tester), 90);
  });

  testWidgets('a failed background reload does not leave the old numbers up', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.text('30d'));
    await settle(tester);

    config.fails = true;
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
    await settle(tester);
    expectError();

    // The next reload, after the user logs something, recovers by itself.
    config.fails = false;
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
    await settle(tester);
    expect(selectedRange(tester), 30);
  });

  testWidgets('an old load that fails late does not replace the newer page', (
    tester,
  ) async {
    config.gates.add(Completer());
    await pumpPage(tester);
    locator<TrendsBloc>().add(const LoadTrendsEvent(rangeDays: 90));
    await settle(tester);
    expect(selectedRange(tester), 90);

    config.fails = true;
    config.gates.first.complete();
    await settle(tester);
    expect(find.byType(ErrorDialog), findsNothing);
    expect(selectedRange(tester), 90);
  });

  testWidgets('an old load that succeeds late replaces neither the newer '
      'error nor the newer range', (tester) async {
    config.gates.addAll([Completer(), Completer()]);
    await pumpPage(tester);
    locator<TrendsBloc>().add(const LoadTrendsEvent(rangeDays: 90));
    await settle(tester);

    config.fails = true;
    config.gates[1].complete();
    await settle(tester);
    expectError();

    config.fails = false;
    config.gates[0].complete();
    await settle(tester);
    expectError();

    await tester.tap(retry());
    await settle(tester);
    expect(selectedRange(tester), 90);
  });

  testWidgets('after a profile switch a failed load shows nothing of the '
      'previous profile', (tester) async {
    tracked.onTrackDays = 3;
    await pumpPage(tester, key: const ValueKey('first profile'));
    expect(streak(3), findsWidgets);

    // The switch replaces the main screen; the bloc is a singleton and stays.
    config.fails = true;
    await pumpPage(tester, key: const ValueKey('second profile'));
    expectError();
    expect(find.text('day streak'), findsNothing);

    config.fails = false;
    tracked.onTrackDays = 0;
    await tester.tap(retry());
    await settle(tester);
    expect(streak(0), findsWidgets);
    expect(streak(3), findsNothing);
  });

  for (final (name, direction) in [
    ('left-to-right', TextDirection.ltr),
    ('right-to-left', TextDirection.rtl),
  ]) {
    testWidgets('the error fits a small $name screen at the largest text', (
      tester,
    ) async {
      config.fails = true;
      await pumpPage(
        tester,
        size: const Size(320, 480),
        textScale: 3.2,
        locale: const Locale('de'),
        textDirection: direction,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorDialog), findsOneWidget);

      await tester.ensureVisible(retry());
      await settle(tester);
      final button = tester.getRect(retry());
      expect(button.left, greaterThanOrEqualTo(0));
      expect(button.right, lessThanOrEqualTo(320));

      // Only that it reloads: the loaded cards themselves do not fit at this
      // size, with or without a failure before them.
      config.gates.addAll([Completer(), Completer()]);
      await tester.tap(retry());
      await settle(tester);
      expect(config.loads, 2);
      expect(spinner, findsOneWidget);
    });
  }
}
