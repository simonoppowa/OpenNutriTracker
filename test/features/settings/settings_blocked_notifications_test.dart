import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_daily_totals_service.dart';
import '../../helpers/fake_notification_platform.dart';
import '../../helpers/test_l10n.dart';

// The reminder is on, but the phone blocks the app's notifications: the
// reminder row has to say so, for as long as that is the case.

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  _FakeSettingsBloc(bool reminder) : state = _state(reminder);

  static SettingsState _state(bool reminder) => SettingsLoadedState(
    '1.0.0',
    false,
    AppThemeEntity.system,
    false,
    notificationsEnabled: reminder,
    notificationHour: 19,
    notificationMinute: 30,
  );

  @override
  SettingsState state;

  final _states = StreamController<SettingsState>.broadcast();

  @override
  Stream<SettingsState> get stream => _states.stream;

  void showReminder(bool on) => _states.add(state = _state(on));

  @override
  void add(SettingsEvent event) {}
}

/// Saves the switch the way the app does: Settings then shows what is saved.
class _FakeScheduler extends Fake implements DailyReminderScheduler {
  _FakeScheduler(this._bloc);

  final _FakeSettingsBloc _bloc;

  @override
  Future<void> setEnabled(bool enabled, {required Locale locale}) async =>
      _bloc.showReminder(enabled);
}

class _FakeProfileBloc extends Fake implements ProfileBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {}

class _FakeTrendsBloc extends Fake implements TrendsBloc {}

class _EmptyStorage implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProber extends Fake implements AiEndpointProber {}

void main() {
  late FakeNotificationPlatform platform;
  late _FakeSettingsBloc bloc;

  setUp(() => platform = FakeNotificationPlatform());
  tearDown(() => locator.reset());

  Future<void> pump(
    WidgetTester tester, {
    bool reminder = true,
    double width = 540,
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    bloc = _FakeSettingsBloc(reminder);
    final credentials = AiCredentialStorage(_EmptyStorage());
    GetIt.instance
      ..registerSingleton<NotificationService>(NotificationService())
      ..registerSingleton<SettingsBloc>(bloc)
      ..registerSingleton<DailyReminderScheduler>(_FakeScheduler(bloc))
      ..registerSingleton<ProfileBloc>(_FakeProfileBloc())
      ..registerSingleton<HomeBloc>(_FakeHomeBloc())
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<TrendsBloc>(_FakeTrendsBloc())
      ..registerSingleton<DailyTotalsService>(FakeDailyTotalsService())
      ..registerSingleton<AiCredentialStorage>(credentials)
      ..registerSingleton<AiEndpointProbeRunner>(
        AiEndpointProbeRunner(credentials, _FakeProber()),
      );
    // The whole list fits, so every row is built.
    tester.view.physicalSize = Size(width, 30000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const SettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> leaveAndReturn(
    WidgetTester tester, {
    void Function()? whileAway,
  }) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    whileAway?.call();
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  final hint = find.text(l10nEn.notificationsPermissionDeniedSnack);
  final time = find.text(l10nEn.settingsNotificationsTimeLabel('19:30'));
  final reminderRow = find.ancestor(
    of: find.byIcon(Icons.notifications_rounded),
    matching: find.byType(SwitchListTile),
  );
  bool switchedOn(WidgetTester tester) =>
      tester.widget<SwitchListTile>(reminderRow).value;

  /// Runs [body] as if on [target], whose override must be gone again before
  /// the test ends.
  void testOn(
    TargetPlatform target,
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) => testWidgets('${target.name}: $description', (tester) async {
    platform.install(platform: target);
    try {
      await body(tester);
    } finally {
      platform.uninstall();
    }
  });

  for (final target in [TargetPlatform.android, TargetPlatform.iOS]) {
    testOn(target, 'no hint while notifications are allowed', (tester) async {
      await pump(tester);

      expect(hint, findsNothing);
      expect(time, findsNWidgets(2));
    });

    testOn(target, 'blocked: the row says so and stays on', (tester) async {
      platform.permissionGranted = false;
      await pump(tester);

      expect(find.descendant(of: reminderRow, matching: hint), findsOneWidget);
      expect(switchedOn(tester), isTrue);
      expect(time, findsOneWidget, reason: 'the time row keeps the time');
      expect(platform.permissionRequests, 0);
    });

    testOn(target, 'the hint follows a change made in the phone settings', (
      tester,
    ) async {
      await pump(tester);

      await leaveAndReturn(
        tester,
        whileAway: () => platform.permissionGranted = false,
      );
      expect(hint, findsOneWidget);

      await leaveAndReturn(
        tester,
        whileAway: () => platform.permissionGranted = true,
      );
      expect(hint, findsNothing);
      expect(time, findsNWidgets(2));
      expect(platform.permissionRequests, 0);
    });

    testOn(target, 'no hint when the permission cannot be read', (
      tester,
    ) async {
      platform.permissionCheck = () =>
          throw PlatformException(code: 'unavailable');
      await pump(tester);
      expect(hint, findsNothing);

      platform.permissionCheck = () => null;
      await leaveAndReturn(tester);
      expect(hint, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testOn(target, 'a hint goes away when a later read fails', (tester) async {
      platform.permissionGranted = false;
      await pump(tester);
      expect(hint, findsOneWidget);

      platform.permissionCheck = () =>
          throw PlatformException(code: 'unavailable');
      await leaveAndReturn(tester);
      expect(hint, findsNothing);
    });

    testOn(target, 'nothing is read or shown while the reminder is off', (
      tester,
    ) async {
      platform.permissionGranted = false;
      await pump(tester, reminder: false);
      await leaveAndReturn(tester);

      expect(hint, findsNothing);
      expect(platform.calls, isEmpty);
    });

    testOn(target, 'switching the reminder off and on again reads anew', (
      tester,
    ) async {
      platform.permissionGranted = false;
      await pump(tester);
      expect(hint, findsOneWidget);

      await tester.tap(reminderRow);
      await tester.pumpAndSettle();
      expect(switchedOn(tester), isFalse);
      expect(hint, findsNothing);

      platform.permissionGranted = true;
      await tester.tap(reminderRow);
      await tester.pumpAndSettle();
      expect(switchedOn(tester), isTrue);
      expect(hint, findsNothing);
      expect(time, findsNWidgets(2));
    });
  }

  testOn(TargetPlatform.iOS, 'quiet delivery is not blocked', (tester) async {
    platform
      ..permissionGranted = false
      ..provisional = true;
    await pump(tester);

    expect(hint, findsNothing);
  });

  testOn(TargetPlatform.android, 'leaving Settings during a read is fine', (
    tester,
  ) async {
    await pump(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'de', 'hu']) {
    testOn(TargetPlatform.android, 'fits 320 px with large text: $language', (
      tester,
    ) async {
      platform.permissionGranted = false;
      await pump(tester, width: 320, textScale: 2, locale: Locale(language));

      final text = find.descendant(
        of: reminderRow,
        matching: find.text(
          lookupS(Locale(language)).notificationsPermissionDeniedSnack,
        ),
      );
      expect(text, findsOneWidget);
      final row = tester.getRect(reminderRow);
      final box = tester.getRect(text);
      expect(box.left, greaterThanOrEqualTo(row.left));
      expect(box.right, lessThanOrEqualTo(row.right));
      expect(box.bottom, lessThanOrEqualTo(row.bottom));
    });
  }
}
