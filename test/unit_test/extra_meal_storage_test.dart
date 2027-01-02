import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/extra_meal_section.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/core/utils/json_meal_importer.dart';
import 'package:opennutritracker/core/utils/off_micronutrient_repair.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/meals.dart';

/// The `IntakeDBO` adapter as every build before #1562 has it: it knows the
/// fields 0 to 5.
class _AdapterBefore1562 extends TypeAdapter<IntakeDBO> {
  @override
  final typeId = 0;

  @override
  IntakeDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return IntakeDBO(
      id: fields[0] as String,
      unit: fields[1] as String,
      amount: (fields[2] as num).toDouble(),
      type: fields[3] as IntakeTypeDBO,
      meal: fields[4] as MealDBO,
      dateTime: fields[5] as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, IntakeDBO obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.unit)
      ..writeByte(2)
      ..write(obj.amount)
      ..writeByte(3)
      ..write(obj.type)
      ..writeByte(4)
      ..write(obj.meal)
      ..writeByte(5)
      ..write(obj.dateTime);
  }
}

MealDBO _meal({
  String name = 'Porridge',
  MealSourceDBO source = MealSourceDBO.custom,
}) => MealDBO(
  code: 'code-$name',
  name: name,
  brands: null,
  thumbnailImageUrl: null,
  mainImageUrl: null,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: '100 g',
  nutriments: MealNutrimentsDBO(
    energyKcal100: 100,
    carbohydrates100: 10,
    fat100: 2,
    proteins100: 5,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
);

final _day = DateTime(2026, 12, 24);

IntakeDBO _dbo(
  String id, {
  IntakeTypeDBO type = IntakeTypeDBO.snack,
  String? extraMeal,
  DateTime? dateTime,
  int? loggedUtcOffsetMinutes,
  MealDBO? meal,
}) => IntakeDBO(
  id: id,
  unit: 'g',
  amount: 100,
  type: type,
  meal: meal ?? _meal(),
  dateTime: dateTime ?? _day.add(const Duration(hours: 10)),
  loggedUtcOffsetMinutes: loggedUtcOffsetMinutes,
  extraMeal: extraMeal,
);

/// #1562: what an entry in an extra meal is on disk, in a backup and to a
/// build that has never heard of extra meals.
void main() {
  late Directory tempDir;
  late Box<IntakeDBO> box;
  late IntakeDataSource source;
  late IntakeRepository repository;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('extra_meal_storage');
    Hive.init(tempDir.path);
    registerHiveAdaptersOnce();
    box = await Hive.openBox<IntakeDBO>('intakes');
    source = IntakeDataSource(FakeHiveDBProvider(intakeBox: box));
    repository = IntakeRepository(source);
  });

  tearDown(() async {
    Hive.registerAdapter(IntakeDBOAdapter(), override: true);
    await Hive.deleteFromDisk();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<void> reopenWith(TypeAdapter<IntakeDBO> adapter) async {
    await box.close();
    Hive.registerAdapter<IntakeDBO>(adapter, override: true);
    box = await Hive.openBox<IntakeDBO>('intakes');
    source = IntakeDataSource(FakeHiveDBProvider(intakeBox: box));
    repository = IntakeRepository(source);
  }

  Future<List<String>> idsIn(IntakeTypeEntity type) async => [
    for (final intake in await repository.getIntakeByDateAndType(type, _day))
      intake.id,
  ];

  Future<List<String>> extraIds() async => [
    for (final intake in await repository.getExtraMealIntakesByDate(_day))
      intake.id,
  ];

  group('with the time zone an entry was logged in (#1309)', () {
    // 01:30 on the 25th in UTC, logged at 22:30 on the 24th in UTC-3.
    IntakeDBO logged(String id, {String? extraMeal, MealDBO? meal}) => _dbo(
      id,
      extraMeal: extraMeal,
      dateTime: DateTime.utc(2026, 12, 25, 1, 30).toLocal(),
      loggedUtcOffsetMinutes: -180,
      meal: meal,
    );
    void expectBothKept(IntakeDBO dbo) {
      expect(dbo.extraMeal, 'Supper');
      expect(dbo.loggedUtcOffsetMinutes, -180);
    }

    test('an extra meal lists it on the day it was logged on', () async {
      await box.add(logged('a', extraMeal: 'Supper'));

      expect(await extraIds(), ['a']);
    });

    test('an import keeps both', () async {
      await source.upsertAllIntakes([logged('', extraMeal: 'Supper')]);
      expectBothKept(box.values.single);

      // As a build without extra meals exports the same entry.
      await box.clear();
      await box.add(logged('a', extraMeal: 'Supper'));
      await source.upsertAllIntakes([logged('a')]);
      expectBothKept(box.values.single);
    });

    test('rewriting and repairing its food keep both', () async {
      await box.add(logged('a', extraMeal: 'Supper'));
      await source.remapCustomMealOnIntakes(
        fromMealKey: 'code-Porridge',
        toMeal: _meal(name: 'Oats'),
      );
      expectBothKept(box.values.single);

      expectBothKept(
        OffMicronutrientRepair.repairIntake(
          logged(
            'a',
            extraMeal: 'Supper',
            meal: _meal(source: MealSourceDBO.off),
          ),
        ),
      );
    });

    test('a JSON and a CSV backup keep both', () {
      final dbo = logged('a', extraMeal: 'Supper');

      expectBothKept(
        IntakeDBO.fromJson(
          jsonDecode(jsonEncode(dbo.toJson())) as Map<String, dynamic>,
        ),
      );
      expectBothKept(
        CsvDataExporter.parseIntakesFromCsv(
          CsvDataExporter.intakesToCsv([dbo]),
        ).single,
      );
    });
  });

  group('storage', () {
    test('an entry logged in an extra meal comes back in it, and in no '
        'other meal', () async {
      final brunch = IntakeTypeEntity.extra('Second breakfast');
      final snack = IntakeEntity.fromIntakeDBO(_dbo('snack'));
      await repository.addIntake(snack);
      await repository.addIntake(
        IntakeEntity(
          id: 'extra',
          unit: 'g',
          amount: 100,
          type: brunch,
          meal: snack.meal,
          dateTime: snack.dateTime,
        ),
      );
      await reopenWith(IntakeDBOAdapter());

      expect(await extraIds(), ['extra']);
      expect(
        (await repository.getExtraMealIntakesByDate(_day)).single.type,
        brunch,
      );
      expect(await idsIn(IntakeTypeEntity.snack), ['snack']);
      for (final type in IntakeTypeEntity.values.take(3)) {
        expect(await idsIn(type), isEmpty, reason: type.key);
      }
    });

    test('reading one extra meal gives its entries, not those of snack or '
        'another extra meal', () async {
      await box.addAll([
        _dbo('snack'),
        _dbo('supper', extraMeal: 'Supper'),
        _dbo('brunch', extraMeal: 'Brunch'),
      ]);

      expect(await idsIn(IntakeTypeEntity.extra('supper')), ['supper']);
    });

    test('the extra meals of a day go by the day boundary', () async {
      await box.add(
        _dbo('late', extraMeal: 'Supper', dateTime: DateTime(2026, 12, 25, 2)),
      );

      expect(await extraIds(), isEmpty);
      expect(
        (await repository.getExtraMealIntakesByDate(
          _day,
          dayStartOffsetHours: 4,
        )).single.id,
        'late',
      );
    });

    test('a build before #1562 reads the entry as a snack', () async {
      await box.add(_dbo('extra', extraMeal: 'Second breakfast'));
      await box.add(_dbo('lunch', type: IntakeTypeDBO.lunch));

      await reopenWith(_AdapterBefore1562());

      expect(await idsIn(IntakeTypeEntity.snack), ['extra']);
      expect(await idsIn(IntakeTypeEntity.lunch), ['lunch']);
    });

    test('entries a build before #1562 stored stay in their meals', () async {
      await reopenWith(_AdapterBefore1562());
      for (final type in IntakeTypeDBO.values) {
        await box.add(_dbo(type.name, type: type));
      }

      await reopenWith(IntakeDBOAdapter());

      for (final type in IntakeTypeEntity.values) {
        expect(await idsIn(type), [type.key]);
      }
      expect(await extraIds(), isEmpty);
    });

    test('a blank extra meal name counts as none', () async {
      await box.add(_dbo('blank', type: IntakeTypeDBO.lunch, extraMeal: ' \n'));

      expect(await idsIn(IntakeTypeEntity.lunch), ['blank']);
      expect(await extraIds(), isEmpty);
    });

    test(
      'editing the amount and deleting another entry keep the meal',
      () async {
        await box.add(_dbo('a', extraMeal: 'Supper'));
        await box.add(_dbo('b', extraMeal: 'Supper'));

        final updated = await repository.updateIntake('a', {'amount': 50.0});
        expect(updated!.type, IntakeTypeEntity.extra('Supper'));
        await repository.deleteIntake(IntakeEntity.fromIntakeDBO(_dbo('b')));

        expect(await extraIds(), ['a']);
      },
    );

    test('rewriting the food behind an entry keeps the meal', () async {
      await box.add(_dbo('a', extraMeal: 'Supper'));

      await source.remapCustomMealOnIntakes(
        fromMealKey: 'code-Porridge',
        toMeal: _meal(name: 'Oats'),
      );

      expect(box.values.single.meal.name, 'Oats');
      expect(box.values.single.extraMeal, 'Supper');
    });

    test('the Open Food Facts repair keeps the meal', () {
      final old = _dbo(
        'a',
        extraMeal: 'Supper',
        meal: _meal(source: MealSourceDBO.off),
      );
      final repaired = OffMicronutrientRepair.repairIntake(old);

      expect(identical(repaired, old), isFalse);
      expect(repaired.extraMeal, 'Supper');
    });
  });

  group('import', () {
    test('a row with a blank id keeps its meal, and importing it twice '
        'stores it once', () async {
      List<IntakeDBO> rows() => [_dbo('', extraMeal: 'Supper'), _dbo('')];
      await source.upsertAllIntakes(rows());
      await source.upsertAllIntakes(rows());

      expect(box.values.map((dbo) => dbo.extraMeal), ['Supper', null]);
    });

    test('a row without an id is stored once, also when an older build '
        'imported it first', () async {
      List<IntakeDBO> rows() => [
        _dbo('', extraMeal: 'Supper'),
        _dbo('', extraMeal: 'Supper')..amount = 50,
      ];
      // An older build does not know the name when it derives the id.
      await source.upsertAllIntakes([_dbo(''), _dbo('')..amount = 50]);

      await source.upsertAllIntakes(rows());

      expect(box.values.map((dbo) => (dbo.amount, dbo.extraMeal)), [
        (100, 'Supper'),
        (50, 'Supper'),
      ]);
    });

    test(
      'equal rows without an id keep their own meals in any order',
      () async {
        final rows = [_dbo('', extraMeal: 'Supper'), _dbo('')];
        await source.upsertAllIntakes(rows);
        await source.upsertAllIntakes(rows.reversed.toList());

        expect(
          box.values.map((dbo) => dbo.extraMeal),
          unorderedEquals([null, 'Supper']),
        );
      },
    );

    test('a nameless snack does not take a stored entry out of its extra '
        'meal, as an older build exports it', () async {
      await box.addAll([
        _dbo('kept', extraMeal: 'Supper'),
        _dbo('named', extraMeal: 'Supper'),
        _dbo('lunch', extraMeal: 'Supper'),
        _dbo('snack'),
      ]);

      await source.upsertAllIntakes([
        _dbo('kept')..amount = 50,
        _dbo('named', extraMeal: 'Brunch'),
        _dbo('lunch', type: IntakeTypeDBO.lunch),
        _dbo('snack'),
        _dbo('new'),
      ]);

      expect(
        {for (final dbo in box.values) dbo.id: (dbo.type, dbo.extraMeal)},
        {
          'kept': (IntakeTypeDBO.snack, 'Supper'),
          'named': (IntakeTypeDBO.snack, 'Brunch'),
          'lunch': (IntakeTypeDBO.lunch, null),
          'snack': (IntakeTypeDBO.snack, null),
          'new': (IntakeTypeDBO.snack, null),
        },
      );
      expect(box.values.first.amount, 50, reason: 'the row is still imported');
    });

    test('the JSON names the extra meal, and has no key for it otherwise', () {
      // Through text, as the export writes it.
      Map<String, dynamic> encode(IntakeDBO dbo) =>
          jsonDecode(jsonEncode(dbo.toJson())) as Map<String, dynamic>;
      final extra = encode(_dbo('a', extraMeal: 'Supper'));

      expect(extra['type'], 'snack');
      expect(extra['extraMeal'], 'Supper');
      expect(IntakeDBO.fromJson(extra).extraMeal, 'Supper');
      expect(encode(_dbo('b')).containsKey('extraMeal'), isFalse);
    });

    test('the CSV round trip keeps the meal, whatever is in its name', () {
      const name = 'Pre, "post" & Wörkout';
      final csv = CsvDataExporter.intakesToCsv([
        _dbo('a', extraMeal: name),
        _dbo('b', type: IntakeTypeDBO.dinner),
      ]);
      final parsed = CsvDataExporter.parseIntakesFromCsv(csv);

      expect(parsed.map((dbo) => dbo.extraMeal), [name, null]);
      expect(parsed.map((dbo) => dbo.type), [
        IntakeTypeDBO.snack,
        IntakeTypeDBO.dinner,
      ]);
    });

    test('a CSV without the column parses as before', () {
      final lines = CsvDataExporter.intakesToCsv([
        _dbo('a', type: IntakeTypeDBO.lunch),
      ]).trim().split('\n');
      // A file from before #1562 had neither this column nor any appended
      // after it (#705). No cell of this row has a comma in it.
      final cut = lines.first.split(',').indexOf('extra_meal');
      final old = lines
          .map((line) => line.split(',').take(cut).join(','))
          .join('\n');
      expect(old, isNot(contains('extra_meal')));

      final parsed = CsvDataExporter.parseIntakesFromCsv(old).single;
      expect(parsed.type, IntakeTypeDBO.lunch);
      expect(parsed.extraMeal, isNull);
    });

    test('pasted JSON can name an extra meal the user has, and no other', () {
      String entry(String mealType) =>
          '{"name":"Egg","kcal":70,"protein":6,"carbs":1,"fat":5,'
          '"mealType":"$mealType"}';

      final known = JsonMealImporter.parse(
        entry('second  BREAKFAST'),
        extraMeals: ['Second breakfast'],
      );
      expect(known.intakes.single.type.extraMeal, 'Second breakfast');

      final unknown = JsonMealImporter.parse(
        entry('lunhc'),
        extraMeals: ['Second breakfast'],
      );
      expect(unknown.intakes, isEmpty);
      expect(
        unknown.errors.single,
        'Entry 1: mealType must be one of breakfast, lunch, dinner, snack, '
        'Second breakfast (got "lunhc")',
      );

      // An extra meal named like one of the four in English, which another
      // language of the app allows. The exact key still means the usual meal.
      for (final (mealType, meal) in [
        ('Lunch', IntakeTypeEntity.extra('Lunch')),
        ('LUNCH', IntakeTypeEntity.extra('Lunch')),
        ('lunch', IntakeTypeEntity.lunch),
        ('Dinner', IntakeTypeEntity.dinner),
      ]) {
        final parsed = JsonMealImporter.parse(
          entry(mealType),
          extraMeals: ['Lunch'],
        );
        expect(parsed.intakes.single.type, meal, reason: mealType);
      }

      final off = JsonMealImporter.parse(entry('Second breakfast'));
      expect(off.intakes, isEmpty);
      expect(
        off.errors.single,
        'Entry 1: mealType must be one of breakfast, lunch, dinner, snack '
        '(got "second breakfast")',
      );
    });
  });

  group('names', () {
    test('are cleaned, and compared without case', () {
      expect(ExtraMealName.clean('  Second \n breakfast '), 'Second breakfast');
      expect(ExtraMealName.clean(null), isNull);
      expect(ExtraMealName.clean(' \t'), isNull);
      expect(ExtraMealName.cleanAll(['Supper', ' ', 'SUPPER', 'Brunch']), [
        'Supper',
        'Brunch',
      ]);
      expect(
        IntakeTypeEntity.extra('Supper'),
        IntakeTypeEntity.extra('supper '),
      );
      expect(IntakeTypeEntity.extra('  '), IntakeTypeEntity.snack);
    });

    test('an extra meal called snack is not snack', () {
      final extra = IntakeTypeEntity.extra('snack');
      expect(extra, isNot(IntakeTypeEntity.snack));
      expect(extra.key, isNot(IntakeTypeEntity.snack.key));
    });
  });

  group('sections', () {
    IntakeEntity logged(String id, String meal) =>
        IntakeEntity.fromIntakeDBO(_dbo(id, extraMeal: meal));

    test('list every configured meal, then the others with entries', () {
      final sections = ExtraMealSection.build(
        configured: ['Brunch', 'Supper'],
        dayIntakes: [logged('1', 'Removed'), logged('2', 'supper')],
      );

      expect(sections.map((s) => s.type.extraMeal), [
        'Brunch',
        'Supper',
        'Removed',
      ]);
      expect(sections.map((s) => [for (final i in s.intakes) i.id]), [
        <String>[],
        ['2'],
        ['1'],
      ]);
    });

    test('are empty without extra meals', () {
      expect(
        ExtraMealSection.build(configured: const [], dayIntakes: const []),
        isEmpty,
      );
    });
  });

  group('the setting', () {
    late Box<ConfigDBO> appBox;
    late Box<ConfigDBO> firstBox;
    late Box<ConfigDBO> secondBox;

    setUp(() async {
      appBox = await Hive.openBox<ConfigDBO>('app');
      firstBox = await Hive.openBox<ConfigDBO>('first');
      secondBox = await Hive.openBox<ConfigDBO>('second');
    });

    ConfigDataSource config(Box<ConfigDBO> profile) => ConfigDataSource(
      FakeHiveDBProvider(appConfigBox: appBox, configBox: profile),
    );

    Future<ConfigEntity> read(Box<ConfigDBO> profile) async =>
        ConfigEntity.fromConfigDBO(await config(profile).getConfig());

    test('is empty by default, and the four shares still add up to 100 with '
        'a meal added', () async {
      await config(firstBox).initializeConfig();
      expect((await read(firstBox)).extraMeals, isEmpty);

      await config(
        firstBox,
      ).setConfigMeals(mealsWith(['Supper', ' ', 'supper']));

      final after = await read(firstBox);
      expect(after.extraMeals, ['Supper']);
      expect(after.mealKcalSharesPct, ConfigEntity.defaultMealKcalSharesPct);
      expect(after.mealKcalSharesPct.values.reduce((a, b) => a + b), 100);
    });

    test('belongs to one profile', () async {
      await config(firstBox).initializeConfig();
      await config(firstBox).setConfigMeals(mealsWith(['Supper']));
      await config(secondBox).initializeConfig();

      expect((await read(secondBox)).extraMeals, isEmpty);
      expect((await read(firstBox)).extraMeals, ['Supper']);
    });
  });
}
