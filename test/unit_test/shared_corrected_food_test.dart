import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/share_qr_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/vertical_list_popup_menu_selections.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/home/presentation/widgets/shared_meal_importer.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/test_l10n.dart';

const _barcode = '4000000000001';

MealEntity _product({
  String code = _barcode,
  double? kcal = 37,
  double? fiber = 1,
  double? iron = 2.1,
  bool detailed = true,
  MealSourceEntity source = MealSourceEntity.off,
  bool photos = false,
}) {
  final path = 'https://images.openfoodfacts.org/images/products/400/$code';
  return MealEntity(
    code: code,
    name: 'Muesli $code',
    brands: 'Brand',
    thumbnailImageUrl: photos ? '$path/front_de.12.100.jpg' : null,
    mainImageUrl: photos ? '$path/front_de.12.400.jpg' : null,
    url: null,
    mealQuantity: '500',
    mealUnit: 'g',
    servingQuantity: 40,
    servingUnit: 'g',
    servingSize: '40 g',
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: 60,
      fat100: 7,
      proteins100: 13,
      sugars100: 1,
      saturatedFat100: 1,
      fiber100: fiber,
      iron100: iron,
    ),
    source: source,
    detailed: detailed,
  );
}

IntakeEntity _logged(MealEntity meal, {double amount = 100}) => IntakeEntity(
  id: 'i',
  unit: 'g',
  amount: amount,
  type: IntakeTypeEntity.breakfast,
  meal: meal,
  dateTime: DateTime(2026, 12, 28, 8),
);

/// What the edit screen makes of [product] when the energy is corrected.
MealEntity _corrected(MealEntity product, {String kcal = '370'}) =>
    EditMealBloc(
      _Config(),
      _CustomMeals(),
      _ConfigRepository(),
      _Favourites(),
      _Intakes(),
    ).createNewMealEntity(
      product,
      product.name!,
      'Brand',
      '500',
      '40',
      '100',
      'g',
      kcal,
      '60',
      '7',
      '13',
    );

