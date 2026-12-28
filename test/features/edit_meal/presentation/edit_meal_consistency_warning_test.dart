import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// What Save says in the Advanced form when the typed energy and macros do
/// not fit together (#1750).
void main() {
  final getIt = GetIt.instance;
  late _RecordingCustomMealDataSource dataSource;

  setUp(() {
    dataSource = _RecordingCustomMealDataSource();
    getIt.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(),
        dataSource,
        _AdvancedFormConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      ),
    );
  });

  tearDown(() async {
    await getIt.reset();
  });

  /// Types a food into the Advanced form, per 100 g/ml unless [per] says
  /// otherwise, and presses Save.
  Future<void> saveFood(
    WidgetTester tester, {
    required String energy,
    required String carbs,
    required String fat,
    required String protein,
    String? per,
    bool usesKj = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(usesKilojoules: usesKj),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('custom meals')),
            ),
            MaterialPageRoute<void>(
              settings: RouteSettings(
                arguments: EditMealScreenArguments(
                  DateTime(2026, 12, 9),
                  MealEntity.empty(),
                  IntakeTypeEntity.breakfast,
                  false,
                  editOnly: true,
                ),
              ),
              builder: (_) => const EditMealScreen(),
            ),
          ],
          // Without a route factory MaterialApp builds no Navigator at all.
          onGenerateRoute: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final energyUnit = usesKj ? l10nEn.kjLabel : l10nEn.kcalLabel;
    // First: a new base quantity rescales the values below it.
    if (per != null) {
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          '${l10nEn.baseQuantityLabel} (${l10nEn.gramMilliliterUnit})',
        ),
        per,
      );
    }
    for (final (label, text) in [
      (l10nEn.mealNameLabel, 'Granola'),
      ('${l10nEn.mealEnergyLabel} ($energyUnit)', energy),
      (l10nEn.mealCarbsLabel, carbs),
      (l10nEn.mealFatLabel, fat),
      (l10nEn.mealProteinLabel, protein),
    ]) {
      await tester.enterText(find.widgetWithText(TextFormField, label), text);
    }
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
  }

  final warning = find.text(l10nEn.inconsistentNutritionWarningTitle);

  testWidgets('saves without a warning when the gap is normal for a label', (
    tester,
  ) async {
    // The macros add up to 225 kcal, 11 % more than declared.
    await saveFood(tester, energy: '200', carbs: '40', fat: '5', protein: '5');

    expect(warning, findsNothing);
    expect(dataSource.saves.single.nutriments.energyKcal100, 200);
  });

  testWidgets('names the entered and the calculated energy', (tester) async {
    await saveFood(tester, energy: '20', carbs: '40', fat: '5', protein: '5.2');

    expect(warning, findsOneWidget);
    expect(find.textContaining('You entered 20 kcal.'), findsOneWidget);
    expect(find.textContaining('about 226 kcal.'), findsOneWidget);

    await tester.tap(find.text(l10nEn.inconsistentNutritionWarningEdit));
    await tester.pumpAndSettle();
    expect(dataSource.saves, isEmpty);

    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.inconsistentNutritionWarningSaveAnyway));
    await tester.pumpAndSettle();
    expect(dataSource.saves.single.nutriments.energyKcal100, 20);
  });

  testWidgets('names both values in kJ when the field is in kJ', (
    tester,
  ) async {
    await saveFood(
      tester,
      energy: '94.5',
      carbs: '40',
      fat: '5',
      protein: '5',
      usesKj: true,
    );

    expect(find.textContaining('You entered 94.5 kJ.'), findsOneWidget);
    // 225 kcal.
    expect(find.textContaining('about 941 kJ.'), findsOneWidget);
  });

  testWidgets('saves a diet drink of 1 kcal and no macros', (tester) async {
    await saveFood(tester, energy: '1', carbs: '0', fat: '0', protein: '0');

    expect(warning, findsNothing);
    expect(dataSource.saves.single.nutriments.energyKcal100, 1);
  });

  // 5 kcal are rounding per 100 g, not per 1 g: this food is stored as
  // 400 kcal with 100 g of fat per 100 g.
  testWidgets('warns about a gap of 5 kcal in 1 g', (tester) async {
    await saveFood(
      tester,
      per: '1',
      energy: '4',
      carbs: '0',
      fat: '1',
      protein: '0',
    );

    expect(warning, findsOneWidget);
    expect(find.textContaining('You entered 4 kcal.'), findsOneWidget);
    expect(find.textContaining('about 9 kcal.'), findsOneWidget);
    expect(dataSource.saves, isEmpty);
  });

  testWidgets('allows a gap of 5 kcal in more than 100 g', (tester) async {
    await saveFood(
      tester,
      per: '250',
      energy: '5',
      carbs: '0',
      fat: '0',
      protein: '0',
    );

    expect(warning, findsNothing);
    expect(dataSource.saves, hasLength(1));
  });

  testWidgets('warns when the energy is 0 but the macros are not', (
    tester,
  ) async {
    await saveFood(tester, energy: '0', carbs: '40', fat: '5', protein: '5');

    expect(find.textContaining('You entered 0 kcal.'), findsOneWidget);
    expect(find.textContaining('about 225 kcal.'), findsOneWidget);
  });

  testWidgets('names the macro field that exceeds the base quantity', (
    tester,
  ) async {
    await saveFood(tester, energy: '400', carbs: '120', fat: '0', protein: '0');

    expect(
      find.text('Carbohydrates cannot exceed base quantity (100g/ml)'),
      findsOneWidget,
    );
    expect(dataSource.saves, isEmpty);
  });

  testWidgets('rejects macros that exceed the base quantity together', (
    tester,
  ) async {
    await saveFood(
      tester,
      energy: '500',
      carbs: '60',
      fat: '40',
      protein: '12.5',
    );

    expect(
      find.text('Total macros (112.5g) exceed base quantity (100g)'),
      findsOneWidget,
    );
    expect(dataSource.saves, isEmpty);
  });

  testWidgets('rejects an energy no food can have, whatever the unit', (
    tester,
  ) async {
    await saveFood(
      tester,
      energy: '4000',
      carbs: '0',
      fat: '100',
      protein: '0',
      usesKj: true,
    );

    expect(
      find.text('Energy value seems too high for 100g/ml'),
      findsOneWidget,
    );
    expect(dataSource.saves, isEmpty);
  });
}

class _RecordingCustomMealDataSource implements CustomMealDataSource {
  final saves = <MealDBO>[];

  @override
  List<MealDBO> getAllCustomMeals() => const [];

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) async {
    saves.add(mealDBO);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeIntakeRepository implements IntakeRepository {
  @override
  Future<int> moveCustomMealInEveryProfile({
    required String fromMealKey,
    required MealDBO toMeal,
  }) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _AdvancedFormConfigRepository implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.advanced.name;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeFavouriteMealRepository implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
