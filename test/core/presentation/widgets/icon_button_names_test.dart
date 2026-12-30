import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/activity_item_card.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/profile/presentation/weight_history_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_overview.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipes_page.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/custom_meals_tab.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../helpers/fake_reload_blocs.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import '../../../helpers/fake_prepared_food_bloc.dart';

class _Profiles extends Fake
    implements GetProfilesUsecase, DeleteProfileUsecase {
  _Profiles(List<String> names)
    : profiles = [
        for (final name in names)
          ProfileEntity(
            id: name,
            name: name,
            createdAt: DateTime(2026),
            boxSuffix: name,
          ),
      ];

  final List<ProfileEntity> profiles;

  @override
  List<ProfileEntity> getProfiles() => List.of(profiles);

  @override
  String get activeProfileId => profiles.first.id;

  @override
  ProfileEntity? getActiveProfile() => profiles.first;

  @override
  Future<void> deleteProfile(ProfileEntity profile) async =>
      profiles.remove(profile);
}

class _WeightLog extends Fake
    implements
        GetWeightLogUsecase,
        AddWeightLogUsecase,
        DeleteWeightLogUsecase {
  final entries = [
    WeightLogEntity(date: DateTime(2026, 10, 2), weightKg: 72),
    WeightLogEntity(date: DateTime(2026, 10), weightKg: 73),
  ];

  @override
  Future<List<WeightLogEntity>> getAllEntries() async => List.of(entries);

  @override
  Future<void> deleteEntry(WeightLogEntity entry) async =>
      entries.remove(entry);
}

