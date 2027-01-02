import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/extra_meal_section.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import '../../../../helpers/test_l10n.dart';

class _EmptyLibrary extends Fake implements CustomMealDataSource {
  @override
  List<MealDBO> getAllCustomMeals() => [];
  @override
  Stream<void> watch() => const Stream.empty();
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {}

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

IntakeEntity _intake(IntakeTypeEntity type, String name) {
  return IntakeEntity(
    id: 'intake-$name',
    unit: 'g',
    amount: 100,
    type: type,
    dateTime: DateTime(2026, 6, 15, 8),
    meal: MealEntity(
      code: 'meal-$name',
      name: name,
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: 'g',
      servingSize: '100 g',
      nutriments: MealNutrimentsEntity(
        energyKcal100: 200,
        carbohydrates100: 20,
        fat100: 10,
        proteins100: 5,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
      source: MealSourceEntity.custom,
    ),
  );
}

final _dinner = _intake(IntakeTypeEntity.dinner, 'Dinner Stew');

/// OMAD shares: only dinner has a share, breakfast is at 0 %.
Future<void> _pumpOmadDay(
  WidgetTester tester, {
  required List<IntakeEntity> breakfastIntake,
  void Function(IntakeEntity intake, DateTime day)? onDeleteIntake,
  void Function(IntakeEntity intake)? onCopyIntake,
  void Function(IntakeEntity intake, AddMealType? meal)? onCopyIntakeTo,
  List<ExtraMealSection> extraMeals = const [],
  List<IntakeTypeEntity> meals = IntakeTypeEntity.values,
  // A past day unless a test says otherwise.
  DateTime? currentDay,
  TrackedDayEntity? trackedDay,
  Locale locale = const Locale('en'),
  EnergyUnit energyUnit = EnergyUnit.kcal,
}) async {
  await tester.pumpWidget(ChangeNotifierProvider<EnergyUnitProvider>(
    create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
    child: MaterialApp(
      locale: locale,
      // The Global delegates also load the date symbols, as in `main.dart`.
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: DayInfoWidget(
            selectedDay: DateTime(2026, 6, 15),
            currentDay: currentDay ?? DateTime(2026, 6, 16),
            trackedDayEntity: trackedDay,
            userActivities: const [],
            breakfastIntake: breakfastIntake,
            lunchIntake: const [],
            dinnerIntake: [_dinner],
            snackIntake: const [],
            usesImperialUnits: false,
            showActivityTracking: false,
            onDeleteIntake: onDeleteIntake ?? (_, _) {},
            onDeleteIntakes: (_, _, _) {},
            onDeleteActivity: (_, _) {},
            onCopyIntake: (intake, _, meal) {
              onCopyIntake?.call(intake);
              onCopyIntakeTo?.call(intake, meal);
            },
            onCopyIntakes: (intakes, meal, _) {
              for (final intake in intakes) {
                onCopyIntakeTo?.call(intake, meal);
              }
            },
            extraMeals: extraMeals,
            meals: meals,
            onCopyActivity: (_, _) {},
            onCopyActivities: (_) {},
            breakfastSharePct: 0,
            lunchSharePct: 0,
            dinnerSharePct: 100,
            snackSharePct: 0,
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  setUpAll(() {
    final locator = GetIt.instance;
    locator.registerSingleton<CustomMealDataSource>(_EmptyLibrary());
    locator.registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new);
    locator.registerFactory<HomeBloc>(_FakeHomeBloc.new);
    locator.registerFactory<GetProfilesUsecase>(
      _SingleProfileGetProfilesUsecase.new,
    );
  });

  tearDownAll(() {
    GetIt.instance.reset();
  });

  // The calendar above it follows the app language (#1442); the heading of the
  // selected day stayed English in every language.
  for (final (language, heading) in const [
    ('en', 'Monday, June 15, 2026'),
    ('de', 'Montag, 15. Juni 2026'),
    ('fr', 'lundi 15 juin 2026'),
    ('zh', '2026年6月15日星期一'),
  ]) {
    testWidgets('the date heading follows the app language: $language',
        (WidgetTester tester) async {
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        locale: Locale(language),
      );

      expect(find.text(heading), findsOneWidget);
    });
  }

  // #1305: OMAD puts breakfast, lunch and snack at 0 %. Food that still lands
  // in breakfast must get a section, or it counts toward the day with no way
  // to see, edit or delete it. Empty 0 % sections stay hidden.
  testWidgets('a 0 % meal section with intakes is shown, an empty one is not',
      (WidgetTester tester) async {
    await _pumpOmadDay(
      tester,
      breakfastIntake: [
        _intake(IntakeTypeEntity.breakfast, 'Hidden Porridge'),
      ],
    );

    expect(find.text(l10nEn.breakfastLabel), findsOneWidget);
    expect(find.text('Hidden Porridge'), findsOneWidget);
    expect(find.text(l10nEn.dinnerLabel), findsOneWidget);
    expect(find.text(l10nEn.lunchLabel), findsNothing);
    expect(find.text(l10nEn.snackLabel), findsNothing);
  });

  // #1641: a day imported from another app has no goal: it is neither
  // compared with one nor coloured as if it had missed it.
  testWidgets('a day without a goal shows what was eaten, unrated',
      (WidgetTester tester) async {
    await _pumpOmadDay(
      tester,
      breakfastIntake: const [],
      trackedDay: TrackedDayEntity(
        day: DateTime(2026, 6, 15),
        calorieGoal: 0,
        caloriesTracked: 200,
        carbsTracked: 20,
        fatTracked: 10,
        proteinTracked: 5,
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    final kcal = tester.widget<Text>(find.text('200 kcal').first);
    final context = tester.element(find.text('200 kcal').first);
    final colors = Theme.of(context).colorScheme;
    expect(kcal.style!.color, isNot(colors.onErrorContainer));
    expect(kcal.style!.color, isNot(colors.onSecondaryContainer));
    expect(find.text(l10nEn.diaryNoGoalForDayLabel), findsOneWidget);
    expect(find.text('20 g'), findsOneWidget);
    expect(find.textContaining('/0'), findsNothing);
  });

  testWidgets('the day total and its goal are in Wh when the app is (#1716)',
      (WidgetTester tester) async {
    await _pumpOmadDay(
      tester,
      breakfastIntake: const [],
      energyUnit: EnergyUnit.wh,
      trackedDay: TrackedDayEntity(
        day: DateTime(2026, 6, 15),
        calorieGoal: 2000,
        caloriesTracked: 200,
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    // 200 kcal is 232.4 Wh, 2000 kcal is 2324.4 Wh.
    expect(find.text('232/2324 Wh'), findsOneWidget);
    expect(find.textContaining('kcal'), findsNothing);
  });

  // #1305: showing the entry is half the fix; it must also be deletable
  // through the same long-press flow as any other entry. Once it is gone the
  // empty 0 % section hides again.
  testWidgets('an entry in a 0 % meal section can be deleted',
      (WidgetTester tester) async {
    final porridge = _intake(IntakeTypeEntity.breakfast, 'Hidden Porridge');
    final deleted = <IntakeEntity>[];
    await _pumpOmadDay(
      tester,
      breakfastIntake: [porridge],
      onDeleteIntake: (intake, _) => deleted.add(intake),
    );

    // A past day, so the long-press asks copy-or-delete before confirming.
    await tester.longPress(find.text('Hidden Porridge'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogDeleteLabel.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.deleteTimeDialogTitle), findsOneWidget);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(deleted, [porridge]);

    // The page reloads without the deleted entry.
    await _pumpOmadDay(tester, breakfastIntake: const []);

    expect(find.text('Hidden Porridge'), findsNothing);
    expect(find.text(l10nEn.breakfastLabel), findsNothing);
    expect(find.text(l10nEn.dinnerLabel), findsOneWidget);
    expect(find.text('Dinner Stew'), findsOneWidget);
  });

  // #1360: with "Day starts at" still ahead, the Diary's today is
  // yesterday's date. Copying goes to that day, so it must not be offered
  // there, whatever DateTime.now() says.
  group('on the Diary\'s today', () {
    testWidgets('a long-press asks to delete, without offering a copy', (
      WidgetTester tester,
    ) async {
      final deleted = <DateTime>[];
      final copied = <IntakeEntity>[];
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        currentDay: DateTime(2026, 6, 15),
        onDeleteIntake: (_, day) => deleted.add(day),
        onCopyIntake: copied.add,
      );

      await tester.longPress(find.text('Dinner Stew'));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.dialogCopyLabel.toUpperCase()), findsNothing);
      expect(find.text(l10nEn.deleteTimeDialogTitle), findsOneWidget);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(deleted, [DateTime(2026, 6, 15)]);
      expect(copied, isEmpty);
    });

    testWidgets('the section menu has no Copy to today, but Copy to other '
        'meal', (WidgetTester tester) async {
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        currentDay: DateTime(2026, 6, 15),
      );

      await tester.tap(find.bySemanticsIdentifier('intake-section-menu'));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.dialogCopyLabel), findsNothing);
      // #842: copying within the day stays on offer.
      expect(find.text(l10nEn.copyToOtherMealLabel), findsOneWidget);
    });
  });

  testWidgets('a past day\'s section menu offers Copy', (
    WidgetTester tester,
  ) async {
    await _pumpOmadDay(tester, breakfastIntake: const []);

    await tester.tap(find.bySemanticsIdentifier('intake-section-menu'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.dialogCopyLabel), findsOneWidget);
    // #842: and copying into another meal of that past day.
    expect(find.text(l10nEn.copyToOtherMealLabel), findsOneWidget);
  });

  // #1689: a coloured day says in one tap why it does or does not count.
  testWidgets('the day total explains its colour, for the day shown',
      (WidgetTester tester) async {
    final info = find.bySemanticsIdentifier('diary-day-rating-info');
    await _pumpOmadDay(tester, breakfastIntake: const []);
    expect(info, findsNothing);

    Future<void> openOn(DateTime currentDay) async {
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        currentDay: currentDay,
        trackedDay: TrackedDayEntity(
          day: DateTime(2026, 6, 15),
          calorieGoal: 2000,
          caloriesTracked: 200,
        ),
      );
      await tester.tap(info);
      await tester.pumpAndSettle();
      expect(
        find.text(l10nEn.dayRatingBelow('200 kcal', '1800 kcal', '2000 kcal')),
        findsOneWidget,
      );
      expect(find.text(l10nEn.dayRatingDiaryHint), findsNothing);
    }

    await openOn(DateTime(2026, 6, 16));
    expect(find.text(l10nEn.dayRatingDayOpen), findsNothing);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    await openOn(DateTime(2026, 6, 15));
    expect(find.text(l10nEn.dayRatingDayOpen), findsOneWidget);
  });

  group('extra meals (#1562)', () {
    ExtraMealSection section(String name, [List<IntakeEntity>? intakes]) =>
        ExtraMealSection(
          IntakeTypeEntity.extra(name),
          intakes ?? const [],
        );

    Finder menuOf(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(Row)),
      matching: find.bySemanticsIdentifier('intake-section-menu'),
    );

    void tallScreen(WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('a section is shown with its entries, and an entry in it can '
        'be deleted', (tester) async {
      tallScreen(tester);
      final toast = _intake(IntakeTypeEntity.extra('Supper'), 'Toast');
      final deleted = <IntakeEntity>[];
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        extraMeals: [
          section('Supper', [toast]),
        ],
        onDeleteIntake: (intake, _) => deleted.add(intake),
      );
      expect(find.text('Supper'), findsOneWidget);

      await tester.longPress(find.text('Toast'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogDeleteLabel.toUpperCase()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(deleted, [toast]);
    });

    testWidgets('a long name fits the section header on a narrow screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final long = 'W' * 80;
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        extraMeals: [
          section(long, [_intake(IntakeTypeEntity.extra(long), 'Toast')]),
        ],
      );

      expect(find.text(long), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the sections and the copy dialog follow the order of the '
        'meals, with one that is off the list last', (tester) async {
      tallScreen(tester);
      final early = IntakeTypeEntity.extra('Early');
      await _pumpOmadDay(
        tester,
        breakfastIntake: [_intake(IntakeTypeEntity.breakfast, 'Egg')],
        extraMeals: [
          section('Early'),
          section('Removed', [
            _intake(IntakeTypeEntity.extra('Removed'), 'Toast'),
          ]),
        ],
        meals: [
          IntakeTypeEntity.breakfast,
          early,
          ...IntakeTypeEntity.values.skip(1),
        ],
      );
      // Lunch and snack are at 0 % and empty, so they are hidden.
      expect(
        tester
            .widgetList<IntakeVerticalList>(find.byType(IntakeVerticalList))
            .map((list) => list.title),
        [l10nEn.breakfastLabel, 'Early', l10nEn.dinnerLabel, 'Removed'],
      );

      await tester.tap(menuOf(l10nEn.dinnerLabel).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogCopyLabel));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButton<AddMealType>>(
              find.byType(DropdownButton<AddMealType>),
            )
            .items!
            .map((item) => (item.child as Text).data),
        [
          l10nEn.breakfastLabel,
          'Early',
          l10nEn.lunchLabel,
          l10nEn.dinnerLabel,
          l10nEn.snackLabel,
          'Removed',
        ],
      );
    });

    testWidgets('a meal can be copied into an extra meal', (tester) async {
      tallScreen(tester);
      final copied = <(IntakeEntity, AddMealType?)>[];
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        extraMeals: [section('Supper')],
        onCopyIntakeTo: (intake, meal) => copied.add((intake, meal)),
      );

      await tester.tap(menuOf(l10nEn.dinnerLabel).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogCopyLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<AddMealType>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supper').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(copied, [
        (_dinner, AddMealType(IntakeTypeEntity.extra('Supper'))),
      ]);
    });

    testWidgets('an entry in a meal that is off the list can be copied, to '
        'that meal by default', (tester) async {
      tallScreen(tester);
      final removed = IntakeTypeEntity.extra('Removed');
      final toast = _intake(removed, 'Toast');
      final copied = <(IntakeEntity, AddMealType?)>[];
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        extraMeals: [
          section('Removed', [toast]),
        ],
        onCopyIntakeTo: (intake, meal) => copied.add((intake, meal)),
      );

      await tester.longPress(find.text('Toast'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogCopyLabel.toUpperCase()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(copied, [(toast, AddMealType(removed))]);
    });
  });
}
