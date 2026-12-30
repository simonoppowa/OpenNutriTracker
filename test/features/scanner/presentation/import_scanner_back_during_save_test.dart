import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_activity_payload.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_activity_scanner_screen.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/import_recipe_scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_reload_blocs.dart';
import '../../../helpers/test_l10n.dart';

/// Back while a scanned recipe or activity is being stored leaves the import
/// screen, which stays mounted while it slides out. The import then has to
/// leave the screen below it alone.
void main() {
  late _SlowStore store;

  setUp(() {
    store = _SlowStore();
    ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton<RecipesBloc>(_FakeRecipesBloc())
      ..registerSingleton<SaveRecipeUseCase>(_SlowSaveRecipe(store))
      ..registerSingleton<ActivityDetailBloc>(_SlowActivityBloc(store))
      ..registerSingleton<GetUserUsecase>(_FakeGetUser())
      ..registerSingleton<GetPhysicalActivityUsecase>(_FakeGetActivities());
  });

  tearDown(() async => locator.reset());

  final imports = <String, _Import>{
    'recipe': _Import(
      screen: const ImportRecipeScannerScreen(),
      code: SharedRecipePayload.fromRecipe(
        RecipeEntity(
          id: 'r',
          name: 'Chicken curry',
          description: null,
          ingredients: const [],
          totalWeightG: 800,
          aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          servingsCount: 4,
        ),
      ).toJsonString(),
      importLabel: l10nEn.importRecipeLabel,
      successLabel: l10nEn.importRecipeSuccessLabel,
      uncaught: [isA<StateError>()],
    ),
    'activity': _Import(
      screen: const ImportActivityScannerScreen(),
      code: SharedActivityPayload(
        version: 1,
        items: [
          SharedActivityItem(
            code: PhysicalActivityFixtures.vigorousRunning.code,
            duration: 30,
          ),
        ],
      ).toJsonString(),
      importLabel: l10nEn.importActivityLabel,
      successLabel: l10nEn.importActivitySuccessLabel,
      uncaught: isEmpty,
    ),
  };

  for (final MapEntry(key: name, value: import) in imports.entries) {
    group('$name import', () {
      late List<Object> errors;

      /// Opens the import screen over two others, pastes the code and
      /// confirms, up to the point where the store is being written.
      Future<void> startImport(WidgetTester tester) async {
        errors = [];
        final navigatorKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigatorKey,
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: const Scaffold(body: Text('main screen')),
          ),
        );
        for (final screen in [
          const Scaffold(body: Text('screen below')),
          import.screen,
        ]) {
          unawaited(
            navigatorKey.currentState!.push(
              MaterialPageRoute<void>(builder: (_) => screen),
            ),
          );
          await tester.pumpAndSettle();
        }

        // The recipe screen does not catch a failed write; it goes to the
        // zone the tap ran in, which in the app is the crash reporter's.
        await runZonedGuarded(
          () => tester.tap(find.byTooltip(l10nEn.pasteCodeLabel)),
          (e, _) => errors.add(e),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), import.code);
        await tester.tap(find.widgetWithText(TextButton, import.importLabel));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10nEn.dialogOKLabel));
        await tester.pumpAndSettle();
        expect(store.writes, 1);
      }

      Future<void> goBack(WidgetTester tester) async {
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        // Still sliding out, so still mounted.
        expect(find.byWidget(import.screen), findsOneWidget);
      }

      testWidgets('Back during the save closes only the import screen', (
        tester,
      ) async {
        await startImport(tester);
        await goBack(tester);
        store.finish();
        await tester.pumpAndSettle();

        expect(find.text('screen below'), findsOneWidget);
        // It was stored, so the message is true and still appears.
        expect(find.text(import.successLabel), findsOneWidget);
        expect(find.byWidget(import.screen), findsNothing);
        expect(errors, isEmpty);
      });

      testWidgets('nor does a save that ends after the screen is gone', (
        tester,
      ) async {
        await startImport(tester);
        await goBack(tester);
        await tester.pumpAndSettle();
        store.finish();
        await tester.pumpAndSettle();

        expect(find.text('screen below'), findsOneWidget);
        expect(errors, isEmpty);
      });

      testWidgets('Back and then a failed save closes only it too', (
        tester,
      ) async {
        await startImport(tester);
        await goBack(tester);
        store.fail();
        await tester.pumpAndSettle();

        expect(errors, import.uncaught);
        expect(find.text(import.successLabel), findsNothing);
        expect(find.text('screen below'), findsOneWidget);
        expect(find.byWidget(import.screen), findsNothing);
      });

      testWidgets('without Back it closes itself and says so', (tester) async {
        await startImport(tester);
        store.finish();
        await tester.pumpAndSettle();

        expect(find.text('screen below'), findsOneWidget);
        expect(find.text(import.successLabel), findsOneWidget);
        expect(find.byWidget(import.screen), findsNothing);
        expect(errors, isEmpty);
      });

      testWidgets('a failed save keeps the import screen open', (tester) async {
        await startImport(tester);
        store.fail();
        await tester.pumpAndSettle();

        expect(errors, import.uncaught);
        expect(find.text(import.successLabel), findsNothing);
        expect(find.byWidget(import.screen), findsOneWidget);
      });
    });
  }
}

class _Import {
  final Widget screen;
  final String code;
  final String importLabel;
  final String successLabel;

  /// What a failed write leaves uncaught.
  final Object uncaught;

  const _Import({
    required this.screen,
    required this.code,
    required this.importLabel,
    required this.successLabel,
    required this.uncaught,
  });
}

/// Every write waits until the test ends it.
class _SlowStore {
  int writes = 0;
  late Completer<void> _write;

  Future<void> write() {
    writes++;
    // Made here, not in a field: one made in setUp would belong to the zone
    // outside the test's fake clock and never complete inside it.
    _write = Completer<void>();
    return _write.future;
  }

  void finish() => _write.complete();

  void fail() => _write.completeError(StateError('box is closed'));
}

class _SlowSaveRecipe extends Fake implements SaveRecipeUseCase {
  final _SlowStore _store;

  _SlowSaveRecipe(this._store);

  @override
  Future<RecipeEntity> save(
    RecipeEntity recipe, {
    bool totalWeightOverridden = false,
  }) async {
    await _store.write();
    return recipe;
  }
}

class _SlowActivityBloc extends Fake implements ActivityDetailBloc {
  final _SlowStore _store;

  _SlowActivityBloc(this._store);

  @override
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day, {
    double? sourceReportedKcal,
  }) async {
    await _store.write();
    return true;
  }
}

class _FakeRecipesBloc extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _FakeGetActivities extends Fake implements GetPhysicalActivityUsecase {
  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async =>
      const [PhysicalActivityFixtures.vigorousRunning];
}
