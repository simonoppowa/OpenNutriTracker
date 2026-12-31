import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/off_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/sp_food_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../helpers/fake_favourites.dart';
import '../helpers/fake_kept_barcodes.dart';
import '../helpers/hive_test_setup.dart';

// An Open Food Facts product whose label states its energy only in kJ. The
// units are the ones OFF documents: kcal in `energy-kcal_100g`, kJ in
// `energy-kj_100g` and in `energy_100g`.

const _code = '4000000000017';

Map<String, dynamic> _json(Map<String, dynamic> energy) => {
  'code': _code,
  'product_name': 'Crackers',
  'serving_size': '30 g',
  'serving_quantity': 30,
  'nutriments': {
    'carbohydrates_100g': 60,
    'fat_100g': 10,
    'proteins_100g': 10,
    ...energy,
  },
};

MealEntity _product(Map<String, dynamic> energy) =>
    MealEntity.fromOFFProduct(OFFProductDTO.fromJson(_json(energy)));

double? _kcal(Map<String, dynamic> energy) =>
    _product(energy).nutriments.energyKcal100;

/// A real repository in front of an Open Food Facts that always answers with
/// [energy].
ProductsRepository _repository(
  Map<String, dynamic> energy, {
  void Function()? onRequest,
}) => ProductsRepository(
  OFFDataSource(
    clientFactory: () => MockClient((request) async {
      onRequest?.call();
      final product = _json(energy);
      final body = request.url.path.contains('/product/')
          ? {'status': 1, 'product': product}
          : {
              'count': 1,
              'page': 1,
              'page_count': 1,
              'page_size': 100,
              'hits': [product],
            };
      return http.Response(jsonEncode(body), 200);
    }),
  ),
  SpFoodDataSource(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    // OFFDataSource builds its User-Agent from PackageInfo.
    PackageInfo.setMockInitialValues(
      appName: 'ont-test',
      packageName: 'test',
      version: '0.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  group('energy of an Open Food Facts product', () {
    test('only energy-kj_100g: converted, and the food can be logged', () {
      final product = _product({'energy-kj_100g': 1570});

      expect(product.nutriments.energyKcal100, closeTo(375.24, 0.01));
      expect(product.missingRequiredNutrients, isEmpty);
    });

    test('only energy_100g: read as kJ, not as kcal', () {
      expect(_kcal({'energy_100g': 1570}), closeTo(375.24, 0.01));
    });

    test('energy-kj_100g goes before energy_100g', () {
      expect(
        _kcal({'energy-kj_100g': 1570, 'energy_100g': 800}),
        closeTo(375.24, 0.01),
      );
    });

    test('kcal wins when both are there, also when they disagree', () {
      expect(_kcal({'energy-kcal_100g': 373, 'energy-kj_100g': 1570}), 373);
      expect(
        _kcal({
          'energy-kcal_100g': 100,
          'energy-kj_100g': 1570,
          'energy_100g': 1570,
        }),
        100,
      );
    });

    test('0 is a value, in either unit', () {
      expect(_kcal({'energy-kcal_100g': 0, 'energy-kj_100g': 1570}), 0);
      expect(_kcal({'energy-kj_100g': 0}), 0);
      expect(_kcal({'energy-kj_100g': 0, 'energy_100g': 1570}), 0);
      expect(_kcal({'energy_100g': '0'}), 0);
    });

    test('numbers sent as text are read', () {
      expect(_kcal({'energy-kj_100g': '1570'}), closeTo(375.24, 0.01));
      expect(_kcal({'energy_100g': '1570.0'}), closeTo(375.24, 0.01));
      expect(_kcal({'energy-kcal_100g': '373', 'energy_100g': 1570}), 373);
    });

    for (final invalid in <Object?>[
      null,
      '',
      'unknown',
      'NaN',
      'Infinity',
      -1570,
      '-1570',
      157000,
      [1570],
      {'value': 1570},
      true,
    ]) {
      test('a kJ value of $invalid counts as missing', () {
        final product = _product({
          'energy-kj_100g': invalid,
          'energy_100g': invalid,
        });

        expect(product.nutriments.energyKcal100, isNull);
        expect(product.missingRequiredNutrients, [RequiredNutrient.energy]);
      });

      test('energy-kj_100g of $invalid gives way to energy_100g', () {
        expect(
          _kcal({'energy-kj_100g': invalid, 'energy_100g': 1570}),
          closeTo(375.24, 0.01),
        );
      });
    }

    for (final invalid in <Object?>[null, '', 'unknown', 'NaN', -375]) {
      test('a kcal value of $invalid gives way to kJ', () {
        expect(
          _kcal({'energy-kcal_100g': invalid, 'energy-kj_100g': 1570}),
          closeTo(375.24, 0.01),
        );
      });
    }

    test('a negative kcal value on its own counts as missing', () {
      expect(_kcal({'energy-kcal_100g': -375}), isNull);
    });

    test('pure fat is not too much', () {
      // 900 kcal, rounded to three digits the way OFF does.
      expect(_kcal({'energy-kj_100g': 3770}), closeTo(901.05, 0.01));
    });

    test('no energy at all stays unknown', () {
      expect(_kcal({}), isNull);
    });

    test('a serving value alone is not taken for a value per 100 g', () {
      expect(_kcal({'energy-kj_serving': 471, 'energy-kj': 471}), isNull);
    });
  });

  group('the lookups', () {
    test('a text search shows the calories', () async {
      final found = await _repository({
        'energy-kj_100g': 1570,
      }).getOFFProductsByString('crackers');

      expect(found.single.nutriments.energyKcal100, closeTo(375.24, 0.01));
    });

    test('a barcode lookup shows the calories', () async {
      final found = await _repository({
        'energy_100g': 1570,
      }).getOFFProductByBarcode(_code);

      expect(found.nutriments.energyKcal100, closeTo(375.24, 0.01));
      expect(found.missingRequiredNutrients, isEmpty);
    });
  });

  group('a product cached without calories by an older version', () {
    late Directory directory;
    late Box<MealDBO> cacheBox;
    late Box<int> timestampsBox;
    late RemoteSearchCacheDataSource cache;
    late FakeFavourites favourites;
    late int requests;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('off_kj_test');
      Hive.init(directory.path);
      registerHiveAdaptersOnce();
      cacheBox = await Hive.openBox<MealDBO>('cache');
      timestampsBox = await Hive.openBox<int>('timestamps');
      cache = RemoteSearchCacheDataSource(cacheBox, timestampsBox);
      favourites = FakeFavourites();
      requests = 0;
      await cache.cache(
        MealDBO.fromMealEntity(
          MealEntity.fromOFFProduct(
            OFFProductDTO.fromJson(_json({})),
            detailed: true,
          ),
        ),
      );
    });

    tearDown(() async {
      await favourites.dispose();
      await Hive.deleteFromDisk();
      await directory.delete(recursive: true);
    });

    Future<MealEntity> scan() => SearchProductByBarcodeUseCase(
      _repository({'energy-kj_100g': 1570}, onRequest: () => requests++),
      _NoCustomMeals(),
      cache,
      favourites.toggle,
      FakeGetConfig(),
    ).searchProductByBarcode(_code);

    test('has them on the first scan after the next app start', () async {
      await cache.pruneStale(const Duration(days: 90));

      final scanned = await scan();

      expect(scanned.nutriments.energyKcal100, closeTo(375.24, 0.01));
      expect(requests, 1);

      // Cached with its calories now, so it survives the next start.
      await cache.pruneStale(const Duration(days: 90));
      await scan();
      expect(requests, 1);
    });
  });

  group('shown in kJ', () {
    Future<void> pumpTable(WidgetTester tester, num kj) => tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: true),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: MealDetailNutrimentsTable(
                product: _product({'energy-kj_100g': kj}),
                usesImperialUnits: false,
                showMicronutrients: false,
              ),
            ),
          ),
        ),
      ),
    );

    for (final kj in [1, 87, 1570, 2255, 3700]) {
      testWidgets('$kj kJ on the label reads $kj kJ', (tester) async {
        await pumpTable(tester, kj);
        await tester.pumpAndSettle();

        expect(find.text('$kj kJ'), findsOneWidget);
      });
    }

    test('the stored value is not rounded', () {
      for (var kj = 0; kj <= 3911; kj++) {
        final kcal = MealNutrimentsDBO.fromProductNutrimentsEntity(
          _product({'energy-kj_100g': kj}).nutriments,
        ).energyKcal100!;
        expect((kcal * 4.184).round(), kj);
      }
    });
  });
}

class _NoCustomMeals extends Fake implements CustomMealDataSource {
  @override
  List<MealDBO> getAllCustomMeals() => const [];
}
