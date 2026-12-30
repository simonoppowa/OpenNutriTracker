import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

const _slug = 'recipe_images/r1.webp';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

class _FakeRecipeRepository implements RecipeRepository {
  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

Future<List<int>> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint()..color = const Color(0xFFCC3300));
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  late Directory documents;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('ont_user_image_');
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
    imageCache.clear();
  });

  tearDown(() async {
    if (await documents.exists()) await documents.delete(recursive: true);
  });

  Future<void> writePhoto(int width, int height) async {
    final file = File('${documents.path}/$_slug')..createSync(recursive: true);
    file.writeAsBytesSync(await _png(width, height));
  }

  /// Pumps until [read] gives [expected]. File reads and decodes take real
  /// time, which varies too much for a fixed wait.
  Future<void> expectSoon(
    WidgetTester tester,
    Object? Function() read,
    Object? expected, {
    String? reason,
  }) async {
    final waited = Stopwatch()..start();
    while (read() != expected && waited.elapsed < const Duration(seconds: 20)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
    }
    expect(read(), expected, reason: reason);
  }

  const row = UserImage(
    storedPath: _slug,
    width: 56,
    height: 56,
    thumbnail: true,
    fallback: Icon(Icons.restaurant_rounded),
  );
  const page = UserImage(
    storedPath: _slug,
    width: 250,
    height: 250,
    fallback: Icon(Icons.restaurant_rounded),
  );

  /// The width of the decoded picture on show, or null for the placeholder.
  int? shownWidth(WidgetTester tester) {
    final raw = find.byType(RawImage).evaluate();
    return raw.isEmpty ? null : (raw.single.widget as RawImage).image?.width;
  }

  testWidgets('a list row decodes a small copy, a page the whole photo', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await writePhoto(1360, 1024);
      await tester.pumpWidget(const MaterialApp(home: Center(child: row)));
      await expectSoon(tester, () => shownWidth(tester), 400);

      await tester.pumpWidget(const MaterialApp(home: Center(child: page)));
      await expectSoon(tester, () => shownWidth(tester), 1360);
    });
  });

  for (final (name, image) in [('row', row), ('page', page)]) {
    testWidgets('a $name follows a photo replaced, removed and added again', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await writePhoto(20, 20);
        await tester.pumpWidget(MaterialApp(home: Center(child: image)));
        await expectSoon(tester, () => shownWidth(tester), 20);

        await writePhoto(30, 30);
        await UserImage.photoChanged(_slug);
        await expectSoon(
          tester,
          () => shownWidth(tester),
          30,
          reason: 'replaced under one path',
        );

        File('${documents.path}/$_slug').deleteSync();
        await UserImage.photoChanged(_slug);
        await expectSoon(tester, () => shownWidth(tester), null);
        expect(find.byIcon(Icons.restaurant_rounded), findsOneWidget);

        await writePhoto(40, 40);
        await UserImage.photoChanged(_slug);
        await expectSoon(
          tester,
          () => shownWidth(tester),
          40,
          reason: 'added again',
        );
      });
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the recipe builder tells photos on show about a saved change', (
    tester,
  ) async {
    final compute = ComputeRecipeNutritionUseCase();
    GetIt.instance.registerFactory<RecipeBuilderBloc>(
      () => RecipeBuilderBloc(
        compute,
        SaveRecipeUseCase(_FakeRecipeRepository(), compute),
      ),
    );
    addTearDown(GetIt.instance.reset);
    final recipe = RecipeEntity(
      id: 'r1',
      name: 'Soup',
      description: null,
      ingredients: [
        RecipeIngredientEntity(
          snapshotMeal: MealEntity.empty(),
          amount: 800,
          unit: 'g',
          convertedAmountG: 800,
        ),
      ],
      totalWeightG: 800,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
      servingsCount: 4,
      imagePath: _slug,
    );

    await tester.runAsync(() async {
      await writePhoto(20, 20);
      final picked = File('${documents.path}/picked.png');
      picked.writeAsBytesSync(await _png(30, 30));
      const picker = MethodChannel('plugins.flutter.io/image_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(picker, (_) async => picked.path);
      addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

      final navigator = GlobalKey<NavigatorState>();
      // A diary card stays alive under the builder, so both are on screen.
      await tester.pumpWidget(
        ChangeNotifierProvider<EnergyUnitProvider>(
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.supportedLocales,
            navigatorKey: navigator,
            home: const SizedBox(),
            builder: (_, child) => Column(
              children: [
                const SizedBox(key: ValueKey('card'), child: row),
                Expanded(child: child!),
              ],
            ),
          ),
        ),
      );
      final card = find.byKey(const ValueKey('card'));
      int? cardWidth() {
        final raw = find.descendant(of: card, matching: find.byType(RawImage));
        return raw.evaluate().isEmpty
            ? null
            : tester.widget<RawImage>(raw).image?.width;
      }

      await expectSoon(tester, cardWidth, 20);

      final builder = find.byType(RecipeBuilderScreen);
      Future<UserImagePickerTile> openBuilder() async {
        unawaited(
          navigator.currentState!.push(
            MaterialPageRoute<void>(
              settings: RouteSettings(
                arguments: RecipeBuilderArguments(existing: recipe),
              ),
              builder: (_) => const RecipeBuilderScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return tester.widget(find.byType(UserImagePickerTile));
      }

      Future<void> save() async {
        await tester.tap(find.text(l10nEn.recipeSaveLabel));
        final waited = Stopwatch()..start();
        while (builder.evaluate().isNotEmpty &&
            waited.elapsed < const Duration(seconds: 20)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(builder, findsNothing);
      }

      await (await openBuilder()).onPickFromGallery();
      await tester.pumpAndSettle();
      expect(cardWidth(), 20, reason: 'not saved yet');
      await save();
      await expectSoon(tester, cardWidth, 30);

      await (await openBuilder()).onRemove();
      await tester.pumpAndSettle();
      expect(cardWidth(), 30, reason: 'not saved yet');
      await save();
      await expectSoon(tester, cardWidth, null);
      expect(File('${documents.path}/$_slug').existsSync(), isFalse);
    });
  });
}
