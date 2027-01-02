import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/profile/presentation/screens/profile_editor_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';

/// The profile, recipe and custom meal editors let the user change a picture
/// before Save. Until a save has succeeded, what is stored still points at the
/// old picture, so its file has to stay as it was. Files that end up unused
/// have to go.
void main() {
  late Directory documents;
  late _Store store;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('ont_editor_picture_');
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
    imageCache.clear();
    store = _Store();
    final compute = ComputeRecipeNutritionUseCase();
    locator
      ..registerSingleton<UpdateProfileUsecase>(_Profiles(store))
      ..registerFactory<RecipeBuilderBloc>(
        () => RecipeBuilderBloc(
          compute,
          SaveRecipeUseCase(_Recipes(store), compute),
        ),
      )
      ..registerFactory<EditMealBloc>(
        () => EditMealBloc(
          _FakeGetConfig(),
          _CustomMeals(store),
          _FakeConfigRepository(),
          _FakeFavourites(),
          _FakeIntakes(),
        ),
      );
  });

  tearDown(() async {
    // A meal save holds the global tracked-day lock, which would hang every
    // later test here if one failed in the middle of it.
    if (store.gate?.isCompleted == false) store.gate!.complete();
    await locator.reset();
    if (await documents.exists()) await documents.delete(recursive: true);
  });

  for (final editor in _editors) {
    group(editor.name, () {
      final slug = '${editor.kind.subdir}/x1.webp';

      /// The pictures on disk, by content.
      Map<String, String> pictures() {
        final dir = Directory('${documents.path}/${editor.kind.subdir}');
        if (!dir.existsSync()) return {};
        return {
          for (final file in dir.listSync().whereType<File>())
            '${editor.kind.subdir}/${file.uri.pathSegments.last}': file
                .readAsStringSync(),
        };
      }

      /// Lets animations and file work finish. Files take real time, and the
      /// recipe builder's progress ring never settles.
      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 12; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      /// Waits for the files to be [expected], then checks that they stay so.
      Future<void> expectPictures(
        WidgetTester tester,
        Map<String?, String> expected,
      ) async {
        final waited = Stopwatch()..start();
        while (!mapEquals<String?, String>(pictures(), expected) &&
            waited.elapsed < const Duration(seconds: 20)) {
          await settle(tester);
        }
        await settle(tester);
        expect(pictures(), expected);
      }

      /// Waits for the editor to close, which a save does only after its work
      /// on the files.
      Future<void> expectClosed(WidgetTester tester) async {
        final waited = Stopwatch()..start();
        while (find.byType(editor.type).evaluate().isNotEmpty &&
            waited.elapsed < const Duration(seconds: 20)) {
          await settle(tester);
        }
        expect(find.byType(editor.type), findsNothing);
      }

      UserImagePickerTile tile(WidgetTester tester) =>
          tester.widget(find.byType(UserImagePickerTile));

      /// Has the system picker answer with a picture that holds [content].
      void answerPicker(WidgetTester tester, Future<String?> path) {
        const picker = MethodChannel('plugins.flutter.io/image_picker');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(picker, (_) => path);
        addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
      }

      String cameraFile(String content) => (File(
        '${documents.path}/$content.jpg',
      )..writeAsStringSync(content)).path;

      Future<void> pick(WidgetTester tester, String content) async {
        answerPicker(tester, Future.value(cameraFile(content)));
        await tile(tester).onPickFromGallery();
        await settle(tester);
        expect(tile(tester).imagePath, isNotNull);
        expect(
          pictures()[tile(tester).imagePath],
          content,
          reason: 'the editor shows the new picture',
        );
      }

      Future<void> remove(WidgetTester tester) async {
        await tile(tester).onRemove();
        await settle(tester);
        expect(tile(tester).imagePath, isNull);
      }

      /// The profile editor lets the error of a failed save through, so the
      /// tap runs in a zone that takes it.
      Future<void> save(WidgetTester tester) async {
        final errors = <Object>[];
        addTearDown(() => expect(errors, everyElement(isA<StateError>())));
        await runZonedGuarded(
          () => tester.tap(find.text(editor.saveLabel)),
          (error, _) => errors.add(error),
        );
        await settle(tester);
      }

      Future<void> failingSave(WidgetTester tester) async {
        store.fails = true;
        await save(tester);
        store.fails = false;
        expect(find.byType(editor.type), findsOneWidget);
      }

      Future<void> goBack(WidgetTester tester) async {
        await tester.binding.handlePopRoute();
        await settle(tester);
        final discard = find.text(l10nEn.discardChangesConfirmLabel);
        if (discard.evaluate().isNotEmpty) {
          await tester.tap(discard);
          await settle(tester);
        }
        expect(find.byType(editor.type), findsNothing);
      }

      /// Runs [body] with the editor open on something that has a picture, or
      /// that has none.
      void testEditor(
        String description,
        Future<void> Function(WidgetTester tester) body, {
        bool hasPicture = true,
        bool editOnly = true,
      }) {
        testWidgets(description, (tester) async {
          tester.view.physicalSize = const Size(1080, 6000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.runAsync(() async {
            if (hasPicture) {
              File('${documents.path}/$slug')
                ..createSync(recursive: true)
                ..writeAsStringSync('old');
            }
            await tester.pumpWidget(
              _app(editor, hasPicture ? slug : null, editOnly: editOnly),
            );
            await settle(tester);
            expect(tile(tester).imagePath, hasPicture ? slug : null);
            await body(tester);
          });
        });
      }

      testEditor('removing the picture, then Back, keeps it', (tester) async {
        await remove(tester);
        await goBack(tester);

        await expectPictures(tester, {slug: 'old'});
        expect(store.saved, isEmpty);
      });

      testEditor('removing the picture, then Save, deletes it', (tester) async {
        await remove(tester);
        await save(tester);

        expect(store.saved, [null]);
        await expectPictures(tester, {});
        await expectClosed(tester);
      });

      testEditor('replacing the picture, then Back, keeps the old one only', (
        tester,
      ) async {
        await pick(tester, 'new');
        expect(pictures(), containsPair(slug, 'old'));
        await goBack(tester);

        await expectPictures(tester, {slug: 'old'});
      });

      testEditor('replacing the picture, then Save, keeps the new one only', (
        tester,
      ) async {
        await pick(tester, 'new');
        await save(tester);

        expect(store.saved, [slug]);
        await expectPictures(tester, {slug: 'new'});
      });

      testEditor('the old picture is there until the save has ended', (
        tester,
      ) async {
        await pick(tester, 'new');
        store.gate = Completer<void>();
        await save(tester);
        expect(pictures(), containsPair(slug, 'old'));

        store.gate!.complete();
        await settle(tester);
        await expectPictures(tester, {slug: 'new'});
      });

      testEditor('Save while the picture is still imported stores it', (
        tester,
      ) async {
        answerPicker(tester, Future.value(cameraFile('new')));
        final disk = Completer<void>();
        (PathProviderPlatform.instance as _FakePathProvider).gate = disk.future;
        final picking = tile(tester).onPickFromGallery();
        await settle(tester);
        await save(tester);
        disk.complete();
        await picking;
        await settle(tester);

        await expectPictures(tester, {slug: 'new'});
        expect(store.saved, [slug]);
        await expectClosed(tester);
      }, hasPicture: false);

      testEditor('picking twice, then Save, keeps the second one only', (
        tester,
      ) async {
        await pick(tester, 'first');
        await pick(tester, 'second');
        await save(tester);

        expect(store.saved, [slug]);
        await expectPictures(tester, {slug: 'second'});
      });

      testEditor('picking twice, then Back, keeps the old one only', (
        tester,
      ) async {
        await pick(tester, 'first');
        await pick(tester, 'second');
        await goBack(tester);

        await expectPictures(tester, {slug: 'old'});
      });

      testEditor('picking and removing again, then Save, leaves no picture', (
        tester,
      ) async {
        await pick(tester, 'new');
        await remove(tester);
        await save(tester);

        expect(store.saved, [null]);
        await expectPictures(tester, {});
      });

      testEditor('a failed save after removing keeps the picture', (
        tester,
      ) async {
        await remove(tester);
        await failingSave(tester);
        await expectPictures(tester, {slug: 'old'});
        await goBack(tester);

        await expectPictures(tester, {slug: 'old'});
      });

      testEditor('a failed save after replacing keeps the old picture', (
        tester,
      ) async {
        await pick(tester, 'new');
        await failingSave(tester);
        expect(pictures(), containsPair(slug, 'old'));
        await goBack(tester);

        await expectPictures(tester, {slug: 'old'});
      });

      testEditor('saving again after a failure stores the new picture', (
        tester,
      ) async {
        await pick(tester, 'new');
        await failingSave(tester);
        await save(tester);

        await expectPictures(tester, {slug: 'new'});
      });

      testEditor('Back during a save that succeeds stores the new picture', (
        tester,
      ) async {
        await pick(tester, 'new');
        store.gate = Completer<void>();
        await save(tester);
        await goBack(tester);
        expect(pictures(), containsPair(slug, 'old'));

        store.gate!.complete();
        await settle(tester);
        await expectPictures(tester, {slug: 'new'});
      });

      testEditor('Back during a save that fails keeps the old picture only', (
        tester,
      ) async {
        await pick(tester, 'new');
        store.gate = Completer<void>();
        await save(tester);
        await goBack(tester);

        store.fails = true;
        store.gate!.complete();
        await settle(tester);
        await expectPictures(tester, {slug: 'old'});
      });

      testEditor('a picture picked after Back is not kept', (tester) async {
        final answer = Completer<String?>();
        answerPicker(tester, answer.future);
        final picking = tile(tester).onPickFromGallery();
        await goBack(tester);
        answer.complete(cameraFile('late'));
        await picking;
        await settle(tester);

        await expectPictures(tester, {slug: 'old'});
        expect(tester.takeException(), isNull);
      });

      testEditor('a first picture, then Save, is stored', (tester) async {
        await pick(tester, 'new');
        await save(tester);

        expect(store.saved, [slug]);
        await expectPictures(tester, {slug: 'new'});
      }, hasPicture: false);

      testEditor('a first picture, then Back, leaves nothing behind', (
        tester,
      ) async {
        await pick(tester, 'new');
        await goBack(tester);

        await expectPictures(tester, {});
      }, hasPicture: false);

      testEditor('saving without touching the picture keeps it', (
        tester,
      ) async {
        await save(tester);

        expect(store.saved, [slug]);
        await expectPictures(tester, {slug: 'old'});
      });

      if (editor.kind != UserImageKind.meal) return;

      /// Turns "Save for next time" off and saves: the entry goes on to be
      /// logged, and the saved meal is not written.
      Future<MealEntity> saveOnce(WidgetTester tester) async {
        await tester.tap(find.byType(Checkbox).last);
        await settle(tester);
        await save(tester);
        expect(store.saved, isEmpty);
        final detail = find.byType(_MealDetailStub);
        final waited = Stopwatch()..start();
        while (detail.evaluate().isEmpty &&
            waited.elapsed < const Duration(seconds: 20)) {
          await settle(tester);
        }
        return tester.widget<_MealDetailStub>(detail).meal;
      }

      testEditor('removing it for one entry keeps the saved meal\'s picture', (
        tester,
      ) async {
        await remove(tester);
        final logged = await saveOnce(tester);

        expect(logged.localImagePath, isNull);
        await expectPictures(tester, {slug: 'old'});
      }, editOnly: false);

      testEditor('replacing it for one entry keeps the saved meal\'s picture', (
        tester,
      ) async {
        await pick(tester, 'new');
        final logged = await saveOnce(tester);

        expect(logged.localImagePath, isNot(slug));
        await expectPictures(tester, {
          slug: 'old',
          logged.localImagePath: 'new',
        });
      }, editOnly: false);

      // #2002: the form stays open under the detail screen, so it can save
      // its picture more than once.
      for (final (:change, :left) in [
        (change: 'replacing', left: {slug: 'second'}),
        (change: 'removing', left: <String, String>{}),
        (change: 'keeping', left: {slug: 'first'}),
      ]) {
        testEditor(
          '$change a new food\'s picture after going back leaves no other '
          'file',
          (tester) async {
            Future<void> saveToDetail() async {
              await save(tester);
              final waited = Stopwatch()..start();
              while (find.byType(_MealDetailStub).evaluate().isEmpty &&
                  waited.elapsed < const Duration(seconds: 20)) {
                await settle(tester);
              }
              expect(find.byType(_MealDetailStub), findsOneWidget);
            }

            await pick(tester, 'first');
            await saveToDetail();
            await tester.binding.handlePopRoute();
            await settle(tester);
            expect(find.byType(editor.type), findsOneWidget);
            expect(tile(tester).imagePath, slug);

            if (change == 'replacing') await pick(tester, 'second');
            if (change == 'removing') await remove(tester);
            await saveToDetail();

            expect(store.saved, [slug, change == 'removing' ? null : slug]);
            await expectPictures(tester, left);
          },
          hasPicture: false,
          editOnly: false,
        );
      }

      testEditor(
        'a first picture for one entry is kept for it',
        (tester) async {
          await pick(tester, 'new');
          final logged = await saveOnce(tester);

          await expectPictures(tester, {logged.localImagePath: 'new'});
        },
        hasPicture: false,
        editOnly: false,
      );
    });
  }
}

