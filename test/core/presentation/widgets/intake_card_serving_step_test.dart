import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

IntakeEntity _intake(double amount, {double? serving = 8, String? name}) =>
    IntakeEntity(
      id: 'bread',
      unit: 'serving',
      amount: amount,
      type: IntakeTypeEntity.breakfast,
      dateTime: DateTime(2026, 1, 1),
      meal: MealEntity(
        code: 'bread',
        name: name ?? 'Bread',
        url: null,
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: serving,
        servingUnit: 'g',
        servingSize: null,
        nutriments: MealNutrimentsEntity(
          energyKcal100: 250,
          carbohydrates100: 50,
          fat100: 2,
          proteins100: 10,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
        source: MealSourceEntity.custom,
      ),
    );

Finder get add => find.bySemanticsIdentifier('intake-serving-add');
Finder get remove => find.bySemanticsIdentifier('intake-serving-remove');

void main() {
  late List<bool> steps;
  late int edits;

  setUp(() {
    steps = [];
    edits = 0;
  });

  Future<void> pumpCard(
    WidgetTester tester,
    IntakeEntity intake, {
    bool canStep = true,
    double width = 393,
    double scale = 1,
    Locale locale = const Locale('en'),
    DiarySortType? sort,
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            S.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Directionality(textDirection: direction, child: child!),
          ),
          home: Scaffold(
            body: ListView(
              children: [
                IntakeCard(
                  key: const ValueKey('card'),
                  intake: intake,
                  firstListElement: false,
                  usesImperialUnits: false,
                  sortType: sort,
                  onShare: () {},
                  onItemTapped: (_, _, _) => edits++,
                  onServingStep: canStep
                      ? (_, {required add}) => steps.add(add)
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('− and + report their step and do not open the edit dialog', (
    tester,
  ) async {
    await pumpCard(tester, _intake(16));
    expect(find.text('2 servings'), findsOneWidget);
    expect(find.text('16 g'), findsOneWidget);
    await tester.tap(add);
    await tester.tap(add);
    await tester.tap(remove);
    expect(steps, [true, true, false]);
    expect(edits, 0);
  });

  testWidgets('a tap elsewhere on the entry, the count included, edits it', (
    tester,
  ) async {
    await pumpCard(tester, _intake(16));
    await tester.tap(find.text('Bread'));
    await tester.tapAt(tester.getCenter(find.text('2 servings')));
    // Left of the buttons, on their line.
    await tester.tapAt(Offset(60, tester.getCenter(add).dy));
    expect(edits, 3);
    expect(steps, isEmpty);
  });

  testWidgets('at the last serving − is off, and a tap on it does nothing', (
    tester,
  ) async {
    await pumpCard(tester, _intake(8));
    expect(find.text('1 serving'), findsOneWidget);
    expect(
      tester.getSemantics(
        find.descendant(of: remove, matching: find.byType(Icon)),
      ),
      isSemantics(
        label: 'Remove one serving of Bread',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    await tester.tap(remove, warnIfMissed: false);
    expect(steps, isEmpty);
    expect(edits, 0, reason: 'fell through to the card');
  });

  testWidgets('no buttons without a serving size, or without a callback', (
    tester,
  ) async {
    await pumpCard(tester, _intake(100, serving: null));
    expect(add, findsNothing);
    expect(remove, findsNothing);
    final plain = tester.getSize(find.byType(IntakeCard)).height;

    await pumpCard(tester, _intake(100), canStep: false);
    expect(add, findsNothing);
    expect(tester.getSize(find.byType(IntakeCard)).height, plain);

    await pumpCard(tester, _intake(100));
    expect(add, findsOneWidget);
    expect(
      tester.getSize(find.byType(IntakeCard)).height,
      plain + IntakeCard.servingStepperExtent,
    );
  });

  testWidgets('the buttons are labelled 48 px targets', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpCard(tester, _intake(16));
    for (final (button, label) in [
      (add, 'Add one serving of Bread'),
      (remove, 'Remove one serving of Bread'),
    ]) {
      expect(tester.getSize(button), const Size(48, 48));
      expect(
        tester.getSemantics(
          find.descendant(of: button, matching: find.byType(Icon)),
        ),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    expect(
      tester.getSemantics(find.text('2 servings')),
      isSemantics(label: '2 servings'),
      reason: 'read on its own, not as part of what is around it',
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('a food counted in servings shows the count once', (
    tester,
  ) async {
    final bread = _intake(2 * MealEntity.countedServing);
    await pumpCard(
      tester,
      IntakeEntity(
        id: bread.id,
        unit: bread.unit,
        amount: bread.amount,
        type: bread.type,
        dateTime: bread.dateTime,
        meal: bread.meal.asCountedInServings(),
      ),
    );

    expect(find.text('2 servings'), findsOneWidget);
    expect(add, findsOneWidget);
  });

  testWidgets('the count is rounded, and left out when it rounds to none', (
    tester,
  ) async {
    await pumpCard(tester, _intake(12));
    expect(find.text('1.5 servings'), findsOneWidget);
    await pumpCard(tester, _intake(8.0000001));
    expect(find.text('1 serving'), findsOneWidget);
    await pumpCard(tester, _intake(1, serving: 1000));
    expect(find.textContaining('serving'), findsNothing);
    expect(add, findsOneWidget);
  });

  for (final width in [320.0, 360.0, 393.0]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('fits ${width.toInt()} px at ${scale}x text', (tester) async {
        await pumpCard(
          tester,
          _intake(9999.99, name: 'A long meal name that does not fit the row'),
          width: width,
          scale: scale,
          locale: const Locale('de'),
          sort: DiarySortType.carbs,
        );
        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byType(IntakeCard));
        final menu = tester.getRect(
          find.bySemanticsIdentifier('intake-item-menu'),
        );
        for (final button in [add, remove]) {
          final rect = tester.getRect(button);
          expect(rect.size, const Size(48, 48));
          expect(card.contains(rect.topLeft), isTrue);
          expect(card.contains(rect.bottomRight - const Offset(1, 1)), isTrue);
          expect(rect.overlaps(menu), isFalse);
        }
        await tester.tap(add);
        await tester.tap(remove);
        expect(steps, [true, false]);
      });
    }
  }

  testWidgets('mirrors in a right-to-left layout', (tester) async {
    await pumpCard(tester, _intake(16), direction: TextDirection.rtl);
    expect(tester.getCenter(add).dx, lessThan(tester.getCenter(remove).dx));
    expect(tester.takeException(), isNull);
  });
}
