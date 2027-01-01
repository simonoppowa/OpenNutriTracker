import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/weight_history_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_get_profiles.dart';
import '../../../helpers/fake_hive_db_provider.dart';
import '../../../helpers/hive_test_setup.dart';
import '../../../helpers/test_l10n.dart';
import '../../../helpers/trends_tiles.dart';

/// The boxes of the active profile, which a test can swap.
class _Boxes extends FakeHiveDBProvider {
  @override
  Box<UserDBO> userBox;
  @override
  Box<WeightLogDBO> weightLogBox;

  _Boxes(this.userBox, this.weightLogBox);
}

class _Weights extends WeightLogDataSource {
  bool failing = false;

  _Weights(super.db);

  @override
  Future<void> addEntry(WeightLogDBO entry) async {
    if (failing) throw StateError('disk full');
    await super.addEntry(entry);
  }
}

/// The page's state and nothing else: [updateUser] would reload other pages.
class _FakeProfileBloc extends Bloc<ProfileEvent, ProfileState>
    implements ProfileBloc {
  _FakeProfileBloc(super.initialState) {
    on<LoadProfileEvent>((event, emit) {});
  }

  @override
  Future<UserEntity> getUser() => locator<GetUserUsecase>().getUserData();

  @override
  Future<void> setCaloriesTaperEnabled(bool enabled) async {}

  @override
  Future<void> updateUser(UserEntity userEntity) async {}
}

class _OneProfile extends FakeGetProfiles {
  _OneProfile() : super(1);

  @override
  String get activeProfileId => 'profile-0';

  @override
  ProfileEntity? getActiveProfile() => getProfiles().single;
}

class _NoDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

