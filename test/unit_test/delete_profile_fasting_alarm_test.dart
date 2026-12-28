import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/dbo/fasting_session_dbo.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/fake_notification_platform.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

/// The box swap alone; the repairs that follow it are not what is tested here.
class _BoxSwap extends Fake implements SwitchProfileUsecase {
  _BoxSwap(this._db);

  final HiveDBProvider _db;

  @override
  Future<void> switchProfile(ProfileEntity profile) =>
      _db.switchProfile(profile.id, profile.boxSuffix);
}

ProfileEntity _profile(String id, {String? boxSuffix}) => ProfileEntity(
  id: id,
  name: id,
  boxSuffix: boxSuffix ?? id,
  createdAt: DateTime(2026),
);

/// A deleted profile's fast must not ring later, on real encrypted box files:
/// a profile that is not active has its fasting box closed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The first profile of an install has the unsuffixed boxes.
  final a = _profile('a', boxSuffix: '');
  final b = _profile('b');

  late Directory dir;
  late HiveDBProvider db;
  late FakeNotificationPlatform platform;
  late NotificationService notifications;
  late ProfileRepository profiles;
  late DeleteProfileUsecase usecase;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_delete_profile_test_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    platform = FakeNotificationPlatform()..install();
    notifications = NotificationService();
    db = HiveDBProvider();
    await db.initHiveDB(Uint8List.fromList(List.generate(32, (i) => i)));
    profiles = ProfileRepository(ProfileDataSource(db));
    await profiles.saveProfile(a);
    await profiles.saveProfile(b);
    // Both have fasted.
    for (final profile in [a, b]) {
      if (profile == a) {
        await db.openProfileBoxes(a.id, a.boxSuffix);
      } else {
        await db.switchProfile(b.id, b.boxSuffix);
      }
      for (final id in ['${profile.id}-old', '${profile.id}-now']) {
        await db.fastingBox.put(
          id,
          FastingSessionDBO(
            id: id,
            startedAt: DateTime(2026),
            targetDurationMinutes: 960,
          ),
        );
      }
    }
    await db.switchProfile(a.id, a.boxSuffix);
    usecase = DeleteProfileUsecase(
      profiles,
      db,
      _BoxSwap(db),
      notificationService: notifications,
    );
  });

  tearDown(() async {
    platform.uninstall();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> setAlarmFor(String sessionId) =>
      notifications.scheduleFastingComplete(
        sessionId: sessionId,
        when: DateTime.now().add(const Duration(hours: 1)),
        title: 'title',
        body: 'body',
        channelName: 'name',
        channelDescription: 'description',
      );

  Object? alarm() => platform.pending[1]?['payload'];

  File fastingFile(ProfileEntity profile) {
    final name = HiveDBProvider.boxNameFor(
      HiveDBProvider.fastingBoxName,
      profile.boxSuffix,
    );
    return File('${dir.path}/${name.toLowerCase()}.hive');
  }

  void expectDeleted(ProfileEntity profile) {
    expect(profiles.getAllProfiles(), isNot(contains(profile)));
    expect(fastingFile(profile).existsSync(), isFalse);
  }

  test('deleting a profile that is not active cancels its alarm', () async {
    await setAlarmFor('b-now');
    await usecase.deleteProfile(b);
    expectDeleted(b);
    expect(alarm(), isNull);
    expect(db.fastingBox.keys, ['a-now', 'a-old'], reason: 'A is untouched');
  });

  test('deleting the active profile cancels its alarm', () async {
    await setAlarmFor('a-now');
    await usecase.deleteProfile(a);
    expectDeleted(a);
    expect(alarm(), isNull);
    expect(db.activeProfileId, b.id);
    expect(db.fastingBox.keys, ['b-now', 'b-old'], reason: 'B is untouched');
  });

  test("the alarm of a profile that stays is kept", () async {
    await setAlarmFor('a-now');
    await usecase.deleteProfile(b);
    expectDeleted(b);
    expect(alarm(), 'a-now');
  });

  test('so is that of the profile the deletion switches to', () async {
    await setAlarmFor('b-now');
    await usecase.deleteProfile(a);
    expectDeleted(a);
    expect(alarm(), 'b-now');
  });

  test('a notification plugin that fails does not keep the profile', () async {
    await setAlarmFor('b-now');
    platform.failNextPendingQuery = true;
    await usecase.deleteProfile(b);
    expectDeleted(b);

    await profiles.saveProfile(b);
    await setAlarmFor('a-now');
    platform.failNextCancel = true;
    await usecase.deleteProfile(a);
    expectDeleted(a);
  });

  test('neither does a fasting box that cannot be read', () async {
    await setAlarmFor('a-now');
    final bytes = await fastingFile(b).readAsBytes();
    bytes[bytes.length ~/ 2] ^= 1;
    await fastingFile(b).writeAsBytes(bytes);

    await usecase.deleteProfile(b);
    expectDeleted(b);
    expect(alarm(), 'a-now');
  });

  test('the last profile is refused and keeps its alarm', () async {
    await profiles.deleteProfile(b.id);
    await setAlarmFor('a-now');
    await expectLater(usecase.deleteProfile(a), throwsStateError);
    expect(alarm(), 'a-now');
  });
}
