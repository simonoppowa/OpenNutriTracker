import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/demo/demo_seeder.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

/// Stands in for the OS, which holds the alarm whatever the app stores.
class _FakeNotifications extends Fake implements NotificationService {
  bool reminderPending = false;

  /// The fast the one fasting alarm is set for.
  String? fastPending;
  bool failsOnFasts = false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> scheduleDailyReminder({
    required int hour,
    required int minute,
    required String title,
    required String body,
    required String channelName,
    required String channelDescription,
  }) async => reminderPending = true;

  @override
  Future<void> cancelDailyReminder() async => reminderPending = false;

  @override
  Future<bool> isDailyReminderPending() async => reminderPending;

  @override
  Future<void> cancelFastingCompleteOf(Set<String> sessionIds) async {
    if (failsOnFasts) throw StateError('notification plugin unavailable');
    if (sessionIds.contains(fastPending)) fastPending = null;
  }

  @override
  Future<void> cancelAllScheduled() async {
    reminderPending = false;
    fastPending = null;
  }
}

/// The AI key, the daily reminder and the "you left a tip" line belong to
/// every profile, and neither "Try Demo" nor the demo banner says it would
/// clear them. Runs on the app's own locator and encrypted boxes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late _FakeNotifications notifications;

  /// The notification plugin is the one part that cannot run here.
  Future<void> startApp() async {
    await initLocator();
    locator.allowReassignment = true;
    locator.registerSingleton<NotificationService>(notifications);
    locator.allowReassignment = false;
  }

  Future<void> stopApp() async {
    await locator.reset();
    await Supabase.instance.dispose();
    await Hive.close();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_demo_settings_test_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    // Supabase reads its stored session at start-up.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/shared_preferences'),
          (call) async => call.method == 'getAll' ? <String, Object>{} : true,
        );
    notifications = _FakeNotifications();
    await startApp();
  });

  tearDown(() async {
    await stopApp();
    await dir.delete(recursive: true);
  });

  HiveDBProvider db() => locator<HiveDBProvider>();
  AiCredentialStorage ai() => locator<AiCredentialStorage>();
  ConfigRepository configs() => locator<ConfigRepository>();

  Future<void> tryDemo() => seedDemoData(DemoSeedOptions.onboarding);

  Future<void> addAndOpenProfile() async {
    final profile = await locator<CreateProfileUsecase>().createProfile(
      name: 'Second',
    );
    await locator<SwitchProfileUsecase>().switchProfile(profile);
  }

  /// An AI provider in use, the reminder on at 18:30 and a tip left.
  Future<void> storeSharedSettings() async {
    await ai().writeApiKey('test-key', provider: AiProvider.anthropic);
    await ai().setTermsAccepted(true);
    await ai().setEnabled(true);
    await configs().setNotificationTime(18, 30);
    await locator<DailyReminderScheduler>().setEnabled(
      true,
      locale: const Locale('en'),
    );
    await configs().setHasLeftTip();
  }

  Future<void> expectSharedSettings({required bool kept}) async {
    expect(
      await ai().readApiKey(provider: AiProvider.anthropic),
      kept ? 'test-key' : isNull,
      reason: 'AI key',
    );
    expect(await ai().isEnabled(), kept, reason: 'AI switched on');
    expect(await ai().hasAcceptedTerms(), kept, reason: 'AI terms');
    final config = await configs().getConfig();
    expect(config.notificationsEnabled, kept, reason: 'reminder setting');
    expect(config.notificationHour, 18);
    expect(config.notificationMinute, 30);
    expect(notifications.reminderPending, kept, reason: 'reminder alarm');
    expect(await configs().getHasLeftTip(), kept, reason: 'tip line');
  }

  /// Everything the demo stored for its own profile is gone.
  Future<void> expectBlankProfile() async {
    expect((await configs().getConfig()).isDemoData, isFalse);
    expect(db().userBox.values, isEmpty);
    expect(db().intakeBox.values, isEmpty);
    expect(db().userActivityBox.values, isEmpty);
    expect(db().trackedDayBox.values, isEmpty);
    expect(db().weightLogBox.values, isEmpty);
    expect(db().waterIntakeBox.values, isEmpty);
    expect(db().fastingBox.values, isEmpty);
    expect(db().recipeBox.values, isEmpty);
    expect(locator<GetProfilesUsecase>().getActiveProfile()!.name, isEmpty);
  }

  group('with another profile on the device', () {
    late ProfileEntity first;

    setUp(() async {
      first = locator<GetProfilesUsecase>().getActiveProfile()!;
      await storeSharedSettings();
      await addAndOpenProfile();
      await expectSharedSettings(kept: true);
    });

    test('trying the demo keeps what every profile shares', () async {
      await tryDemo();

      expect(db().intakeBox.values, isNotEmpty);
      await expectSharedSettings(kept: true);
    });

    test('leaving it keeps that too, and clears the demo profile', () async {
      await tryDemo();
      await storeSharedSettings();

      await exitDemoMode();

      await expectSharedSettings(kept: true);
      await expectBlankProfile();
      await locator<SwitchProfileUsecase>().switchProfile(first);
      await expectSharedSettings(kept: true);
    });

    test('leaving cancels the alarm of a demo fast', () async {
      await tryDemo();
      final fast = db().fastingBox.values.singleWhere(
        (session) => session.completedAt == null && session.cancelledAt == null,
      );
      notifications.fastPending = fast.id;

      await exitDemoMode();

      expect(notifications.fastPending, isNull);
    });

    test("the alarm of another profile's fast stays", () async {
      notifications.fastPending = 'fast-of-the-first-profile';

      await tryDemo();
      await exitDemoMode();

      expect(notifications.fastPending, 'fast-of-the-first-profile');
    });

    test('an alarm that cannot be cancelled does not keep the demo', () async {
      await tryDemo();
      notifications.failsOnFasts = true;

      await exitDemoMode();

      await expectBlankProfile();
    });

    test('leaving it twice changes nothing more', () async {
      await tryDemo();
      await exitDemoMode();
      await exitDemoMode();

      await expectSharedSettings(kept: true);
      await expectBlankProfile();
    });

    test('an exit that fails halfway keeps it, and can be repeated', () async {
      await tryDemo();
      // A box that cannot be written to, as with a failing disk.
      await db().fastingBox.close();

      await expectLater(exitDemoMode(), throwsA(isA<HiveError>()));
      await expectSharedSettings(kept: true);

      await stopApp();
      await startApp();
      expect(db().fastingBox.values, isNotEmpty);
      await exitDemoMode();
      await expectSharedSettings(kept: true);
      await expectBlankProfile();
    });

    test('"Reset profile data" still clears it for everyone', () async {
      await locator<DeleteAllUserDataUsecase>().deleteAll();

      await expectSharedSettings(kept: false);
    });

    test('a demo that fails to start keeps it', () async {
      await db().fastingBox.close();

      await expectLater(tryDemo(), throwsA(isA<HiveError>()));

      await expectSharedSettings(kept: true);
    });
  });

  group('with only the demo profile on the device', () {
    // Nobody else uses the settings, and whoever sets the profile up next
    // must not find a working key (#892).
    test('leaving clears the shared settings, as a reset does', () async {
      await tryDemo();
      await storeSharedSettings();

      await exitDemoMode();

      await expectSharedSettings(kept: false);
      await expectBlankProfile();
    });

    test('leaving twice clears them once and does not fail', () async {
      await tryDemo();
      await storeSharedSettings();

      await exitDemoMode();
      await exitDemoMode();

      await expectSharedSettings(kept: false);
      await expectBlankProfile();
    });
  });
}
