import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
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

class _FakeNotifications extends Fake implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// Finishing onboarding over a restored weigh-in, on the app's own locator
/// and encrypted boxes. The cases are in `restore_backup_usecase_test.dart`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  Future<void> startApp() async {
    await initLocator();
    locator.allowReassignment = true;
    locator.registerSingleton<NotificationService>(_FakeNotifications());
    locator.allowReassignment = false;
  }

  Future<void> stopApp() async {
    await locator.reset();
    await Supabase.instance.dispose();
    await Hive.close();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_restored_weigh_in_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    // Supabase reads its stored session at start-up.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/shared_preferences'),
          (call) async => call.method == 'getAll' ? <String, Object>{} : true,
        );
    await startApp();
  });

  tearDown(() async {
    await stopApp();
    await dir.delete(recursive: true);
  });

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final weighIn = WeightLogEntity(
    date: today,
    weightKg: 78.4,
    note: 'after a run',
  );

  /// What a restore writes to the weight log of the active profile.
  Future<void> restoreWeighIn() => locator<WeightLogRepository>().addAllEntries(
    [WeightLogDBO.fromWeightLogEntity(weighIn)],
  );

  Future<List<WeightLogEntity>> weighIns() =>
      locator<WeightLogRepository>().getAllEntries();

  Future<void> finishOnboarding(double weightKg) async {
    await locator<OnboardingBloc>().saveOnboardingData(
      UserEntity(
        birthday: DateTime(1990, 6, 15),
        heightCM: 180,
        weightKG: weightKg,
        gender: UserGenderEntity.male,
        goal: UserWeightGoalEntity.maintainWeight,
        pal: UserPALEntity.active,
      ),
      false,
      false,
      BodyWeightUnit.kg,
      false,
      appTheme: AppThemeEntity.system,
      foodSourceToggles: const {},
      dailyReminderEnabled: false,
      reminderLocale: const Locale('en'),
      useMaterialYou: true,
      accentColor: null,
    );
  }

  test('the weigh-in survives an app restart between the restore and the '
      'end of onboarding', () async {
    await restoreWeighIn();
    await stopApp();
    await startApp();
    expect(await locator<RestoreBackupUsecase>().hasUnfinishedRestore(), true);

    await finishOnboarding(78.4);

    expect(await weighIns(), [weighIn]);
  });

  test("a further profile gets its own first reading, not the other "
      "profile's note", () async {
    final first = locator<GetProfilesUsecase>().getActiveProfile()!;
    await restoreWeighIn();
    await finishOnboarding(78.4);
    final second = await locator<CreateProfileUsecase>().createProfile(
      name: 'Second',
    );
    await locator<SwitchProfileUsecase>().switchProfile(second);

    await finishOnboarding(61);

    expect(await weighIns(), [WeightLogEntity(date: today, weightKg: 61)]);
    await locator<SwitchProfileUsecase>().switchProfile(first);
    expect(await weighIns(), [weighIn]);
    expect((await locator<GetUserUsecase>().getUserData()).weightKG, 78.4);
  });
}
