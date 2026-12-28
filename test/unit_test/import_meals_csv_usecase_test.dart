import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_csv_usecase.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/picked_file.dart';

/// Hands the importer [picked].
class _FakePicker extends FilePickerPlatform with MockPlatformInterfaceMixin {
  late File picked;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => PickedFile('meals.csv', picked.uri);
}

/// Runs out of space after [writesLeft] meals.
class _FullDisk extends CustomMealDataSource {
  _FullDisk(super.db, this.writesLeft);
  int writesLeft;

  @override
  Future<void> restoreCustomMeal(MealDBO mealDBO) {
    if (writesLeft-- == 0) {
      throw const FileSystemException('No space left on device');
    }
    return super.restoreCustomMeal(mealDBO);
  }
}

const _header =
    'name,brands,barcode,kcal_per_100g,carbs_per_100g,fat_per_100g,'
    'protein_per_100g\n';

/// A food made in the app: [MealEntity.empty] gives each one an id as code.
MealEntity _ownBanana({String code = 'uuid-banana'}) => MealEntity(
  code: code,
  name: 'Banana',
  brands: 'Market stall',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: 120,
  servingUnit: 'g',
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 95,
    carbohydrates100: 21,
    fat100: 0.2,
    proteins100: 1.2,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
  localImagePath: 'meal_images/$code.webp',
);

