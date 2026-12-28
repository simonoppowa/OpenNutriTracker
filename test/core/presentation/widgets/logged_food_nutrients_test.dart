import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/presentation/widgets/logged_food_nutrients_sheet.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/off_disclaimer.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// #811: the nutrients of a logged food, for the amount logged.
class _Config extends Fake implements GetConfigUsecase {
  final bool showMicronutrients;
  _Config(this.showMicronutrients);

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    showMicronutrients: showMicronutrients,
  );
}

IntakeEntity _intake({
  MealSourceEntity source = MealSourceEntity.off,
  double? energyKcal100 = 200,
  double amount = 150,
  bool countedInServings = false,
}) => IntakeEntity(
  id: 'i',
  unit: 'g',
  amount: amount,
  type: IntakeTypeEntity.lunch,
  dateTime: DateTime.utc(2026, 11, 3),
  meal: _meal(source, energyKcal100, countedInServings),
);

MealEntity _meal(
  MealSourceEntity source,
  double? energyKcal100,
  bool countedInServings,
) {
  final meal = MealEntity(
    code: '123',
    name: 'Muesli',
    brands: 'Acme',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: 50,
    servingUnit: 'g',
    servingSize: '50 g',
    nutriments: MealNutrimentsEntity(
      energyKcal100: energyKcal100,
      carbohydrates100: 60,
      fat100: 7,
      proteins100: 11,
      sugars100: 20,
      saturatedFat100: null,
      fiber100: 8,
      iron100: 4,
    ),
    source: source,
  );
  return countedInServings ? meal.asCountedInServings() : meal;
}

