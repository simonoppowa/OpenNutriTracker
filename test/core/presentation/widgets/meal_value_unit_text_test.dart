import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/l10n/shipped_locales.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/presentation/widgets/logged_food_nutrients_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_item_card.dart';
import 'package:opennutritracker/features/home/presentation/widgets/shared_meal_import_dialogs.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_title_expanded.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/generated/l10n_en.dart';
import 'package:provider/provider.dart';

import '../../../helpers/fake_favourites.dart';

/// With imperial food units, 150 g read "150 uncia" in Hungarian: the amount
/// was converted by the translated name of the unit, which only matched where
/// a language writes "oz" and "fl.oz" as English does.

MealEntity _meal(String? unit) => MealEntity(
  code: '1',
  name: 'Food',
  url: null,
  mealQuantity: '150',
  mealUnit: unit,
  servingQuantity: null,
  servingUnit: unit,
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: MealSourceEntity.custom,
);

IntakeEntity _intake(MealEntity meal) => IntakeEntity(
  id: 'i',
  unit: meal.mealUnit ?? 'g',
  amount: 150,
  type: IntakeTypeEntity.lunch,
  meal: meal,
  dateTime: DateTime(2026, 12, 1, 12),
);

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      ConfigEntity(true, true, false, AppThemeEntity.system);
}

/// A language whose names for the units are other units' keys.
class _MisleadingUnits extends SEn {
  @override
  String get gramUnit => 'oz';
  @override
  String get milliliterUnit => 'fl oz';
  @override
  String get ozUnit => 'g';
  @override
  String get flOzUnit => 'oz';
}

class _MisleadingDelegate extends LocalizationsDelegate<S> {
  const _MisleadingDelegate();

  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<S> load(Locale locale) async => _MisleadingUnits();
  @override
  bool shouldReload(_MisleadingDelegate old) => false;
}

