import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/meal_photo_usage_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/prepared_food_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_ingredient_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

// #1140: deleting a recipe used to leave its photo file on the device for
// good, whether the photo was imported or picked.

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

/// Profile `a` is active, `b` is reached the way the real provider opens a
/// profile that is not.
class _TwoProfiles extends FakeHiveDBProvider {
  _TwoProfiles({
    required this.otherIntakes,
    required this.otherFavourites,
    required this.otherPrepared,
    required super.intakeBox,
    required super.favouriteMealBox,
    required super.preparedFoodBox,
    required super.recipeBox,
    required super.customMealBox,
    required super.profileBox,
  }) : super(activeProfileId: 'a');

  final Box<IntakeDBO> otherIntakes;
  final Box<FavouriteMealDBO> otherFavourites;
  final Box<PreparedFoodDBO> otherPrepared;
  int open = 0;

  @override
  Future<Box<E>> openScopedBox<E>(String baseName, String boxSuffix) async {
    expect(boxSuffix, 'b');
    open++;
    final Object box = switch (baseName) {
      HiveDBProvider.intakeBoxName => otherIntakes,
      HiveDBProvider.favouriteMealBoxName => otherFavourites,
      HiveDBProvider.preparedFoodBoxName => otherPrepared,
      _ => fail('unexpected box $baseName'),
    };
    return box as Box<E>;
  }

  @override
  Future<void> closeScopedBox<E>(String baseName, String boxSuffix) async {
    open--;
  }

  @override
  Future<R?> readScopedBox<E, R>(
    String baseName,
    String boxSuffix,
    R Function(Box<E> box) read,
  ) async {
    final box = await openScopedBox<E>(baseName, boxSuffix);
    try {
      return read(box);
    } finally {
      await closeScopedBox<E>(baseName, boxSuffix);
    }
  }
}

const _slug = 'recipe_images/r1.webp';

RecipeEntity _recipe({String? imagePath = _slug}) => RecipeEntity(
  id: 'r1',
  name: 'Chili',
  description: null,
  ingredients: const [],
  totalWeightG: 300,
  aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  servingsCount: null,
  imagePath: imagePath,
);

/// A logged or starred meal that shows the photo at [imagePath].
MealDBO _mealShowing(String imagePath) => MealDBO.fromMealEntity(
  MealEntity(
    code: 'r1',
    name: 'Chili',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    nutriments: MealNutrimentsEntity.empty(),
    source: MealSourceEntity.custom,
    localImagePath: imagePath,
  ),
);

IntakeDBO _intakeShowing(String imagePath) => IntakeDBO(
  id: 'i1',
  unit: 'g',
  amount: 100,
  type: IntakeTypeDBO.dinner,
  meal: _mealShowing(imagePath),
  dateTime: DateTime(2026, 5),
);

PreparedFoodDBO _preparedShowing(String imagePath) => PreparedFoodDBO(
  id: 'p1',
  meal: _mealShowing(imagePath),
  portions: 4,
  portionSize: 75,
  preparedAt: DateTime(2026, 5),
);

