import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

// #1624: a total that lacks a food's value must not read as a complete one.

class _Config extends Fake implements GetConfigUsecase {
  final Map<String, bool> visibility;

  _Config(this.visibility);

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    false,
    false,
    false,
    AppThemeEntity.system,
    nutrientPanelVisibility: visibility,
  );
}

class _User extends Fake implements GetUserUsecase {
  final UserGenderEntity gender;

  _User(this.gender);

  @override
  Future<UserEntity> getUserData() async => UserEntity(
    birthday: DateTime(1990),
    heightCM: 170,
    weightKG: 70,
    gender: gender,
    goal: UserWeightGoalEntity.maintainWeight,
    pal: UserPALEntity.sedentary,
  );
}

/// 100 g of a food with only the given values.
IntakeEntity _food({
  double? fiber,
  double? sodium,
  double? thiamin,
  double? copper,
  double? selenium,
  double? folateTotal,
}) => IntakeEntity(
  id: 'i',
  unit: 'g',
  amount: 100,
  type: IntakeTypeEntity.lunch,
  dateTime: DateTime(2026, 12, 30, 12),
  meal: MealEntity(
    code: 'c',
    name: 'Food',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    source: MealSourceEntity.off,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 100,
      carbohydrates100: 10,
      fat100: 1,
      proteins100: 1,
      sugars100: null,
      saturatedFat100: null,
      fiber100: fiber,
      sodium100: sodium,
      thiamin100: thiamin,
      copper100: copper,
      selenium100: selenium,
      folateTotal100: folateTotal,
    ),
  ),
);

const _newRows = {
  NutrientPanelKeys.thiamin,
  NutrientPanelKeys.riboflavin,
  NutrientPanelKeys.pantothenicAcid,
  NutrientPanelKeys.vitaminE,
  NutrientPanelKeys.copper,
  NutrientPanelKeys.manganese,
  NutrientPanelKeys.selenium,
};

