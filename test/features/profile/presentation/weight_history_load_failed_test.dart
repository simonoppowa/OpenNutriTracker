import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/weight_history_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_reload_blocs.dart';
import '../../../helpers/test_l10n.dart';

// When the weight history could not be read, the screen kept its progress
// circle for good. The real screen runs here over a store that fails on
// demand.

/// Everything the screen reads and writes. Each source fails while its flag
/// is set, and [gate] holds a load until the test lets it go on.
class _Store extends Fake
    implements
        ConfigRepository,
        GetWeightLogUsecase,
        AddWeightLogUsecase,
        DeleteWeightLogUsecase,
        GetUserUsecase {
  _Store([List<WeightLogEntity> entries = const []]) : entries = [...entries];

  final List<WeightLogEntity> entries;
  double weightKg = 80;
  bool configFails = false;
  bool logFails = false;
  bool userFails = false;
  bool deleteFails = false;
  Completer<void>? gate;

  /// What deleting today's reading sets the current weight back to, before
  /// the row itself goes.
  double? weightAfterDelete;

  @override
  Future<ConfigEntity> getConfig() async {
    await gate?.future;
    if (configFails) throw StateError('settings not readable');
    return const ConfigEntity(false, false, false, AppThemeEntity.system);
  }

  @override
  Future<List<WeightLogEntity>> getAllEntries() async {
    if (logFails) throw StateError('weight log not readable');
    return List.of(entries);
  }

  @override
  Future<UserEntity> getUserData() async {
    if (userFails) throw StateError('profile not readable');
    return UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight
      ..weightKG = weightKg;
  }

  @override
  Future<void> addEntry(WeightLogEntity entry) async => entries.add(entry);

  @override
  Future<void> deleteEntry(WeightLogEntity entry) async {
    weightKg = weightAfterDelete ?? weightKg;
    if (deleteFails) throw StateError('row not deleted');
    entries.remove(entry);
  }
}

class _RecordingProfileBloc extends Fake implements ProfileBloc {
  final weights = <double>[];

  @override
  Future<void> updateUser(UserEntity userEntity) async =>
      weights.add(userEntity.weightKG!);
}

List<WeightLogEntity> _readings() {
  final now = DateTime.now();
  return [
    for (final (ago, kg) in [(0, 80.0), (3, 82.0)])
      WeightLogEntity(
        date: DateTime(now.year, now.month, now.day - ago),
        weightKg: kg,
      ),
  ];
}

final _spinner = find.byType(CircularProgressIndicator);
final _error = find.text(l10nEn.errorLoadingData);
final _retry = find.bySemanticsIdentifier('weight-history-retry');
final _add = find.bySemanticsIdentifier('weight-history-add');
final _deleteError = find.text(l10nEn.customMealsChangeFailedSnackbar);

Widget _app(_Store store, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: S.supportedLocales,
  home: WeightHistoryScreen(
    getUsecase: store,
    addUsecase: store,
    deleteUsecase: store,
    configRepository: store,
    getUserUsecase: store,
  ),
);

/// Not pumpAndSettle: a progress circle that stays would time it out.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

List<LogRecord> _recordErrors() {
  final records = <LogRecord>[];
  final subscription = Logger.root.onRecord
      .where((record) => record.level >= Level.SEVERE)
      .listen(records.add);
  addTearDown(subscription.cancel);
  return records;
}

