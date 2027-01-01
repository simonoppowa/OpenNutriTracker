import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

class _FakeGetUserActivity extends Fake implements GetUserActivityUsecase {}

class _FakeDeleteUserActivity extends Fake
    implements DeleteUserActivityUsecase {}

class _FakeGetKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoal extends Fake implements GetMacroGoalUsecase {}

class _FakeUpdateUserActivity extends Fake
    implements UpdateUserActivityUsecase {}

class _FakeGetUser extends Fake implements GetUserUsecase {}

class _FakeGetWaterIntake extends Fake implements GetWaterIntakeUsecase {}

class _FakeAddWaterIntake extends Fake implements AddWaterIntakeUsecase {}

class _FakeDeleteWaterIntake extends Fake implements DeleteWaterIntakeUsecase {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// 40 g of a 500 kcal-per-100 g chocolate bar, typed in at 01:00 on the
/// 13th although it was eaten the evening before.
final _bar = IntakeEntity(
  id: 'bar',
  unit: 'g',
  amount: 40,
  type: IntakeTypeEntity.snack,
  meal: MealEntity(
    code: null,
    name: 'Chocolate bar',
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: 100,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 500,
      carbohydrates100: 60,
      fat100: 30,
      proteins100: 5,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
  dateTime: DateTime(2026, 12, 13, 1),
);

TrackedDayDBO _row(DateTime day, {required double kcal}) => TrackedDayDBO(
  day: day,
  calorieGoal: 2000,
  caloriesTracked: kcal,
  carbsGoal: 250,
  carbsTracked: kcal * 0.12,
  fatGoal: 70,
  fatTracked: kcal * 0.06,
  proteinGoal: 100,
  proteinTracked: kcal * 0.01,
);

/// Editing an entry on Home can change the day it was eaten on, not only
/// its amount. The entry then leaves today, and so must its calories.
void main() {
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late Box<IntakeDBO> intakeBox;
  late HomeBloc bloc;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    DayBoundaryCalc.clock = () => DateTime(2026, 12, 13, 1, 5);
    GetIt.instance
      ..registerFactory<DiaryBloc>(_FakeDiaryBloc.new)
      ..registerFactory<CalendarDayBloc>(_FakeCalendarDayBloc.new);

    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('home_move_${name}_$tag', bytes: Uint8List(0));
    trackedDayBox = await open<TrackedDayDBO>('day');
    intakeBox = await open<IntakeDBO>('intake');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    final configRepository = ConfigRepository(configDataSource);
    final intakeRepository = IntakeRepository(IntakeDataSource(db));
    final addTrackedDay = AddTrackedDayUsecase(
      TrackedDayRepository(TrackedDayDataSource(db)),
    );
    final getConfig = GetConfigUsecase(configRepository);

    await intakeRepository.addIntake(_bar);
    await trackedDayBox.put(
      '2026-12-12',
      _row(DateTime(2026, 12, 12), kcal: 1500),
    );
    await trackedDayBox.put(
      '2026-12-13',
      _row(DateTime(2026, 12, 13), kcal: 200),
    );

    bloc = HomeBloc(
      getConfig,
      AddConfigUsecase(configRepository),
      GetIntakeUsecase(
        intakeRepository,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakeRepository),
      UpdateIntakeUsecase(intakeRepository),
      _FakeGetUserActivity(),
      _FakeDeleteUserActivity(),
      addTrackedDay,
      _FakeGetKcalGoal(),
      _FakeGetMacroGoal(),
      _FakeUpdateUserActivity(),
      _FakeGetUser(),
      _FakeGetWaterIntake(),
      _FakeAddWaterIntake(),
      _FakeDeleteWaterIntake(),
      moveIntakeTotals: MoveIntakeTotalsUsecase(
        addTrackedDay,
        getConfig,
        _FakeGetKcalGoal(),
        _FakeGetMacroGoal(),
      ),
    );
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await bloc.close();
    await GetIt.instance.reset();
  });

  IntakeEntity entry() => IntakeEntity.fromIntakeDBO(intakeBox.values.single);

  test('a new date moves the entry and its totals to that day', () async {
    final eaten = DateTime(2026, 12, 12, 20);

    final (:stored, :movedTo) = await bloc.updateIntakeItem('bar', {
      'amount': 40.0,
      'dateTime': eaten,
    });

    expect(stored, isTrue);
    expect(movedTo, DateTime(2026, 12, 12));
    expect(entry().dateTime, eaten);
    expect(entry().amount, 40);
    expect(trackedDayBox.get('2026-12-13')!.caloriesTracked, closeTo(0, 1e-9));
    expect(
      trackedDayBox.get('2026-12-12')!.caloriesTracked,
      closeTo(1700, 1e-9),
    );
  });

  test('a new date and amount arrive together', () async {
    final (:stored, :movedTo) = await bloc.updateIntakeItem('bar', {
      'amount': 60.0,
      'dateTime': DateTime(2026, 12, 12, 20),
    });

    expect(stored, isTrue);
    expect(movedTo, DateTime(2026, 12, 12));
    expect(entry().amount, 60);
    expect(trackedDayBox.get('2026-12-13')!.caloriesTracked, closeTo(0, 1e-9));
    expect(
      trackedDayBox.get('2026-12-12')!.caloriesTracked,
      closeTo(1800, 1e-9),
    );
  });

  test('a new time on the same day leaves the totals where they are', () async {
    final earlier = DateTime(2026, 12, 13, 0, 30);

    final (:stored, :movedTo) = await bloc.updateIntakeItem('bar', {
      'amount': 40.0,
      'dateTime': earlier,
    });

    expect(stored, isTrue);
    expect(movedTo, isNull);
    expect(entry().dateTime, earlier);
    expect(trackedDayBox.get('2026-12-13')!.caloriesTracked, 200);
    expect(trackedDayBox.get('2026-12-12')!.caloriesTracked, 1500);
  });

  test('an edit of the amount alone still adjusts today', () async {
    final (:stored, :movedTo) = await bloc.updateIntakeItem('bar', {'amount': 60.0});

    expect(stored, isTrue);
    expect(movedTo, isNull);
    expect(entry().dateTime, _bar.dateTime);
    expect(
      trackedDayBox.get('2026-12-13')!.caloriesTracked,
      closeTo(300, 1e-9),
    );
    expect(trackedDayBox.get('2026-12-12')!.caloriesTracked, 1500);
  });
}
