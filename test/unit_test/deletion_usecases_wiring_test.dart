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
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';

class _FakeExport extends Fake implements ExportDiaryToHealthUsecase {
  final cleared = <String>[];
  void Function()? whileClearing;

  @override
  Future<bool> clearProfile(String profileId) async {
    cleared.add(profileId);
    whileClearing?.call();
    return false;
  }
}

class _FakeProvider extends Fake implements HiveDBProvider {
  @override
  String activeProfileId = 'a';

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

class _FakeDailyTotals extends Fake implements DailyTotalsService {
  final List<String> stopped;

  _FakeDailyTotals(this.stopped);

  @override
  Future<void> turnOff() async => stopped.add('totals active');

  @override
  Future<void> forgetProfile(ProfileEntity profile) async =>
      stopped.add('totals ${profile.id}');
}

class _FakeMealieConnections extends Fake implements MealieConnectionStorage {
  final deleted = <String>[];

  @override
  Future<void> delete(String profileId) async => deleted.add(profileId);
}

/// Both use cases also work without the health store, the automatic export,
/// the daily totals and the Mealie server, so one the app forgets to wire up would fail no other
/// test and leave the entries behind.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GetIt getIt;
  late _FakeExport export;
  late _FakeProvider provider;
  late _FakeMealieConnections mealie;
  late List<String> stopped;

  setUp(() {
    getIt = GetIt.asNewInstance();
    export = _FakeExport();
    provider = _FakeProvider();
    mealie = _FakeMealieConnections();
    stopped = [];
    getIt
      ..registerSingleton<ExportDiaryToHealthUsecase>(export)
      ..registerSingleton<HiveDBProvider>(provider)
      ..registerSingleton<MealieConnectionStorage>(mealie)
      ..registerSingleton<ProfileRepository>(_FakeProfiles())
      ..registerSingleton<SwitchProfileUsecase>(_FakeSwitch())
      ..registerSingleton<DailyReminderScheduler>(_FakeReminders())
      ..registerSingleton<AiCredentialStorage>(_FakeCredentials())
      ..registerSingleton<CalorieWidgetStore>(_FakeWidgetStore())
      ..registerSingleton<NotificationService>(_FakeNotifications())
      ..registerSingleton<AutoExportService>(_FakeAutoExport(stopped))
      ..registerSingleton<DailyTotalsService>(_FakeDailyTotals(stopped));
    registerDeletionUsecases(getIt);
  });

  test('deleting a profile clears what it exported', () async {
    final profile = _FakeProfiles().getAllProfiles().last;
    expect(await getIt<DeleteProfileUsecase>().deleteProfile(profile), isFalse);
    expect(export.cleared, ['b']);
    expect(stopped, ['totals b', 'export b']);
    expect(mealie.deleted, ['b']);
  });

  test('a reset clears what the active profile exported', () async {
    // The boxes are not under test: the wipe ends at the first one.
    await expectLater(
      getIt<DeleteAllUserDataUsecase>().deleteAll(),
      throwsA(isA<UnimplementedError>()),
    );
    expect(export.cleared, ['a']);
    expect(stopped, ['export active', 'totals active']);
  });

  test(
    'a reset removes the Mealie server of the profile it began with',
    () async {
      // After a switch the wipe needs no open box, so it runs to its end.
      export.whileClearing = () => provider.activeProfileId = 'b';
      await getIt<DeleteAllUserDataUsecase>().clearActiveProfile();
      expect(mealie.deleted, ['a']);
    },
  );
}