void main() {
  late _RecordingProfileBloc profileBloc;

  setUp(() {
    ReloadRecorder().register();
    profileBloc = _RecordingProfileBloc();
    locator.registerSingleton<ProfileBloc>(profileBloc);
  });
  tearDown(locator.reset);

  for (final (name, fail) in <(String, void Function(_Store, bool))>[
    ('settings', (store, fails) => store.configFails = fails),
    ('weight log', (store, fails) => store.logFails = fails),
    ('profile', (store, fails) => store.userFails = fails),
  ]) {
    testWidgets('$name not readable: shows the error, and Retry loads the '
        'history', (tester) async {
      final errors = _recordErrors();
      final store = _Store(_readings());
      fail(store, true);
      await tester.pumpWidget(_app(store));
      await _settle(tester);

      expect(_spinner, findsNothing);
      expect(_error, findsOneWidget);
      expect(find.text(l10nEn.weightHistoryNoEntries), findsNothing);
      // It would open on a made-up weight and unit.
      expect(_add, findsNothing);
      expect(errors, hasLength(1));
      expect(errors.single.error, isA<StateError>());
      expect(errors.single.stackTrace, isNotNull);

      // Still failing: the error comes back.
      store.gate = Completer();
      await tester.tap(_retry);
      await tester.pump();
      expect(_spinner, findsOneWidget);
      expect(_error, findsNothing);
      store.gate!.complete();
      await _settle(tester);
      expect(_spinner, findsNothing);
      expect(_error, findsOneWidget);

      fail(store, false);
      await tester.tap(_retry);
      await _settle(tester);
      expect(_error, findsNothing);
      expect(_spinner, findsNothing);
      expect(find.byType(LineChart), findsOneWidget);
      expect(find.text('80 ${l10nEn.kgLabel}'), findsOneWidget);
      expect(find.text('82 ${l10nEn.kgLabel}'), findsOneWidget);
      expect(_add, findsOneWidget);
    });
  }

  testWidgets('a history that loads shows no error', (tester) async {
    await tester.pumpWidget(_app(_Store(_readings())));
    await _settle(tester);

    expect(_error, findsNothing);
    expect(find.byType(LineChart), findsOneWidget);
    expect(_add, findsOneWidget);
  });

  testWidgets('an empty history is not an error', (tester) async {
    await tester.pumpWidget(_app(_Store()));
    await _settle(tester);

    expect(_error, findsNothing);
    expect(find.text(l10nEn.weightHistoryNoEntries), findsOneWidget);
    expect(_add, findsOneWidget);
  });

  for (final fails in [false, true]) {
    testWidgets('closing the screen while it loads is safe when the load '
        '${fails ? 'fails' : 'works'}', (tester) async {
      final store = _Store(_readings())
        ..gate = Completer()
        ..logFails = fails;
      await tester.pumpWidget(_app(store));
      await tester.pump();
      expect(_spinner, findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      store.gate!.complete();
      await _settle(tester);

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the error and Retry fit 320 px with large German text', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 480)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final store = _Store(_readings())..logFails = true;
    await tester.pumpWidget(_app(store, locale: const Locale('de')));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    final german = lookupS(const Locale('de'));
    expect(find.text(german.retryLabel), findsOneWidget);
    store.logFails = false;
    await tester.ensureVisible(_retry);
    await tester.pump();
    await tester.tap(_retry);
    await _settle(tester);
    expect(find.text(german.errorLoadingData), findsNothing);
    expect(find.text(german.weightHistoryAddEntry), findsOneWidget);
  });

  group('a delete', () {
    Future<void> deleteToday(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, '80 ${l10nEn.kgLabel}'),
          matching: find.byIcon(Icons.delete_outline),
        ),
      );
      await _settle(tester);
    }

    testWidgets('that fails says so, keeps the row and can be tried again', (
      tester,
    ) async {
      final errors = _recordErrors();
      final store = _Store(_readings())..deleteFails = true;
      await tester.pumpWidget(_app(store));
      await _settle(tester);
      await deleteToday(tester);

      expect(_deleteError, findsOneWidget);
      expect(find.text('80 ${l10nEn.kgLabel}'), findsOneWidget);
      expect(errors, hasLength(1));
      expect(profileBloc.weights, isEmpty);

      store.deleteFails = false;
      await deleteToday(tester);
      expect(find.text('80 ${l10nEn.kgLabel}'), findsNothing);
      expect(find.text('82 ${l10nEn.kgLabel}'), findsOneWidget);
    });

    testWidgets('that fails after the current weight was set back still '
        'tells the other pages', (tester) async {
      final store = _Store(_readings())
        ..deleteFails = true
        ..weightAfterDelete = 82;
      await tester.pumpWidget(_app(store));
      await _settle(tester);
      await deleteToday(tester);

      expect(_deleteError, findsOneWidget);
      expect(profileBloc.weights, [82]);
    });

    testWidgets('that works with a failing reload shows the error, not the '
        'old rows', (tester) async {
      final store = _Store(_readings());
      await tester.pumpWidget(_app(store));
      await _settle(tester);
      store.logFails = true;
      await deleteToday(tester);

      expect(_deleteError, findsNothing);
      expect(_error, findsOneWidget);
      expect(find.byType(ListTile), findsNothing);

      store.logFails = false;
      await tester.tap(_retry);
      await _settle(tester);
      expect(find.text('80 ${l10nEn.kgLabel}'), findsNothing);
      expect(find.text('82 ${l10nEn.kgLabel}'), findsOneWidget);
    });
  });
}