Future<void> _pump(
  WidgetTester tester,
  Locale locale,
  Widget child, {
  LocalizationsDelegate<S> delegate = S.delegate,
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<EnergyUnitProvider>(
      // A new tree each time, so nothing is left from the last language.
      key: UniqueKey(),
      create: (_) => EnergyUnitProvider(),
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: [
          delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('every shipped language is among the ones looped over', () {
    expect(
      S.supportedLocales.map((l) => l.languageCode),
      containsAll(shippedLocales.keys),
    );
  });

  Future<String> textOf(
    WidgetTester tester,
    Locale locale,
    MealEntity meal, {
    required bool imperial,
    String? displayUnit,
    LocalizationsDelegate<S> delegate = S.delegate,
  }) async {
    await _pump(
      tester,
      locale,
      MealValueUnitText(
        value: 150,
        meal: meal,
        displayUnit: displayUnit,
        usesImperialUnits: imperial,
      ),
      delegate: delegate,
    );
    return tester.widget<Text>(find.byType(Text)).data!;
  }

  for (final locale in S.supportedLocales) {
    final s = lookupS(locale);

    testWidgets('$locale: every unit, metric and imperial', (tester) async {
      for (final (unit, metric, imperial) in [
        ('g', '150 ${s.gramUnit}', '5.29 ${s.ozUnit}'),
        ('ml', '150 ${s.milliliterUnit}', '5.07 ${s.flOzUnit}'),
        // Already in ounces, or no weight or volume at all: as stored.
        ('oz', '150 oz', '150 oz'),
        ('fl oz', '150 fl oz', '150 fl oz'),
        ('fl.oz', '150 fl.oz', '150 fl.oz'),
        ('serving', '150 serving', '150 serving'),
        ('piece', '150 piece', '150 piece'),
        ('g/ml', '150 g/ml', '150 g/ml'),
        ('', '150 ', '150 '),
        ('gml', '150 ${s.gramMilliliterUnit}', '150 ${s.gramMilliliterUnit}'),
        (null, '150 ${s.gramMilliliterUnit}', '150 ${s.gramMilliliterUnit}'),
      ]) {
        final meal = _meal(unit);
        expect(
          await textOf(tester, locale, meal, imperial: false),
          metric,
          reason: '$unit, metric',
        );
        expect(
          await textOf(tester, locale, meal, imperial: true),
          imperial,
          reason: '$unit, imperial',
        );
      }
    });

    testWidgets('$locale: a food counted in servings', (tester) async {
      final meal = _meal('g').asCountedInServings();
      for (final imperial in [false, true]) {
        expect(
          await textOf(tester, locale, meal, imperial: imperial),
          '1.5 ${s.measureUnitServing(1.5)}',
        );
      }
    });

    testWidgets('$locale: the unit picked on the food page', (tester) async {
      for (final (unit, picked, text) in [
        ('g', 'g', '150 g'),
        ('g', 'oz', '5.29 oz'),
        ('ml', 'ml', '150 ml'),
        ('ml', 'fl.oz', '5.07 fl.oz'),
        (null, 'g/ml', '150 g/ml'),
      ]) {
        for (final imperial in [false, true]) {
          expect(
            await textOf(
              tester,
              locale,
              _meal(unit),
              displayUnit: picked,
              imperial: imperial,
            ),
            text,
            reason: '$unit shown in $picked, imperial: $imperial',
          );
        }
      }
    });
  }

  testWidgets('English and German read as before', (tester) async {
    for (final locale in const [Locale('en'), Locale('de')]) {
      for (final (unit, imperial, text) in [
        ('g', false, '150 g'),
        ('g', true, '5.29 oz'),
        ('ml', false, '150 ml'),
        ('ml', true, '5.07 fl.oz'),
        ('gml', true, '150 g/ml'),
        (null, true, '150 g/ml'),
      ]) {
        expect(
          await textOf(tester, locale, _meal(unit), imperial: imperial),
          text,
        );
      }
    }
  });

  testWidgets('the name of a unit never decides the conversion', (
    tester,
  ) async {
    for (final (unit, imperial, text) in [
      ('g', false, '150 oz'),
      ('g', true, '5.29 g'),
      ('ml', false, '150 fl oz'),
      ('ml', true, '5.07 oz'),
    ]) {
      expect(
        await textOf(
          tester,
          const Locale('en'),
          _meal(unit),
          imperial: imperial,
          delegate: const _MisleadingDelegate(),
        ),
        text,
      );
    }
  });

  group('every card, in ounces in every language', () {
    final getIt = GetIt.instance;
    late FakeFavourites favourites;

    setUp(() {
      favourites = FakeFavourites();
      getIt
        ..registerFactory<FavouriteToggleBloc>(
          () => FavouriteToggleBloc(favourites.get, favourites.toggle),
        )
        ..registerSingleton<GetConfigUsecase>(_Config());
    });

    tearDown(() async {
      await getIt.reset();
      await favourites.dispose();
    });

    final cards = <String, Widget Function(MealEntity)>{
      'diary row': (meal) => IntakeCard(
        key: const ValueKey('card'),
        intake: _intake(meal),
        firstListElement: false,
        usesImperialUnits: true,
      ),
      'search result': (meal) => MealItemCard(
        day: DateTime(2026, 12, 1),
        mealEntity: meal,
        addMealType: AddMealType.lunchType,
        usesImperialUnits: true,
      ),
      'nutrients of a logged food': (meal) => LoggedFoodNutrientsSheet(
        intake: _intake(meal),
        usesImperialUnits: true,
      ),
      'title of the food page': (meal) =>
          MealTitleExpanded(meal: meal, usesImperialUnits: true),
      'preview of a shared meal': (meal) => SharedMealPreviewDialog(
        items: [SharedMealPreviewItem(meal: meal, amount: 150, unit: 'g')],
        mealType: 'Lunch',
        usesImperialUnits: true,
      ),
    };

    for (final MapEntry(key: name, value: card) in cards.entries) {
      testWidgets(name, (tester) async {
        for (final locale in S.supportedLocales) {
          final s = lookupS(locale);
          for (final (unit, text) in [
            ('g', '5.29 ${s.ozUnit}'),
            ('ml', '5.07 ${s.flOzUnit}'),
          ]) {
            await _pump(tester, locale, card(_meal(unit)));
            expect(
              tester
                  .widget<Text>(
                    find.descendant(
                      of: find.byType(MealValueUnitText),
                      matching: find.byType(Text),
                    ),
                  )
                  .data!
                  .replaceFirst(' / ', ''),
              text,
              reason: '$locale, $unit',
            );
          }
        }
      });
    }
  });
}
