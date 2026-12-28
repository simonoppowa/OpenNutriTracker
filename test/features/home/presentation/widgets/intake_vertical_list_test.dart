import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/presentation/widgets/placeholder_card.dart';
import 'package:opennutritracker/core/presentation/widgets/share_qr_dialog.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/core/utils/vertical_list_popup_menu_selections.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_meal_scanner_screen.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import '../../../../helpers/test_l10n.dart';

/// What a drag between meals did, in order (#1317 review).
final _dropLog = <String>[];

/// Holds the add of a drag open, as a slow write would.
Completer<void>? _addGate;

/// Writes like the real blocs: each under the tracked-day lock.
class _FakeMealDetailBloc extends Fake implements MealDetailBloc {
  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) async {
    final written = await withTrackedDayLockOnProfile(() async {
      await _addGate?.future;
      _dropLog.add('add');
      return true;
    });
    if (written == null) _dropLog.add('add dropped');
    return written ?? false;
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  Future<void> deleteIntakeItem(IntakeEntity intakeEntity) =>
      withTrackedDayLock(() async => _dropLog.add('delete'));

  @override
  void add(HomeEvent event) {}
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// Single-profile stub: with only one profile the "Copy to profile" menu
/// item stays hidden, so the section menu matches its pre-multi-profile
/// shape in these tests.
class _SingleProfileGetProfilesUsecase implements GetProfilesUsecase {
  static final _profile = ProfileEntity(
    id: 'p1',
    name: 'Me',
    createdAt: DateTime(2026, 1, 1),
    boxSuffix: '',
  );

  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'p1';

  @override
  ProfileEntity? getActiveProfile() => _profile;
}

class _RecipeDataSource extends Fake implements RecipeDataSource {
  final _recipes = <String, RecipeDBO>{};

  @override
  Future<void> saveRecipe(RecipeDBO recipe) async {
    _recipes[recipe.id] = recipe;
  }

  @override
  RecipeDBO? getRecipeById(String id) => _recipes[id];
}

IntakeEntity _buildIntake({
  String id = 'test-intake',
  String name = 'Test Meal',
  required double amount,
  required double kcal100,
  required double? carbs100,
  required double? fat100,
  required double? protein100,
}) {
  return IntakeEntity(
    id: id,
    unit: 'g',
    amount: amount,
    type: IntakeTypeEntity.breakfast,
    dateTime: DateTime(2026, 1, 1),
    meal: MealEntity(
      code: 'test-meal',
      name: name,
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: 'g',
      servingSize: '100 g',
      nutriments: MealNutrimentsEntity(
        energyKcal100: kcal100,
        carbohydrates100: carbs100,
        fat100: fat100,
        proteins100: protein100,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
      source: MealSourceEntity.custom,
    ),
  );
}

Widget _wrapWithMaterial(Widget child) {
  return ChangeNotifierProvider<EnergyUnitProvider>(
    create: (_) => EnergyUnitProvider(),
    child: MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(() {
    final locator = GetIt.instance;
    locator.registerSingleton<RecipeRepository>(
      RecipeRepository(_RecipeDataSource()),
    );
    locator.registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new);
    locator.registerFactory<HomeBloc>(_FakeHomeBloc.new);
    locator.registerFactory<DiaryBloc>(_FakeDiaryBloc.new);
    locator.registerFactory<CalendarDayBloc>(_FakeCalendarDayBloc.new);
    locator.registerFactory<GetProfilesUsecase>(
      _SingleProfileGetProfilesUsecase.new,
    );
  });

  tearDownAll(() {
    GetIt.instance.reset();
  });

  // 100 g intake of food with 200 kcal/100g, 20 g carbs/100g, 10 g fat/100g, 5 g protein/100g
  // → totals: 200 kcal, 20 g C, 10 g F, 5 g P
  final intakes = [
    _buildIntake(
      amount: 100,
      kcal100: 200,
      carbs100: 20,
      fat100: 10,
      protein100: 5,
    ),
  ];

  String headerWithMacros() =>
      '200 ${l10nEn.kcalLabel}\n'
      '20 ${l10nEn.carbsLabelShort}  '
      '10 ${l10nEn.fatLabelShort}  '
      '5 ${l10nEn.proteinLabelShort}';

  String headerKcalOnly() => '200 ${l10nEn.kcalLabel}';

  testWidgets('sharing one food exports only its logged portion', (
    tester,
  ) async {
    final selected = _buildIntake(
      id: 'selected',
      name: 'Selected food',
      amount: 60,
      kcal100: 200,
      carbs100: 20,
      fat100: 10,
      protein100: 5,
    );
    await tester.pumpWidget(
      _wrapWithMaterial(
        IntakeVerticalList(
          day: DateTime(2026, 1, 1),
          title: 'Breakfast',
          listIcon: Icons.bakery_dining_outlined,
          addMealType: AddMealType.breakfastType,
          intakeList: [intakes.single, selected],
          usesImperialUnits: false,
          onDeleteIntakeCallback: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('selected')),
        matching: find.byIcon(Icons.more_vert_rounded),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share food'));
    await tester.pumpAndSettle();

    final dialog = tester.widget<ShareQrDialog>(find.byType(ShareQrDialog));
    expect(dialog.title, 'Share food');
    final shared = SharedMealPayload.fromJsonString(dialog.code);
    expect(shared.totalCount, 1);
    expect(shared.items.single.name, 'Selected food');
    expect(shared.items.single.amount, 60);
    expect(shared.items.single.unit, 'g');
    expect(shared.items.single.energyKcal100, 200);
    expect(shared.items.single.carbohydrates100, 20);
    expect(shared.items.single.fat100, 10);
    expect(shared.items.single.proteins100, 5);

    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byType(PopupMenuButton<VerticalListPopupMenuSelections>),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.shareMealLabel));
    await tester.pumpAndSettle();

    final mealDialog = tester.widget<ShareQrDialog>(find.byType(ShareQrDialog));
    expect(mealDialog.title, l10nEn.shareMealLabel);
    final wholeMeal = SharedMealPayload.fromJsonString(mealDialog.code);
    expect(wholeMeal.totalCount, 2);
    expect(wholeMeal.items.map((item) => item.name), [
      'Test Meal',
      'Selected food',
    ]);
  });

  testWidgets('sharing one recipe keeps its ingredients and logged portion', (
    tester,
  ) async {
    final recipe = RecipeEntity(
      id: 'recipe',
      name: 'Homemade soup',
      description: null,
      ingredients: [
        RecipeIngredientEntity(
          snapshotMeal: intakes.single.meal,
          amount: 100,
          unit: 'g',
          convertedAmountG: 100,
        ),
      ],
      totalWeightG: 100,
      aggregatedNutrimentsPer100: intakes.single.meal.nutriments,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
      servingsCount: null,
    );
    await GetIt.instance<RecipeRepository>().saveRecipe(recipe);
    final selected = IntakeEntity(
      id: 'recipe-intake',
      unit: 'g',
      amount: 75,
      type: IntakeTypeEntity.breakfast,
      meal: recipe.toMealEntity(),
      dateTime: DateTime(2026, 1, 1),
    );
    await tester.pumpWidget(
      _wrapWithMaterial(
        IntakeVerticalList(
          day: DateTime(2026, 1, 1),
          title: 'Breakfast',
          listIcon: Icons.bakery_dining_outlined,
          addMealType: AddMealType.breakfastType,
          intakeList: [intakes.single, selected],
          usesImperialUnits: false,
          onDeleteIntakeCallback: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('recipe-intake')),
        matching: find.byIcon(Icons.more_vert_rounded),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share food'));
    await tester.pumpAndSettle();

    final dialog = tester.widget<ShareQrDialog>(find.byType(ShareQrDialog));
    final shared = SharedMealPayload.fromJsonString(dialog.code);
    expect(shared.totalCount, 1);
    expect(shared.items, isEmpty);
    expect(shared.recipes.single.amount, 75);
    expect(shared.recipes.single.unit, 'g');
    final importedRecipe = shared.recipes.single.recipe.toRecipeEntity();
    expect(importedRecipe.name, 'Homemade soup');
    expect(importedRecipe.ingredients.single.snapshotMeal.name, 'Test Meal');
    expect(importedRecipe.ingredients.single.convertedAmountG, 100);
    expect(importedRecipe.aggregatedNutrimentsPer100.energyKcal100, 200);
  });

  group('the time a food added from a section is logged with (#1218)', () {
    final builtAt = DateTime(2026, 1, 1, 8);

    /// When the widget had been built and the tap was about to happen.
    late DateTime beforeTap;

    Future<Object?> argumentsAfter(
      WidgetTester tester,
      DateTime day,
      Future<void> Function() act,
    ) async {
      Object? arguments;
      await tester.pumpWidget(
        ChangeNotifierProvider<EnergyUnitProvider>(
          // A fresh navigator each time.
          key: UniqueKey(),
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.supportedLocales,
            onGenerateRoute: (settings) {
              arguments = settings.arguments;
              return MaterialPageRoute<void>(builder: (_) => const SizedBox());
            },
            home: Scaffold(
              body: IntakeVerticalList(
                day: day,
                title: 'Lunch',
                listIcon: Icons.lunch_dining_outlined,
                addMealType: AddMealType.lunchType,
                intakeList: const [],
                usesImperialUnits: false,
                onDeleteIntakeCallback: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      beforeTap = DateTime.now();
      await act();
      await tester.pumpAndSettle();
      return arguments;
    }

    Future<void> import(WidgetTester tester) async {
      await tester.tap(
        find.byType(PopupMenuButton<VerticalListPopupMenuSelections>),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.importMealLabel));
    }

    testWidgets('is the moment of the tap, not when Home was last built', (
      tester,
    ) async {
      final add = await argumentsAfter(
        tester,
        builtAt,
        () => tester.tap(find.byType(PlaceholderCard)),
      );
      expect((add! as AddMealScreenArguments).day.isBefore(beforeTap), isFalse);

      final scan = await argumentsAfter(tester, builtAt, () => import(tester));
      expect(
        (scan! as ImportMealScannerArguments).day.isBefore(beforeTap),
        isFalse,
      );
    });

    testWidgets('stays a day without a time in the Diary', (tester) async {
      for (final day in [DateTime.utc(2025, 12, 30), DateTime(2025, 12, 30)]) {
        final add = await argumentsAfter(
          tester,
          day,
          () => tester.tap(find.byType(PlaceholderCard)),
        );
        expect((add! as AddMealScreenArguments).day, day);

        final scan = await argumentsAfter(tester, day, () => import(tester));
        expect((scan! as ImportMealScannerArguments).day, day);
      }
    });
  });

  testWidgets('passes macro sort to rows and drag feedback', (tester) async {
    await tester.pumpWidget(_wrapWithMaterial(IntakeVerticalList(
      day: DateTime(2026, 1, 1),
      title: 'Breakfast',
      listIcon: Icons.bakery_dining_outlined,
      addMealType: AddMealType.breakfastType,
      intakeList: intakes,
      usesImperialUnits: false,
      showMealMacros: false,
      sortType: DiarySortType.protein,
      onDeleteIntakeCallback: (_, _) {},
    )));
    await tester.pump();
    final card = find.byType(IntakeCard);
    expect(find.text('5.0 g protein'), findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(card));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(find.text('5.0 g protein'), findsOneWidget);
    expect(tester.widget<IntakeCard>(find.byType(IntakeCard)).sortType,
        DiarySortType.protein);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shows kcal + macro breakdown when showMealMacros is true',
    (WidgetTester tester) async {
      await tester.pumpWidget(_wrapWithMaterial(IntakeVerticalList(
        day: DateTime(2026, 1, 1),
        title: 'Breakfast',
        listIcon: Icons.bakery_dining_outlined,
        addMealType: AddMealType.breakfastType,
        intakeList: intakes,
        usesImperialUnits: false,
        showMealMacros: true,
        onDeleteIntakeCallback: (_, _) {},
      )));
      await tester.pump();

      expect(find.text(headerWithMacros()), findsOneWidget);
    },
  );

  testWidgets(
    'shows only kcal when showMealMacros is false',
    (WidgetTester tester) async {
      await tester.pumpWidget(_wrapWithMaterial(IntakeVerticalList(
        day: DateTime(2026, 1, 1),
        title: 'Breakfast',
        listIcon: Icons.bakery_dining_outlined,
        addMealType: AddMealType.breakfastType,
        intakeList: intakes,
        usesImperialUnits: false,
        showMealMacros: false,
        onDeleteIntakeCallback: (_, _) {},
      )));
      await tester.pump();

      expect(find.text(headerWithMacros()), findsNothing);
    },
  );

  testWidgets(
    'defaults to showing macro breakdown when showMealMacros is omitted',
    (WidgetTester tester) async {
      await tester.pumpWidget(_wrapWithMaterial(IntakeVerticalList(
        day: DateTime(2026, 1, 1),
        title: 'Breakfast',
        listIcon: Icons.bakery_dining_outlined,
        addMealType: AddMealType.breakfastType,
        intakeList: intakes,
        usesImperialUnits: false,
        onDeleteIntakeCallback: (_, _) {},
      )));
      await tester.pump();

      expect(find.text(headerWithMacros()), findsOneWidget);
    },
  );

  testWidgets(
    'shows no header text when intake list is empty',
    (WidgetTester tester) async {
      await tester.pumpWidget(_wrapWithMaterial(IntakeVerticalList(
        day: DateTime(2026, 1, 1),
        title: 'Breakfast',
        listIcon: Icons.bakery_dining_outlined,
        addMealType: AddMealType.breakfastType,
        intakeList: const [],
        usesImperialUnits: false,
        showMealMacros: true,
        onDeleteIntakeCallback: (_, _) {},
      )));
      await tester.pump();

      expect(find.text(headerWithMacros()), findsNothing);
      expect(find.text(headerKcalOnly()), findsNothing);
    },
  );

  // Regression: the QR-share/import options were dropped from the popup
  // menu when the macros toggle PR landed on a stale base. Lock in the
  // expected items so it can't happen again silently.
  testWidgets(
    'popup menu shows Copy/Delete/Share/Import for non-empty section',
    (WidgetTester tester) async {
      await tester.pumpWidget(_wrapWithMaterial(IntakeVerticalList(
        day: DateTime(2026, 1, 1),
        title: 'Breakfast',
        listIcon: Icons.bakery_dining_outlined,
        addMealType: AddMealType.breakfastType,
        intakeList: intakes,
        usesImperialUnits: false,
        showMealMacros: true,
        onCopyIntakeCallback: (_, _, _) {},
        onDeleteIntakeCallback: (_, _) {},
      )));
      await tester.pump();

      await tester.tap(find.byType(PopupMenuButton<VerticalListPopupMenuSelections>));
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.dialogCopyLabel), findsOneWidget);
      expect(find.text(l10nEn.deleteAllLabel), findsOneWidget);
      expect(find.text(l10nEn.shareMealLabel), findsOneWidget);
      expect(find.text(l10nEn.importMealLabel), findsOneWidget);
      expect(find.text(l10nEn.pasteCodeLabel), findsOneWidget);
    },
  );

  testWidgets(
    'popup menu shows only Import when section is empty',
    (WidgetTester tester) async {
      await tester.pumpWidget(_wrapWithMaterial(IntakeVerticalList(
        day: DateTime(2026, 1, 1),
        title: 'Breakfast',
        listIcon: Icons.bakery_dining_outlined,
        addMealType: AddMealType.breakfastType,
        intakeList: const [],
        usesImperialUnits: false,
        showMealMacros: true,
        onDeleteIntakeCallback: (_, _) {},
      )));
      await tester.pump();

      await tester.tap(find.byType(PopupMenuButton<VerticalListPopupMenuSelections>));
      await tester.pumpAndSettle();

      // Empty section: no Copy/Delete/Share — nothing to act on. Import is
      // always available so the user can scan a QR to populate the section.
      expect(find.text(l10nEn.dialogCopyLabel), findsNothing);
      expect(find.text(l10nEn.deleteAllLabel), findsNothing);
      expect(find.text(l10nEn.shareMealLabel), findsNothing);
      expect(find.text(l10nEn.importMealLabel), findsOneWidget);
      expect(find.text(l10nEn.pasteCodeLabel), findsOneWidget);
    },
  );

  // #1315: with a meal target the header read "837 / 2439 kcal" in kJ mode,
  // because the unit was baked into the string while both numbers were kJ.
  Widget targetHeader({required bool usesKilojoules}) {
    return ChangeNotifierProvider<EnergyUnitProvider>(
      create: (_) => EnergyUnitProvider(usesKilojoules: usesKilojoules),
      child: MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: IntakeVerticalList(
            day: DateTime(2026, 1, 1),
            title: 'Breakfast',
            listIcon: Icons.bakery_dining_outlined,
            addMealType: AddMealType.breakfastType,
            intakeList: intakes,
            usesImperialUnits: false,
            showMealMacros: false,
            mealKcalTarget: 583,
            onDeleteIntakeCallback: (_, _) {},
          ),
        ),
      ),
    );
  }

  testWidgets('meal target header shows kcal in kcal mode', (tester) async {
    await tester.pumpWidget(targetHeader(usesKilojoules: false));
    await tester.pump();

    expect(find.text('200 / 583 ${l10nEn.kcalLabel}'), findsOneWidget);
  });

  testWidgets('meal target header shows kJ in kJ mode (#1315)', (
    tester,
  ) async {
    await tester.pumpWidget(targetHeader(usesKilojoules: true));
    await tester.pump();

    // 200 kcal * 4.184 = 836.8 -> 837; 583 kcal * 4.184 = 2439.3 -> 2439
    expect(find.text('837 / 2439 ${l10nEn.kjLabel}'), findsOneWidget);
    expect(find.textContaining(l10nEn.kcalLabel), findsNothing);
  });

  testWidgets('a screen reader reads the target header in kJ in kJ mode', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(targetHeader(usesKilojoules: true));
    await tester.pump();

    expect(
      find.bySemanticsLabel('837 / 2439 ${l10nEn.kjLabel}'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  // Regression: at a phone-width header the title used to be starved of space
  // by a Spacer competing with the kcal summary for flex, so "Breakfast"
  // wrapped onto a second line ("Breakfas" / "t"). The title now takes an
  // Expanded and shrinks to fit, so it must stay on exactly one line.
  testWidgets(
    'meal title stays on a single line beside the kcal summary',
    (WidgetTester tester) async {
      await tester.pumpWidget(_wrapWithMaterial(
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 360,
            child: IntakeVerticalList(
              day: DateTime(2026, 1, 1),
              title: 'Breakfast',
              listIcon: Icons.bakery_dining_outlined,
              addMealType: AddMealType.breakfastType,
              intakeList: intakes,
              usesImperialUnits: false,
              showMealMacros: false,
              mealKcalTarget: 583,
              onDeleteIntakeCallback: (_, _) {},
            ),
          ),
        ),
      ));
      await tester.pump();

      // No RenderFlex overflow from the header competing for width.
      expect(tester.takeException(), isNull);

      final titleFinder = find.text('Breakfast');
      expect(titleFinder, findsOneWidget);
      // A single line of titleLarge (21px) renders around one line-height tall;
      // the old wrapped layout produced two lines (~double). Anything under
      // this threshold can only be a single line.
      final paragraph = tester.renderObject<RenderParagraph>(titleFinder);
      expect(paragraph.size.height, lessThan(35));
    },
  );

  // #1642: the per-meal targets can be turned off, which reaches the header
  // as a target of 0, and each meal's macros stay readable.
  Widget section({
    required double? target,
    required List<IntakeEntity> intakeList,
    bool usesKilojoules = false,
    bool diary = false,
    double textScale = 1,
    Locale locale = const Locale('en'),
    String Function(S s)? title,
  }) => ChangeNotifierProvider<EnergyUnitProvider>(
    create: (_) => EnergyUnitProvider(usesKilojoules: usesKilojoules),
    child: MaterialApp(
      theme: buildAppTheme(AppPalette.light),
      locale: locale,
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Builder(
            builder: (context) => IntakeVerticalList(
              day: DateTime(2026, 1, 1),
              title: (title ?? (s) => s.breakfastLabel)(S.of(context)),
              listIcon: Icons.bakery_dining_outlined,
              addMealType: AddMealType.breakfastType,
              intakeList: intakeList,
              usesImperialUnits: false,
              mealKcalTarget: target,
              sortType: diary ? DiarySortType.timeAdded : null,
              onSortTypeChanged: diary ? (_) {} : null,
              onDeleteIntakeCallback: (_, _) {},
            ),
          ),
        ),
      ),
    ),
  );

  String macros(int carbs, int fat, int protein) =>
      '$carbs ${l10nEn.carbsLabelShort}  '
      '$fat ${l10nEn.fatLabelShort}  '
      '$protein ${l10nEn.proteinLabelShort}';

  group('per-meal targets off (#1642)', () {
    for (final (usesKilojoules, on, off) in [
      (false, '200 / 583 ', '200 ${l10nEn.kcalLabel}'),
      (true, '837 / 2439 ', '837 ${l10nEn.kjLabel}'),
    ]) {
      final unit = usesKilojoules ? 'kJ' : 'kcal';

      testWidgets('on: the header reads consumed / target in $unit', (
        tester,
      ) async {
        await tester.pumpWidget(
          section(
            target: 583,
            intakeList: intakes,
            usesKilojoules: usesKilojoules,
          ),
        );
        await tester.pump();

        expect(find.textContaining(on), findsOneWidget);
        expect(find.textContaining(macros(20, 10, 5)), findsOneWidget);
      });

      testWidgets('off: the header reads only what was eaten in $unit, with '
          'the macros', (tester) async {
        await tester.pumpWidget(
          section(
            target: 0,
            intakeList: intakes,
            usesKilojoules: usesKilojoules,
          ),
        );
        await tester.pump();

        expect(find.text('$off\n${macros(20, 10, 5)}'), findsOneWidget);
        expect(find.textContaining(' / '), findsNothing);
      });
    }

    testWidgets('an empty meal reads 0 / target when on, and nothing when '
        'off', (tester) async {
      await tester.pumpWidget(section(target: 583, intakeList: const []));
      await tester.pump();
      expect(find.textContaining('0 / 583'), findsOneWidget);

      await tester.pumpWidget(section(target: 0, intakeList: const []));
      await tester.pump();
      expect(find.textContaining(' / '), findsNothing);
      expect(find.textContaining(l10nEn.kcalLabel), findsNothing);
      expect(find.text(l10nEn.breakfastLabel), findsOneWidget);
    });

    testWidgets('a meal with only 0 kcal foods still reads 0 when off', (
      tester,
    ) async {
      await tester.pumpWidget(
        section(
          target: 0,
          intakeList: [
            _buildIntake(
              id: 'water',
              amount: 100,
              kcal100: 0,
              carbs100: 0,
              fat100: 0,
              protein100: 0,
            ),
          ],
        ),
      );
      await tester.pump();

      // Only the header: the food's own card reads "0 kcal" as well.
      final header = find
          .ancestor(
            of: find.text(l10nEn.breakfastLabel),
            matching: find.byType(Row),
          )
          .first;
      expect(
        find.descendant(
          of: header,
          matching: find.text('0 ${l10nEn.kcalLabel}'),
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('a food without macros adds nothing to the meal totals', (
    tester,
  ) async {
    await tester.pumpWidget(
      section(
        target: 0,
        intakeList: [
          intakes.single,
          _buildIntake(
            id: 'no-macros',
            amount: 100,
            kcal100: 50,
            carbs100: null,
            fat100: null,
            protein100: null,
          ),
          _buildIntake(
            id: 'carbs-only',
            amount: 100,
            kcal100: 40,
            carbs100: 10,
            fat100: null,
            protein100: null,
          ),
        ],
      ),
    );
    await tester.pump();

    expect(
      find.text('290 ${l10nEn.kcalLabel}\n${macros(30, 10, 5)}'),
      findsOneWidget,
    );
  });

  // In the app's own font: the test font is far wider than Nunito.
  group('the header shows every macro (#1642)', () {
    setUpAll(() async {
      final bytes = File('fonts/Nunito.ttf').readAsBytesSync();
      final loader = FontLoader('Nunito')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    });

    final large = [
      _buildIntake(
        amount: 100,
        kcal100: 1234,
        carbs100: 120,
        fat100: 45,
        protein100: 60,
      ),
    ];

    for (final (locale, scale, target) in [
      // The Diary's sort button narrows the header, so this one was cut off
      // at the default font size already.
      (const Locale('en'), 1.0, 2000.0),
      (const Locale('en'), 1.0, 0.0),
      (const Locale('de'), 2.0, 2000.0),
      (const Locale('de'), 2.0, 0.0),
    ]) {
      testWidgets('in ${locale.languageCode} at ${scale}x on a 360 dp phone, '
          'target $target', (tester) async {
        tester.view.physicalSize = const Size(360, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final s = lookupS(locale);

        for (final title in [
          (S s) => s.breakfastLabel,
          (S s) => s.lunchLabel,
          (S s) => s.dinnerLabel,
        ]) {
          await tester.pumpWidget(
            section(
              target: target,
              intakeList: large,
              diary: true,
              textScale: scale,
              locale: locale,
              title: title,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);

          final summary = tester.renderObject<RenderParagraph>(
            // The text itself, inside its semantics label.
            find.descendant(
              of: find.textContaining('120 ${s.carbsLabelShort}'),
              matching: find.byType(RichText),
            ),
          );
          expect(summary.didExceedMaxLines, isFalse);
          // The last macro has to be painted inside the text's own box.
          final text = summary.text.toPlainText();
          final protein = '60 ${s.proteinLabelShort}';
          expect(text, endsWith(protein));
          final boxes = summary.getBoxesForSelection(
            TextSelection(
              baseOffset: text.length - protein.length,
              extentOffset: text.length,
            ),
          );
          expect(boxes, isNotEmpty);
          expect(boxes.last.bottom, lessThanOrEqualTo(summary.size.height + 1));

          // One line: two would be taller than twice the font size.
          final heading = tester.renderObject<RenderParagraph>(
            find.text(title(s)),
          );
          expect(heading.size.height, lessThan(21 * scale * 2));
        }
      });
    }
  });

  testWidgets('a profile switch queued during a drag between meals waits '
      'for the delete', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrapWithMaterial(
        IntakeVerticalList(
          day: DateTime(2026, 1, 1),
          title: 'Lunch',
          listIcon: Icons.lunch_dining_outlined,
          addMealType: AddMealType.lunchType,
          intakeList: const [],
          usesImperialUnits: false,
          onDeleteIntakeCallback: (_, _) {},
        ),
      ),
    );
    _dropLog.clear();
    _addGate = Completer<void>();
    addTearDown(() => _addGate = null);

    final target = tester.widget<DragTarget<IntakeEntity>>(
      find.byType(DragTarget<IntakeEntity>),
    );
    target.onAcceptWithDetails!(
      DragTargetDetails(data: intakes.single, offset: Offset.zero),
    );
    await tester.pump();
    // The switch takes the lock from the box swap on.
    final switched = withProfileSwitchLock(
      () async => _dropLog.add('switch'),
    );
    _addGate!.complete();
    await tester.pump();
    await switched;
    await tester.pump();

    expect(_dropLog, ['add', 'delete', 'switch']);
  });

  // The add inside the move cannot be dropped on its own, which would leave
  // the delete to lose the entry: the move holds the lock a switch needs.
  testWidgets('a drag between meals that a profile switch overtakes neither '
      'adds nor deletes', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrapWithMaterial(
        IntakeVerticalList(
          day: DateTime(2026, 1, 1),
          title: 'Lunch',
          listIcon: Icons.lunch_dining_outlined,
          addMealType: AddMealType.lunchType,
          intakeList: const [],
          usesImperialUnits: false,
          onDeleteIntakeCallback: (_, _) {},
        ),
      ),
    );
    _dropLog.clear();
    final target = tester.widget<DragTarget<IntakeEntity>>(
      find.byType(DragTarget<IntakeEntity>),
    );
    void drop() => target.onAcceptWithDetails!(
      DragTargetDetails(data: intakes.single, offset: Offset.zero),
    );

    final otherWrite = Completer<void>();
    final writing = withTrackedDayLock(() => otherWrite.future);
    final release = Completer<void>();
    final switched = withProfileSwitchLock(() => release.future);
    drop(); // Before the switch starts.
    otherWrite.complete();
    await writing;
    await tester.pump();
    drop(); // While it runs.
    release.complete();
    await switched;
    await tester.pumpAndSettle();

    expect(_dropLog, isEmpty);
  });

  testWidgets('the section title is a heading and its menu names the section', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrapWithMaterial(
        IntakeVerticalList(
          day: DateTime(2026, 1, 1),
          title: 'Breakfast',
          listIcon: Icons.bakery_dining_outlined,
          addMealType: AddMealType.breakfastType,
          intakeList: intakes,
          usesImperialUnits: false,
          onDeleteIntakeCallback: (_, _) {},
        ),
      ),
    );
    await tester.pump();

    expect(
      tester.getSemantics(find.text('Breakfast')),
      isSemantics(isHeader: true),
    );
    expect(
      find.byTooltip(l10nEn.sectionOptionsLabel('Breakfast')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the header summary is read in words', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrapWithMaterial(
        IntakeVerticalList(
          day: DateTime(2026, 1, 1),
          title: 'Breakfast',
          listIcon: Icons.bakery_dining_outlined,
          addMealType: AddMealType.breakfastType,
          intakeList: intakes,
          usesImperialUnits: false,
          onDeleteIntakeCallback: (_, _) {},
        ),
      ),
    );
    await tester.pump();

    expect(
      find.bySemanticsLabel(
        '200 ${l10nEn.kcalLabel}, '
        '20 ${l10nEn.gramUnit} ${l10nEn.carbsLabel}, '
        '10 ${l10nEn.gramUnit} ${l10nEn.fatLabel}, '
        '5 ${l10nEn.gramUnit} ${l10nEn.proteinLabel}',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('at twice the font size the header summary wraps, uncut', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _wrapWithMaterial(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            textScaler: TextScaler.linear(2),
          ),
          child: IntakeVerticalList(
            day: DateTime(2026, 1, 1),
            title: 'Breakfast',
            listIcon: Icons.bakery_dining_outlined,
            addMealType: AddMealType.breakfastType,
            intakeList: intakes,
            usesImperialUnits: false,
            onDeleteIntakeCallback: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pump();

    final summary = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(headerWithMacros()),
        matching: find.byType(RichText),
      ),
    );
    expect(summary.didExceedMaxLines, isFalse);
  });
}
