import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import '../../../../helpers/test_l10n.dart';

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
  void Function(IntakeEntity intake, AddMealType? type)? onCopyIntakeToMeal,
  // A past day unless a test says otherwise.
  DateTime? currentDay,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(ChangeNotifierProvider<EnergyUnitProvider>(
    create: (_) => EnergyUnitProvider(),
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
            trackedDayEntity: null,
            userActivities: const [],
            breakfastIntake: breakfastIntake,
            lunchIntake: const [],
            dinnerIntake: [_dinner],
            snackIntake: const [],
            usesImperialUnits: false,
            showActivityTracking: false,
            onDeleteIntake: onDeleteIntake ?? (_, _) {},
            onDeleteActivity: (_, _) {},
            onCopyIntake: (intake, _, type) {
              onCopyIntake?.call(intake);
              onCopyIntakeToMeal?.call(intake, type);
            },
            onCopyActivity: (_, _) {},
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
  // yesterday's date. Copying goes to that day, so a long-pressed entry
  // does not offer it there, whatever DateTime.now() says; a meal section
  // does, to copy the meal into another meal of the same day (#842).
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

    testWidgets('the section menu copies a meal into another meal', (
      WidgetTester tester,
    ) async {
      final copied = <(IntakeEntity, AddMealType?)>[];
      await _pumpOmadDay(
        tester,
        breakfastIntake: const [],
        currentDay: DateTime(2026, 6, 15),
        onCopyIntakeToMeal: (intake, type) => copied.add((intake, type)),
      );

      await tester.tap(find.bySemanticsIdentifier('intake-section-menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogCopyLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<AddMealType>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.snackLabel).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(copied, [(_dinner, AddMealType.snackType)]);
    });
  });

  testWidgets('a past day\'s section menu offers Copy', (
    WidgetTester tester,
  ) async {
    await _pumpOmadDay(tester, breakfastIntake: const []);

    await tester.tap(find.bySemanticsIdentifier('intake-section-menu'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.dialogCopyLabel), findsOneWidget);
  });
}
