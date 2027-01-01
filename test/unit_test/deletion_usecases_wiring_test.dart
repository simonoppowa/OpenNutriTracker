import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/settings/data/web_dav_connection_storage.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/domain/server_export_service.dart';

class _FakeExport extends Fake implements ExportDiaryToHealthUsecase {
  final cleared = <String>[];

  @override
  Future<bool> clearProfile(String profileId) async {
    cleared.add(profileId);
    return false;
  }
}

class _FakeProvider extends Fake implements HiveDBProvider {
  @override
  String get activeProfileId => 'a';

  @override
  String get activeBoxSuffix => '';

  @override
  Future<void> deleteProfileBoxes(String boxSuffix) async {}
}

class _FakeProfiles extends Fake implements ProfileRepository {
  @override
  List<ProfileEntity> getAllProfiles() => [
    for (final id in ['a', 'b'])
      ProfileEntity(id: id, name: id, createdAt: DateTime(2026), boxSuffix: id),
  ];

  @override
  Future<void> deleteProfile(String id) async {}
}

class _FakeSwitch extends Fake implements SwitchProfileUsecase {}

class _FakeReminders extends Fake implements DailyReminderScheduler {
  @override
  Future<void> stopAll() async {}
}

class _FakeCredentials extends Fake implements AiCredentialStorage {}

class _FakeWidgetStore extends Fake implements CalorieWidgetStore {}

class _FakeNotifications extends Fake implements NotificationService {}

class _FakeAutoExport extends Fake implements AutoExportService {
  final List<String> stopped;

  _FakeAutoExport(this.stopped);

  @override
  Future<void> forgetActiveProfile() async => stopped.add('export active');

  @override
  Future<void> forgetProfile(ProfileEntity profile) async =>
      stopped.add('export ${profile.id}');
}

class _FakeServerExport extends Fake implements ServerExportService {
  final List<String> stopped;

  _FakeServerExport(this.stopped);

  @override
  Future<void> forgetActiveProfile() async => stopped.add('server active');

  @override
  Future<void> forgetProfile(ProfileEntity profile) async =>
      stopped.add('server ${profile.id}');
}

class _FakeConnections extends Fake implements WebDavConnectionStorage {
  final List<String> stopped;

  _FakeConnections(this.stopped);

  @override
  Future<void> delete(String profileId) async =>
      stopped.add('login $profileId');
}

class _FakeDailyTotals extends Fake implements DailyTotalsService {
  final List<String> stopped;

  _FakeDailyTotals(this.stopped);

  @override
  Future<void> turnOff() async => stopped.add('totals active');

  @override
  Future<void> forgetProfile(ProfileEntity profile) async =>
      stopped.add('totals ${profile.id}');
}

/// Both use cases also work without the health store, the automatic export
/// and the daily totals, so one the app forgets to wire up would fail no other
/// test and leave the entries behind.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GetIt getIt;
  late _FakeExport export;
  late List<String> stopped;

  setUp(() {
    getIt = GetIt.asNewInstance();
    export = _FakeExport();
    stopped = [];
    getIt
      ..registerSingleton<ExportDiaryToHealthUsecase>(export)
      ..registerSingleton<HiveDBProvider>(_FakeProvider())
      ..registerSingleton<ProfileRepository>(_FakeProfiles())
      ..registerSingleton<SwitchProfileUsecase>(_FakeSwitch())
      ..registerSingleton<DailyReminderScheduler>(_FakeReminders())
      ..registerSingleton<AiCredentialStorage>(_FakeCredentials())
      ..registerSingleton<CalorieWidgetStore>(_FakeWidgetStore())
      ..registerSingleton<NotificationService>(_FakeNotifications())
      ..registerSingleton<AutoExportService>(_FakeAutoExport(stopped))
      ..registerSingleton<ServerExportService>(_FakeServerExport(stopped))
      ..registerSingleton<WebDavConnectionStorage>(_FakeConnections(stopped))
      ..registerSingleton<DailyTotalsService>(_FakeDailyTotals(stopped));
    registerDeletionUsecases(getIt);
  });

  test('deleting a profile clears what it exported', () async {
    final profile = _FakeProfiles().getAllProfiles().last;
    expect(await getIt<DeleteProfileUsecase>().deleteProfile(profile), isFalse);
    expect(export.cleared, ['b']);
    expect(stopped, ['totals b', 'login b', 'export b', 'server b']);
  });

  test('a reset clears what the active profile exported', () async {
    // The boxes are not under test: the wipe ends at the first one.
    await expectLater(
      getIt<DeleteAllUserDataUsecase>().deleteAll(),
      throwsA(isA<UnimplementedError>()),
    );
    expect(export.cleared, ['a']);
    expect(stopped, ['export active', 'server active', 'totals active']);
  });
}
