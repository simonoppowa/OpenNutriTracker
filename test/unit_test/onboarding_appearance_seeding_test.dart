import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/locale_units.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_get_profiles.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/recording_add_weight_log_usecase.dart';

/// The theme, the accent, the units and the food databases are shared by all
/// profiles and finishing onboarding writes them. Adding a second profile must
/// therefore start from the stored ones, or it would drop the first profile's
/// choice (#523).

class _FakeUserRepository extends Fake implements UserRepository {
  @override
  Future<void> updateUserData(UserEntity userEntity) async {}
}

class _FakeReminderScheduler extends Fake implements DailyReminderScheduler {
  @override
  noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late Directory dir;
  late Box<ConfigDBO> box;
  late ConfigDataSource source;

  setUp(() async {
    registerHiveAdaptersOnce();
    dir = await Directory.systemTemp.createTemp('onboarding_appearance_');
    Hive.init(dir.path);
    box = await Hive.openBox<ConfigDBO>('config');
    await box.put('ConfigKey', ConfigDBO.empty());
    source = ConfigDataSource(FakeHiveDBProvider(configBox: box));
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  /// Runs onboarding as the screen does: reset, load, answer, save.
  Future<ConfigEntity> onboard({
    int profiles = 1,
    String? localeName,
    void Function(OnboardingBloc bloc)? answer,
  }) async {
    final repository = ConfigRepository(source);
    final bloc = OnboardingBloc(
      AddUserUsecase(_FakeUserRepository()),
      AddConfigUsecase(repository),
      GetConfigUsecase(repository),
      RecordingAddWeightLogUsecase(),
      _FakeReminderScheduler(),
      getProfilesUsecase: FakeGetProfiles(profiles),
      localeName: localeName,
    );
    addTearDown(bloc.close);
    bloc.resetSelection();
    bloc.add(LoadOnboardingEvent());
    await bloc.stream.firstWhere((state) => state is OnboardingLoadedState);
    answer?.call(bloc);
    final selection = bloc.userSelection;
    await bloc.saveOnboardingData(
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      false,
      selection.heightUsesImperial,
      selection.bodyWeightUnit,
      selection.foodUsesImperial,
      appTheme: selection.appTheme,
      foodSourceToggles: selection.foodSourceToggles,
      dailyReminderEnabled: false,
      reminderLocale: const Locale('en'),
      useMaterialYou: selection.useMaterialYou,
      accentColor: selection.accentColor,
    );
    return ConfigEntity.fromConfigDBO(await source.getConfig());
  }

  test('adding a profile keeps the stored green', () async {
    await source.setConfigUseMaterialYou(false);
    await source.setConfigAccentColor(originalGreen.toARGB32());

    final config = await onboard();

    expect(config.accentColor, originalGreen.toARGB32());
    expect(config.useMaterialYou, isFalse);
  });

  test(
    'adding a profile keeps Material You switched off without an accent',
    () async {
      await source.setConfigUseMaterialYou(false);

      final config = await onboard();

      expect(config.accentColor, isNull);
      expect(config.useMaterialYou, isFalse);
    },
  );

  test('a choice made while adding the profile still wins', () async {
    await source.setConfigUseMaterialYou(false);
    await source.setConfigAccentColor(originalGreen.toARGB32());

    final config = await onboard(
      answer: (bloc) => bloc.userSelection
        ..useMaterialYou = true
        ..accentColor = null,
    );

    expect(config.accentColor, isNull);
    expect(config.useMaterialYou, isTrue);
  });

  test('a first run keeps the default: Material You, no accent', () async {
    final config = await onboard();

    expect(config.accentColor, isNull);
    expect(config.useMaterialYou, isTrue);
  });

  for (final theme in [AppThemeEntity.dark, AppThemeEntity.light]) {
    test('adding a profile keeps the stored ${theme.name} theme', () async {
      await source.setConfigAppTheme(AppThemeDBO.fromAppThemeEntity(theme));

      final config = await onboard();

      expect(config.appTheme, theme);
    });
  }

  test('a theme picked while adding the profile still wins', () async {
    await source.setConfigAppTheme(AppThemeDBO.dark);

    final config = await onboard(
      answer: (bloc) => bloc.userSelection.appTheme = AppThemeEntity.light,
    );

    expect(config.appTheme, AppThemeEntity.light);
  });

  test(
    'going back to the system theme while adding the profile is saved',
    () async {
      await source.setConfigAppTheme(AppThemeDBO.dark);

      final config = await onboard(
        answer: (bloc) => bloc.userSelection.appTheme = AppThemeEntity.system,
      );

      expect(config.appTheme, AppThemeEntity.system);
    },
  );

  test('a first run starts on the system theme', () async {
    AppThemeEntity? offered;

    final config = await onboard(
      answer: (bloc) => offered = bloc.userSelection.appTheme,
    );

    expect(offered, AppThemeEntity.system);
    expect(config.appTheme, AppThemeEntity.system);
  });

  // Installs set up before onboarding asked for the food databases, or whose
  // user left them alone in 2.0, have no stored choice: every one is on.
  group('food databases nobody chose', () {
    Future<Map<String, bool>?> stored() => source.getFoodSourceToggles();

    test('stay on when a profile is added', () async {
      final config = await onboard(profiles: 2);

      expect(await stored(), isNull);
      for (final code in SPConst.settingsSelectableFoodSources) {
        expect(config.isFoodSourceEnabled(code), isTrue, reason: code);
      }
    });

    test('save only what is switched off while adding a profile', () async {
      await onboard(
        profiles: 2,
        answer: (bloc) =>
            bloc.userSelection.foodSourceToggles['fdc_branded'] = false,
      );

      expect(await stored(), {'fdc_branded': false});
    });

    test('follow the region on a first run', () async {
      await onboard();

      expect(await stored(), defaultFoodSourceToggles(Platform.localeName));
    });
  });

  test('adding a profile keeps the chosen food databases', () async {
    await source.setConfigFoodSourceToggles({'bls': true, 'fdc_survey': false});

    await onboard(profiles: 2);

    expect(await source.getFoodSourceToggles(), {
      'bls': true,
      'fdc_survey': false,
    });
  });

  // Before the units were split, onboarding stored a metric choice as the
  // same value an untouched install has.
  group('metric units from before the split', () {
    test('stay metric when a profile is added on a US device', () async {
      final config = await onboard(profiles: 2, localeName: 'en_US');

      expect(config.usesImperialHeightUnits, isFalse);
      expect(config.usesImperialFoodUnits, isFalse);
      expect(config.bodyWeightUnit, BodyWeightUnit.kg);
    });

    test('still follow the region on a first run', () async {
      final config = await onboard(localeName: 'en_US');

      expect(config.usesImperialHeightUnits, isTrue);
      expect(config.usesImperialFoodUnits, isTrue);
      expect(config.bodyWeightUnit, BodyWeightUnit.lb);
    });
  });

  test('adding a profile keeps the chosen units', () async {
    await source.setConfigUsesImperialHeightUnits(true);
    await source.setConfigUsesImperialFoodUnits(false);
    await source.setConfigBodyWeightUnitIndex(BodyWeightUnit.st.index);

    final config = await onboard(profiles: 2, localeName: 'de_DE');

    expect(config.usesImperialHeightUnits, isTrue);
    expect(config.usesImperialFoodUnits, isFalse);
    expect(config.bodyWeightUnit, BodyWeightUnit.st);
  });
}
