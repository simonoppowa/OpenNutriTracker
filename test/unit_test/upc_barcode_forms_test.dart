import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recent_ingredients_usecase.dart';
import 'package:opennutritracker/core/utils/csv_meal_importer.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_csv_usecase.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/fake_favourites.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/fake_kept_barcodes.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/picked_file.dart';

/// One UPC-A, as Android's camera and the printed digits give it and as the
/// iPhone's camera and Open Food Facts do.
const _upc = '036000291452';
const _ean = '0036000291452';

void main() {
  late Box<MealDBO> customBox;
  late Box<MealDBO> cacheBox;
  late Box<int> timestampBox;
  late Box<IntakeDBO> intakeBox;
  late Box<RecipeDBO> recipeBox;
  late Box<DateTime> hiddenRecentBox;
  late FakeHiveDBProvider db;
  late CustomMealDataSource library;
  late RemoteSearchCacheDataSource cache;
  late _OpenFoodFacts off;
  late SearchProductByBarcodeUseCase search;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    customBox = await Hive.openBox<MealDBO>('upc_custom_$tag');
    cacheBox = await Hive.openBox<MealDBO>('upc_cache_$tag');
    timestampBox = await Hive.openBox<int>('upc_cache_ts_$tag');
    intakeBox = await Hive.openBox<IntakeDBO>('upc_intake_$tag');
    recipeBox = await Hive.openBox<RecipeDBO>('upc_recipe_$tag');
    hiddenRecentBox = await Hive.openBox<DateTime>('upc_hidden_$tag');
    db = FakeHiveDBProvider(
      customMealBox: customBox,
      intakeBox: intakeBox,
      recipeBox: recipeBox,
      hiddenRecentBox: hiddenRecentBox,
    );
    library = CustomMealDataSource(db);
    cache = RemoteSearchCacheDataSource(cacheBox, timestampBox);
    off = _OpenFoodFacts();
    final favourites = FakeFavourites();
    addTearDown(favourites.dispose);
    search = SearchProductByBarcodeUseCase(
      off,
      library,
      cache,
      favourites.toggle,
      FakeGetConfig(),
    );
  });

  tearDown(() async {
    await customBox.deleteFromDisk();
    await cacheBox.deleteFromDisk();
    await timestampBox.deleteFromDisk();
    await intakeBox.deleteFromDisk();
    await recipeBox.deleteFromDisk();
    await hiddenRecentBox.deleteFromDisk();
  });

  for (final (stored, scanned) in [(_upc, _ean), (_ean, _upc)]) {
    group('stored as $stored, scanned as $scanned:', () {
      test('an own food is found and keeps its code', () async {
        off.products[_ean] = 'From the internet';
        await library.saveCustomMeal(_dbo(stored, 'Own'));

        final found = await search.searchProductByBarcode(scanned);

        expect(found.name, 'Own');
        expect(found.code, stored);
        expect(library.getAllCustomMeals().single.code, stored);
        expect(off.asked, isEmpty);
      });

      test('a cached product is found offline', () async {
        off.offline = true;
        await cache.cache(_dbo(stored, 'Cached', source: MealSourceDBO.off));

        final found = await search.searchProductByBarcode(scanned);

        expect(found.name, 'Cached');
        expect(found.code, stored);
        expect(off.asked, isEmpty);
      });

      test('a cached search result without details is not enough', () async {
        off.products[_ean] = 'Full';
        await cache.cache(
          _dbo(stored, 'Thin', source: MealSourceDBO.off, detailed: false),
        );

        expect((await search.searchProductByBarcode(scanned)).name, 'Full');
        expect(off.asked, [scanned]);
      });

      test('with both saved, the exact code wins', () async {
        await library.saveCustomMeal(_dbo(stored, 'Other form'));
        await library.saveCustomMeal(_dbo(scanned, 'Exact'));
        await cache.cache(_dbo(stored, 'Other', source: MealSourceDBO.off));
        await cache.cache(_dbo(scanned, 'Exact', source: MealSourceDBO.off));

        expect((await search.searchProductByBarcode(scanned)).name, 'Exact');
        expect(
          (await search.searchProductByBarcode(stored)).name,
          'Other form',
        );
        expect(cache.getDetailedByBarcode(scanned)?.name, 'Exact');
        expect(cache.getDetailedByBarcode(stored)?.name, 'Other');
      });

      test('Recent lists the food once', () async {
        await intakeBox.addAll([
          _intake('older', _dbo(stored, 'Own'), DateTime.utc(2025, 1, 1)),
          _intake(
            'newer',
            _dbo(scanned, 'Product', source: MealSourceDBO.off),
            DateTime.utc(2025, 1, 2),
          ),
        ]);
        final intakes = IntakeRepository(IntakeDataSource(db));
        final recipes = RecipeRepository(RecipeDataSource(db));
        final getIntake = GetIntakeUsecase(
          intakes,
          recipes,
          HiddenRecentDataSource(db),
        );

        expect((await getIntake.getRecentIntake()).map((i) => i.id), ['newer']);
        final ingredients = GetRecentIngredientsUsecase(
          getIntake,
          recipes,
          library,
        );
        expect((await ingredients.getRecentIngredients()).map((m) => m.name), [
          'Product',
        ]);
      });

      test('a CSV row updates the own food under its stored code', () async {
        await library.saveCustomMeal(_dbo(stored, 'Before'));

        await _importCsv(library, ['After,,$scanned,120,1,1,1,1,1,1,']);
        await _importCsv(library, ['After,,$scanned,130,1,1,1,1,1,1,']);

        final saved = library.getAllCustomMeals().single;
        expect(saved.code, stored);
        expect(saved.name, 'After');
        expect(saved.nutriments.energyKcal100, 130);
      });
    });
  }

  for (final code in [_upc, _ean]) {
    test('a product fetched as $code is then found offline as both', () async {
      off.products[_ean] = 'Product';
      await search.searchProductByBarcode(code);
      off.offline = true;

      expect((await search.searchProductByBarcode(_upc)).name, 'Product');
      expect((await search.searchProductByBarcode(_ean)).name, 'Product');
      expect(off.asked, [code]);
      expect(cacheBox, hasLength(1));
    });

    test('$code offline and unknown here fails, then works online', () async {
      off.offline = true;
      await expectLater(
        search.searchProductByBarcode(code),
        throwsA(isA<SocketException>()),
      );
      off
        ..offline = false
        ..products[_ean] = 'Product';

      expect((await search.searchProductByBarcode(code)).name, 'Product');
    });
  }

  test('a CSV with both forms of one new product adds one food', () async {
    await _importCsv(library, [
      'First,,$_upc,120,1,1,1,1,1,1,',
      'Second,,$_ean,130,1,1,1,1,1,1,',
    ]);

    final saved = library.getAllCustomMeals().single;
    expect((saved.code, saved.name), (_upc, 'Second'));
  });

  test('a CSV updates the exact code when the library has both', () async {
    await library.saveCustomMeal(_dbo(_upc, 'Short'));
    await library.saveCustomMeal(_dbo(_ean, 'Long'));

    await _importCsv(library, ['New,,$_ean,120,1,1,1,1,1,1,']);

    expect(library.getAllCustomMeals().map((m) => (m.code, m.name)), [
      (_upc, 'Short'),
      (_ean, 'New'),
    ]);
  });

  // Pairs that differ by a leading 0 but are not one UPC-A.
  for (final (name, stored, scanned) in [
    ('an EAN-8', '96385074', '096385074'),
    ('a UPC-E', '04252614', '4252614'),
    ('a UPC-E and its UPC-A', '04252614', '042100005264'),
    ('12 digits without a check digit', '036000291453', '0036000291453'),
    ('an EAN-13 without a leading 0', '4006381333931', '04006381333931'),
    ('an id that is no number', 'abcdefghijkl', '0abcdefghijkl'),
  ]) {
    test('$name stays as it is', () async {
      for (final (a, b) in [(stored, scanned), (scanned, stored)]) {
        await customBox.clear();
        await cache.clear();
        await library.saveCustomMeal(_dbo(a, 'Own'));
        await cache.cache(_dbo(a, 'Cached', source: MealSourceDBO.off));

        expect((await search.searchProductByBarcode(a)).name, 'Own');
        await expectLater(
          search.searchProductByBarcode(b),
          throwsA(isA<ProductNotFoundException>()),
        );
      }
    });
  }
}