void main() {
  late _CustomMeals customMeals;
  late _Lookup lookup;
  late _Diary diary;
  late RemoteSearchCacheDataSource cache;
  late Box<MealDBO> cacheBox;
  late Box<int> stampBox;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    // In memory: a widget test's fake clock never finishes a file write.
    cacheBox = await Hive.openBox('share_corrected', bytes: _noBytes());
    stampBox = await Hive.openBox('share_corrected_ts', bytes: _noBytes());
    cache = RemoteSearchCacheDataSource(cacheBox, stampBox);
    customMeals = _CustomMeals();
    lookup = _Lookup();
    diary = _Diary();
    locator
      ..registerSingleton<RemoteSearchCacheDataSource>(cache)
      ..registerSingleton<RecipeRepository>(_RecipeRepository())
      ..registerSingleton<GetProfilesUsecase>(_Profiles())
      ..registerSingleton<GetConfigUsecase>(_Config())
      ..registerSingleton<CustomMealDataSource>(customMeals)
      ..registerSingleton<SearchProductByBarcodeUseCase>(lookup)
      ..registerSingleton<MealDetailBloc>(diary)
      ..registerSingleton<HomeBloc>(_Home())
      ..registerSingleton<DiaryBloc>(_DiaryPage())
      ..registerSingleton<CalendarDayBloc>(_Day())
      ..registerSingleton<RecipesBloc>(_Recipes())
      ..registerSingleton<CustomMealsBloc>(_CustomMealsPage());
  });

  tearDown(() async {
    await locator.reset();
    await cacheBox.close();
    await stampBox.close();
  });

  Future<void> cacheProduct(WidgetTester tester, MealEntity product) =>
      tester.runAsync(() => cache.cache(MealDBO.fromMealEntity(product)));

  /// The code the share dialog shows for [intakes].
  Future<String> share(WidgetTester tester, List<IntakeEntity> intakes) async {
    await tester.pumpWidget(
      _app(
        IntakeVerticalList(
          day: DateTime(2026, 12, 28),
          title: 'Breakfast',
          listIcon: Icons.bakery_dining_outlined,
          addMealType: AddMealType.breakfastType,
          intakeList: intakes,
          usesImperialUnits: false,
          onDeleteIntakeCallback: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byType(PopupMenuButton<VerticalListPopupMenuSelections>),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.shareMealLabel));
    await tester.pumpAndSettle();
    return tester.widget<ShareQrDialog>(find.byType(ShareQrDialog)).code;
  }

  /// Imports [code] as the other phone does.
  Future<void> receive(WidgetTester tester, String code) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => SharedMealImporter(
              context,
              IntakeTypeEntity.breakfast,
              AddMealType.breakfastType,
              DateTime(2026, 12, 28),
            ).importCode(code),
            child: const Text('scan'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.importAction));
    await tester.pumpAndSettle();
  }

  group('from the share menu to the other phone', () {
    testWidgets('a corrected product arrives with the corrected energy', (
      tester,
    ) async {
      await cacheProduct(tester, _product());
      final sent = _logged(_corrected(_product()));
      expect(sent.totalKcal, 370);

      await receive(tester, await share(tester, [sent]));

      expect(diary.logged.single.totalKcal, 370);
      expect(lookup.calls, isEmpty);
      // Saved as a food of its own: under the barcode it would replace the
      // product in the receiver's next scan.
      expect(customMeals.saved.single.code, isNot(_barcode));
    });

    testWidgets('an unchanged product is still looked up', (tester) async {
      await cacheProduct(tester, _product());

      await receive(tester, await share(tester, [_logged(_product())]));

      expect(lookup.calls, [_barcode]);
      expect(diary.logged.single.totalKcal, 37);
      expect(diary.logged.single.meal.code, _barcode);
      expect(customMeals.saved, isEmpty);
    });

    testWidgets('a corrected product nobody has cached keeps its values', (
      tester,
    ) async {
      await receive(
        tester,
        await share(tester, [_logged(_corrected(_product()))]),
      );

      expect(diary.logged.single.totalKcal, 370);
      expect(lookup.calls, isEmpty);
    });

    testWidgets('a received meal can be shared on', (tester) async {
      await cacheProduct(tester, _product());
      await receive(
        tester,
        await share(tester, [_logged(_corrected(_product()))]),
      );
      final received = diary.logged.single;
      diary.logged.clear();

      await receive(tester, await share(tester, [received]));

      expect(diary.logged.single.totalKcal, 370);
      expect(lookup.calls, isEmpty);
    });

    testWidgets('a product changed online since keeps the logged values', (
      tester,
    ) async {
      // A later search or log replaced this phone's copy.
      await cacheProduct(tester, _product(kcal: 41));

      await receive(tester, await share(tester, [_logged(_product())]));

      expect(diary.logged.single.totalKcal, 37);
      expect(lookup.calls, isEmpty);
    });
  });

  group('what the code holds', () {
    SharedMealPayload sent(MealEntity logged, MealEntity? original) =>
        SharedMealPayload.fromJsonString(
          SharedMealPayload.fromIntakeList(
            [_logged(logged)],
            offProduct: (_) =>
                original == null ? null : MealDBO.fromMealEntity(original),
          ).toJsonString(),
        );

    test('the barcode for an unchanged product, as small as before', () {
      final payload = sent(_product(), _product());

      expect(payload.items, isEmpty);
      expect(payload.offRefs.single.toArray(), [_barcode, 100, 'g']);
    });

    test('the barcode when the edit screen was saved without a change', () {
      final payload = sent(_corrected(_product(), kcal: '37'), _product());

      expect(payload.offRefs, hasLength(1));
    });

    test('the barcode for an unchanged search hit without micronutrients', () {
      final payload = sent(_product(iron: null, detailed: false), _product());

      expect(payload.offRefs, hasLength(1));
    });

    test('the values without a copy to compare with', () {
      final payload = sent(_product(), null);

      expect(payload.offRefs, isEmpty);
      expect(payload.items.single.energyKcal100, 37);
    });

    test('the values when the copy is a food of another database', () {
      final payload = sent(_product(), _product(source: MealSourceEntity.fdc));

      expect(payload.offRefs, isEmpty);
    });

    test('the values when only fibre was corrected', () {
      final payload = sent(_product(fiber: 9), _product());

      expect(payload.offRefs, isEmpty);
      expect(payload.items.single.fiber100, 9);
    });

    test('no original iron when only iron was corrected', () {
      final payload = sent(_product(iron: 4), _product());

      // Like every food sent with its values, it has no micronutrients.
      expect(payload.offRefs, isEmpty);
      expect(payload.items.single.toMealEntity().nutriments.iron100, isNull);
    });

    test('an energy the user cleared stays unknown', () {
      final payload = sent(_corrected(_product(), kcal: ''), _product());

      expect(payload.offRefs, isEmpty);
      expect(payload.items.single.energyKcal100, isNull);
    });

    test('each food its own way in a mixed meal', () {
      final other = _product(code: '4000000000002');
      final payload = SharedMealPayload.fromIntakeList([
        _logged(_corrected(_product())),
        _logged(other),
      ], offProduct: (code) => MealDBO.fromMealEntity(_product(code: code)));

      expect(payload.items.single.energyKcal100, 370);
      expect(payload.offRefs.single.barcode, other.code);
    });

    test('a corrected ingredient of a shared recipe', () {
      final corrected = _corrected(_product());
      final recipe = RecipeEntity(
        id: 'r',
        name: 'Breakfast bowl',
        description: null,
        ingredients: [
          RecipeIngredientEntity(
            snapshotMeal: corrected,
            amount: 100,
            unit: 'g',
            convertedAmountG: 100,
          ),
        ],
        totalWeightG: 100,
        aggregatedNutrimentsPer100: corrected.nutriments,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        servingsCount: null,
      );
      final received = SharedRecipePayload.fromJsonString(
        SharedRecipePayload.fromRecipe(recipe).toJsonString(),
      ).toRecipeEntity();

      final food = received.ingredients.single.snapshotMeal;
      expect(food.nutriments.energyKcal100, 370);
    });
  });

  group('the size of the code', () {
    /// The code for [count] different products, all corrected or none.
    String code(int count, {required bool corrected}) {
      final random = Random(1);
      double upTo(int max) => (random.nextDouble() * max * 10).round() / 10;
      final foods = [
        for (var i = 0; i < count; i++)
          _product(
            code: '4${List.generate(12, (_) => random.nextInt(10)).join()}',
            kcal: upTo(600),
            fiber: upTo(12),
            photos: true,
          ),
      ];
      return SharedMealPayload.fromIntakeList(
        [for (final food in foods) _logged(food, amount: upTo(300))],
        offProduct: (code) => corrected
            ? null
            : MealDBO.fromMealEntity(
                foods.firstWhere((food) => food.code == code),
              ),
      ).toJsonString();
    }

    bool fits(String code) => code.length <= 2331; // QR version 40, level M

    test('20 corrected products fit, with their photos', () {
      final json = code(20, corrected: true);

      expect(fits(json), isTrue, reason: '${json.length}');
      expect(SharedMealPayload.fromJsonString(json).items, hasLength(20));
    });

    test('100 unchanged products fit', () {
      expect(fits(code(100, corrected: false)), isTrue);
    });

    test('too many corrected products for a QR can still be pasted', () {
      final json = code(60, corrected: true);

      expect(fits(json), isFalse);
      expect(SharedMealPayload.fromJsonString(json).items, hasLength(60));
    });
  });

  group('older versions', () {
    test('version 2.7.0 reads the corrected values', () {
      final code = SharedMealPayload.fromIntakeList([
        _logged(_corrected(_product(photos: true))),
      ], offProduct: (_) => MealDBO.fromMealEntity(_product())).toJsonString();

      final read = _readAs270(code);

      expect(read.barcodes, isEmpty);
      expect(read.foods.single, {
        'name': 'Muesli $_barcode',
        'unit': 'g',
        'amount': 100,
        'kcal': 370,
        'carbs': 60,
        'fat': 7,
        'protein': 13,
        'fdc': false,
      });
    });

    test('a code from version 2.7.0 reads as before', () {
      final code = base64Url.encode(
        gzip.encode(
          utf8.encode(
            jsonEncode([
              2,
              [
                [_barcode, 100, 'g'],
              ],
              [
                [
                  'Soup',
                  null,
                  'g',
                  200,
                  80,
                  9,
                  3,
                  4,
                  1,
                  1,
                  1,
                ].followedBy([null, null, 'custom', 'uuid']).toList(),
              ],
              [],
            ]),
          ),
        ),
      );

      final payload = SharedMealPayload.fromJsonString(code);

      expect(payload.offRefs.single.toArray(), [_barcode, 100, 'g']);
      expect(payload.items.single.energyKcal100, 80);
    });
  });
}

