import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/fasting_session_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/fasting/data/data_source/fasting_data_source.dart';
import 'package:opennutritracker/features/fasting/data/repository/fasting_repository.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_notification_platform.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// Hands out the fasting box of whichever profile is active.
class _ProfilesDBProvider extends FakeHiveDBProvider {
  _ProfilesDBProvider(this._fastingBoxes) : super(activeProfileId: 'a');

  final Map<String, Box<FastingSessionDBO>> _fastingBoxes;

  @override
  Box<FastingSessionDBO> get fastingBox => _fastingBoxes[activeProfileId]!;
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  bool acknowledged = true;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    fastingWarningAcknowledged: acknowledged,
  );

  @override
  Future<void> setFastingWarningAcknowledged(bool value) async =>
      acknowledged = value;
}

Finder _byIdentifier(String id) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == id,
);

final _startButton = find.descendant(
  of: _byIdentifier('fasting-start'),
  matching: find.byType(FilledButton),
);

/// The phone holds one "fast complete" notification for all profiles, so the
/// screen may only cancel it when it belongs to the active one.
void main() {
  late FakeNotificationPlatform platform;
  late _ProfilesDBProvider db;
  late _FakeConfigRepository config;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    Future<Box<FastingSessionDBO>> open(String profile) =>
        Hive.openBox('fasting_alarm_$profile', bytes: Uint8List(0));
    db = _ProfilesDBProvider({'a': await open('a'), 'b': await open('b')});
    platform = FakeNotificationPlatform();
    config = _FakeConfigRepository();
    final repository = FastingRepository(FastingDataSource(db));
    locator
      ..registerSingleton(repository)
      ..registerSingleton(NotificationService())
      ..registerFactory(
        () => FastingBloc(
          GetConfigUsecase(config),
          GetActiveFastingSessionUseCase(repository),
          StartFastingUseCase(repository),
          CancelFastingUseCase(repository),
          CompleteFastingUseCase(repository),
          AcknowledgeFastingWarningUseCase(config),
        ),
      );
  });

  tearDown(() async {
    await locator.reset();
    await Hive.close();
  });

  /// A plain [testWidgets], except that the platform override it sets has to
  /// be gone before the body returns.
  void alarmTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        platform.install();
        try {
          await body(tester);
        } finally {
          await tester.pumpWidget(const SizedBox());
          platform.uninstall();
        }
      });

  /// Not `pumpAndSettle`: a running fast rebuilds the screen every second.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> openScreen(WidgetTester tester, String profile) async {
    db.activeProfileId = profile;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: FastingScreen(),
      ),
    );
    await settle(tester);
  }

  Future<void> start(WidgetTester tester) async {
    await tester.tap(_startButton);
    await settle(tester);
  }

  Future<void> end(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.fastingCancel));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: _byIdentifier('fasting-cancel-confirm'),
        matching: find.byType(TextButton),
      ),
    );
    await settle(tester);
    expect(_startButton, findsOneWidget, reason: 'the fast has ended');
  }

  String sessionOf(String profile) => db._fastingBoxes[profile]!.values.last.id;

  Object? alarm() => platform.pending[1]?['payload'];

  alarmTest("opening the screen without a fast keeps another profile's "
      'alarm', (tester) async {
    await openScreen(tester, 'a');
    await start(tester);
    expect(alarm(), sessionOf('a'), reason: 'setup');

    await openScreen(tester, 'b');
    expect(_startButton, findsOneWidget);
    expect(alarm(), sessionOf('a'));
  });

  alarmTest('so does accepting the warning on the first visit', (tester) async {
    await openScreen(tester, 'a');
    await start(tester);

    config.acknowledged = false;
    await openScreen(tester, 'b');
    await tester.tap(find.text(l10nEn.fastingWarningAccept));
    await settle(tester);
    expect(_startButton, findsOneWidget);
    expect(alarm(), sessionOf('a'));
  });

  alarmTest('ending the own fast cancels its alarm', (tester) async {
    await openScreen(tester, 'a');
    await start(tester);
    expect(alarm(), isNotNull, reason: 'setup');

    await end(tester);
    expect(alarm(), isNull);
  });

  alarmTest("ending the own fast keeps another profile's alarm", (
    tester,
  ) async {
    await openScreen(tester, 'b');
    await start(tester);
    await openScreen(tester, 'a');
    await start(tester);
    // Without the permission B's fast does not take the alarm back.
    platform.permissionGranted = false;
    await openScreen(tester, 'b');
    expect(alarm(), sessionOf('a'), reason: 'setup');

    await end(tester);
    expect(alarm(), sessionOf('a'));
  });

  alarmTest('a cancel that failed is made up for on the next visit', (
    tester,
  ) async {
    await openScreen(tester, 'a');
    await start(tester);

    platform.failNextCancel = true;
    await end(tester);
    expect(tester.takeException(), isNull);
    expect(alarm(), sessionOf('a'), reason: 'the plugin refused');

    await openScreen(tester, 'a');
    expect(alarm(), isNull);
  });
}
