import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';

class _SilentNotificationService extends NotificationService {
  @override
  Future<void> cancelAllScheduled() async {}
}

class _FakeWidgetStore extends Fake implements CalorieWidgetStore {
  int clears = 0;

  @override
  Future<void> clear() async => clears++;
}

class _FakeStorage extends Fake implements FlutterSecureStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<String?>.value();
}

TrackedDayDBO _row(DateTime day) => TrackedDayDBO(
  day: day,
  calorieGoal: 2000,
  caloriesTracked: 0,
  carbsGoal: 250,
  carbsTracked: 0,
  fatGoal: 70,
  fatTracked: 0,
  proteinGoal: 100,
  proteinTracked: 0,
);

/// The wipe against real boxes and a real switch: which profile it hits
/// depends on boxes the provider swaps in place, so a fake that swaps
/// nothing cannot tell a right wipe from a wrong one.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');

  late Directory directory;
  late HiveDBProvider provider;
  late _FakeWidgetStore widgetStore;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ont_wipe_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (_) async => directory.path);
    provider = HiveDBProvider();
    await provider.initHiveDB(Uint8List(32));
    widgetStore = _FakeWidgetStore();

    // Profile B, with a row of its own, then A, which is the one in use.
    await provider.openProfileBoxes('b', 'b');
    await ConfigDataSource(provider).initializeConfig();
    await provider.trackedDayBox.put('b-day', _row(DateTime(2026, 10, 5)));
    await provider.switchProfile('a', '');
    await ConfigDataSource(provider).initializeConfig();
    await provider.trackedDayBox.put('a-day', _row(DateTime(2026, 10, 4)));
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
  });

  DeleteAllUserDataUsecase usecase(
    Future<bool> Function(String) clear, {
    Future<void> Function()? forgetDailyTotals,
    Future<void> Function(String profileId)? forgetExportServer,
  }) => DeleteAllUserDataUsecase(
    provider,
    DailyReminderScheduler(
      ConfigRepository(ConfigDataSource(provider)),
      _SilentNotificationService(),
    ),
    AiCredentialStorage(_FakeStorage()),
    calorieWidgetStore: widgetStore,
    clearHealthExport: clear,
    forgetDailyTotals: forgetDailyTotals,
    forgetExportServer: forgetExportServer,
  );

  test('a switch while the export is cleared does not move the wipe to the '
      'profile switched to', () async {
    final cleared = <String>[];
    final result = await usecase((profileId) async {
      cleared.add(profileId);
      await provider.switchProfile('b', 'b');
      return false;
    }).deleteAll();

    expect(cleared, ['a']);
    expect(result, isFalse);
    expect(provider.activeProfileId, 'b');
    expect(provider.trackedDayBox.keys, ['b-day']);
    // The widget shows the profile in use, which is not the one wiped.
    expect(widgetStore.clears, 0);

    await provider.switchProfile('a', '');
    expect(provider.trackedDayBox.isEmpty, isTrue);
    expect(provider.configBox.isEmpty, isTrue);
  });

  test('a switch while the export is cleared does not stop the daily totals '
      'of the profile switched to', () async {
    final stoppedOn = <String>[];
    await usecase(
      (_) async {
        await provider.switchProfile('b', 'b');
        return true;
      },
      forgetDailyTotals: () async => stoppedOn.add(provider.activeProfileId),
    ).deleteAll();

    expect(stoppedOn, ['a']);
  });

  test('a secret that stayed behind is reported after a switch too, with the '
      'profile wiped', () async {
    await expectLater(
      usecase(
        (_) async {
          await provider.switchProfile('b', 'b');
          return true;
        },
        forgetDailyTotals: () async => throw StateError('no keystore'),
      ).deleteAll(),
      throwsStateError,
    );

    await provider.switchProfile('a', '');
    expect(provider.trackedDayBox.isEmpty, isTrue);
  });

  test('the export server of the profile wiped is forgotten, also after a '
      'switch (#585)', () async {
    final forgotten = <String>[];
    await usecase((_) async {
      await provider.switchProfile('b', 'b');
      return true;
    }, forgetExportServer: (id) async => forgotten.add(id)).deleteAll();
    expect(forgotten, ['a']);
  });

  test('an export login that stayed behind is reported, and keeps no data '
      '(#585)', () async {
    await expectLater(
      usecase(
        (_) async => true,
        forgetDailyTotals: () async => throw StateError('no keystore'),
        forgetExportServer: (_) async => throw StateError('no keystore'),
      ).deleteAll(),
      throwsStateError,
    );
    expect(provider.trackedDayBox.isEmpty, isTrue);
  });

  test('a wipe without a switch leaves the other profile alone', () async {
    expect(await usecase((_) async => true).deleteAll(), isTrue);

    expect(provider.trackedDayBox.isEmpty, isTrue);
    expect(widgetStore.clears, 1);
    await provider.switchProfile('b', 'b');
    expect(provider.trackedDayBox.keys, ['b-day']);
  });

  test('the wipe waits for a switch that is under way', () async {
    final started = Completer<void>();
    final resume = Completer<void>();
    final switching = withTrackedDayLock(() async {
      started.complete();
      await resume.future;
      await provider.switchProfile('b', 'b');
    });
    await started.future;
    final wiping = usecase((_) async => true).deleteAll();
    // Real files, so no number of event-loop turns says it is waiting.
    await expectLater(
      wiping.timeout(const Duration(milliseconds: 500)),
      throwsA(isA<TimeoutException>()),
    );
    expect(provider.trackedDayBox.keys, ['a-day']);

    resume.complete();
    await switching;
    await wiping;
    expect(provider.trackedDayBox.keys, ['b-day']);
    await provider.switchProfile('a', '');
    expect(provider.trackedDayBox.isEmpty, isTrue);
  });
}