void main() {
  tearDown(() async => locator.reset());

  Future<void> open(
    WidgetTester tester,
    List<IntakeEntity> intakes, {
    Map<String, bool> visibility = const {},
    UserGenderEntity? gender,
    TrackedDayEntity? trackedDay,
    double textScale = 1,
  }) async {
    locator.registerSingleton<GetConfigUsecase>(_Config(visibility));
    if (gender != null) {
      locator.registerSingleton<GetUserUsecase>(_User(gender));
    }
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          child: Scaffold(
            body: SingleChildScrollView(
              child: DailyNutrientPanel(
                intakes: intakes,
                selectedDay: DateTime(2026, 12, 30),
                trackedDay: trackedDay,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.diaryNutrientPanelTitle));
    await tester.pumpAndSettle();
  }

  final note = find.text(l10nEn.nutrientPanelIncompleteNote);

  testWidgets('every food has a value: a plain total, no note', (tester) async {
    await open(
      tester,
      [_food(copper: 0.3), _food(copper: 0.4)],
      visibility: {
        for (final key in NutrientPanelKeys.all)
          key: key == NutrientPanelKeys.copper,
      },
    );

    expect(find.text('0.7 / 0.9mg'), findsOneWidget);
    expect(note, findsNothing);
  });

  testWidgets('a food without a value: marked, with the note', (tester) async {
    await open(tester, [_food(copper: 0.3, fiber: 12), _food(fiber: 3)]);

    expect(find.text('≥ 0.3 / 0.9mg'), findsOneWidget);
    expect(find.text('15 / 30g'), findsOneWidget);
    expect(note, findsOneWidget);
  });

  testWidgets('no food has a value: a dash, not 0', (tester) async {
    await open(tester, [_food(fiber: 12)]);

    expect(find.text('— / 0.9mg'), findsOneWidget);
    expect(find.text('— / 55µg'), findsOneWidget);
    expect(find.textContaining('0.0 / '), findsNothing);
    expect(note, findsOneWidget);
  });

  testWidgets('a known 0 stays 0', (tester) async {
    await open(tester, [_food(sodium: 0)]);

    expect(find.text('0.0 / 2300mg'), findsOneWidget);
  });

  testWidgets('nothing logged: 0, as before', (tester) async {
    await open(tester, []);

    expect(find.text('0.0 / 0.9mg'), findsOneWidget);
    expect(note, findsNothing);
  });

  testWidgets('the week average is marked too', (tester) async {
    await open(tester, [_food(selenium: 70), _food()]);
    await tester.tap(find.text(l10nEn.nutrientPanelWeekLabel));
    await tester.pumpAndSettle();

    expect(find.text('≥ 10 / 55µg'), findsOneWidget);
  });

  testWidgets('references follow the profile', (tester) async {
    for (final (gender, thiamin, manganese) in [
      (UserGenderEntity.male, '1.2', '2.3'),
      (UserGenderEntity.female, '1.1', '1.8'),
    ]) {
      await open(tester, [_food(thiamin: 0.5)], gender: gender);
      expect(find.text('0.5 / ${thiamin}mg'), findsOneWidget);
      expect(find.text('— / ${manganese}mg'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await locator.reset();
    }
  });

  testWidgets('goals the user set still apply, and are marked', (tester) async {
    await open(
      tester,
      [_food(fiber: 12, copper: 0.3), _food()],
      trackedDay: TrackedDayEntity(
        day: DateTime(2026, 12, 30),
        calorieGoal: 2000,
        caloriesTracked: 200,
        fibreGoal: 44,
      ),
    );

    expect(find.text('≥ 12 / 44g'), findsOneWidget);
    expect(find.text('≥ 0.3 / 0.9mg'), findsOneWidget);
  });

  testWidgets('total folate and vitamin K have no row', (tester) async {
    await open(tester, [_food(folateTotal: 200)]);

    expect(find.text(l10nEn.folateTotalLabel), findsNothing);
    expect(find.text(l10nEn.vitaminKLabel), findsNothing);
  });

  testWidgets('each new row can be hidden, and shows by default', (
    tester,
  ) async {
    final labels = {
      NutrientPanelKeys.thiamin: l10nEn.thiaminLabel,
      NutrientPanelKeys.riboflavin: l10nEn.riboflavinLabel,
      NutrientPanelKeys.pantothenicAcid: l10nEn.pantothenicAcidLabel,
      NutrientPanelKeys.vitaminE: l10nEn.vitaminELabel,
      NutrientPanelKeys.copper: l10nEn.copperLabel,
      NutrientPanelKeys.manganese: l10nEn.manganeseLabel,
      NutrientPanelKeys.selenium: l10nEn.seleniumLabel,
    };
    expect(labels.keys.toSet(), _newRows);

    // A map saved by an older version knows none of the new keys.
    await open(
      tester,
      [_food(copper: 1)],
      visibility: {NutrientPanelKeys.iron: false},
    );
    for (final label in labels.values) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text(l10nEn.ironLabel), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await locator.reset();

    for (final hidden in _newRows) {
      await open(tester, [_food(copper: 1)], visibility: {hidden: false});
      for (final MapEntry(:key, :value) in labels.entries) {
        expect(
          find.text(value),
          key == hidden ? findsNothing : findsOneWidget,
          reason: '$key with $hidden hidden',
        );
      }
      await tester.pumpWidget(const SizedBox());
      await locator.reset();
    }
  });

  testWidgets('the note goes with the last marked row', (tester) async {
    await open(
      tester,
      [_food(fiber: 12)],
      visibility: {
        for (final key in NutrientPanelKeys.all)
          key: key == NutrientPanelKeys.fiber,
      },
    );
    expect(find.text('12 / 30g'), findsOneWidget);
    expect(note, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await locator.reset();

    await open(
      tester,
      [_food(fiber: 12)],
      visibility: {for (final key in NutrientPanelKeys.all) key: false},
    );
    expect(find.text(l10nEn.nutrientPanelAllHiddenLabel), findsOneWidget);
    expect(note, findsNothing);
  });

  testWidgets('fits a narrow screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, [
      _food(sodium: 1234, copper: 0.3),
      _food(),
    ], textScale: 2);

    expect(find.text('≥ 1234 / 2300mg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