typedef _Editor = ({
  String name,
  UserImageKind kind,
  Type type,
  String saveLabel,
  Widget Function(String? picture) build,
  Object? Function(String? picture, {required bool editOnly}) arguments,
});

final _editors = <_Editor>[
  (
    name: 'profile editor',
    kind: UserImageKind.profile,
    type: ProfileEditorScreen,
    saveLabel: l10nEn.buttonSaveLabel,
    build: (picture) => ProfileEditorScreen(
      profile: ProfileEntity(
        id: 'x1',
        name: 'Alex',
        createdAt: DateTime(2026),
        boxSuffix: 'x1',
        imagePath: picture,
      ),
    ),
    arguments: (_, {required editOnly}) => null,
  ),
  (
    name: 'recipe builder',
    kind: UserImageKind.recipe,
    type: RecipeBuilderScreen,
    saveLabel: l10nEn.recipeSaveLabel,
    build: (_) => const RecipeBuilderScreen(),
    arguments: (picture, {required editOnly}) =>
        RecipeBuilderArguments(existing: _soup(picture)),
  ),
  (
    name: 'custom meal editor',
    kind: UserImageKind.meal,
    type: EditMealScreen,
    saveLabel: l10nEn.buttonSaveLabel,
    build: (_) => const EditMealScreen(),
    arguments: (picture, {required editOnly}) => EditMealScreenArguments(
      DateTime(2026, 10, 18),
      _oats(picture),
      IntakeTypeEntity.breakfast,
      false,
      editOnly: editOnly,
    ),
  ),
];