class _DefaultConfig extends Fake
    implements GetConfigUsecase, ConfigRepository {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

/// A place that changes the weight without showing the entry's note.
typedef _Place = ({
  Widget Function() page,
  String control,
  Object Function(double kg, DateTime day) picked,
});

final _places = <String, _Place>{
  'Home': (
    page: () => const Center(
      child: QuickWeightWidget(weightKg: 80, bodyWeightUnit: BodyWeightUnit.kg),
    ),
    control: 'home-weight-chip',
    picked: (kg, _) => kg,
  ),
  'You tab': (
    page: () => const ProfilePage(),
    control: 'profile-weight',
    picked: (kg, _) => kg,
  ),
  'Trends': (
    page: () => const TrendsPage(),
    control: 'trends-log-weight',
    picked: (kg, day) => (weight: kg, date: day),
  ),
};

/// The note of a weigh-in is typed in the weight history. The other places
/// that change the weight don't show it, so they must not drop it.
void main() {
  late _Boxes boxes;
  late _Weights weights;
  late UserRepository users;
  late WeightLogRepository log;
  var tag = 0;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = DateTime(now.year, now.month, now.day - 1);

  Future<Box<T>> open<T>(String name) =>
      Hive.openBox<T>('keeps_note_${name}_${tag++}', bytes: Uint8List(0));

  Future<void> storeUser() => users.updateUserData(
    UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
  );

  setUp(() async {
    registerHiveAdaptersOnce();
    boxes = _Boxes(await open('users'), await open('weights'));
    weights = _Weights(boxes);
    users = UserRepository(UserDataSource(boxes));
    log = WeightLogRepository(weights);
    await storeUser();
    locator
      ..registerSingleton<GetUserUsecase>(GetUserUsecase(users))
      ..registerSingleton<GetWeightLogUsecase>(GetWeightLogUsecase(log))
      ..registerSingleton<AddWeightLogUsecase>(AddWeightLogUsecase(log, users))
      ..registerSingleton<DeleteWeightLogUsecase>(
        DeleteWeightLogUsecase(log, users),
      )
      ..registerSingleton<ConfigRepository>(_DefaultConfig())
      ..registerSingleton<GetProfilesUsecase>(_OneProfile());
  });

  tearDown(() async {
    await locator.reset();
    await Hive.close();
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1000, 4500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (!locator.isRegistered<ProfileBloc>()) {
      // Made here and not in setUp, so that events run on the test's clock.
      locator
        ..registerSingleton<ProfileBloc>(
          _FakeProfileBloc(
            ProfileLoadedState(
              userBMI: const UserBMIEntity(
                bmiValue: 24.7,
                nutritionalStatus: UserNutritionalStatus.normalWeight,
              ),
              userEntity: await users.getUserData(),
              bodyWeightUnit: BodyWeightUnit.kg,
              usesImperialHeightUnits: false,
              effectiveWaterGoalMl: 2000,
            ),
          ),
        )
        ..registerSingleton<TrendsBloc>(
          TrendsBloc(
            _NoDays(),
            locator(),
            locator(),
            _DefaultConfig(),
            _NoWater(),
          ),
        );
    }
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          key: UniqueKey(),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Everything in the log of the active profile, by the day it is filed under.
  Map<Object?, (double, String?)> stored() => {
    for (final MapEntry(:key, :value) in boxes.weightLogBox.toMap().entries)
      key: (value.weightKg, value.note),
  };

  for (final MapEntry(key: name, value: place) in _places.entries) {
    group(name, () {
      Future<void> change(
        WidgetTester tester,
        double kg, {
        DateTime? day,
      }) async {
        await show(tester, place.page());
        if (name == 'Trends') await openTrendsTile(tester, 'weight');
        await tester.tap(find.bySemanticsIdentifier(place.control));
        await tester.pumpAndSettle();
        Navigator.of(
          tester.element(find.byType(SetWeightDialog)),
        ).pop(place.picked(kg, day ?? today));
        await tester.pumpAndSettle();
      }

      for (final kg in [75.0, 80.0]) {
        testWidgets("today's note stays when 80 kg becomes $kg", (
          tester,
        ) async {
          await log.addEntry(
            WeightLogEntity(date: today, weightKg: 80, note: 'after a run'),
          );
          await change(tester, kg);

          expect(stored(), {today.toParsedDay(): (kg, 'after a run')});
          expect((await users.getUserData()).weightKG, kg);
        });
      }

      testWidgets('an entry without a note stays without one', (tester) async {
        await log.addEntry(WeightLogEntity(date: today, weightKg: 80));
        await change(tester, 75);

        expect(stored(), {today.toParsedDay(): (75.0, null)});
      });

      testWidgets('the first entry has no note', (tester) async {
        await change(tester, 75);

        expect(stored(), {today.toParsedDay(): (75.0, null)});
      });

      testWidgets("yesterday's note is not carried over", (tester) async {
        await log.addEntry(
          WeightLogEntity(date: yesterday, weightKg: 80, note: 'after a run'),
        );
        await change(tester, 75);

        expect(stored(), {
          yesterday.toParsedDay(): (80.0, 'after a run'),
          today.toParsedDay(): (75.0, null),
        });
      });

      testWidgets('a note cleared in the weight history stays cleared', (
        tester,
      ) async {
        await log.addEntry(
          WeightLogEntity(date: today, weightKg: 80, note: 'after a run'),
        );
        // A new entry for the same day, with the note left empty.
        await show(tester, const WeightHistoryScreen());
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10nEn.dialogOKLabel));
        await tester.pumpAndSettle();
        expect(stored().values.single.$2, isNull);

        await change(tester, 75);

        expect(stored(), {today.toParsedDay(): (75.0, null)});
      });

      testWidgets('a failed save leaves weight and note, and a retry keeps the '
          'note', (tester) async {
        await log.addEntry(
          WeightLogEntity(date: today, weightKg: 80, note: 'after a run'),
        );
        weights.failing = true;
        // Whether the page reports the failure is not what this is about.
        await runZonedGuarded(() => change(tester, 75), (_, _) {});
        expect(stored(), {today.toParsedDay(): (80.0, 'after a run')});

        weights.failing = false;
        await change(tester, 75);
        expect(stored(), {today.toParsedDay(): (75.0, 'after a run')});
      });

      testWidgets('after a profile switch it is the note of the new profile', (
        tester,
      ) async {
        await log.addEntry(
          WeightLogEntity(date: today, weightKg: 80, note: 'after a run'),
        );
        final first = stored();
        final firstBox = boxes.weightLogBox;
        boxes
          ..userBox = await open('users')
          ..weightLogBox = await open('weights');
        await storeUser();
        await change(tester, 75);
        expect(stored(), {today.toParsedDay(): (75.0, null)});

        await log.addEntry(
          WeightLogEntity(date: today, weightKg: 75, note: 'before breakfast'),
        );
        await change(tester, 74);
        expect(stored(), {today.toParsedDay(): (74.0, 'before breakfast')});

        boxes.weightLogBox = firstBox;
        expect(stored(), first);
      });

      if (name == 'Trends') {
        testWidgets("a past day keeps that day's note", (tester) async {
          await log.addEntry(
            WeightLogEntity(date: yesterday, weightKg: 80, note: 'after a run'),
          );
          await log.addEntry(
            WeightLogEntity(
              date: today,
              weightKg: 79,
              note: 'before breakfast',
            ),
          );
          await change(tester, 75, day: yesterday);

          expect(stored(), {
            yesterday.toParsedDay(): (75.0, 'after a run'),
            today.toParsedDay(): (79.0, 'before breakfast'),
          });
        });
      }
    });
  }
}
