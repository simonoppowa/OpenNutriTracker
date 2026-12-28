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
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// The salt field of the custom food form (#846): a view in grams of the
/// sodium field, which stays the only value saved.
void main() {
  final getIt = GetIt.instance;
  late _RecordingCustomMealDataSource dataSource;

  setUp(() {
    dataSource = _RecordingCustomMealDataSource();
    getIt.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(),
        dataSource,
        _FakeConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      ),
    );
  });

  tearDown(() async {
    await getIt.reset();
  });

  Future<void> pumpEditor(
    WidgetTester tester, {
    double? sodium100,
    double serving = 100,
  }) async {
    final meal = MealEntity(
      code: 'uuid-soup',
      name: 'Soup',
      url: null,
      mealQuantity: '200',
      mealUnit: 'g',
      servingQuantity: serving,
      servingUnit: 'g',
      servingSize: '',
      nutriments: MealNutrimentsEntity(
        energyKcal100: 77,
        carbohydrates100: 10,
        fat100: 1,
        proteins100: 7,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
        sodium100: sodium100,
      ),
      source: MealSourceEntity.custom,
    );
    dataSource.library.add(MealDBO.fromMealEntity(meal));
    // Tall enough for the form's ListView to build every field.
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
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
                  DateTime(2026, 12, 24),
                  meal,
                  IntakeTypeEntity.breakfast,
                  false,
                  editOnly: true,
                ),
              ),
              builder: (_) => const EditMealScreen(),
            ),
          ],
          onGenerateRoute: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final saltField = find.widgetWithText(TextFormField, l10nEn.saltLabel);
  final sodiumField = find.widgetWithText(TextFormField, l10nEn.sodiumLabel);

  String textOf(WidgetTester tester, Finder field) =>
      tester.widget<TextFormField>(field).controller!.text;

  Future<double?> saveAndReadSodium(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    expect(dataSource.saves, hasLength(1));
    return dataSource.saves.single.nutriments.sodium100;
  }

  testWidgets('salt typed from a label saves the sodium it stands for', (
    tester,
  ) async {
    await pumpEditor(tester);

    await tester.enterText(saltField, '1.23');

    expect(textOf(tester, sodiumField), '492');
    expect(await saveAndReadSodium(tester), 492);
  });

  testWidgets('a decimal comma is accepted', (tester) async {
    await pumpEditor(tester);

    await tester.enterText(saltField, '0,5');

    expect(textOf(tester, saltField), '0.5');
    expect(textOf(tester, sodiumField), '200');
  });

  testWidgets('sodium typed shows as salt', (tester) async {
    await pumpEditor(tester);

    await tester.enterText(sodiumField, '481.3');

    expect(textOf(tester, saltField), '1.203');
    expect(await saveAndReadSodium(tester), 481.3);
  });

  testWidgets('a food with only sodium shows salt and saves unchanged', (
    tester,
  ) async {
    // Scaled from another base quantity, so neither text can hold it rounded.
    const stored = 481.23456789;
    await pumpEditor(tester, sodium100: stored);

    expect(textOf(tester, saltField), '1.203');
    expect(await saveAndReadSodium(tester), stored);
  });

  testWidgets('a food without sodium shows no salt and saves none', (
    tester,
  ) async {
    await pumpEditor(tester);

    expect(textOf(tester, saltField), isEmpty);
    expect(await saveAndReadSodium(tester), isNull);
  });

  testWidgets('zero sodium is zero salt, not blank', (tester) async {
    await pumpEditor(tester, sodium100: 0);

    expect(textOf(tester, saltField), '0');
    expect(await saveAndReadSodium(tester), 0);
  });

  testWidgets('typing salt never rewrites the text being typed', (
    tester,
  ) async {
    await pumpEditor(tester, sodium100: 480);
    final sodiumSeen = <String>[];

    for (final typed in ['', '.', '0.', '0.0', '0.05', '0.050']) {
      await tester.enterText(saltField, typed);
      await tester.pump();
      expect(textOf(tester, saltField), typed);
      sodiumSeen.add(textOf(tester, sodiumField));
    }

    // A lone "." is not an amount yet and leaves sodium as it was.
    expect(sodiumSeen, ['', '', '0', '0', '20', '20']);
  });

  testWidgets('typing sodium never rewrites the text being typed', (
    tester,
  ) async {
    await pumpEditor(tester, sodium100: 480);
    final saltSeen = <String>[];

    for (final typed in ['4', '40', '40.', '40.0', '400', '']) {
      await tester.enterText(sodiumField, typed);
      await tester.pump();
      expect(textOf(tester, sodiumField), typed);
      saltSeen.add(textOf(tester, saltField));
    }

    expect(saltSeen, ['0.01', '0.1', '0.1', '0.1', '1', '']);
  });

  testWidgets('salt changed and typed back restores the exact sodium', (
    tester,
  ) async {
    const stored = 481.23456789;
    await pumpEditor(tester, sodium100: stored);

    await tester.enterText(saltField, '1.20');
    expect(textOf(tester, sodiumField), '480');
    await tester.enterText(saltField, '1.203');

    expect(await saveAndReadSodium(tester), stored);
  });

  testWidgets('a zero typed over a trace of sodium is saved as zero', (
    tester,
  ) async {
    await pumpEditor(tester, sodium100: 0.15);
    expect(textOf(tester, saltField), '0');

    await tester.enterText(saltField, '');
    await tester.enterText(saltField, '0');

    expect(await saveAndReadSodium(tester), 0);
  });

  testWidgets('a trace of sodium that is not touched is kept', (tester) async {
    await pumpEditor(tester, sodium100: 0.15);

    expect(await saveAndReadSodium(tester), 0.15);
  });

  testWidgets('an amount too long for plain digits keeps its size', (
    tester,
  ) async {
    await pumpEditor(tester);

    // 2.5e27 g: Dart writes a double from 1e21 on with an exponent.
    await tester.enterText(saltField, '25${'0' * 26}');

    expect(double.parse(textOf(tester, sodiumField)), closeTo(1e30, 1e15));
  });

  testWidgets('salt that is not an amount leaves sodium alone', (tester) async {
    await pumpEditor(tester, sodium100: 480);

    for (final typed in ['abc', '-1', '1.2.3', 'Infinity', 'NaN']) {
      await tester.enterText(saltField, typed);
      expect(textOf(tester, sodiumField), '480.0', reason: typed);
    }

    expect(await saveAndReadSodium(tester), 480);
  });

  testWidgets('sodium that is not an amount leaves salt alone', (tester) async {
    await pumpEditor(tester, sodium100: 480);

    for (final typed in ['abc', '-1', '.']) {
      await tester.enterText(sodiumField, typed);
      expect(textOf(tester, saltField), '1.2', reason: typed);
    }
  });

  testWidgets('salt for the whole pack is stored per 100 g', (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.textContaining(l10nEn.mealNutrientsTotalLabel).first);
    await tester.pumpAndSettle();
    // The pack weighs 200 g.
    await tester.enterText(saltField, '2.4');

    expect(await saveAndReadSodium(tester), 480);
  });

  group('one serving instead of 100 g (#1751)', () {
    final weightField = find.descendant(
      of: find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.identifier == 'edit-meal-serving-weight',
      ),
      matching: find.byType(TextFormField),
    );

    Future<void> switchTo(WidgetTester tester, String view) async {
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
    }

    testWidgets('salt typed per 100 g follows a new serving weight', (
      tester,
    ) async {
      await pumpEditor(tester);
      await tester.enterText(saltField, '1.23');

      // The 492 mg are now what one serving of 250 g holds.
      await switchTo(tester, l10nEn.customMealFormSimple);
      expect(saltField, findsNothing);
      await tester.enterText(weightField, '250');
      await switchTo(tester, l10nEn.customMealFormAdvanced);

      expect(textOf(tester, sodiumField), '196.8');
      expect(textOf(tester, saltField), '0.492');
      expect(await saveAndReadSodium(tester), closeTo(196.8, 1e-9));
    });

    testWidgets('salt typed for a serving without a weight is stored for '
        'that serving', (tester) async {
      await pumpEditor(tester, serving: 50);
      await switchTo(tester, l10nEn.customMealFormSimple);
      await tester.enterText(weightField, '');
      await switchTo(tester, l10nEn.customMealFormAdvanced);
      await tester.enterText(saltField, '2.4');
      await switchTo(tester, l10nEn.customMealFormSimple);

      expect(await saveAndReadSodium(tester), 960);
      expect(
        MealEntity.fromMealDBO(dataSource.saves.single).isCountedInServings,
        isTrue,
      );
    });

    testWidgets('switching and back keeps the salt and the exact sodium', (
      tester,
    ) async {
      const stored = 481.23456789;
      await pumpEditor(tester, sodium100: stored, serving: 30);

      await switchTo(tester, l10nEn.customMealFormSimple);
      await switchTo(tester, l10nEn.customMealFormAdvanced);
      expect(textOf(tester, saltField), '1.203');
      await tester.enterText(saltField, '1');
      await tester.enterText(saltField, '1.203');

      expect(await saveAndReadSodium(tester), closeTo(stored, 1e-8));
    });
  });
}

class _RecordingCustomMealDataSource implements CustomMealDataSource {
  final saves = <MealDBO>[];
  final library = <MealDBO>[];

  @override
  List<MealDBO> getAllCustomMeals() => library;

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

class _FakeConfigRepository implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.advanced.name;

  @override
  Future<void> setCustomMealFormMode(String mode) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

/// #1307 moves a favourite along with the edit; nothing is starred here.
class _FakeFavouriteMealRepository implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
