import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/split_recipe_intake_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_vertial_list.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_activity_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/presentation/widgets/logged_food_nutrients_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/split_recipe_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/describe_activity_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/described_activity_card.dart';
import 'package:opennutritracker/features/add_activity/util/activity_matcher.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/log_tray_widgets.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_macros_line.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/home/presentation/widgets/shared_meal_import_dialogs.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_overview_page_body.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_list_item.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/recipe_list_item.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/recipe_nutrition_summary.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../helpers/shown_text.dart';
import '../../helpers/test_l10n.dart';

/// #1312, the places outside the four main screens.

/// 777 kcal, 88 g carbs, 44 g fat, 11 g protein per 100 g.
final _nutriments = MealNutrimentsEntity(
  energyKcal100: 777,
  carbohydrates100: 88,
  fat100: 44,
  proteins100: 11,
  sugars100: null,
  saturatedFat100: null,
  fiber100: null,
);

final _food = MealEntity(
  code: 'food',
  name: 'Granola',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: _nutriments,
  source: MealSourceEntity.custom,
);

final _ingredient = RecipeIngredientEntity(
  snapshotMeal: _food,
  amount: 100,
  unit: 'g',
  convertedAmountG: 100,
);

final _recipe = RecipeEntity(
  id: 'r',
  name: 'Bowl',
  description: null,
  ingredients: [_ingredient],
  totalWeightG: 100,
  aggregatedNutrimentsPer100: _nutriments,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  servingsCount: 1,
);

LogTray _tray() => LogTray()
  ..add(LogTrayItem(meal: _food, unit: 'g', amount: 100, amountLabel: '100 g'));

IntakeCard _intakeCard(DiarySortType sort) => IntakeCard(
  key: const Key('card'),
  intake: IntakeEntity(
    id: 'i',
    unit: 'g',
    amount: 100,
    type: IntakeTypeEntity.lunch,
    meal: _food,
    dateTime: DateTime(2026),
  ),
  firstListElement: true,
  usesImperialUnits: false,
  sortType: sort,
);

UserActivityEntity _activity(PhysicalActivityEntity type) =>
    UserActivityEntity('a', 30, 321, DateTime(2026), type);

class _GetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

