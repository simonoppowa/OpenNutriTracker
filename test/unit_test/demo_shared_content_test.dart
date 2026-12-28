import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/custom_activity_template_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/demo/demo_content.dart';
import 'package:opennutritracker/core/utils/demo/demo_seeder.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

class _FailingWipe extends Fake implements DeleteAllUserDataUsecase {
  @override
  Future<void> deleteAll() async =>
      throw const FileSystemException('disk full');
}

const _sampleRecipes = {
  'Protein Power Bowl',
  'Salmon & Greens Bowl',
  'Morning Oat Bowl',
  'Greek Yogurt Parfait',
};

/// Recipes, custom meals and activity templates are one library for every
/// profile, so the demo may only take back out what it put in. Runs on the
/// app's own locator and encrypted boxes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_demo_test_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    // Supabase reads its stored session at start-up.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/shared_preferences'),
          (call) async => call.method == 'getAll' ? <String, Object>{} : true,
        );
    await initLocator();
  });

  Future<void> stopApp() async {
    await locator.reset();
    await Supabase.instance.dispose();
    await Hive.close();
  }

  tearDown(() async {
    await stopApp();
    await dir.delete(recursive: true);
  });

  /// A cold start on the same disk.
  Future<void> restartApp() async {
    await stopApp();
    await initLocator();
  }

  HiveDBProvider db() => locator<HiveDBProvider>();

  Set<String> recipeNames() => {
    for (final recipe in db().recipeBox.values) recipe.name,
  };

  RecipeEntity recipeNamed(String name) => locator<GetAllRecipesUseCase>()
      .getAll()
      .singleWhere((recipe) => recipe.name == name);

  Map<String, double> templates() => {
    for (final template in db().customActivityTemplateBox.values)
      template.name: template.typicalKcal,
  };

  Future<bool> isDemo() async =>
      (await locator<ConfigRepository>().getConfig()).isDemoData;

  MealEntity food(String name, double kcal, {String? photo}) => MealEntity(
    code: 'own-$name',
    name: name,
    url: null,
    localImagePath: photo,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    source: MealSourceEntity.custom,
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: 20,
      fat100: 1,
      proteins100: 5,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
  );

  Future<void> saveOwnRecipe(String name, {String? photo}) =>
      locator<SaveRecipeUseCase>().save(
        RecipeEntity(
          id: 'own-$name',
          name: name,
          description: null,
          ingredients: [
            RecipeIngredientEntity(
              snapshotMeal: food('Lentils', 116),
              amount: 200,
              unit: 'g',
              convertedAmountG: 200,
            ),
          ],
          totalWeightG: 200,
          aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
          createdAt: DateTime(2026, 11, 1),
          updatedAt: DateTime(2026, 11, 1),
          servingsCount: 2,
          tags: const [],
          imagePath: photo,
        ),
      );

  Future<void> saveOwnTemplate(String name, double kcal) =>
      locator<AddCustomActivityTemplateUsecase>().addTemplate(
        CustomActivityTemplateEntity(name: name, typicalKcal: kcal),
      );

  Future<void> tryDemo() => seedDemoData(DemoSeedOptions.onboarding);

  Future<ProfileEntity> addAndOpenProfile(String name) async {
    final profile = await locator<CreateProfileUsecase>().createProfile(
      name: name,
    );
    await locator<SwitchProfileUsecase>().switchProfile(profile);
    return profile;
  }

  test('trying and leaving the demo on a second profile keeps the recipes, '
      'custom meals, templates and photos of the first', () async {
    final first = locator<GetProfilesUsecase>().getActiveProfile()!;
    final recipePhoto = UserImageStorage.relativePathFor(
      UserImageKind.recipe,
      'own-Dal',
    );
    final mealPhoto = UserImageStorage.relativePathFor(
      UserImageKind.meal,
      'own-Porridge',
    );
    for (final photo in [recipePhoto, mealPhoto]) {
      final file = File('${dir.path}/$photo');
      await file.create(recursive: true);
      await file.writeAsString('photo');
    }
    await saveOwnRecipe('Dal', photo: recipePhoto);
    await locator<CustomMealDataSource>().saveCustomMeal(
      MealDBO.fromMealEntity(food('Porridge', 90, photo: mealPhoto)),
    );
    await saveOwnTemplate('Bike commute', 250);

    void expectFirstProfilesContent() {
      expect(recipeNames(), contains('Dal'));
      expect(db().customMealBox.values.map((meal) => meal.name), ['Porridge']);
      expect(templates(), containsPair('Bike commute', 250));
      expect(File('${dir.path}/$recipePhoto').existsSync(), isTrue);
      expect(File('${dir.path}/$mealPhoto').existsSync(), isTrue);
    }

    await addAndOpenProfile('Second');
    await tryDemo();
    expect(await isDemo(), isTrue);
    expect(recipeNames(), containsAll(_sampleRecipes));
    expectFirstProfilesContent();

    await exitDemoMode();
    expect(await isDemo(), isFalse);
    expectFirstProfilesContent();
    expect(recipeNames(), {'Dal'});
    expect(templates(), {'Bike commute': 250});

    await locator<SwitchProfileUsecase>().switchProfile(first);
    expectFirstProfilesContent();
  });

  test('leaving the demo leaves no sample content behind', () async {
    await tryDemo();
    expect(recipeNames(), _sampleRecipes);
    expect(templates(), {'Gym session': 400});

    await exitDemoMode();

    expect(db().recipeBox.values, isEmpty);
    expect(db().customActivityTemplateBox.values, isEmpty);
    expect(db().customMealBox.values, isEmpty);
    expect(db().intakeBox.values, isEmpty);
  });

  test('leaving after an app restart leaves no sample content', () async {
    await tryDemo();
    await restartApp();
    expect(await isDemo(), isTrue);

    await exitDemoMode();

    expect(db().recipeBox.values, isEmpty);
    expect(db().customActivityTemplateBox.values, isEmpty);
  });

  test('trying the demo again does not double the samples', () async {
    await tryDemo();
    await exitDemoMode();
    await tryDemo();
    await tryDemo();
    expect(db().recipeBox.length, _sampleRecipes.length);
    expect(db().customActivityTemplateBox.length, 1);

    await exitDemoMode();
    expect(db().recipeBox.values, isEmpty);
    expect(db().customActivityTemplateBox.values, isEmpty);
  });

  test('a demo that failed halfway is cleaned up by the next try', () async {
    // The recipes were stored, then the seed stopped: no template, no flag.
    await seedRecipes(DateTime.now(), await buildDemoFoods());
    expect(await isDemo(), isFalse);

    await tryDemo();
    expect(db().recipeBox.length, _sampleRecipes.length);

    await exitDemoMode();
    expect(db().recipeBox.values, isEmpty);
  });

  test(
    'a failed exit keeps the demo flag, so leaving can be retried',
    () async {
      await saveOwnRecipe('Dal');
      await tryDemo();
      final realWipe = locator<DeleteAllUserDataUsecase>();
      locator.allowReassignment = true;
      addTearDown(() => locator.allowReassignment = false);
      locator.registerSingleton<DeleteAllUserDataUsecase>(_FailingWipe());

      await expectLater(exitDemoMode(), throwsA(isA<FileSystemException>()));
      expect(await isDemo(), isTrue);
      expect(recipeNames(), contains('Dal'));

      locator.registerSingleton<DeleteAllUserDataUsecase>(realWipe);
      await exitDemoMode();
      expect(await isDemo(), isFalse);
      expect(recipeNames(), {'Dal'});
      expect(templates(), isEmpty);
    },
  );

  test('content made while in the demo is kept', () async {
    await tryDemo();
    await saveOwnRecipe('Dal');
    await saveOwnTemplate('Bike commute', 250);
    await locator<CustomMealDataSource>().saveCustomMeal(
      MealDBO.fromMealEntity(food('Porridge', 90)),
    );

    await exitDemoMode();

    expect(recipeNames(), {'Dal'});
    expect(templates(), {'Bike commute': 250});
    expect(db().customMealBox.values.map((meal) => meal.name), ['Porridge']);
  });

  test('a sample someone edited is kept, and survives another try', () async {
    await tryDemo();
    final save = locator<SaveRecipeUseCase>();
    await save.save(recipeNamed('Morning Oat Bowl').copyWith(servingsCount: 3));
    // Same name and weight, but the user's own banana.
    final parfait = recipeNamed('Greek Yogurt Parfait');
    await save.save(
      parfait.copyWith(
        ingredients: [
          for (final ingredient in parfait.ingredients)
            ingredient.snapshotMeal.name == 'Banana'
                ? ingredient.copyWith(snapshotMeal: food('Banana', 95))
                : ingredient,
        ],
      ),
    );
    final bowl = recipeNamed('Protein Power Bowl');
    await save.save(bowl.copyWith(imagePath: 'recipe_images/${bowl.id}.webp'));
    await saveOwnTemplate('Gym session', 520);

    await exitDemoMode();

    const kept = {
      'Morning Oat Bowl',
      'Greek Yogurt Parfait',
      'Protein Power Bowl',
    };
    expect(recipeNames(), kept);
    expect(templates(), {'Gym session': 520});

    await tryDemo();
    await exitDemoMode();
    expect(recipeNames(), kept);
    expect(db().recipeBox.length, kept.length);
    expect(recipeNamed('Morning Oat Bowl').servingsCount, 3);
    expect(templates(), {'Gym session': 520});
  });

  test("the demo does not overwrite another profile's template of the same "
      'name', () async {
    await saveOwnTemplate('Gym session', 310);
    await addAndOpenProfile('Second');

    await tryDemo();
    expect(templates(), {'Gym session': 310});

    await exitDemoMode();
    expect(templates(), {'Gym session': 310});
  });

  test('samples an older version stored are recognised', () async {
    await tryDemo();
    // 2.0.1 hotlinked the photos, and an import could double a template.
    final box = db().recipeBox;
    for (final MapEntry(:key, :value) in box.toMap().entries.toList()) {
      final json =
          jsonDecode(jsonEncode(value.toJson())) as Map<String, dynamic>;
      for (final ingredient in json['ingredients'] as List) {
        (ingredient as Map)['snapshotMeal']
          ..['localImagePath'] = null
          ..['thumbnailImageUrl'] = 'https://images.unsplash.com/photo';
      }
      await box.put(key, RecipeDBO.fromJson(json));
    }
    final template = db().customActivityTemplateBox.values.single;
    await db().customActivityTemplateBox.add(
      CustomActivityTemplateDBO(
        template.name,
        template.typicalKcal,
        notes: template.notes,
      ),
    );
    await restartApp();

    await exitDemoMode();

    expect(db().recipeBox.values, isEmpty);
    expect(db().customActivityTemplateBox.values, isEmpty);
  });
}