/// What `SharedMealPayload.fromJsonString` of version 2.7.0 takes from
/// [code], with its indexes and casts.
({List<String> barcodes, List<Map<String, Object?>> foods}) _readAs270(
  String code,
) {
  final decoded =
      jsonDecode(
            utf8.decode(
              gzip.decode(base64Url.decode(base64Url.normalize(code))),
            ),
          )
          as List;
  final version = decoded[0] as int;
  if (version < 1 || version > 2) fail('refused: version $version');
  num? number(List a, int i) => a.length > i ? a[i] as num? : null;
  String? text(List a, int i) => a.length > i ? a[i] as String? : null;
  return (
    barcodes: [for (final ref in decoded[1] as List) ref[0] as String],
    foods: [
      for (final List a in decoded[2] as List)
        {
          'name': text(a, 0),
          'unit': text(a, 2) ?? 'g',
          'amount': number(a, 3) ?? 100,
          'kcal': number(a, 4),
          'carbs': number(a, 5),
          'fat': number(a, 6),
          'protein': number(a, 7),
          'fdc': text(a, 13) == 'fdc',
        },
    ],
  );
}

Uint8List _noBytes() => Uint8List(0);

Widget _app(Widget child) => ChangeNotifierProvider<EnergyUnitProvider>(
  create: (_) => EnergyUnitProvider(),
  child: MaterialApp(
    localizationsDelegates: const [S.delegate],
    supportedLocales: S.supportedLocales,
    home: Scaffold(body: child),
  ),
);

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _ConfigRepository extends Fake implements ConfigRepository {}