/// [editor] over another screen, so that Back has somewhere to go.
Widget _app(_Editor editor, String? picture, {required bool editOnly}) {
  Route<void> routeFor(RouteSettings settings) => MaterialPageRoute<void>(
    settings: settings,
    builder: (_) => switch (settings.name) {
      'editor' => editor.build(picture),
      NavigationOptions.mealDetailRoute => _MealDetailStub(
        (settings.arguments! as MealDetailScreenArguments).mealEntity,
      ),
      _ => const Scaffold(),
    },
  );

  return ChangeNotifierProvider<EnergyUnitProvider>(
    create: (_) => EnergyUnitProvider(),
    child: MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: const [Locale('en')],
      onGenerateInitialRoutes: (_) => [
        routeFor(const RouteSettings(name: NavigationOptions.addMealRoute)),
        routeFor(
          RouteSettings(
            name: 'editor',
            arguments: editor.arguments(picture, editOnly: editOnly),
          ),
        ),
      ],
      onGenerateRoute: routeFor,
    ),
  );
}

class _MealDetailStub extends StatelessWidget {
  const _MealDetailStub(this.meal);

  final MealEntity meal;

  @override
  Widget build(BuildContext context) => const Scaffold();
}

MealEntity _oats(String? picture) => MealEntity(
  code: 'x1',
  name: 'Oats',
  url: null,
  mealQuantity: '100',
  mealUnit: 'gml',
  servingQuantity: 100,
  servingUnit: 'gml',
  servingSize: '',
  localImagePath: picture,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 370,
    carbohydrates100: 60,
    fat100: 7,
    proteins100: 13,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

RecipeEntity _soup(String? picture) => RecipeEntity(
  id: 'x1',
  name: 'Soup',
  description: null,
  ingredients: [
    RecipeIngredientEntity(
      snapshotMeal: _oats(null),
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
  imagePath: picture,
);

/// Takes the writes of all three editors.
class _Store {
  /// The picture path of every write that succeeded.
  final saved = <String?>[];

  bool fails = false;

  /// When set, a write waits for it.
  Completer<void>? gate;

  Future<void> write(String? picture) async {
    await gate?.future;
    if (fails) throw StateError('box is closed');
    saved.add(picture);
  }
}

class _Profiles extends Fake implements UpdateProfileUsecase {
  _Profiles(this._store);

  final _Store _store;

  @override
  Future<void> updateProfile(ProfileEntity profile) =>
      _store.write(profile.imagePath);
}

class _Recipes extends Fake implements RecipeRepository {
  _Recipes(this._store);

  final _Store _store;

  @override
  Future<void> saveRecipe(RecipeEntity recipe) =>
      _store.write(recipe.imagePath);
}

class _CustomMeals extends Fake implements CustomMealDataSource {
  _CustomMeals(this._store);

  final _Store _store;

  @override
  List<MealDBO> getAllCustomMeals() => [];

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) =>
      _store.write(mealDBO.localImagePath);
}

class _FakeIntakes extends Fake implements IntakeRepository {}

class _FakeFavourites extends Fake implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}
}

class _FakeGetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.simple.name;
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  /// Holds everything that needs the folder until it completes.
  Future<void>? gate;

  @override
  Future<String?> getApplicationDocumentsPath() async {
    await gate;
    return documentsPath;
  }
}
