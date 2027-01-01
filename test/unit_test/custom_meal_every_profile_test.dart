import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/prepared_food_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/prepared_food_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/fake_reload_blocs.dart';
import '../helpers/hive_test_setup.dart';

/// The custom-meal library is shared by every profile, so deleting or
/// merging a meal reaches the diary entries each profile logged with it,
/// and keeps each profile's day totals in step (#1421).
void main() {
  final day = DateTime(2026, 10, 1, 9);

  late Box<MealDBO> customMealBox;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<FavouriteMealDBO> favouriteMealBox;
  late Box<ConfigDBO> configBox;
  late Box<ConfigDBO> appConfigBox;
  late Map<String, Box<dynamic>> partnerBoxes;
  late Map<String, Box<dynamic>> guestBoxes;
  late _ProfilesHiveDBProvider db;
  late _NoFavourites favourites;
  late _FlakyTrackedDays activeTrackedDays;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  Future<Map<String, Box<dynamic>>> openProfileBoxes(String name) async {
    final configBox = await Hive.openBox<ConfigDBO>('${name}_config');
    await configBox.put('ConfigKey', ConfigDBO.empty());
    return {
      HiveDBProvider.intakeBoxName: await Hive.openBox<IntakeDBO>(
        '${name}_intake',
      ),
      HiveDBProvider.trackedDayBoxName: await Hive.openBox<TrackedDayDBO>(
        '${name}_tracked',
      ),
      HiveDBProvider.userBoxName: await Hive.openBox<UserDBO>('${name}_user'),
      HiveDBProvider.configBoxName: configBox,
      HiveDBProvider.userActivityBoxName: await Hive.openBox<UserActivityDBO>(
        '${name}_activity',
      ),
      HiveDBProvider.favouriteMealBoxName: await Hive.openBox<FavouriteMealDBO>(
        '${name}_favourites',
      ),
      HiveDBProvider.preparedFoodBoxName: await Hive.openBox<PreparedFoodDBO>(
        '${name}_prepared',
      ),
    };
  }

  setUp(() async {
    // A delete or merge has the open screens reload.
    ReloadRecorder()
      ..register()
      ..registerHome();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    customMealBox = await Hive.openBox<MealDBO>('every_custom_$stamp');
    intakeBox = await Hive.openBox<IntakeDBO>('every_intake_$stamp');
    trackedDayBox = await Hive.openBox<TrackedDayDBO>('every_tracked_$stamp');
    favouriteMealBox = await Hive.openBox<FavouriteMealDBO>(
      'every_favourites_$stamp',
    );
    configBox = await Hive.openBox<ConfigDBO>('every_config_$stamp');
    await configBox.put('ConfigKey', ConfigDBO.empty());
    appConfigBox = await Hive.openBox<ConfigDBO>('every_app_$stamp');
    partnerBoxes = await openProfileBoxes('every_partner_$stamp');
    guestBoxes = await openProfileBoxes('every_guest_$stamp');
    final profileBox = await Hive.openBox<ProfileDBO>('every_profiles_$stamp');
    await profileBox.addAll([
      ProfileDBO(
        id: 'me',
        name: 'Me',
        createdAt: DateTime(2026),
        boxSuffix: '',
      ),
      ProfileDBO(
        id: 'partner',
        name: 'Partner',
        createdAt: DateTime(2026),
        boxSuffix: '_partner',
      ),
      ProfileDBO(
        id: 'guest',
        name: 'Guest',
        createdAt: DateTime(2026),
        boxSuffix: '_guest',
      ),
    ]);
    db = _ProfilesHiveDBProvider(
      profiles: profileBox,
      scopedBoxes: {'_partner': partnerBoxes, '_guest': guestBoxes},
      customMealBox: customMealBox,
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      favouriteMealBox: favouriteMealBox,
      userActivityBox: await Hive.openBox<UserActivityDBO>(
        'every_activity_$stamp',
      ),
      configBox: configBox,
      appConfigBox: appConfigBox,
    );
    favourites = _NoFavourites();
    activeTrackedDays = _FlakyTrackedDays(
      TrackedDayRepository(TrackedDayDataSource(db)),
    );
  });

  tearDown(() async {
    await locator.reset();
    await Hive.deleteFromDisk();
  });

  MealEntity customMeal(
    String code, {
    double kcal = 100,
    MealSourceEntity source = MealSourceEntity.custom,
  }) => MealEntity(
    code: code,
    name: 'Oats $code',
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: 100,
    servingUnit: 'g',
    servingSize: '',
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: kcal / 10,
      fat100: kcal / 50,
      proteins100: kcal / 20,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: source,
  );

  IntakeDBO intakeOf(String id, MealEntity meal) => IntakeDBO(
    id: id,
    unit: 'g',
    amount: 100,
    type: IntakeTypeDBO.breakfast,
    meal: MealDBO.fromMealEntity(meal),
    dateTime: day,
  );

  Box<IntakeDBO> intakesOf(Map<String, Box<dynamic>> boxes) =>
      boxes[HiveDBProvider.intakeBoxName]! as Box<IntakeDBO>;
  Box<ConfigDBO> configOf(Map<String, Box<dynamic>> boxes) =>
      boxes[HiveDBProvider.configBoxName]! as Box<ConfigDBO>;
  Box<FavouriteMealDBO> favouritesOf(Map<String, Box<dynamic>> boxes) =>
      boxes[HiveDBProvider.favouriteMealBoxName]! as Box<FavouriteMealDBO>;
  Box<TrackedDayDBO> trackedDaysOf(Map<String, Box<dynamic>> boxes) =>
      boxes[HiveDBProvider.trackedDayBoxName]! as Box<TrackedDayDBO>;

  /// Logs [intakes] into a profile's diary, with its day's totals.
  Future<void> log(
    Box<IntakeDBO> intakes,
    Box<TrackedDayDBO> trackedDays,
    Box<ConfigDBO> config,
    List<IntakeDBO> logged,
  ) async {
    await intakes.addAll(logged);
    final addTrackedDay = AddTrackedDayUsecase(
      TrackedDayRepository(
        TrackedDayDataSource(
          FakeHiveDBProvider(
            trackedDayBox: trackedDays,
            configBox: config,
            appConfigBox: appConfigBox,
          ),
        ),
      ),
    );
    await addTrackedDay.addNewTrackedDay(day, 2000, 250, 70, 100);
    for (final intake in logged) {
      final meal = intake.meal.nutriments;
      await addTrackedDay.addDayCaloriesTracked(day, meal.energyKcal100!);
      await addTrackedDay.addDayMacrosTracked(
        day,
        carbsTracked: meal.carbohydrates100,
        fatTracked: meal.fat100,
        proteinTracked: meal.proteins100,
      );
    }
  }

  MergeCustomMealsUseCase mergeUsecase() => MergeCustomMealsUseCase(
    CustomMealDataSource(db),
    IntakeRepository(IntakeDataSource(db)),
    activeTrackedDays,
    favourites,
    OtherProfileDiariesUsecase(db),
  );

  CustomMealsBloc customMealsBloc({
    FavouriteMealRepository? starred,
    CustomMealDataSource? library,
  }) {
    final intakeRepository = IntakeRepository(IntakeDataSource(db));
    final bloc = CustomMealsBloc(
      library ?? CustomMealDataSource(db),
      GetIntakeUsecase(
        intakeRepository,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakeRepository),
      activeTrackedDays,
      mergeUsecase(),
      starred ?? favourites,
      OtherProfileDiariesUsecase(db),
    );
    addTearDown(bloc.close);
    return bloc;
  }

  /// Sends [event] and waits for the delete or merge to end.
  Future<CustomMealsState> run(CustomMealsBloc bloc, CustomMealsEvent event) {
    final ended = bloc.stream.firstWhere(
      (state) =>
          state is CustomMealsLoadedState || state is CustomMealsFailedState,
    );
    bloc.add(event);
    return ended;
  }

  /// What the library and every profile's diary hold.
  Map<String, Object> stored() => {
    'library': customMealBox.values.map((meal) => meal.code).toList(),
    for (final (name, intakes, trackedDays) in [
      ('me', intakeBox, trackedDayBox),
      ('partner', intakesOf(partnerBoxes), trackedDaysOf(partnerBoxes)),
      ('guest', intakesOf(guestBoxes), trackedDaysOf(guestBoxes)),
    ]) ...{
      '$name entries': [
        for (final intake in intakes.values) '${intake.id} ${intake.meal.code}',
      ],
      '$name kcal': trackedDays.values.single.caloriesTracked,
    },
  };

  /// Every profile logs oats twice and rice once on the same day: 330 kcal.
  Future<void> logOatsAndRiceInEveryProfile() async {
    final oats = customMeal('oats');
    final rice = customMeal('rice', kcal: 130);
    await customMealBox.addAll([
      MealDBO.fromMealEntity(oats),
      MealDBO.fromMealEntity(rice),
    ]);
    List<IntakeDBO> logged(String id) => [
      intakeOf('${id}1', oats),
      intakeOf('${id}2', oats),
      intakeOf('${id}3', rice),
    ];
    await log(intakeBox, trackedDayBox, configBox, logged('m'));
    for (final (id, boxes) in [('p', partnerBoxes), ('g', guestBoxes)]) {
      await log(
        intakesOf(boxes),
        trackedDaysOf(boxes),
        configOf(boxes),
        logged(id),
      );
    }
  }

  test('deleting a food corrected from a database removes the entries logged '
      'with the correction and keeps those logged before it (#506)', () async {
    final corrected = customMeal('4006381333931');
    final original = customMeal('4006381333931', source: MealSourceEntity.off);
    await customMealBox.add(MealDBO.fromMealEntity(corrected));
    await log(intakeBox, trackedDayBox, configBox, [
      intakeOf('before', original),
      intakeOf('after', corrected),
    ]);
    for (final boxes in [partnerBoxes, guestBoxes]) {
      await log(intakesOf(boxes), trackedDaysOf(boxes), configOf(boxes), []);
    }

    await run(customMealsBloc(), DeleteCustomMealEvent('4006381333931'));

    expect(customMealBox.isEmpty, isTrue);
    expect(intakeBox.values.map((intake) => intake.id), ['before']);
    expect(trackedDayBox.values.single.caloriesTracked, closeTo(100, 1e-9));
  });

  test('deleting a meal removes the entries every profile logged with it, '
      'and takes them off each day', () async {
    final oats = customMeal('oats');
    final rice = customMeal('rice', kcal: 130);
    await customMealBox.addAll([
      MealDBO.fromMealEntity(oats),
      MealDBO.fromMealEntity(rice),
    ]);
    await log(intakeBox, trackedDayBox, configBox, [intakeOf('m1', oats)]);
    await log(
      intakesOf(partnerBoxes),
      trackedDaysOf(partnerBoxes),
      configOf(partnerBoxes),
      [intakeOf('p1', oats), intakeOf('p2', oats), intakeOf('p3', rice)],
    );
    await log(
      intakesOf(guestBoxes),
      trackedDaysOf(guestBoxes),
      configOf(guestBoxes),
      [intakeOf('g1', rice)],
    );

    await run(customMealsBloc(), DeleteCustomMealEvent('oats'));

    expect(customMealBox.values.map((meal) => meal.code), ['rice']);
    expect(intakeBox.isEmpty, isTrue);
    expect(trackedDayBox.values.single.caloriesTracked, 0);
    expect(intakesOf(partnerBoxes).values.map((intake) => intake.id), ['p3']);
    final partnerDay = trackedDaysOf(partnerBoxes).values.single;
    expect(partnerDay.caloriesTracked, closeTo(130, 1e-9));
    expect(partnerDay.carbsTracked, closeTo(13, 1e-9));
    expect(partnerDay.fatTracked, closeTo(2.6, 1e-9));
    expect(partnerDay.proteinTracked, closeTo(6.5, 1e-9));
    // The guest never logged oats: their diary reads as it did.
    expect(intakesOf(guestBoxes).values.map((intake) => intake.id), ['g1']);
    expect(trackedDaysOf(guestBoxes).values.single.caloriesTracked, 130);
    expect(db.openedScopedBoxes, [
      (HiveDBProvider.intakeBoxName, '_partner'),
      (HiveDBProvider.favouriteMealBoxName, '_partner'),
      (HiveDBProvider.trackedDayBoxName, '_partner'),
      (HiveDBProvider.userBoxName, '_partner'),
      (HiveDBProvider.configBoxName, '_partner'),
      (HiveDBProvider.userActivityBoxName, '_partner'),
      (HiveDBProvider.preparedFoodBoxName, '_partner'),
      (HiveDBProvider.intakeBoxName, '_guest'),
      (HiveDBProvider.favouriteMealBoxName, '_guest'),
      (HiveDBProvider.trackedDayBoxName, '_guest'),
    ]);
    expect(
      db.closedScopedBoxes.toSet(),
      db.openedScopedBoxes.toSet(),
      reason: 'every box opened for another profile is closed again',
    );
  });

  // The entries go because the meal does, so the portions stay eaten (#745).
  test(
    'deleting a meal puts no portion back that another profile ate',
    () async {
      final oats = customMeal('oats');
      await customMealBox.add(MealDBO.fromMealEntity(oats));
      await log(
        intakesOf(partnerBoxes),
        trackedDaysOf(partnerBoxes),
        configOf(partnerBoxes),
        [intakeOf('p1', oats)],
      );
      final partner = FakeHiveDBProvider(
        intakeBox: intakesOf(partnerBoxes),
        preparedFoodBox:
            partnerBoxes[HiveDBProvider.preparedFoodBoxName]!
                as Box<PreparedFoodDBO>,
      );
      final prepared = PreparedFoodRepository(
        PreparedFoodDataSource(partner),
        IntakeDataSource(partner),
      );
      await prepared.addPreparedFood(oats, portions: 4, portionSize: 100);
      final food = (await prepared.getPreparedFood()).single;
      await prepared.linkIntake(food.id, 'p1', portions: 1);
      expect((await prepared.getPreparedFood()).single.portionsLeft, 3);

      await run(customMealsBloc(), DeleteCustomMealEvent('oats'));

      expect(intakesOf(partnerBoxes).isEmpty, isTrue);
      expect((await prepared.getPreparedFood()).single.portionsLeft, 3);
    },
  );

  // Its settings are not created until it is first activated, so nothing may
  // write them before.
  test(
    'leaves the diary of a profile that has not logged a day unopened',
    () async {
      final oats = customMeal('oats');
      await customMealBox.add(MealDBO.fromMealEntity(oats));
      await log(intakeBox, trackedDayBox, configBox, [intakeOf('m1', oats)]);
      await configOf(guestBoxes).clear();

      await run(customMealsBloc(), DeleteCustomMealEvent('oats'));

      expect(customMealBox.isEmpty, isTrue);
      expect(configOf(guestBoxes).isEmpty, isTrue);
      expect(db.openedScopedBoxes.where((box) => box.$2 == '_guest').toList(), [
        (HiveDBProvider.intakeBoxName, '_guest'),
        (HiveDBProvider.favouriteMealBoxName, '_guest'),
        (HiveDBProvider.trackedDayBoxName, '_guest'),
      ]);
      expect(db.closedScopedBoxes.toSet(), db.openedScopedBoxes.toSet());
    },
  );

  for (final event in [
    DeleteCustomMealEvent('oats'),
    MergeCustomMealsEvent(loserKey: 'oats', winnerKey: 'rice'),
  ]) {
    test('a failed ${event.runtimeType} ends in the failed state when the '
        'list cannot be loaded either', () async {
      await logOatsAndRiceInEveryProfile();
      activeTrackedDays.failNext = true;

      final state = await run(
        customMealsBloc(library: _UnreadableLibrary(db)),
        event,
      ).timeout(const Duration(seconds: 2));

      expect(state, isA<CustomMealsFailedState>());
    });
  }

  // A delete takes the calories off a day before the macros, and can fail
  // between the two.
  test('a delete run again corrects macros that did not follow the '
      'calories', () async {
    final oats = customMeal('oats');
    await customMealBox.add(MealDBO.fromMealEntity(oats));
    await log(intakeBox, trackedDayBox, configBox, []);
    final partnerDays = trackedDaysOf(partnerBoxes);
    await log(intakesOf(partnerBoxes), partnerDays, configOf(partnerBoxes), [
      intakeOf('p1', oats),
    ]);
    await intakesOf(partnerBoxes).clear();
    final partnerDay = partnerDays.values.single..caloriesTracked = 0;
    await partnerDays.put(partnerDays.keys.single, partnerDay);

    await run(customMealsBloc(), DeleteCustomMealEvent('oats'));

    final corrected = partnerDays.values.single;
    expect(corrected.carbsTracked, 0);
    expect(corrected.fatTracked, 0);
    expect(corrected.proteinTracked, 0);
  });

  // A star outlives the meal as the snapshot it holds, which an edit made
  // outside the edit form leaves behind.
  test('deleting a starred meal leaves its last version on every profile\'s '
      'favourites', () async {
    await customMealBox.add(MealDBO.fromMealEntity(customMeal('oats')));
    final starred = [favouriteMealBox, favouritesOf(partnerBoxes)];
    for (final box in starred) {
      final favourite = FavouriteMealDBO(
        meal: MealDBO.fromMealEntity(customMeal('oats', kcal: 90)),
        addedAt: DateTime(2026),
      );
      await box.put(favourite.mealKey, favourite);
    }

    await run(
      customMealsBloc(
        starred: FavouriteMealRepository(
          FavouriteMealDataSource(db),
          CustomMealDataSource(db),
          RecipeDataSource(db),
        ),
      ),
      DeleteCustomMealEvent('oats'),
    );

    expect(customMealBox.isEmpty, isTrue);
    for (final box in starred) {
      expect(box.values.single.meal.nutriments.energyKcal100, 100);
      expect(box.values.single.addedAt, DateTime(2026));
    }
    expect(favouritesOf(guestBoxes).isEmpty, isTrue);
  });

  test('merging a meal moves the entries every profile logged with it to '
      'the survivor, and corrects each day by the difference', () async {
    final loser = customMeal('loser');
    final winner = customMeal('winner', kcal: 160);
    await customMealBox.addAll([
      MealDBO.fromMealEntity(loser),
      MealDBO.fromMealEntity(winner),
    ]);
    await log(intakeBox, trackedDayBox, configBox, [intakeOf('m1', loser)]);
    await log(
      intakesOf(partnerBoxes),
      trackedDaysOf(partnerBoxes),
      configOf(partnerBoxes),
      [intakeOf('p1', loser), intakeOf('p2', loser)],
    );

    final result = await mergeUsecase().merge(
      loserKey: 'loser',
      winnerKey: 'winner',
    );

    expect(result.rewrittenIntakeCount, 3);
    expect(customMealBox.values.map((meal) => meal.code), ['winner']);
    expect(intakeBox.values.single.meal.code, 'winner');
    expect(trackedDayBox.values.single.caloriesTracked, closeTo(160, 1e-9));
    expect(intakesOf(partnerBoxes).values.map((intake) => intake.meal.code), [
      'winner',
      'winner',
    ]);
    final partnerDay = trackedDaysOf(partnerBoxes).values.single;
    expect(partnerDay.caloriesTracked, closeTo(320, 1e-9));
    expect(partnerDay.carbsTracked, closeTo(32, 1e-9));
    expect(partnerDay.fatTracked, closeTo(6.4, 1e-9));
    expect(partnerDay.proteinTracked, closeTo(16, 1e-9));
    expect(db.closedScopedBoxes.toSet(), db.openedScopedBoxes.toSet());
  });

  for (final (name, event, kcalAfter) in [
    ('delete', DeleteCustomMealEvent('oats'), 130),
    ('merge', MergeCustomMealsEvent(loserKey: 'oats', winnerKey: 'rice'), 390),
  ]) {
    test("a $name retried after it failed between an entry and its day's "
        'total leaves every total right', () async {
      await logOatsAndRiceInEveryProfile();
      final bloc = customMealsBloc();

      activeTrackedDays.failNext = true;
      expect(await run(bloc, event), isA<CustomMealsChangeFailedState>());
      // The entry changed and its day did not follow; the meal is still
      // there to try again with.
      expect(customMealBox.values.map((meal) => meal.code), ['oats', 'rice']);
      expect(trackedDayBox.values.single.caloriesTracked, 330);

      expect(
        await run(bloc, event),
        allOf(
          isA<CustomMealsLoadedState>(),
          isNot(isA<CustomMealsChangeFailedState>()),
        ),
      );

      expect(customMealBox.values.map((meal) => meal.code), ['rice']);
      for (final (intakes, trackedDays) in [
        (intakeBox, trackedDayBox),
        (intakesOf(partnerBoxes), trackedDaysOf(partnerBoxes)),
        (intakesOf(guestBoxes), trackedDaysOf(guestBoxes)),
      ]) {
        expect(intakes.values.map((intake) => intake.meal.code).toSet(), {
          'rice',
        });
        final tracked = trackedDays.values.single;
        expect(tracked.caloriesTracked, closeTo(kcalAfter, 1e-6));
        expect(tracked.carbsTracked, closeTo(kcalAfter / 10, 1e-6));
        expect(tracked.fatTracked, closeTo(kcalAfter / 50, 1e-6));
        expect(tracked.proteinTracked, closeTo(kcalAfter / 20, 1e-6));
      }
    });

    // The first try changed the partner's only entry of the meal and failed
    // before the day's total followed, so no entry of theirs names the meal
    // any more when it is run again.
    test("a $name run again corrects the day of a profile whose only entry of "
        'the meal had already changed', () async {
      final oats = customMeal('oats');
      final rice = customMeal('rice', kcal: 130);
      await customMealBox.addAll([
        MealDBO.fromMealEntity(oats),
        MealDBO.fromMealEntity(rice),
      ]);
      await log(intakeBox, trackedDayBox, configBox, [intakeOf('m1', rice)]);
      final partnerIntakes = intakesOf(partnerBoxes);
      await log(
        partnerIntakes,
        trackedDaysOf(partnerBoxes),
        configOf(partnerBoxes),
        [intakeOf('p1', rice), intakeOf('p2', oats)],
      );
      if (event is MergeCustomMealsEvent) {
        await partnerIntakes.putAt(1, intakeOf('p2', rice));
      } else {
        await partnerIntakes.deleteAt(1);
      }
      expect(
        trackedDaysOf(partnerBoxes).values.single.caloriesTracked,
        230,
        reason: 'the total still counts the entry as it was',
      );

      await run(customMealsBloc(), event);

      expect(customMealBox.values.map((meal) => meal.code), ['rice']);
      final kcal = event is MergeCustomMealsEvent ? 260 : 130;
      final partnerDay = trackedDaysOf(partnerBoxes).values.single;
      expect(partnerDay.caloriesTracked, closeTo(kcal, 1e-6));
      expect(partnerDay.carbsTracked, closeTo(kcal / 10, 1e-6));
      expect(partnerDay.fatTracked, closeTo(kcal / 50, 1e-6));
      expect(partnerDay.proteinTracked, closeTo(kcal / 20, 1e-6));
      expect(db.closedScopedBoxes.toSet(), db.openedScopedBoxes.toSet());
    });

    for (final baseName in [
      HiveDBProvider.userBoxName,
      HiveDBProvider.configBoxName,
      HiveDBProvider.userActivityBoxName,
    ]) {
      test("a $name goes through when the unreadable $baseName is of a "
          'profile with nothing to change', () async {
        await logOatsAndRiceInEveryProfile();
        await trackedDaysOf(guestBoxes).clear();
        await intakesOf(guestBoxes).clear();
        await log(
          intakesOf(guestBoxes),
          trackedDaysOf(guestBoxes),
          configOf(guestBoxes),
          [intakeOf('g3', customMeal('rice', kcal: 130))],
        );
        db.unreadableBox = (baseName, '_guest');

        final state = await run(customMealsBloc(), event);

        expect(state, isNot(isA<CustomMealsChangeFailedState>()));
        expect(customMealBox.values.map((meal) => meal.code), ['rice']);
        expect(trackedDayBox.values.single.caloriesTracked, kcalAfter);
        expect(trackedDaysOf(guestBoxes).values.single.caloriesTracked, 130);
        expect(db.closedScopedBoxes.toSet(), db.openedScopedBoxes.toSet());
      });
    }

    // The guest logged none of the meal, but an earlier try left its days
    // wrong. The two errors cancel out over all its days, so only a look at
    // each day finds them.
    test("a $name corrects, or else stops before, a profile with wrong totals "
        'and no entry of the meal', () async {
      await logOatsAndRiceInEveryProfile();
      final guestIntakes = intakesOf(guestBoxes);
      final guestDays = trackedDaysOf(guestBoxes);
      final rice = customMeal('rice', kcal: 130);
      await guestIntakes.clear();
      await guestDays.clear();
      await guestIntakes.addAll([
        intakeOf('g1', rice),
        IntakeDBO(
          id: 'g2',
          unit: 'g',
          amount: 100,
          type: IntakeTypeDBO.breakfast,
          meal: MealDBO.fromMealEntity(rice),
          dateTime: day.add(const Duration(days: 1)),
        ),
      ]);
      final rows = AddTrackedDayUsecase(
        TrackedDayRepository(
          TrackedDayDataSource(
            FakeHiveDBProvider(
              trackedDayBox: guestDays,
              configBox: configOf(guestBoxes),
              appConfigBox: appConfigBox,
            ),
          ),
        ),
      );
      for (final (offset, kcal) in [(0, 180.0), (1, 80.0)]) {
        final date = day.add(Duration(days: offset));
        await rows.addNewTrackedDay(date, 2000, 250, 70, 100);
        await rows.addDayCaloriesTracked(date, kcal);
        await rows.addDayMacrosTracked(
          date,
          carbsTracked: 13,
          fatTracked: 2.6,
          proteinTracked: 6.5,
        );
      }
      List<double> guestKcal() => [
        for (final day in guestDays.values) day.caloriesTracked,
      ];
      final bloc = customMealsBloc();

      db.unreadableBox = (HiveDBProvider.userActivityBoxName, '_guest');
      expect(await run(bloc, event), isA<CustomMealsChangeFailedState>());
      expect(customMealBox.values.map((meal) => meal.code), ['oats', 'rice']);
      expect(trackedDayBox.values.single.caloriesTracked, 330);
      expect(guestKcal(), [180, 80]);

      db.unreadableBox = null;
      expect(
        await run(bloc, event),
        isNot(isA<CustomMealsChangeFailedState>()),
      );
      expect(guestKcal(), [closeTo(130, 1e-6), closeTo(130, 1e-6)]);
      expect(db.closedScopedBoxes.toSet(), db.openedScopedBoxes.toSet());
    });

    // The guest comes last, so without opening every box up front the other
    // two diaries would be changed by the time its box fails.
    for (final baseName in [
      HiveDBProvider.intakeBoxName,
      HiveDBProvider.trackedDayBoxName,
      HiveDBProvider.favouriteMealBoxName,
    ]) {
      test("a $name changes nothing when another profile's $baseName cannot "
          'be opened', () async {
        await logOatsAndRiceInEveryProfile();
        final before = stored();
        db.unreadableBox = (baseName, '_guest');

        final state = await run(customMealsBloc(), event);

        expect(
          state,
          isA<CustomMealsChangeFailedState>().having(
            (state) => state.meals.map((meal) => meal.code),
            'the meals still listed',
            ['oats', 'rice'],
          ),
        );
        expect(stored(), before);
        expect(favourites.calls, 0);
        expect(db.openedScopedBoxes, isNotEmpty);
        expect(db.closedScopedBoxes.toSet(), db.openedScopedBoxes.toSet());
      });
    }
  }
}

