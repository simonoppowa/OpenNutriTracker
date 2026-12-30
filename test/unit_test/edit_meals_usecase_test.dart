import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/kept_barcode_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/kept_barcode_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/meal_list_draft.dart';
import 'package:opennutritracker/core/domain/usecase/edit_meals_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

import '../fixture/meal_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/meals.dart';

IntakeTypeEntity _extra(String name) => IntakeTypeEntity.extra(name);

/// Hive reads the unit to write the row, which throws while [broken].
class _Intake extends IntakeDBO {
  static var broken = false;

  _Intake(String id, {super.extraMeal, int day = 28})
    : super(
        id: id,
        unit: 'g',
        amount: 100,
        type: IntakeTypeDBO.snack,
        meal: MealDBO.fromMealEntity(MealEntityFixtures.mealOne),
        dateTime: DateTime(2026, 12, day, 10),
        loggedUtcOffsetMinutes: 60,
      );

  @override
  String get unit => broken ? throw StateError('disk full') : super.unit;
}

class _FailingConfig extends ConfigDataSource {
  _FailingConfig(super.db);

  @override
  Future<void> setConfigMeals(
    List<IntakeTypeEntity> meals, {
    Map<String, String> renames = const {},
  }) async => throw StateError('disk full');
}

/// A box whose next write fails, as on a full disk.
class _FailingOnce extends Fake implements Box<ConfigDBO> {
  final Box<ConfigDBO> _box;
  var _broken = true;

  _FailingOnce(this._box);

  @override
  ConfigDBO? get(dynamic key, {ConfigDBO? defaultValue}) => _box.get(key);

  @override
  Future<void> put(dynamic key, ConfigDBO value) async {
    if (_broken) {
      _broken = false;
      throw StateError('disk full');
    }
    await _box.put(key, value);
  }
}