class _Config extends Fake implements ConfigRepository, GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _CustomMeals extends Cubit<CustomMealsState> implements CustomMealsBloc {
  _CustomMeals(List<String?> names)
    : super(
        CustomMealsLoadedState(
          meals: [
            for (final name in names)
              MealEntity(
                code: name,
                name: name,
                url: null,
                mealQuantity: null,
                mealUnit: 'g',
                servingQuantity: null,
                servingUnit: 'g',
                servingSize: null,
                nutriments: MealNutrimentsEntity.empty(),
                source: MealSourceEntity.custom,
              ),
          ],
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Recipes extends Fake implements RecipesBloc {
  @override
  RecipesState get state => RecipesLoaded([
    RecipeEntity(
      id: 'soup',
      name: 'Soup',
      description: null,
      ingredients: const [],
      totalWeightG: 100,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      servingsCount: null,
    ),
  ]);

  @override
  Stream<RecipesState> get stream => const Stream.empty();

  @override
  void add(RecipesEvent event) {}
}

/// Buttons that show only an icon say what they do, and on which entry of a
/// list, so a screen reader does not read each of them as just "button".
void main() {
  tearDown(() async => locator.reset());

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    String language = 'en',
  }) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          locale: Locale(language),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: child,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The button a screen reader calls [name].
  SemanticsFinder named(String name) => find.semantics.byPredicate((node) {
    final data = node.getSemanticsData();
    return (data.label == name || data.tooltip == name) &&
        data.hasAction(SemanticsAction.tap);
  }, describeMatch: (_) => 'button named "$name"');

  Future<void> activate(WidgetTester tester, String name) async {
    tester.semantics.tap(named(name));
    await tester.pumpAndSettle();
  }

  Future<void> expectAllNamed(WidgetTester tester) =>
      expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

  group('Manage profiles', () {
    Future<_Profiles> open(
      WidgetTester tester, {
      List<String> names = const ['Ann', 'Ben'],
      String language = 'en',
    }) async {
      final profiles = _Profiles(names);
      locator
        ..registerSingleton<GetProfilesUsecase>(profiles)
        ..registerSingleton<DeleteProfileUsecase>(profiles);
      await pump(tester, const ManageProfilesScreen(), language: language);
      return profiles;
    }

    testWidgets('Edit and Delete say whose profile they are for', (
      tester,
    ) async {
      await open(tester);

      for (final name in ['Ann', 'Ben']) {
        expect(named('Edit profile: $name'), findsOne);
        expect(named('DELETE: $name'), findsOne);
      }
      await expectAllNamed(tester);
    });

    testWidgets('the question names the profile that OK deletes', (
      tester,
    ) async {
      final profiles = await open(tester);

      await activate(tester, 'DELETE: Ben');
      final question = find.byType(AlertDialog);
      expect(
        find.descendant(of: question, matching: find.textContaining('Ben')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: question, matching: find.textContaining('Ann')),
        findsNothing,
      );
      await activate(tester, 'CANCEL');
      expect(profiles.profiles.length, 2);

      await activate(tester, 'DELETE: Ben');
      await activate(tester, 'DELETE');
      expect(profiles.profiles.single.name, 'Ann');
      expect(named('Edit profile: Ann'), findsOne);
      expect(named('DELETE: Ann'), findsNothing);
    });

    testWidgets('the question is readable at 320 px with large German text '
        'and a long name', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final profiles = await open(
        tester,
        names: ['Ann', 'Maximiliane Hohenstein-Oberwinter'],
        language: 'de',
      );
      final name = profiles.profiles.last.name;

      await activate(tester, 'LÖSCHEN: $name');
      expect(tester.takeException(), isNull);
      // Scrolled to its end, the text is not cut off above the buttons.
      final text = find.textContaining('rückgängig');
      final scrollable = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(text).bottom,
        lessThanOrEqualTo(tester.getRect(find.text('ABBRECHEN')).top),
      );
      await activate(tester, 'LÖSCHEN');
      expect(profiles.profiles.single.name, 'Ann');
    });
  });

  testWidgets('deleting a weight entry says which one', (tester) async {
    ReloadRecorder().register();
    final log = _WeightLog();
    await pump(
      tester,
      WeightHistoryScreen(
        getUsecase: log,
        addUsecase: log,
        deleteUsecase: log,
        configRepository: _Config(),
      ),
    );
    await expectAllNamed(tester);

    await activate(tester, 'DELETE: 73 kg, Oct 1, 2026');
    expect(log.entries.single.weightKg, 72);
  });

  testWidgets('deleting a custom food says which one', (tester) async {
    final bloc = _CustomMeals(['Oats', 'Rice', null]);
    addTearDown(bloc.close);
    await pump(
      tester,
      Scaffold(
        body: BlocProvider<CustomMealsBloc>.value(
          value: bloc,
          child: const CustomMealsTab(usesImperialUnits: false),
        ),
      ),
    );

    expect(named('DELETE: Oats'), findsOne);
    expect(named('DELETE'), findsOne, reason: 'a food without a name');
    await activate(tester, 'DELETE: Rice');
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('clearing the recipe search has a name', (tester) async {
    locator
      ..registerSingleton<RecipesBloc>(_Recipes())
      ..registerSingleton<CustomMealsBloc>(_CustomMeals([]))
      ..registerSingleton<GetConfigUsecase>(_Config())
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc());
    await pump(tester, const RecipesPage());

    await tester.enterText(find.byType(TextField), 'bread');
    await tester.pumpAndSettle();
    expect(find.text('Soup'), findsNothing);
    await expectAllNamed(tester);
    await activate(tester, 'Clear text');
    expect(find.text('Soup'), findsOneWidget);
  });

  testWidgets('the plus of an activity says which one it adds', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: ActivityItemCard(
          physicalActivityEntity: PhysicalActivityFixtures.moderateBicycling,
          day: DateTime(2026, 10, 2),
        ),
      ),
    );
    expect(named('Add bicycling'), findsOne);
    await expectAllNamed(tester);
  });

  testWidgets('both buttons beside the BMI have a name', (tester) async {
    await pump(
      tester,
      const Scaffold(
        body: BMIOverview(
          bmiValue: 22,
          nutritionalStatus: UserNutritionalStatus.normalWeight,
        ),
      ),
    );
    expect(named('BMI formula and WHO category'), findsOne);
    expect(named('View sources'), findsOne);
    await expectAllNamed(tester);
  });
}