void main() {
  late Directory tempDir;
  late _FakePicker picker;
  late FilePickerPlatform? originalPicker;
  late FakeHiveDBProvider db;
  late CustomMealDataSource library;
  late FavouriteMealRepository favourites;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ont_csv_meals_');
    Hive.init(tempDir.path);
    try {
      originalPicker = FilePickerPlatform.instance;
    } catch (_) {
      originalPicker = null;
    }
    FilePickerPlatform.instance = picker = _FakePicker();
    final tag = DateTime.now().microsecondsSinceEpoch;
    db = FakeHiveDBProvider(
      customMealBox: await Hive.openBox<MealDBO>('meals_$tag'),
      favouriteMealBox: await Hive.openBox<FavouriteMealDBO>('stars_$tag'),
      recipeBox: await Hive.openBox<RecipeDBO>('recipes_$tag'),
    );
    library = CustomMealDataSource(db);
    favourites = FavouriteMealRepository(
      FavouriteMealDataSource(db),
      library,
      RecipeDataSource(db),
    );
  });

  tearDown(() async {
    await Hive.close();
    if (originalPicker case final original?) {
      FilePickerPlatform.instance = original;
    }
    tempDir.deleteSync(recursive: true);
  });

  Future<ImportMealsCsvResult> import(
    String rows, {
    CustomMealDataSource? into,
  }) async {
    picker.picked = File('${tempDir.path}/meals.csv')
      ..writeAsStringSync('$_header$rows');
    return (await ImportMealsCsvUsecase(
      into ?? library,
    ).importFromPickedFile())!;
  }

  Future<void> make(MealEntity meal) =>
      library.saveCustomMeal(MealDBO.fromMealEntity(meal));

  List<MealDBO> meals() => library.getAllCustomMeals();

  group('a food made by hand', () {
    test('keeps its photo, brand, code and star when a row without a barcode '
        'has its name', () async {
      await make(_ownBanana());
      await favourites.addFavourite(_ownBanana());

      final result = await import('Banana,,,89,22.8,0.3,1.1\n');

      expect(result.imported, 1);
      expect(meals(), hasLength(2));
      final own = meals().singleWhere((m) => m.code == 'uuid-banana');
      expect(own.brands, 'Market stall');
      expect(own.localImagePath, 'meal_images/uuid-banana.webp');
      expect(own.nutriments.energyKcal100, 95);
      expect(await favourites.isFavourite(MealEntity.fromMealDBO(own)), isTrue);

      final fromCsv = meals().singleWhere((m) => m.code == null);
      expect(fromCsv.nutriments.energyKcal100, 89);
      expect(
        await favourites.isFavourite(MealEntity.fromMealDBO(fromCsv)),
        isFalse,
      );
    });

    test('stays beside one imported food however often the file is imported '
        'again', () async {
      await make(_ownBanana());

      await import('Banana,,,89,22.8,0.3,1.1\n');
      await import('Banana,,,90,22.8,0.3,1.1\n');

      expect(meals(), hasLength(2));
      expect(
        {for (final m in meals()) m.code: m.nutriments.energyKcal100},
        {'uuid-banana': 95, null: 90},
      );
    });

    test('with the barcode of a row takes its values, and keeps its star, '
        'its photo and the brand the row leaves blank', () async {
      final own = _ownBanana(code: '4006381333931');
      await make(own);
      await favourites.addFavourite(own);

      final result = await import('Bananas,,4006381333931,89,22.8,0.3,1.1\n');

      expect(result.imported, 1);
      expect(result.anyImportedHadBarcode, isTrue);
      final stored = meals().single;
      expect(stored.name, 'Bananas');
      expect(stored.nutriments.energyKcal100, 89);
      expect(stored.localImagePath, own.localImagePath);
      expect(stored.brands, 'Market stall');
      expect(
        await favourites.isFavourite(MealEntity.fromMealDBO(stored)),
        isTrue,
      );
    });
  });

  test('a barcode match takes the brand the row names', () async {
    await make(_ownBanana(code: '4006381333931'));

    await import('Banana,Chiquita,4006381333931,89,22.8,0.3,1.1\n');

    expect(meals().single.brands, 'Chiquita');
  });

  test('the same file again updates its foods instead of adding them '
      'twice', () async {
    const file =
        'Banana,,,89,22.8,0.3,1.1\n'
        'Milk,Acme,1234567890123,61,4.8,3.3,3.2\n';
    await import(file);
    final result = await import(file.replaceAll(',89,', ',90,'));

    expect(result.imported, 2);
    expect(meals(), hasLength(2));
    expect(
      {for (final m in meals()) m.name: m.nutriments.energyKcal100},
      {'Banana': 90, 'Milk': 61},
    );
  });

  test('two rows with one name and different brands, but no barcode, end as '
      'one food and count as one', () async {
    final result = await import(
      'Yoghurt,Acme,,61,4,3,3\n'
      'Yoghurt,Bertha,,72,5,4,4\n'
      'Apple,,,52,14,0.2,0.3\n',
    );

    expect(meals().map((m) => (m.name, m.brands)), [
      ('Yoghurt', 'Bertha'),
      ('Apple', null),
    ]);
    expect(result.imported, 2);
    expect(result.skipped, 0);
  });

  test('two rows with one name and different barcodes are two foods', () async {
    final result = await import(
      'Yoghurt,Acme,4006381333931,61,4,3,3\n'
      'Yoghurt,Bertha,1234567890123,72,5,4,4\n',
    );

    expect(meals().map((m) => m.brands), ['Acme', 'Bertha']);
    expect(result.imported, 2);
  });

  test('a write that fails part-way leaves the own food alone, and the retry '
      'adds nothing twice', () async {
    const file =
        'Apple,,,52,14,0.2,0.3\n'
        'Banana,,,89,22.8,0.3,1.1\n';
    await make(_ownBanana());

    await expectLater(
      import(file, into: _FullDisk(db, 1)),
      throwsA(
        isA<ExportImportFailure>().having(
          (e) => e.reason,
          'reason',
          ExportImportFailureReason.importIncomplete,
        ),
      ),
    );
    expect(meals().map((m) => (m.code, m.name)), [
      ('uuid-banana', 'Banana'),
      (null, 'Apple'),
    ]);

    final retried = await import(file);

    expect(retried.imported, 2);
    expect(meals().map((m) => (m.code, m.name)), [
      ('uuid-banana', 'Banana'),
      (null, 'Apple'),
      (null, 'Banana'),
    ]);
    expect(meals().first.localImagePath, 'meal_images/uuid-banana.webp');
  });
}