void main() {
  final locator = GetIt.instance;
  late int taps;

  tearDown(locator.reset);

  Future<void> pumpRow(
    WidgetTester tester, {
    IntakeEntity? intake,
    bool imperial = false,
    bool micronutrients = true,
    bool kilojoules = false,
    Locale locale = const Locale('en'),
    ValueNotifier<bool>? loading,
  }) async {
    taps = 0;
    final entry = intake ?? _intake();
    locator.registerSingleton<GetConfigUsecase>(_Config(micronutrients));
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(usesKilojoules: kilojoules),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            S.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: loading ?? ValueNotifier(false),
              builder: (context, isLoading, _) => isLoading
                  ? const SizedBox()
                  : IntakeCard(
                      key: const ValueKey('card'),
                      intake: entry,
                      // As Home and the Diary do it: a tap edits the amount.
                      onItemTapped: (context, intake, usesImperialUnits) {
                        taps++;
                        showDialog<Object>(
                          context: context,
                          builder: (_) => EditDialog(
                            intakeEntity: intake,
                            usesImperialUnits: usesImperialUnits,
                          ),
                        );
                      },
                      onShare: () {},
                      firstListElement: false,
                      usesImperialUnits: imperial,
                    ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openFromMenu(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('intake-show-nutrients'));
    await tester.pumpAndSettle();
  }

  final sheet = find.byType(LoggedFoodNutrientsSheet);
  Finder inSheet(String text) =>
      find.descendant(of: sheet, matching: find.text(text));

  testWidgets('the row menu shows the nutrients of the amount logged', (
    tester,
  ) async {
    await pumpRow(tester);
    await openFromMenu(tester);

    expect(taps, 0);
    expect(inSheet('Muesli'), findsOneWidget);
    expect(inSheet('Acme'), findsOneWidget);
    expect(inSheet(' / 150 g'), findsOneWidget);
    expect(inSheet(l10nEn.mealNutrientsTotalLabel), findsOneWidget);
    expect(inSheet(l10nEn.per100gmlLabel), findsNothing);
    // The headline and the table: 150 g at 200 kcal per 100 g.
    expect(inSheet('300 kcal'), findsNWidgets(2));
    expect(inSheet('90.0g'), findsOneWidget, reason: 'carbs');
    expect(inSheet('10.5g'), findsOneWidget, reason: 'fat');
    expect(inSheet('16.5g'), findsOneWidget, reason: 'protein');
    // Saturated fat is not in the record.
    expect(inSheet('—'), findsWidgets);
  });

  for (final imperial in [false, true]) {
    testWidgets('a food without a weight shows the totals of the servings '
        'eaten (imperial: $imperial)', (tester) async {
      // Two servings, stored as 100 each (#1751).
      await pumpRow(
        tester,
        intake: _intake(
          source: MealSourceEntity.custom,
          amount: 200,
          countedInServings: true,
        ),
        imperial: imperial,
      );
      await openFromMenu(tester);

      expect(inSheet(' / 2 servings'), findsOneWidget);
      expect(inSheet(l10nEn.mealNutrientsTotalLabel), findsOneWidget);
      expect(inSheet(l10nEn.perServingLabel), findsNothing);
      expect(inSheet('400 kcal'), findsNWidgets(2));
      expect(inSheet('120.0g'), findsOneWidget, reason: 'carbs');
    });
  }

  testWidgets('the row, the headline and the table give the same energy', (
    tester,
  ) async {
    // Each comes to a half, 57.5 kcal for the first, which floating point
    // rounds up or down depending on the order it is multiplied in.
    for (final (energy, amount) in [
      (115.0, 50.0),
      (57.0, 150.0),
      (201.0, 150.0),
    ]) {
      await pumpRow(
        tester,
        intake: _intake(energyKcal100: energy, amount: amount),
      );
      final row = tester
          .widget<Text>(
            find.descendant(
              of: find.byType(IntakeCard),
              matching: find.textContaining('kcal'),
            ),
          )
          .data!;
      await openFromMenu(tester);
      expect(inSheet(row), findsNWidgets(2), reason: '$amount g at $energy');

      await locator.reset();
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final backAgain in [false, true]) {
    testWidgets('the row menu opens the nutrients although the list reloaded '
        'behind it, ${backAgain ? 'rows back' : 'still loading'}', (
      tester,
    ) async {
      final loading = ValueNotifier(false);
      addTearDown(loading.dispose);
      await pumpRow(tester, loading: loading);
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();

      // Home and the Diary drop their rows while they load, and both load
      // again when the app is resumed.
      loading.value = true;
      await tester.pump();
      expect(find.byType(IntakeCard), findsNothing);
      if (backAgain) {
        loading.value = false;
        await tester.pump();
      }

      await tester.tap(find.bySemanticsIdentifier('intake-show-nutrients'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(inSheet('Muesli'), findsOneWidget);
      expect(inSheet(' / 150 g'), findsOneWidget);
    });
  }

  testWidgets('it cannot log the food again', (tester) async {
    await pumpRow(tester);
    await openFromMenu(tester);
    expect(inSheet(l10nEn.addLabel), findsNothing);
    expect(
      find.descendant(of: sheet, matching: find.byType(FilledButton)),
      findsNothing,
    );
  });

  testWidgets('a tap still edits the amount, and its dialog leads to the '
      'nutrients and back with the typed amount kept', (tester) async {
    await pumpRow(tester);
    await tester.tap(find.text('Muesli'));
    await tester.pumpAndSettle();
    expect(find.byType(EditDialog), findsOneWidget);
    expect(sheet, findsNothing);

    await tester.enterText(find.byType(TextFormField), '175');
    await tester.tap(find.byTooltip(l10nEn.nutritionInfoLabel));
    await tester.pumpAndSettle();
    expect(inSheet(' / 150 g'), findsOneWidget, reason: 'as logged');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.byType(EditDialog), findsOneWidget);
    expect(find.text('175'), findsOneWidget);
  });

  testWidgets('the dialog title is not cut off at a large font', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpRow(tester, locale: const Locale('de'));
    await tester.tap(find.text('Muesli'));
    await tester.pumpAndSettle();
    final title = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(lookupS(const Locale('de')).editItemDialogTitle),
        matching: find.byType(RichText),
      ),
    );
    expect(title.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('micronutrients follow the setting', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpRow(tester);
    await openFromMenu(tester);
    expect(inSheet(l10nEn.micronutrientsLabel), findsOneWidget);
    expect(inSheet('6.0mg'), findsOneWidget, reason: '150 g at 4 mg iron');

    await locator.reset();
    await tester.pumpWidget(const SizedBox());
    await pumpRow(tester, micronutrients: false);
    await openFromMenu(tester);
    expect(inSheet(l10nEn.micronutrientsLabel), findsNothing);
  });

  testWidgets('imperial units give the amount in ounces and the same totals', (
    tester,
  ) async {
    await pumpRow(tester, imperial: true);
    await openFromMenu(tester);
    expect(inSheet(' / 5.29 oz'), findsOneWidget);
    expect(inSheet('90.0g'), findsOneWidget, reason: 'not per serving');
  });

  testWidgets('energy follows the energy unit', (tester) async {
    await pumpRow(tester, kilojoules: true);
    await openFromMenu(tester);
    expect(inSheet('1255 kJ'), findsNWidgets(2));
  });

  testWidgets('energy the food lacks shows as missing, not as 0', (
    tester,
  ) async {
    await pumpRow(tester);
    await openFromMenu(tester);
    // Saturated fat is missing from every food here.
    final others = inSheet('—').evaluate().length;

    await locator.reset();
    await tester.pumpWidget(const SizedBox());
    await pumpRow(tester, intake: _intake(energyKcal100: null));
    await openFromMenu(tester);
    expect(inSheet('0 kcal'), findsNothing);
    expect(
      inSheet('—'),
      findsNWidgets(others + 2),
      reason: 'the headline and the table',
    );
  });

  testWidgets('only Open Food Facts foods carry its disclaimer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpRow(tester);
    await openFromMenu(tester);
    expect(find.byType(OffDisclaimer), findsOneWidget);

    await locator.reset();
    await tester.pumpWidget(const SizedBox());
    await pumpRow(tester, intake: _intake(source: MealSourceEntity.custom));
    await openFromMenu(tester);
    expect(sheet, findsOneWidget);
    expect(find.byType(OffDisclaimer), findsNothing);
  });

  testWidgets('dialog and sheet fit a small screen at a large font', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpRow(tester, locale: const Locale('de'));
    await tester.tap(find.byType(IntakeCard));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.info_outline_rounded));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    await tester.drag(sheet, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
