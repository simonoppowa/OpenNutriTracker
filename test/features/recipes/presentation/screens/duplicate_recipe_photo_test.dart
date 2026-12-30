import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/meal_photo_usage_data_source.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recipe_by_id_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_detail_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

const _picker = MethodChannel('plugins.flutter.io/image_picker');
const _originalPhoto = 'recipe_images/soup-1.webp';

/// Duplicate on the recipe screen, then a photo for the copy. The copy had no
/// id until it was saved, so choosing a photo did nothing.
void main() {
  late Directory documents;
  late _Recipes recipes;
  late int pickerCalls;

  setUp(() {
    documents = Directory.systemTemp.createTempSync('ont_recipe_copy_');
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
    addTearDown(() => PathProviderPlatform.instance = previousPaths);
    addTearDown(() => documents.deleteSync(recursive: true));
    File('${documents.path}/$_originalPhoto')
      ..createSync(recursive: true)
      ..writeAsStringSync('photo of the original');
    final picked = File('${documents.path}/picked.png')
      ..writeAsStringSync('photo of the copy');

    pickerCalls = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_picker, (_) async {
      pickerCalls++;
      return picked.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_picker, null));

    recipes = _Recipes();
    final compute = ComputeRecipeNutritionUseCase();
    locator.registerFactory<RecipeBuilderBloc>(
      () => RecipeBuilderBloc(compute, SaveRecipeUseCase(recipes, compute)),
    );
    locator.registerFactory<RecipeDetailBloc>(
      () => RecipeDetailBloc(
        GetRecipeByIdUseCase(recipes),
        DeleteRecipeUseCase(recipes, _FakeFavourites(), _PhotoUsage()),
      ),
    );
    addTearDown(locator.reset);
  });

  final builder = find.byType(RecipeBuilderScreen);

  /// Opens the soup and taps Duplicate.
  Future<void> duplicate(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              settings: const RouteSettings(
                arguments: RecipeDetailArguments(recipeId: 'soup-1'),
              ),
              builder: (_) => const RecipeDetailScreen(),
            ),
          ],
          onGenerateRoute: (settings) {
            expect(settings.name, NavigationOptions.recipeBuilderRoute);
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => const RecipeBuilderScreen(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.duplicateRecipeLabel));
    await tester.pumpAndSettle();
    expect(builder, findsOneWidget);
  }

  String? shownPhoto(WidgetTester tester) => tester
      .widget<UserImagePickerTile>(find.byType(UserImagePickerTile))
      .imagePath;

  /// Chooses a photo from the gallery, as the user does.
  Future<void> pickPhoto(WidgetTester tester) async {
    await tester.tap(find.byType(UserImagePickerTile));
    await tester.pumpAndSettle();
    // The photo is copied with real file access.
    await tester.runAsync(() async {
      await tester.tap(find.text(l10nEn.recipeImagePickFromGallery));
      final waited = Stopwatch()..start();
      while (shownPhoto(tester) == null &&
          waited.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(shownPhoto(tester), isNotNull);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.recipeSaveLabel));
    // Save files the photo with real file access.
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  void expectOriginalUntouched() {
    expect(recipes.stored['soup-1'], same(_soup));
    expect(
      File('${documents.path}/$_originalPhoto').readAsStringSync(),
      'photo of the original',
    );
  }

  testWidgets('the picker opens and the photo belongs to the copy', (
    tester,
  ) async {
    await duplicate(tester);
    expect(shownPhoto(tester), isNull);

    await pickPhoto(tester);
    expect(pickerCalls, 1);
    expect(shownPhoto(tester), isNot(_originalPhoto));
    expect(recipes.stored, hasLength(1), reason: 'nothing saved yet');
    expectOriginalUntouched();

    await save(tester);
    expect(builder, findsNothing);
    expect(recipes.stored, hasLength(2));
    final copy = recipes.stored.values.singleWhere((r) => r.id != 'soup-1');
    expect(copy.id, isNotEmpty);
    expect(copy.name, 'Soup ${l10nEn.duplicateRecipeNameSuffix}');
    expect(copy.imagePath, 'recipe_images/${copy.id}.webp');
    expect(
      File('${documents.path}/${copy.imagePath}').readAsStringSync(),
      'photo of the copy',
    );
    expectOriginalUntouched();
  });

  testWidgets('a retry after a failed save keeps one copy and its photo', (
    tester,
  ) async {
    await duplicate(tester);
    await pickPhoto(tester);

    recipes.failsOnce = true;
    await save(tester);
    expect(builder, findsOneWidget);
    expect(find.text(l10nEn.recipeSaveErrorLabel), findsOneWidget);

    await save(tester);
    expect(builder, findsNothing);
    expect(recipes.stored, hasLength(2));
    final copy = recipes.stored.values.singleWhere((r) => r.id != 'soup-1');
    expect(copy.imagePath, 'recipe_images/${copy.id}.webp');
    expectOriginalUntouched();
  });

  testWidgets('a cancelled picker leaves the copy unchanged', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_picker, (
      _,
    ) async {
      pickerCalls++;
      return null;
    });
    await duplicate(tester);
    await tester.tap(find.byType(UserImagePickerTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recipeImagePickFromGallery));
    await tester.pumpAndSettle();
    expect(pickerCalls, 1);
    expect(shownPhoto(tester), isNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(builder, findsNothing);
  });

  testWidgets('Back leaves an unedited copy without asking or saving', (
    tester,
  ) async {
    await duplicate(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(builder, findsNothing);
    expect(recipes.stored, hasLength(1));
    expectOriginalUntouched();
  });

  testWidgets('Back asks once the copy was given a photo', (tester) async {
    await duplicate(tester);
    await pickPhoto(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);
    expect(builder, findsOneWidget);
    expectOriginalUntouched();
  });

  testWidgets('Back asks once the copy was renamed', (tester) async {
    await duplicate(tester);
    await tester.enterText(
      find.widgetWithText(TextField, l10nEn.recipeNameLabel),
      'Soup with leeks',
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);
    expect(builder, findsOneWidget);
  });
}

final _soup = RecipeEntity(
  id: 'soup-1',
  name: 'Soup',
  description: null,
  ingredients: [
    RecipeIngredientEntity(
      snapshotMeal: MealEntity(
        code: 'stock',
        name: 'stock',
        url: null,
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        nutriments: MealNutrimentsEntity.empty(),
        source: MealSourceEntity.off,
      ),
      amount: 800,
      unit: 'g',
      convertedAmountG: 800,
    ),
  ],
  totalWeightG: 800,
  aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
  createdAt: DateTime.utc(2026, 9, 1),
  updatedAt: DateTime.utc(2026, 9, 1),
  servingsCount: null,
  imagePath: _originalPhoto,
);

/// Holds the soup, by id like the real box. A failing save has written the
/// recipe before it reports the failure, the worst case for a retry.
class _Recipes extends Fake implements RecipeRepository {
  final stored = {_soup.id: _soup};
  bool failsOnce = false;

  @override
  RecipeEntity? getRecipeById(String id) => stored[id];

  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {
    stored[recipe.id] = recipe;
    if (failsOnce) {
      failsOnce = false;
      throw StateError('disk is full');
    }
  }
}

class _FakeFavourites extends Fake implements FavouriteMealRepository {}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

class _PhotoUsage extends Fake implements MealPhotoUsageDataSource {}
