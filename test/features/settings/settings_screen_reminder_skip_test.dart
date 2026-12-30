import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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

// #538: the switch under the daily reminder that leaves it out on days with
// food logged.

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  _FakeSettingsBloc(this.state);

  @override
  final SettingsState state;

  int loads = 0;

  @override
  Stream<SettingsState> get stream => const Stream<SettingsState>.empty();

  @override
  void add(SettingsEvent event) => loads++;
}

class _FakeScheduler extends Fake implements DailyReminderScheduler {
  final saved = <(bool, Locale)>[];

  @override
  Future<void> setSkipsLoggedDays(bool skips, {required Locale locale}) async =>
      saved.add((skips, locale));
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
  late _FakeSettingsBloc bloc;
  late _FakeScheduler scheduler;

  Future<void> pump(
    WidgetTester tester, {
    required bool reminder,
    bool skips = false,
  }) async {
    bloc = _FakeSettingsBloc(
      SettingsLoadedState(
        '1.0.0',
        false,
        AppThemeEntity.system,
        false,
        notificationsEnabled: reminder,
        reminderSkipsLoggedDays: skips,
      ),
    );
    scheduler = _FakeScheduler();
    final credentials = AiCredentialStorage(_EmptyStorage());
    GetIt.instance
      ..registerSingleton<DailyTotalsService>(FakeDailyTotalsService())
      ..registerSingleton<SettingsBloc>(bloc)
      ..registerSingleton<DailyReminderScheduler>(scheduler)
      ..registerSingleton<ProfileBloc>(_FakeProfileBloc())
      ..registerSingleton<HomeBloc>(_FakeHomeBloc())
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<TrendsBloc>(_FakeTrendsBloc())
      ..registerSingleton<NotificationService>(NotificationService())
      ..registerSingleton<AiCredentialStorage>(credentials)
      ..registerSingleton<AiEndpointProbeRunner>(
        AiEndpointProbeRunner(credentials, _FakeProber()),
      );
    // The whole list fits, so every row is built.
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  tearDown(() => locator.reset());

  Finder row() => find.bySemanticsIdentifier('settings-reminder-skip-logged');
  bool valueOf(WidgetTester tester) => tester
      .widget<SwitchListTile>(
        find.descendant(of: row(), matching: find.byType(SwitchListTile)),
      )
      .value;

  testWidgets('is not offered while the reminder is off', (tester) async {
    await pump(tester, reminder: false, skips: true);
    expect(find.text('Daily Reminder'), findsWidgets);
    expect(row(), findsNothing);
  });

  testWidgets('is off by default and saves the choice', (tester) async {
    await pump(tester, reminder: true);
    expect(valueOf(tester), isFalse);
    final loadsBefore = bloc.loads;

    await tester.tap(row());
    await tester.pumpAndSettle();

    expect(scheduler.saved, [(true, const Locale('en'))]);
    expect(bloc.loads, loadsBefore + 1);
  });

  testWidgets('shows a saved choice', (tester) async {
    await pump(tester, reminder: true, skips: true);
    expect(valueOf(tester), isTrue);
  });
}