void main() {
  late Directory root;
  late _TwoProfiles db;
  late DeleteRecipeUseCase delete;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ont_1140_delete_');
    Hive.init('${root.path}/hive');
    PathProviderPlatform.instance = _FakePathProvider(root.path);
    Directory('${root.path}/recipe_images').createSync();
    File('${root.path}/$_slug').writeAsBytesSync([1]);

    final profiles = await Hive.openBox<ProfileDBO>('profiles');
    for (final id in ['a', 'b']) {
      await profiles.put(
        id,
        ProfileDBO(id: id, name: id, createdAt: DateTime(2026), boxSuffix: id),
      );
    }
    db = _TwoProfiles(
      intakeBox: await Hive.openBox<IntakeDBO>('intakes_a'),
      otherIntakes: await Hive.openBox<IntakeDBO>('intakes_b'),
      favouriteMealBox: await Hive.openBox<FavouriteMealDBO>('fav_a'),
      otherFavourites: await Hive.openBox<FavouriteMealDBO>('fav_b'),
      preparedFoodBox: await Hive.openBox<PreparedFoodDBO>('prepared_a'),
      otherPrepared: await Hive.openBox<PreparedFoodDBO>('prepared_b'),
      recipeBox: await Hive.openBox<RecipeDBO>('recipes'),
      customMealBox: await Hive.openBox<MealDBO>('custom'),
      profileBox: profiles,
    );
    delete = DeleteRecipeUseCase(
      RecipeRepository(RecipeDataSource(db)),
      FavouriteMealRepository(
        FavouriteMealDataSource(db),
        CustomMealDataSource(db),
        RecipeDataSource(db),
      ),
      MealPhotoUsageDataSource(db),
    );
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  bool exists([String slug = _slug]) => File('${root.path}/$slug').existsSync();

  test('removes the photo with the recipe', () async {
    await db.recipeBox.add(_recipe().toDBO());

    await delete.delete('r1');

    expect(db.recipeBox.isEmpty, isTrue);
    expect(exists(), isFalse);
    expect(db.open, 0, reason: 'every box opened is closed again');
  });

  test('a recipe without a photo, or a photo already gone, deletes', () async {
    await db.recipeBox.add(_recipe(imagePath: null).toDBO());
    await delete.delete('r1');
    expect(db.recipeBox.isEmpty, isTrue);
    expect(exists(), isTrue, reason: 'nothing said the file was its photo');

    File('${root.path}/$_slug').deleteSync();
    await db.recipeBox.add(_recipe().toDBO());
    await delete.delete('r1');
    expect(db.recipeBox.isEmpty, isTrue);

    await delete.delete('unknown');
  });

  for (final (where, put) in <(String, Future<void> Function())>[
    ('the diary', () => db.intakeBox.add(_intakeShowing(_slug))),
    (
      "another profile's diary",
      () => db.otherIntakes.add(_intakeShowing(_slug)),
    ),
    (
      'Favourites',
      () => db.favouriteMealBox.put(
        'custom:r1',
        FavouriteMealDBO(meal: _mealShowing(_slug), addedAt: DateTime(2026)),
      ),
    ),
    (
      "another profile's Favourites",
      () => db.otherFavourites.put(
        'custom:r1',
        FavouriteMealDBO(meal: _mealShowing(_slug), addedAt: DateTime(2026)),
      ),
    ),
    (
      'prepared food',
      () => db.preparedFoodBox.put('p1', _preparedShowing(_slug)),
    ),
    (
      "another profile's prepared food",
      () => db.otherPrepared.put('p1', _preparedShowing(_slug)),
    ),
  ]) {
    test('keeps a photo $where still shows', () async {
      await db.recipeBox.add(_recipe().toDBO());
      await put();

      await delete.delete('r1');

      expect(db.recipeBox.isEmpty, isTrue);
      expect(exists(), isTrue);
      expect(db.open, 0);
    });
  }

  test('keeps a photo a recipe made with this one still shows', () async {
    await db.recipeBox.add(_recipe().toDBO());
    final burrito = _recipe(imagePath: null).copyWith(id: 'r2').toDBO();
    burrito.ingredients.add(
      RecipeIngredientDBO(
        snapshotMeal: _mealShowing(_slug),
        amount: 100,
        unit: 'g',
        convertedAmountG: 100,
      ),
    );
    await db.recipeBox.add(burrito);

    await delete.delete('r1');

    expect(db.recipeBox.values.single.id, 'r2');
    expect(exists(), isTrue);
  });

  test("never removes a file that is not the recipe's own", () async {
    // A restored backup can name any stored photo as this recipe's.
    for (final other in ['recipe_images/r2.webp', 'meal_images/m1.webp']) {
      File('${root.path}/$other')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1]);
      await db.recipeBox.add(_recipe(imagePath: other).toDBO());

      await delete.delete('r1');

      expect(db.recipeBox.isEmpty, isTrue);
      expect(exists(other), isTrue);
    }
  });

  test('a photo that cannot be removed does not fail the delete', () async {
    // Nothing can be removed from a directory that cannot be written to.
    await Process.run('chmod', ['500', '${root.path}/recipe_images']);
    addTearDown(
      () => Process.run('chmod', ['700', '${root.path}/recipe_images']),
    );
    await db.recipeBox.add(_recipe().toDBO());

    await delete.delete('r1');

    expect(db.recipeBox.isEmpty, isTrue);
    expect(exists(), isTrue, reason: 'or the removal never failed');
  });
}