/// Profiles `me` (active), `partner` and `guest`; the other profiles' boxes
/// are handed out by [openScopedBox], as the real provider opens them.
class _ProfilesHiveDBProvider extends FakeHiveDBProvider {
  final Box<ProfileDBO> _profiles;
  final Map<String, Map<String, Box<dynamic>>> _scopedBoxes;
  final openedScopedBoxes = <(String, String)>[];
  final closedScopedBoxes = <(String, String)>[];

  /// The base name and suffix of the box that cannot be opened, as a corrupt
  /// file would be.
  (String, String)? unreadableBox;

  _ProfilesHiveDBProvider({
    required Box<ProfileDBO> profiles,
    required Map<String, Map<String, Box<dynamic>>> scopedBoxes,
    super.customMealBox,
    super.intakeBox,
    super.trackedDayBox,
    super.favouriteMealBox,
    super.userActivityBox,
    super.configBox,
    super.appConfigBox,
  }) : _profiles = profiles,
       _scopedBoxes = scopedBoxes,
       super(activeProfileId: 'me');

  @override
  Box<ProfileDBO> get profileBox => _profiles;

  @override
  Future<Box<E>> openScopedBox<E>(String baseName, String boxSuffix) async {
    if ((baseName, boxSuffix) == unreadableBox) {
      throw HiveError('Cannot open $baseName$boxSuffix');
    }
    openedScopedBoxes.add((baseName, boxSuffix));
    return _scopedBoxes[boxSuffix]![baseName]! as Box<E>;
  }

