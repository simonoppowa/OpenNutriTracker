import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/fasting/data/repository/fasting_repository.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_notification_platform.dart';
import '../../helpers/test_l10n.dart';

// A fast started while the phone blocks notifications gets no alarm, and the
// user has to be told.

class _FakeFastingRepository extends Fake implements FastingRepository {
  FastingSessionEntity? active;

  @override
  Future<void> addSession(FastingSessionEntity session) async =>
      active = session;

  @override
  Future<void> updateSession(FastingSessionEntity session) async =>
      active = null;

  @override
  Future<FastingSessionEntity?> getActiveSession() async => active;

  // Not used on `develop`; #1892 asks for them when no fast is running.
  @override
  Future<List<FastingSessionEntity>> allSessions() async => [?active];
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    fastingWarningAcknowledged: true,
  );
}

Finder _byIdentifier(String id) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == id,
);

void main() {
  late FakeNotificationPlatform platform;
  late _FakeFastingRepository repository;

  setUp(() {
    platform = FakeNotificationPlatform();
    repository = _FakeFastingRepository();
    final config = _FakeConfigRepository();
    locator
      ..registerFactory<FastingBloc>(
        () => FastingBloc(
          GetConfigUsecase(config),
          GetActiveFastingSessionUseCase(repository),
          StartFastingUseCase(repository),
          CancelFastingUseCase(repository),
          CompleteFastingUseCase(repository),
          AcknowledgeFastingWarningUseCase(config),
        ),
      )
      ..registerSingleton<FastingRepository>(repository)
      ..registerSingleton<NotificationService>(NotificationService());
  });

  tearDown(() => locator.reset());

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const FastingScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    await tester.tap(_byIdentifier('fasting-start'));
    await tester.pumpAndSettle();
  }

  Future<void> leaveAndReturn(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  final message = find.text(l10nEn.notificationsPermissionDeniedSnack);
  final endButton = _byIdentifier('fasting-cancel');

  void testOn(
    TargetPlatform target,
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) => testWidgets('${target.name}: $description', (tester) async {
    platform.install(platform: target);
    try {
      await body(tester);
      await close(tester);
    } finally {
      platform.uninstall();
    }
  });

  for (final target in [TargetPlatform.android, TargetPlatform.iOS]) {
    testOn(target, 'allowed: the alarm is set, without a message', (
      tester,
    ) async {
      await open(tester);
      await start(tester);

      expect(endButton, findsOneWidget);
      expect(platform.pending.keys, [1]);
      expect(message, findsNothing);
    });

    testOn(target, 'blocked: the fast runs and the message comes once', (
      tester,
    ) async {
      platform.permissionGranted = false;
      await open(tester);
      expect(message, findsNothing);
      await start(tester);

      expect(repository.active, isNotNull);
      expect(endButton, findsOneWidget);
      expect(platform.pending, isEmpty);
      expect(platform.permissionRequests, 1);
      expect(message, findsOneWidget);

      // Gone after a while, and the running clock does not bring it back.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(message, findsNothing);

      // Nor does opening the screen again.
      await close(tester);
      await open(tester);
      expect(endButton, findsOneWidget);
      expect(message, findsNothing);
    });

    testOn(
      target,
      'blocked, then allowed in the phone settings: the alarm is '
      'set on the way back',
      (tester) async {
        platform.permissionGranted = false;
        await open(tester);
        await start(tester);

        await leaveAndReturn(tester);
        expect(platform.pending, isEmpty, reason: 'still blocked');
        expect(platform.permissionRequests, 1, reason: 'not asked again');

        platform.permissionGranted = true;
        await leaveAndReturn(tester);
        expect(platform.pending.keys, [1]);

        platform.pending.clear();
        await leaveAndReturn(tester);
        expect(platform.pending, isEmpty, reason: 'set once');
      },
    );

    testOn(target, 'blocked, then allowed after the fast was ended: no alarm', (
      tester,
    ) async {
      platform.permissionGranted = false;
      await open(tester);
      await start(tester);
      await tester.tap(endButton);
      await tester.pumpAndSettle();
      await tester.tap(_byIdentifier('fasting-cancel-confirm'));
      await tester.pumpAndSettle();

      platform.permissionGranted = true;
      await leaveAndReturn(tester);
      expect(platform.pending, isEmpty);
    });

    testOn(target, 'blocked: the next fast says so again', (tester) async {
      platform.permissionGranted = false;
      await open(tester);
      await start(tester);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(endButton);
      await tester.pumpAndSettle();
      await tester.tap(_byIdentifier('fasting-cancel-confirm'));
      await tester.pumpAndSettle();
      expect(message, findsNothing);

      await start(tester);
      expect(message, findsOneWidget);
    });

    testOn(
      target,
      'the fast runs without a message when the permission '
      'cannot be read',
      (tester) async {
        platform
          ..permissionGranted = false
          ..permissionCheck = () =>
              throw PlatformException(code: 'unavailable');
        await open(tester);
        await start(tester);

        expect(endButton, findsOneWidget);
        expect(message, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('no message on a platform the plugin does not cover', (
    tester,
  ) async {
    platform.install();
    debugDefaultTargetPlatformOverride = TargetPlatform.fuchsia;
    try {
      await open(tester);
      await start(tester);

      expect(endButton, findsOneWidget);
      expect(message, findsNothing);
      await close(tester);
    } finally {
      platform.uninstall();
    }
  });
}