class _Favourites extends Fake implements FavouriteMealRepository {}

class _Intakes extends Fake implements IntakeRepository {}

class _RecipeRepository extends Fake implements RecipeRepository {}

class _CustomMeals extends Fake implements CustomMealDataSource {
  @override
  Stream<void> watch() => const Stream.empty();

  final saved = <MealDBO>[];

  @override
  List<MealDBO> getAllCustomMeals() => saved;

  @override
  Future<void> saveCustomMeal(MealDBO value, {MealDBO? previous}) async =>
      saved.add(value);
}

/// Open Food Facts as the receiver sees it: always the original record.
class _Lookup extends Fake implements SearchProductByBarcodeUseCase {
  final calls = <String>[];

  @override
  Future<MealEntity> searchProductByBarcode(String barcode) async {
    calls.add(barcode);
    return _product(code: barcode);
  }
}

class _Diary extends Fake implements MealDetailBloc {
  final logged = <IntakeEntity>[];

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) async {
    logged.add(_logged(meal, amount: double.parse(amountText)));
    return true;
  }
}

class _Profiles extends Fake implements GetProfilesUsecase {
  @override
  List<ProfileEntity> getProfiles() => const [];
}

class _Home extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _DiaryPage extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _Day extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _Recipes extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _CustomMealsPage extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) {}
}