  // The test keeps reading the boxes afterwards, so record the close instead.
  @override
  Future<void> closeScopedBox<E>(String baseName, String boxSuffix) async {
    closedScopedBoxes.add((baseName, boxSuffix));
  }
}

/// The active profile's day totals; one write can be made to fail, as when
/// the app is killed after an entry was written and before its day was.
class _FlakyTrackedDays extends AddTrackedDayUsecase {
  _FlakyTrackedDays(super.trackedDayRepository);

  bool failNext = false;

  void _failIfAsked() {
    if (!failNext) return;
    failNext = false;
    throw StateError('cannot write the tracked day');
  }

  @override
  Future<void> addDayCaloriesTracked(DateTime day, double caloriesTracked) {
    _failIfAsked();
    return super.addDayCaloriesTracked(day, caloriesTracked);
  }

  @override
  Future<void> removeDayCaloriesTracked(DateTime day, double caloriesTracked) {
    _failIfAsked();
    return super.removeDayCaloriesTracked(day, caloriesTracked);
  }
}

/// The library as it is when its box cannot be read.
class _UnreadableLibrary extends CustomMealDataSource {
  _UnreadableLibrary(super.db);

  @override
  List<MealDBO> getAllCustomMeals() => throw HiveError('cannot read');
}

/// No meal here is starred.
class _NoFavourites implements FavouriteMealRepository {
  /// How often a delete or merge came to rewrite the favourites.
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    return Future<void>.value();
  }
}
