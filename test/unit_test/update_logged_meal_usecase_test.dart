import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/usecase/update_logged_meal_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Taking a custom meal's edit over to the diary entries already logged
/// with it (#1467).
void main() {
  final monday = DateTime(2026, 10, 5, 12);
  final tuesday = DateTime(2026, 10, 6, 12);
  final wednesday = DateTime(2026, 10, 7, 12);

  late Box<IntakeDBO> intakes;
  late Box<TrackedDayDBO> rows;
  late Box<ProfileDBO> profiles;
  late Box<ConfigDBO> config;
  late Box<UserActivityDBO> activities;
  var boxes = 0;

  setUpAll(registerHiveAdaptersOnce);

  Future<Box<T>> open<T>(String name) =>
      Hive.openBox<T>('update_logged_${name}_${boxes++}', bytes: Uint8List(0));

  ProfileDBO profile(String id) => ProfileDBO(
    id: id,
    name: id,
    createdAt: DateTime(2026),
    boxSuffix: id == 'me' ? '' : '_$id',
  );

  setUp(() async {
    intakes = await open<IntakeDBO>('intake');
    rows = await open<TrackedDayDBO>('day');
    profiles = await open<ProfileDBO>('profile');
    config = await open<ConfigDBO>('config');
    activities = await open<UserActivityDBO>('activity');
    await profiles.add(profile('me'));
  });

  /// The usecase over the boxes above, with [intakeBox] or [trackedDayBox]
  /// in place of one of them.
  Future<UpdateLoggedMealUsecase> usecase({
    Box<IntakeDBO>? intakeBox,
    Box<TrackedDayDBO>? trackedDayBox,
  }) async {
    final db = FakeHiveDBProvider(
      activeProfileId: 'me',
      configBox: config,
      intakeBox: intakeBox ?? intakes,
      trackedDayBox: trackedDayBox ?? rows,
      userActivityBox: activities,
      profileBox: profiles,
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    return UpdateLoggedMealUsecase(
      IntakeRepository(IntakeDataSource(db)),
      configDataSource,
      db,
    );
  }

  MealEntity oats({
    String? code = 'uuid-oats',
    String name = 'Oats',
    double? kcal = 100,
    double carbs = 20,
    double fat = 2,
    double protein = 4,
    double? iron,
    String? unit = 'g',
    double? serving = 50,
    MealSourceEntity source = MealSourceEntity.custom,
  }) => MealEntity(
    code: code,
    name: name,
    url: null,
    mealQuantity: null,
    mealUnit: unit,
    servingQuantity: serving,
    servingUnit: unit,
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: carbs,
      fat100: fat,
      proteins100: protein,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
      iron100: iron,
    ),
    source: source,
  );

  Future<void> log(
    String id,
    MealEntity meal,
    DateTime at, {
    double amount = 100,
    String unit = 'g',
    IntakeTypeDBO type = IntakeTypeDBO.breakfast,
  }) => intakes.add(
    IntakeDBO(
      id: id,
      unit: unit,
      amount: amount,
      type: type,
      meal: MealDBO.fromMealEntity(meal),
      dateTime: at,
      loggedUtcOffsetMinutes: 60,
    ),
  );

  Future<void> row(DateTime at, double kcal) => rows.put(
    at.toParsedDay(),
    TrackedDayDBO(
      day: DateTime(at.year, at.month, at.day),
      calorieGoal: 2000,
      caloriesTracked: kcal,
      carbsGoal: 250,
      carbsTracked: kcal / 5,
      fatGoal: 60,
      fatTracked: kcal / 50,
      proteinGoal: 90,
      proteinTracked: kcal / 25,
    ),
  );

  IntakeDBO stored(String id) => intakes.values.singleWhere((i) => i.id == id);

  double? kcalOf(String id) => stored(id).meal.nutriments.energyKcal100;

  double trackedOn(DateTime at) => rows.get(at.toParsedDay())!.caloriesTracked;

  Future<int?> apply(UpdateLoggedMealUsecase updateLoggedMeal, MealEntity m) =>
      updateLoggedMeal.apply(m, startedOn: ProfileStamp.now());

  test('a meal nothing was logged with has nothing to update', () async {
    await log('other', oats(code: 'uuid-other'), monday);
    final updateLoggedMeal = await usecase();

    expect((await updateLoggedMeal.preview(oats(kcal: 200))).count, 0);
    expect(await apply(updateLoggedMeal, oats(kcal: 200)), 0);
    expect(kcalOf('other'), 100);
  });

  test('a meal without a code or a name matches nothing', () async {
    await log('unnamed', oats(code: null, name: ''), monday);
    final updateLoggedMeal = await usecase();
    final nameless = MealEntity.fromMealDBO(
      MealDBO.fromMealEntity(oats(code: null, kcal: 200)),
    ).withName(null);

    expect((await updateLoggedMeal.preview(nameless)).count, 0);
    expect(await apply(updateLoggedMeal, nameless), 0);
  });

  test('looking changes nothing', () async {
    await log('a', oats(), monday);
    await row(monday, 100);
    final updateLoggedMeal = await usecase();

    expect((await updateLoggedMeal.preview(oats(kcal: 200))).count, 1);

    expect(kcalOf('a'), 100);
    expect(trackedOn(monday), 100);
  });

  test('entries on several days take the new values and keep their amount, '
      'date and meal; every day total follows, and no goal moves', () async {
    await log('mon1', oats(), monday, amount: 100);
    await log('mon2', oats(), monday, amount: 50, type: IntakeTypeDBO.snack);
    await log('tue', oats(), tuesday, amount: 200);
    await log('bread', oats(code: 'uuid-bread', kcal: 300), tuesday);
    await log('wed', oats(code: 'uuid-bread', kcal: 300), wednesday);
    await row(monday, 150);
    await row(tuesday, 500);
    await row(wednesday, 300);
    final updateLoggedMeal = await usecase();
    final edited = oats(
      name: 'Rolled oats',
      kcal: 200,
      carbs: 30,
      fat: 6,
      protein: 8,
      iron: 3,
    );

    expect((await updateLoggedMeal.preview(edited)).count, 3);
    expect(await apply(updateLoggedMeal, edited), 3);

    for (final id in ['mon1', 'mon2', 'tue']) {
      expect(kcalOf(id), 200);
      expect(stored(id).meal.nutriments.iron100, 3);
      expect(stored(id).meal.name, 'Rolled oats');
      expect(stored(id).loggedUtcOffsetMinutes, 60);
    }
    expect(stored('mon2').amount, 50);
    expect(stored('mon2').unit, 'g');
    expect(stored('mon2').type, IntakeTypeDBO.snack);
    expect(stored('mon2').dateTime, monday);
    expect(kcalOf('bread'), 300);
    expect(trackedOn(monday), 300);
    expect(trackedOn(tuesday), 700);
    expect(trackedOn(wednesday), 300);
    final mondayRow = rows.get(monday.toParsedDay())!;
    expect(mondayRow.carbsTracked, closeTo(45, 1e-9));
    expect(mondayRow.fatTracked, closeTo(9, 1e-9));
    expect(mondayRow.proteinTracked, closeTo(12, 1e-9));
    expect(mondayRow.calorieGoal, 2000);
    expect(intakes.length, 5);
  });

  test('the stored entry itself is kept, so a field added to it later '
      'cannot be left behind', () async {
    await log('a', oats(), monday);
    final entry = stored('a');

    await apply(await usecase(), oats(kcal: 200));

    expect(stored('a'), same(entry));
    expect(kcalOf('a'), 200);
  });

  test('entries that already have the values are not counted', () async {
    await log('old', oats(), monday);
    await log('new', oats(kcal: 200), tuesday);
    final updateLoggedMeal = await usecase();

    expect((await updateLoggedMeal.preview(oats(kcal: 200))).count, 1);
    await apply(updateLoggedMeal, oats(kcal: 200));
    expect((await updateLoggedMeal.preview(oats(kcal: 200))).count, 0);
  });

  test('a rounding error is no other value, a small edit is', () async {
    await log('a', oats(kcal: 333.3333, iron: 0.004), monday);
    final updateLoggedMeal = await usecase();

    final noise = oats(kcal: 333.3333 * (1 + 1e-12), iron: 0.004 * (1 + 1e-12));
    expect((await updateLoggedMeal.preview(noise)).count, 0);
    final edited = oats(kcal: 333.3333, iron: 0.0041);
    expect((await updateLoggedMeal.preview(edited)).count, 1);
    final cleared = oats(kcal: 333.3333, iron: 0);
    expect((await updateLoggedMeal.preview(cleared)).count, 1);
  });

  test('an entry stored with a broken value can take the new one', () async {
    await log('nan', oats(kcal: double.nan), monday);
    await log('infinite', oats(kcal: double.infinity), monday);

    expect((await (await usecase()).preview(oats(kcal: 200))).count, 2);
  });

  test('a new serving or package size alone has nothing to update', () async {
    await log('a', oats(unit: 'gml'), monday);
    final updateLoggedMeal = await usecase();

    final preview = await updateLoggedMeal.preview(
      oats(unit: 'g/ml', serving: 80),
    );
    expect(preview.count, 0);
  });

  test('entries logged before different edits all end on the last one, and '
      'the totals count what each had', () async {
    // Logged at 100 kcal, then at 150 after a first edit nobody took over.
    await log('first', oats(), monday);
    await log('second', oats(kcal: 150), monday);
    await row(monday, 250);
    final updateLoggedMeal = await usecase();

    expect(await apply(updateLoggedMeal, oats(kcal: 200)), 2);
    expect(trackedOn(monday), 400);

    expect(await apply(updateLoggedMeal, oats(kcal: 120)), 2);
    expect(trackedOn(monday), 240);
    expect(kcalOf('first'), 120);
    expect(kcalOf('second'), 120);
  });

  test('an edit that also changed the barcode finds the entries under the '
      'new one', () async {
    await log('a', oats(), monday);
    final updateLoggedMeal = await usecase();
    final edited = oats(code: '4006381333931', kcal: 200);
    // What saving the meal does first (#1417).
    await IntakeRepository(
      IntakeDataSource(
        FakeHiveDBProvider(
          activeProfileId: 'me',
          intakeBox: intakes,
          profileBox: profiles,
        ),
      ),
    ).moveCustomMealInEveryProfile(
      fromMealKey: 'uuid-oats',
      toMeal: MealDBO.fromMealEntity(edited),
    );

    expect((await updateLoggedMeal.preview(edited)).count, 1);
    expect(await apply(updateLoggedMeal, edited), 1);
    expect(kcalOf('a'), 200);
  });

  test('foods from a database and recipes are left alone', () async {
    await log('off', oats(source: MealSourceEntity.off), monday);
    await log('recipe', oats(source: MealSourceEntity.recipe), monday);
    final updateLoggedMeal = await usecase();

    expect((await updateLoggedMeal.preview(oats(kcal: 200))).count, 0);
    expect(await apply(updateLoggedMeal, oats(kcal: 200)), 0);
    final recipe = oats(kcal: 200, source: MealSourceEntity.recipe);
    expect((await updateLoggedMeal.preview(recipe)).count, 0);
    expect(await apply(updateLoggedMeal, recipe), 0);
    expect(kcalOf('off'), 100);
    expect(kcalOf('recipe'), 100);
  });

  group('serving and unit', () {
    test('an entry logged in servings keeps its weight when the serving '
        'size changes', () async {
      // Two servings of 50 g are stored as 100 g.
      await log('s', oats(serving: 50), monday, unit: 'serving');
      await row(monday, 100);
      final updateLoggedMeal = await usecase();
      final edited = oats(kcal: 200, serving: 80);

      expect((await updateLoggedMeal.preview(edited)).servingChanged, isTrue);
      await apply(updateLoggedMeal, edited);

      expect(stored('s').amount, 100);
      expect(stored('s').unit, 'serving');
      expect(trackedOn(monday), 200);
    });

    test('the serving is not mentioned when no entry was logged in it, or '
        'when it stayed the same', () async {
      await log('grams', oats(serving: 50), monday);
      final updateLoggedMeal = await usecase();
      expect(
        (await updateLoggedMeal.preview(
          oats(kcal: 200, serving: 80),
        )).servingChanged,
        isFalse,
      );

      await log('s', oats(serving: 50), monday, unit: 'serving');
      expect(
        (await updateLoggedMeal.preview(oats(kcal: 200))).servingChanged,
        isFalse,
      );
    });

    test('grams are never read as millilitres, nor the other way', () async {
      await log('g', oats(unit: 'g'), monday);
      await log('either', oats(unit: 'gml'), monday, unit: 'g/ml');
      await log('ml', oats(unit: 'ml'), monday);
      await row(monday, 300);
      final updateLoggedMeal = await usecase();
      final edited = oats(kcal: 200, unit: 'ml');

      final preview = await updateLoggedMeal.preview(edited);
      expect(preview.count, 2);
      expect(preview.otherUnitCount, 1);
      expect(await apply(updateLoggedMeal, edited), 2);

      expect(kcalOf('g'), 100);
      expect(stored('g').meal.mealUnit, 'g');
      expect(kcalOf('either'), 200);
      expect(kcalOf('ml'), 200);
      expect(trackedOn(monday), 500);
    });
  });

  group('a meal without a weight (#1751)', () {
    // Its values are the totals of one serving, stored as 100.
    MealEntity counted({double kcal = 100}) =>
        oats(kcal: kcal, unit: 'g/ml').asCountedInServings();

    test('entries in servings are left as logged once it gets a '
        'weight', () async {
      await log('two', counted(kcal: 420), monday, amount: 200);
      await row(monday, 840);
      final updateLoggedMeal = await usecase();

      for (final unit in ['g', 'ml', 'g/ml']) {
        // The same serving, now known to weigh 250: 168 kcal per 100.
        final weighed = oats(kcal: 168, unit: unit, serving: 250);
        final preview = await updateLoggedMeal.preview(weighed);
        expect(preview.count, 0, reason: unit);
        expect(preview.otherUnitCount, 1, reason: unit);
        expect(await apply(updateLoggedMeal, weighed), 0, reason: unit);
      }
      expect(kcalOf('two'), 420);
      expect(trackedOn(monday), 840);

      // Next to an entry with a weight, only that one changes.
      await log('grams', oats(unit: 'g/ml'), tuesday);
      await row(tuesday, 100);
      final weighed = oats(kcal: 168, unit: 'g', serving: 250);
      expect((await updateLoggedMeal.preview(weighed)).count, 1);
      expect(await apply(updateLoggedMeal, weighed), 1);
      expect(trackedOn(monday), 840);
      expect(trackedOn(tuesday), 168);
    });

    test('entries with a weight are left as logged once it has none', () async {
      await log('grams', oats(kcal: 168, serving: 250), monday, amount: 250);
      await log(
        'either',
        oats(kcal: 168, unit: 'g/ml', serving: 250),
        monday,
        amount: 250,
        unit: 'serving',
      );
      await row(monday, 840);
      final updateLoggedMeal = await usecase();

      final preview = await updateLoggedMeal.preview(counted(kcal: 420));
      expect(preview.count, 0);
      expect(preview.otherUnitCount, 2);
      expect(await apply(updateLoggedMeal, counted(kcal: 420)), 0);

      expect(kcalOf('grams'), 168);
      expect(kcalOf('either'), 168);
      expect(trackedOn(monday), 840);
    });

    test('entries in servings take new values while it has none', () async {
      await log('two', counted(), monday, amount: 200, unit: 'serving');
      await row(monday, 200);
      final updateLoggedMeal = await usecase();

      final preview = await updateLoggedMeal.preview(counted(kcal: 420));
      expect(preview.count, 1);
      expect(preview.otherUnitCount, 0);
      expect(preview.servingChanged, isFalse);
      expect(await apply(updateLoggedMeal, counted(kcal: 420)), 1);

      expect(stored('two').amount, 200);
      expect(trackedOn(monday), 840);
    });
  });

  group('the unit an entry was logged in', () {
    test('a "g/ml" meal weighed in g or oz does not become ml', () async {
      await log('g', oats(unit: 'g/ml'), monday, unit: 'g');
      await log('oz', oats(unit: 'g/ml'), monday, unit: 'oz');
      await log('fl', oats(unit: 'g/ml'), monday, unit: 'fl.oz');
      await log('serving', oats(unit: 'g/ml'), monday, unit: 'serving');
      final updateLoggedMeal = await usecase();

      final toMl = oats(kcal: 200, unit: 'ml');
      expect((await updateLoggedMeal.preview(toMl)).count, 2);
      expect((await updateLoggedMeal.preview(toMl)).otherUnitCount, 2);
      final toG = oats(kcal: 200, unit: 'g');
      expect((await updateLoggedMeal.preview(toG)).count, 3);
      expect((await updateLoggedMeal.preview(toG)).otherUnitCount, 1);

      await apply(updateLoggedMeal, toMl);
      expect(kcalOf('g'), 100);
      expect(kcalOf('oz'), 100);
      expect(kcalOf('fl'), 200);
      expect(kcalOf('serving'), 200);
    });

    for (final unit in ['oz', 'kg', 'cl', 'can']) {
      test('5 $unit from a pasted import stay 5 $unit', () async {
        // The import stores the amount in the unit it was written in, and
        // the values per 100 of that unit.
        await log('i', oats(unit: unit), monday, amount: 5, unit: unit);
        await row(monday, 5);
        final updateLoggedMeal = await usecase();

        for (final edited in ['g', 'ml', 'g/ml']) {
          final meal = oats(kcal: 200, unit: edited);
          final preview = await updateLoggedMeal.preview(meal);
          expect(preview.count, 0);
          expect(preview.otherUnitCount, 1);
          expect(await apply(updateLoggedMeal, meal), 0);
        }
        expect(stored('i').meal.mealUnit, unit);
        expect(trackedOn(monday), 5);
      });
    }
  });

  test('a nutrient that is unset and one that is 0 are no difference: the '
      'simple form saves a blank one as 0', () async {
    await log('a', oats(), monday);
    final updateLoggedMeal = await usecase();

    expect((await updateLoggedMeal.preview(oats(iron: 0))).count, 0);
    expect((await updateLoggedMeal.preview(oats(iron: 1))).count, 1);
  });

  group('other profiles', () {
    test('are named in the preview only when there are any', () async {
      await log('a', oats(), monday);
      final updateLoggedMeal = await usecase();
      expect(
        (await updateLoggedMeal.preview(oats(kcal: 200))).hasOtherProfiles,
        isFalse,
      );

      await profiles.add(profile('partner'));
      expect(
        (await updateLoggedMeal.preview(oats(kcal: 200))).hasOtherProfiles,
        isTrue,
      );
    });

    test('their boxes are never opened', () async {
      await profiles.add(profile('partner'));
      await log('a', oats(), monday);
      // FakeHiveDBProvider hands out the active boxes only; opening another
      // profile's would reach for an encrypted box and throw.
      expect(await apply(await usecase(), oats(kcal: 200)), 1);
    });

    test('a profile switch after the question changes nothing', () async {
      await log('a', oats(), monday);
      final updateLoggedMeal = await usecase();
      final preview = await updateLoggedMeal.preview(oats(kcal: 200));
      await withProfileSwitchLock(() async {});

      expect(
        await updateLoggedMeal.apply(
          oats(kcal: 200),
          startedOn: preview.startedOn,
        ),
        isNull,
      );
      expect(kcalOf('a'), 100);
    });
  });

  group('a failed write', () {
    setUp(() async {
      await log('mon', oats(), monday);
      await log('tue', oats(), tuesday);
      await row(monday, 100);
      await row(tuesday, 100);
    });

    void expectUntouched() {
      expect(kcalOf('mon'), 100);
      expect(kcalOf('tue'), 100);
      expect(trackedOn(monday), 100);
      expect(trackedOn(tuesday), 100);
      expect(rows.get(monday.toParsedDay())!.carbsTracked, 20);
    }

    test('of the entries leaves entries and totals as they were', () async {
      final failing = _FailingBox<IntakeDBO>(intakes, failures: 1);
      final updateLoggedMeal = await usecase(intakeBox: failing);

      await expectLater(
        apply(updateLoggedMeal, oats(kcal: 200)),
        throwsA(isA<StateError>()),
      );
      expectUntouched();

      // The next try goes through.
      expect(await apply(updateLoggedMeal, oats(kcal: 200)), 2);
      expect(trackedOn(monday), 200);
      expect(trackedOn(tuesday), 200);
    });

    test('of the totals puts the entries and the totals back', () async {
      final failing = _FailingBox<TrackedDayDBO>(rows, failures: 1);
      final updateLoggedMeal = await usecase(trackedDayBox: failing);

      await expectLater(
        apply(updateLoggedMeal, oats(kcal: 200)),
        throwsA(isA<StateError>()),
      );
      expectUntouched();
      expect(await apply(updateLoggedMeal, oats(kcal: 200)), 2);
      expect(trackedOn(monday), 200);
    });

    test('that also fails to be undone reports the first error', () async {
      final failing = _FailingBox<TrackedDayDBO>(rows, failures: 9);
      final updateLoggedMeal = await usecase(trackedDayBox: failing);

      await expectLater(
        apply(updateLoggedMeal, oats(kcal: 200)),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', 'write 1'),
        ),
      );
      expectUntouched();
    });

    test('that cannot be undone on disk still leaves totals that match the '
        'entries', () async {
      final updateLoggedMeal = await usecase(
        // The first write, the update itself, goes through.
        intakeBox: _FailingBox<IntakeDBO>(intakes, failures: 9, after: 1),
        trackedDayBox: _FailingBox<TrackedDayDBO>(rows, failures: 1),
      );

      await expectLater(
        apply(updateLoggedMeal, oats(kcal: 200)),
        throwsA(isA<StateError>()),
      );
      expectUntouched();
    });

    test('that fails only after the entries reached the disk writes the old '
        'ones back', () async {
      // Hive tidies up its file after a write, and that can fail by itself.
      final failing = _FailingBox<IntakeDBO>(
        intakes,
        failures: 1,
        writesFirst: true,
      );
      final onDisk = <List<double?>>[];
      failing.onWrite = (written) => onDisk.add([
        for (final intake in written) intake.meal.nutriments.energyKcal100,
      ]);
      final updateLoggedMeal = await usecase(intakeBox: failing);

      await expectLater(
        apply(updateLoggedMeal, oats(kcal: 200)),
        throwsA(isA<StateError>()),
      );
      expect(onDisk, [
        [200, 200],
        [100, 100],
      ]);
      expectUntouched();
    });

    test(
      'inside Hive leaves entries with their meal, still deletable',
      () async {
        // Written to a real file: only then is it Hive itself that fails.
        final directory = await Directory.systemTemp.createTemp('ont_1467');
        final onDisk = await Hive.openBox<IntakeDBO>(
          'update_logged_file_${boxes++}',
          path: directory.path,
        );
        addTearDown(() async {
          await onDisk.close();
          await directory.delete(recursive: true);
        });
        await onDisk.addAll([
          for (final intake in intakes.values)
            IntakeDBO.fromJson(
              jsonDecode(jsonEncode(intake)) as Map<String, dynamic>,
            ),
        ]);

        await expectLater(
          IntakeDataSource(
            FakeHiveDBProvider(intakeBox: onDisk),
          ).replaceCustomMealOnIntakes(
            mealKey: 'uuid-oats',
            toMeal: _UnwritableMeal(),
            where: (_) => true,
          ),
          throwsA(isA<StateError>()),
        );

        expect(onDisk.values.map((intake) => intake.meal.name), [
          'Oats',
          'Oats',
        ]);
        await onDisk.values.first.delete();
        expect(onDisk.length, 1);
      },
    );
  });
}

/// A meal Hive fails to write, as it does on a full disk.
class _UnwritableMeal extends Fake implements MealDBO {
  @override
  String? get code => throw StateError('disk full');
}

/// [_box], with [failures] batch writes failing once [after] have gone
/// through, as on a full disk: before anything is written, or with
/// [writesFirst] right after.
class _FailingBox<E> implements Box<E> {
  final Box<E> _box;
  final int failures;
  final int after;
  final bool writesFirst;
  void Function(Iterable<E> written)? onWrite;
  var _writes = 0;

  _FailingBox(
    this._box, {
    required this.failures,
    this.after = 0,
    this.writesFirst = false,
  });

  @override
  Iterable<E> get values => _box.values;

  @override
  bool get isEmpty => _box.isEmpty;

  @override
  bool get isNotEmpty => _box.isNotEmpty;

  @override
  Map<dynamic, E> toMap() => _box.toMap();

  @override
  Future<void> putAll(Map<dynamic, E> entries) async {
    _writes++;
    final fails = _writes > after && _writes <= after + failures;
    if (fails && !writesFirst) throw StateError('write $_writes');
    onWrite?.call(entries.values);
    await _box.putAll(entries);
    if (fails) throw StateError('write $_writes');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
