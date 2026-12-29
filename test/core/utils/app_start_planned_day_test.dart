import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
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

/// A cold start on the app's own locator and encrypted boxes. The cases of
/// the refresh itself are in `planned_day_goals_test.dart`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  Future<void> stopApp() async {
    await locator.reset();
    await Supabase.instance.dispose();
    await Hive.close();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_planned_day_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    // Supabase reads its stored session at start-up.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/shared_preferences'),
          (call) async => call.method == 'getAll' ? <String, Object>{} : true,
        );
    await initLocator();
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await stopApp();
    await dir.delete(recursive: true);
  });

  test('a day planned ahead starts with the live goals', () async {
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 22, 12);
    await UserDataSource(locator<HiveDBProvider>()).saveUserData(
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 180,
        weightKG: 80,
        gender: UserGenderDBO.male,
        goal: UserWeightGoalDBO.maintainWeight,
        pal: UserPALDBO.active,
      ),
    );
    final settings = locator<SettingsBloc>();
    await settings.setMacroGoals(50, 19, 31);
    final kcal = await locator<GetKcalGoalUsecase>().getKcalGoal();
    final macros = locator<GetMacroGoalUsecase>();
    await locator<AddTrackedDayUsecase>().addNewTrackedDayIfAbsent(
      DateTime.utc(2026, 10, 23),
      kcal,
      await macros.getCarbsGoal(kcal),
      await macros.getFatsGoal(kcal),
      await macros.getProteinsGoal(kcal),
    );
    await settings.setMacroGoals(40, 30, 30);

    await stopApp();
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
    await initLocator();

    final row = locator<HiveDBProvider>().trackedDayBox.get('2026-10-23')!;
    expect(row.carbsGoal, closeTo(kcal * 0.4 / 4, 1e-9));
    expect(row.proteinGoal, closeTo(kcal * 0.3 / 4, 1e-9));
    expect(row.fatGoal, closeTo(kcal * 0.3 / 9, 1e-9));
  });

  test(
    'a goal that moved with the age reaches today, not the days before',
    () async {
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      await UserDataSource(locator<HiveDBProvider>()).saveUserData(
        UserDBO(
          birthday: DateTime(1990, 6, 15),
          heightCM: 180,
          weightKG: 80,
          gender: UserGenderDBO.male,
          goal: UserWeightGoalDBO.maintainWeight,
          pal: UserPALDBO.active,
        ),
      );
      final live = await locator<GetKcalGoalUsecase>().getKcalGoal();
      // What the row holds when the age was one year ahead.
      final stored = live - 9.72;
      for (final day in [
        DateTime.utc(2026, 10, 22),
        DateTime.utc(2026, 10, 23),
      ]) {
        await locator<AddTrackedDayUsecase>().addNewTrackedDayIfAbsent(
          day,
          stored,
          1,
          2,
          3,
        );
      }

      await stopApp();
      await initLocator();

      final rows = locator<HiveDBProvider>().trackedDayBox;
      expect(rows.get('2026-10-23')!.calorieGoal, closeTo(live, 1e-9));
      final before = rows.get('2026-10-22')!;
      expect(before.calorieGoal, stored);
      expect([before.carbsGoal, before.fatGoal, before.proteinGoal], [1, 2, 3]);
    },
  );
}