/// #1562: renaming and moving extra meals, down to the boxes.
void main() {
  late Directory dir;
  late Box<IntakeDBO> intakes;
  late Box<KeptBarcodeDBO> barcodes;
  late Box<ConfigDBO> appConfig;
  late Box<ConfigDBO> profileConfig;
  late FakeHiveDBProvider db;
  late ConfigDataSource config;

  EditMealsUsecase usecase({ConfigDataSource? failing}) => EditMealsUsecase(
    ConfigRepository(failing ?? config),
    IntakeRepository(IntakeDataSource(db)),
    KeptBarcodeRepository(KeptBarcodeDataSource(db)),
  );

  KeptBarcodeDBO barcode(String? extraMeal) => KeptBarcodeDBO(
    barcode: '4000417025005',
    day: DateTime(2026, 12, 28),
    type: IntakeTypeDBO.snack,
    amount: 30,
    amountInOunces: true,
    extraMeal: extraMeal,
  );

  Map<String, String?> mealById() => {
    for (final intake in intakes.values) intake.id: intake.extraMeal,
  };

  Future<List<String>> storedKeys() async => [
    for (final meal in (await usecase().load()).meals) meal.key,
  ];

  setUp(() async {
    _Intake.broken = false;
    dir = Directory.systemTemp.createTempSync('edit_meals');
    Hive.init(dir.path);
    registerHiveAdaptersOnce();
    intakes = await Hive.openBox('intakes');
    barcodes = await Hive.openBox('barcodes');
    appConfig = await Hive.openBox('app');
    profileConfig = await Hive.openBox('profile');
    db = FakeHiveDBProvider(
      intakeBox: intakes,
      keptBarcodeBox: barcodes,
      appConfigBox: appConfig,
      configBox: profileConfig,
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
  });

  tearDown(() async {
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  test('a rename takes the entries of all days and the kept barcodes along, '
      'and nothing else', () async {
    await config.setConfigMeals(mealsWith(['Supper', 'Late']));
    await intakes.addAll([
      _Intake('today', extraMeal: 'Supper'),
      _Intake('older', extraMeal: 'supper ', day: 1),
      _Intake('copy', extraMeal: 'Supper'),
      _Intake('copy', extraMeal: 'Supper'),
      _Intake('late', extraMeal: 'Late'),
      _Intake('snack'),
    ]);
    await barcodes.addAll([barcode('Supper'), barcode('Late'), barcode(null)]);

    final draft = await usecase().load();
    expect(draft.rename(_extra('Supper'), 'Second dinner', const []), isNull);
    expect(await usecase().save(draft.meals, renames: draft.renames), isTrue);

    // From disk.
    await intakes.close();
    await barcodes.close();
    intakes = await Hive.openBox('intakes');
    barcodes = await Hive.openBox('barcodes');
    expect(mealById(), {
      'today': 'Second dinner',
      'older': 'Second dinner',
      'copy': 'Second dinner',
      'late': 'Late',
      'snack': null,
    });
    expect(intakes.length, 6);
    expect(intakes.values.first.amount, 100);
    expect(intakes.values.first.loggedUtcOffsetMinutes, 60);
    expect(barcodes.values.map((row) => row.extraMeal), [
      'Second dinner',
      'Late',
      null,
    ]);
    expect(barcodes.values.first.barcode, '4000417025005');
    expect(barcodes.values.first.amount, 30);
    expect(barcodes.values.first.amountInOunces, isTrue);
    expect((await config.getConfig()).extraMeals, ['Second dinner', 'Late']);
  });

  test('swapping two names swaps the entries', () async {
    await config.setConfigMeals(mealsWith(['A', 'B']));
    await intakes.addAll([
      _Intake('1', extraMeal: 'A'),
      _Intake('2', extraMeal: 'B'),
    ]);

    expect(
      await usecase().save(
        mealsWith(['B', 'A']),
        renames: {'a': 'B', 'b': 'A'},
      ),
      isTrue,
    );

    expect(mealById(), {'1': 'B', '2': 'A'});
  });

  test('a renamed meal keeps its sort order, and so does the old name, which '
      'another profile can have', () async {
    await config.setConfigMeals(mealsWith(['Supper', 'Late']));
    await config.setDiarySortPreference(_extra('Supper').key, 2);
    await config.setDiarySortPreference('lunch', 1);

    await usecase().save(
      mealsWith(['Night', 'Later']),
      renames: {'supper': 'Night', 'late': 'Later'},
    );

    expect((await config.getConfig()).diarySortPreferences, {
      'extra:supper': 2,
      'lunch': 1,
      'extra:night': 2,
    });
  });

  test('when the list cannot be saved, the entries and barcodes have their '
      'old name back, also on disk', () async {
    await config.setConfigMeals(mealsWith(['Supper']));
    await intakes.addAll([
      _Intake('1', extraMeal: 'Supper'),
      _Intake('2', extraMeal: 'supper'),
    ]);
    await barcodes.add(barcode('Supper'));

    await expectLater(
      usecase(
        failing: _FailingConfig(db),
      ).save(mealsWith(['Night']), renames: {'supper': 'Night'}),
      throwsStateError,
    );

    for (final reopened in [false, true]) {
      if (reopened) {
        await intakes.close();
        await barcodes.close();
        intakes = await Hive.openBox('intakes');
        barcodes = await Hive.openBox('barcodes');
      }
      expect(mealById(), {'1': 'Supper', '2': 'supper'});
      expect(barcodes.values.single.extraMeal, 'Supper');
    }
    expect((await config.getConfig()).extraMeals, ['Supper']);
  });

  // The settings are in two boxes, and either write can be the one that fails.
  for (final broken in ['app', 'profile']) {
    test('when only the $broken box cannot be saved, the list, the entries and '
        'the sort order are as before', () async {
      await config.setConfigMeals(mealsWith(['Supper']));
      await config.setDiarySortPreference(_extra('Supper').key, 2);
      await intakes.add(_Intake('1', extraMeal: 'Supper'));
      final failing = ConfigDataSource(
        FakeHiveDBProvider(
          intakeBox: intakes,
          keptBarcodeBox: barcodes,
          appConfigBox: broken == 'app' ? _FailingOnce(appConfig) : appConfig,
          configBox: broken == 'profile'
              ? _FailingOnce(profileConfig)
              : profileConfig,
        ),
      );

      await expectLater(
        usecase(failing: failing).save(
          [_extra('Night'), ...IntakeTypeEntity.values],
          renames: {'supper': 'Night'},
        ),
        throwsStateError,
      );

      expect(mealById(), {'1': 'Supper'});
      final stored = await config.getConfig();
      expect(stored.extraMeals, ['Supper']);
      expect(stored.mealOrder, isNull);
      expect(stored.diarySortPreferences, {'extra:supper': 2});
    });
  }

  test(
    'a meal without a sort order does not get the one its new name had',
    () async {
      await config.setConfigMeals(mealsWith(['A', 'B']));
      await config.setDiarySortPreference(_extra('B').key, 2);

      await usecase().save(
        mealsWith(['B', 'A']),
        renames: {'a': 'B', 'b': 'A'},
      );

      expect((await config.getConfig()).diarySortPreferences, {'extra:a': 2});
    },
  );

  test('a removed meal of which only a kept barcode is left still has its '
      'name', () async {
    await config.setConfigMeals(mealsWith(['Supper']));
    await barcodes.add(barcode('Tea'));

    expect(
      (await usecase().load()).rename(_extra('Supper'), 'tea', const []),
      ExtraMealNameProblem.inDiary,
    );
  });

  test('when an entry cannot be saved, none is renamed', () async {
    await config.setConfigMeals(mealsWith(['Supper']));
    await intakes.addAll([
      _Intake('1', extraMeal: 'Supper'),
      _Intake('2', extraMeal: 'Supper'),
    ]);
    await barcodes.add(barcode('Supper'));
    _Intake.broken = true;

    await expectLater(
      usecase().save(mealsWith(['Night']), renames: {'supper': 'Night'}),
      throwsStateError,
    );

    expect(mealById(), {'1': 'Supper', '2': 'Supper'});
    expect(barcodes.values.single.extraMeal, 'Supper');
    expect((await config.getConfig()).extraMeals, ['Supper']);
  });

  test('a profile switch in between saves nothing', () async {
    await config.setConfigMeals(mealsWith(['Supper']));
    await intakes.add(_Intake('1', extraMeal: 'Supper'));
    final startedOn = ProfileStamp.now();
    await withProfileSwitchLock(() async {});

    expect(
      await usecase().save(
        mealsWith(['Night']),
        renames: {'supper': 'Night'},
        startedOn: startedOn,
      ),
      isFalse,
    );

    expect(mealById(), {'1': 'Supper'});
    expect((await config.getConfig()).extraMeals, ['Supper']);
  });

  test('the names and the order belong to one profile', () async {
    final otherConfig = await Hive.openBox<ConfigDBO>('other_profile');
    final otherIntakes = await Hive.openBox<IntakeDBO>('other_intakes');
    await otherIntakes.add(_Intake('theirs', extraMeal: 'Supper'));
    final other = ConfigDataSource(
      FakeHiveDBProvider(appConfigBox: appConfig, configBox: otherConfig),
    );
    await other.initializeConfig();
    await other.setConfigMeals(mealsWith(['Supper']));
    final usual = mealsWith([]);

    await usecase().save([usual.first, _extra('Night'), ...usual.skip(1)]);

    expect((await other.getConfig()).extraMeals, ['Supper']);
    expect((await other.getConfig()).mealOrder, isNull);
    expect(otherIntakes.values.single.extraMeal, 'Supper');
    expect((await storedKeys())[1], 'extra:night');

    // A profile with a config box of its own that is still empty.
    final fresh = ConfigDataSource(
      FakeHiveDBProvider(
        appConfigBox: appConfig,
        configBox: await Hive.openBox<ConfigDBO>('fresh_profile'),
      ),
    );
    expect((await fresh.getConfig()).mealOrder, isNull);
  });

  test(
    'an order stored by a build that knows fewer meals is completed',
    () async {
      await config.setConfigMeals(mealsWith(['Supper', 'Late']));
      await profileConfig.put(
        'ConfigKey',
        ConfigDBO.fromJson(profileConfig.get('ConfigKey')!.toJson())
          ..mealOrder = ['breakfast', 'extra:late', 'dinner'],
      );

      expect(await storedKeys(), [
        'breakfast',
        'extra:late',
        'lunch',
        'dinner',
        'snack',
        'extra:supper',
      ]);
    },
  );

  test('the names are stored in the same order, for a build that knows only '
      'them', () async {
    await config.setConfigMeals(mealsWith(['Tea', 'Early']));
    final usual = mealsWith([]);
    await usecase().save([
      _extra('Early'),
      ...usual.take(2),
      _extra('Tea'),
      ...usual.skip(2),
    ]);

    expect((await config.getConfig()).extraMeals, ['Early', 'Tea']);
  });
}