void main() {
  // Read by the nutrients of a logged food.
  setUp(() => locator.registerSingleton<GetConfigUsecase>(_GetConfig()));
  tearDown(locator.reset);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    bool? shown,
    bool usesKilojoules = false,
    EnergyUnit? energyUnit,
    ShownNutrients? nutrients,
  }) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A second pump in one test would keep the first one's providers.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      appShowingEnergyAndMacros(
        Scaffold(body: SingleChildScrollView(child: child)),
        shown: shown,
        usesKilojoules: usesKilojoules,
        energyUnit: energyUnit,
        nutrients: nutrients,
      ),
    );
    await tester.pumpAndSettle();
  }

  final user = UserEntity(
    birthday: DateTime(1990, 6, 15),
    heightCM: 180,
    weightKG: 80,
    gender: UserGenderEntity.male,
    goal: UserWeightGoalEntity.loseWeight,
    pal: UserPALEntity.lowActive,
  );

  final surfaces = <String, Widget Function()>{
    'the log tray': () {
      final tray = _tray();
      return Column(
        children: [
          LogTrayList(tray: tray),
          LogTrayLogButton(tray: tray, onPressed: () {}),
        ],
      );
    },
    'the shared-meal preview': () => SharedMealPreviewDialog(
      mealType: 'Lunch',
      items: [SharedMealPreviewItem(meal: _food, amount: 100, unit: 'g')],
    ),
    'a shared meal with an unknown food': () => SharedMealPreviewDialog(
      mealType: 'Lunch',
      items: [
        SharedMealPreviewItem(meal: _food, amount: 100, unit: 'g'),
        const SharedMealPreviewItem(
          meal: null,
          amount: 100,
          unit: 'g',
          barcode: 'missing',
        ),
      ],
    ),
    'a recipe row': () => RecipeListItem(recipe: _recipe, onTap: () {}),
    'an ingredient row': () => IngredientListItem(ingredient: _ingredient),
    'the recipe summary': () => RecipeNutritionSummary(
      nutrimentsPer100: _nutriments,
      totalWeightG: 100,
    ),
    'the onboarding overview': () => OnboardingOverviewPageBody(
      setButtonActive: (_) {},
      calorieGoalDayString: '1111',
      carbsGoalString: '333',
      fatGoalString: '66',
      proteinGoalString: '99',
      breakdown: KcalGoalBreakdownEntity.compute(
        user: user,
        totalKcalActivities: 0,
      ),
    ),
    'the amount dialog of a logged food': () => EditDialog(
      intakeEntity: _intakeCard(DiarySortType.timeAdded).intake,
      usesImperialUnits: false,
    ),
    'the activities of a day': () => ActivityVerticalList(
      day: DateTime(2026),
      title: 'Activity',
      userActivityList: [
        _activity(PhysicalActivityFixtures.moderateBicycling),
      ],
      onItemLongPressedCallback: (_, _) {},
    ),
    'the question before a recipe is split': () => SplitRecipeDialog(
      split: RecipeSplit(
        original: _intakeCard(DiarySortType.timeAdded).intake,
        entries: const [],
        keepsNutrition: false,
      ),
    ),
    'a described activity': () => DescribedActivityCard(
      row: DescribedActivityRow(
        id: 'row',
        source: 'cycling 30 min',
        activity: PhysicalActivityFixtures.moderateBicycling,
        match: ActivityMatchKind.exact,
        minutesText: '30',
      ),
      burnedKcal: 321,
      enabled: true,
      onChooseActivity: () {},
      onMinutesChanged: (_) {},
      onRemove: () {},
    ),
    'a search result': () => MealMacrosLine(meal: _food),
    'the nutrients of a logged food': () => SizedBox(
      height: 2000,
      child: LoggedFoodNutrientsSheet(
        intake: _intakeCard(DiarySortType.timeAdded).intake,
        usesImperialUnits: false,
      ),
    ),
    for (final sort in DiarySortType.values)
      'a food row sorted by ${sort.name}': () => _intakeCard(sort),
  };

  surfaces.forEach((name, build) {
    for (final kilojoules in [false, true]) {
      final unit = kilojoules ? 'kJ' : 'kcal';

      testWidgets('$name in $unit follows the setting', (tester) async {
        await pump(tester, build(), shown: null, usesKilojoules: kilojoules);
        final before = shownStrings(tester);
        expectEnergyOrMacros(tester);

        await pump(tester, build(), shown: true, usesKilojoules: kilojoules);
        expect(shownStrings(tester), before);

        await pump(tester, build(), shown: false, usesKilojoules: kilojoules);
        expectNoEnergyOrMacros(tester);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('a choice for each nutrient', () {
    final traces = {
      ShownNutrients.energyKey: RegExp(
        r'(?<![\d.,])(777|1111|1,111|321|903|1292|1,292|373)(?!\d)|'
        r'\b(kcal|kJ|Wh|calories?)\b',
        caseSensitive: false,
      ),
      ShownNutrients.carbsKey: RegExp(
        r'(?<!\d)(88|333)(?!\d)|\bcarb|\bC\b',
        caseSensitive: false,
      ),
      ShownNutrients.fatKey: RegExp(
        r'(?<!\d)(44|66)(?!\d)|(?<!saturated )\bfat\b|\bF\b',
        caseSensitive: false,
      ),
      ShownNutrients.proteinKey: RegExp(
        r'(?<!\d)(11|99)(?!\d)|\bprotein|\bP\b',
        caseSensitive: false,
      ),
    };
    Set<String> said(WidgetTester tester) => {
      for (final MapEntry(:key, :value) in traces.entries)
        if (shownStrings(tester).any(value.hasMatch)) key,
    };

    surfaces.forEach((name, build) {
      for (final unit in EnergyUnit.values) {
        testWidgets('$name in ${unit.name} leaves out what is hidden and '
            'nothing else', (tester) async {
          await pump(
            tester,
            build(),
            energyUnit: unit,
            nutrients: const ShownNutrients(),
          );
          final all = said(tester);
          expect(all, isNotEmpty);

          for (final hidden in ShownNutrients.macroKeys) {
            await pump(
              tester,
              build(),
              energyUnit: unit,
              nutrients: const ShownNutrients().withKey(hidden, shown: false),
            );
            expect(said(tester), all.difference({hidden}), reason: hidden);
            expect(tester.takeException(), isNull);
          }

          await pump(
            tester,
            build(),
            energyUnit: unit,
            nutrients: ShownNutrients.read(
              const [],
              showEnergyAndMacros: true,
            ),
          );
          expect(said(tester), isEmpty);
          expect(tester.takeException(), isNull);
        });
      }
    });
  });

  group('the calendar', () {
    Future<Color?> marker(WidgetTester tester, {required bool shown}) async {
      final day = DateTime(2026, 8, 20);
      await pump(
        tester,
        DiaryTableCalendar(
          trackedDaysMap: {
            // Far over the goal, which the rating colour marks.
            '2026-08-20': TrackedDayEntity(
              day: day,
              calorieGoal: 1111,
              caloriesTracked: 9999,
            ),
          },
          daysWithEntries: const {'2026-08-20'},
          onDateSelected: (_, _) {},
          calendarDurationDays: const Duration(days: 365),
          currentDate: DateTime(2026, 8, 21),
          selectedDate: DateTime(2026, 8, 21),
          focusedDate: DateTime(2026, 8, 21),
        ),
        shown: shown,
      );
      final dot = tester.widget<Container>(
        find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.constraints ==
                  const BoxConstraints.tightFor(width: 5, height: 5),
        ),
      );
      return (dot.decoration! as BoxDecoration).color;
    }

    testWidgets('marks a logged day in one neutral colour when off', (
      tester,
    ) async {
      expect(
        await marker(tester, shown: true),
        isNot(AppPalette.light.textMuted),
      );
      expect(await marker(tester, shown: false), AppPalette.light.textMuted);
    });
  });

  group('changing a logged activity', () {
    /// Opens the dialog and returns a reader for what it was closed with;
    /// -1 while it is still open.
    Future<double? Function()> openDialog(
      WidgetTester tester,
      PhysicalActivityEntity type, {
      required bool shown,
    }) async {
      double? result = -1;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<double>(
              context: context,
              builder: (_) =>
                  EditActivityDialog(activityEntity: _activity(type)),
            ),
            child: const Text('open'),
          ),
        ),
        shown: shown,
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('a Custom one starts empty when off, and OK changes nothing', (
      tester,
    ) async {
      final result = await openDialog(
        tester,
        PhysicalActivityEntity.custom,
        shown: false,
      );
      expect(find.text('321'), findsNothing);

      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect(result(), isNull);
      expect(find.byType(EditActivityDialog), findsNothing);
    });

    testWidgets('a Custom one still takes a new value when off', (
      tester,
    ) async {
      final result = await openDialog(
        tester,
        PhysicalActivityEntity.custom,
        shown: false,
      );
      // Zero is no value, on or off: the dialog stays.
      await tester.enterText(find.byType(TextFormField), '0');
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect(find.byType(EditActivityDialog), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '210');
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect(result(), 210);
    });

    testWidgets('a Custom one keeps its value on screen when on', (
      tester,
    ) async {
      await openDialog(tester, PhysicalActivityEntity.custom, shown: true);
      expect(find.text('321'), findsOneWidget);
    });

    testWidgets('a ride keeps its minutes on screen when off', (tester) async {
      await openDialog(
        tester,
        PhysicalActivityFixtures.moderateBicycling,
        shown: false,
      );
      expect(find.text('30'), findsOneWidget);
    });
  });
}