MealDBO _dbo(
  String code,
  String name, {
  MealSourceDBO source = MealSourceDBO.custom,
  bool detailed = true,
}) => MealDBO.fromMealEntity(
  _meal(
    code,
    name,
    MealSourceEntity.fromMealSourceDBO(source),
    detailed: detailed,
  ),
);

MealEntity _meal(
  String code,
  String name,
  MealSourceEntity source, {
  bool detailed = true,
}) => MealEntity(
  code: code,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 100,
    carbohydrates100: null,
    fat100: null,
    proteins100: null,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
  detailed: detailed,
);

IntakeDBO _intake(String id, MealDBO meal, DateTime at) => IntakeDBO(
  id: id,
  unit: 'g',
  amount: 100,
  type: IntakeTypeDBO.lunch,
  meal: meal,
  dateTime: at,
);

Future<void> _importCsv(CustomMealDataSource library, List<String> rows) async {
  final folder = Directory.systemTemp.createTempSync('upc_csv');
  final file = File('${folder.path}/meals.csv');
  final header = CsvMealImporter.orderedColumns.join(',');
  file.writeAsStringSync('$header\n${rows.join('\n')}\n');
  FilePickerPlatform? original;
  try {
    original = FilePickerPlatform.instance;
  } catch (_) {
    // None is registered in a unit test.
  }
  FilePickerPlatform.instance = _Picker(file);
  try {
    final result = await ImportMealsCsvUsecase(library).importFromPickedFile();
    expect(result!.errorMessages, isEmpty);
  } finally {
    if (original != null) FilePickerPlatform.instance = original;
    folder.deleteSync(recursive: true);
  }
}

class _Picker extends FilePickerPlatform with MockPlatformInterfaceMixin {
  _Picker(this.file);

  final File file;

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
  }) async => PickedFile('meals.csv', file.uri);
}

/// Answers both forms of a UPC-A with the 13-digit record, as the real
/// product endpoint does.
class _OpenFoodFacts extends Fake implements ProductsRepository {
  final products = <String, String>{};
  final asked = <String>[];
  bool offline = false;

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async {
    asked.add(barcode);
    if (offline) throw const SocketException('offline');
    final code = barcode.length == 12 ? '0$barcode' : barcode;
    final name = products[code];
    if (name == null) throw ProductNotFoundException();
    return _meal(code, name, MealSourceEntity.off);
  }
}
