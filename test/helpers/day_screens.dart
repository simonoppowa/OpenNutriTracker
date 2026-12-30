import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/compact_layout_provider.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import 'fake_kept_barcodes.dart';
import 'no_weight_export.dart';

/// Home and the Diary, each showing the same logged day, for tests about how
/// the two screens are laid out.
enum DayScreen { home, diary }

/// The meals of a day with ten foods, spread over all four sections.
final typicalDay = <IntakeTypeEntity, List<String>>{
  IntakeTypeEntity.breakfast: ['Porridge', 'Banana', 'Coffee with milk'],
  IntakeTypeEntity.lunch: ['Chicken salad', 'Wholegrain bread'],
  IntakeTypeEntity.dinner: ['Spaghetti', 'Tomato sauce', 'Parmesan'],
  IntakeTypeEntity.snack: ['Apple', 'Almonds'],
};

final _day = DateTime(2026, 3, 11);

class _FakeHomeBloc extends Fake implements HomeBloc {
  _FakeHomeBloc(this.state);

  @override
  DateTime get currentDay => _day;

  @override
  final HomeState state;

  @override
  Stream<HomeState> get stream => const Stream.empty();

  @override
  void add(HomeEvent event) {}
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  DateTime get currentDay => _day;

  @override
  DiaryState get state => const DiaryLoadedState({}, false);

  @override
  Stream<DiaryState> get stream => const Stream.empty();

  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  _FakeCalendarDayBloc(this.state);

  @override
  final CalendarDayState state;

  @override
  Stream<CalendarDayState> get stream => const Stream.empty();

  @override
  void add(CalendarDayEvent event) {}
}

class _FakeFastingBloc extends Fake implements FastingBloc {
  @override
  FastingState get state => const FastingIdle();

  @override
  Stream<FastingState> get stream => const Stream.empty();

  @override
  void add(FastingEvent event) {}

  @override
  Future<void> close() async {}
}

class _FakeImportWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

/// Label widths only mean something in the app's own font.
Future<void> loadAppFont() async {
  final font = File('fonts/Nunito.ttf').readAsBytes();
  await (FontLoader('Nunito')..addFont(font.then(ByteData.sublistView))).load();
}

IntakeEntity _intake(IntakeTypeEntity type, int index, String name) =>
    IntakeEntity(
      id: '${type.key}-$index',
      unit: 'g',
      amount: 150,
      type: type,
      dateTime: _day,
      meal: MealEntity(
        code: '${type.key}-$index',
        name: name,
        url: null,
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        nutriments: MealNutrimentsEntity(
          energyKcal100: 120,
          carbohydrates100: 12,
          fat100: 4,
          proteins100: 6,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
        source: MealSourceEntity.custom,
      ),
    );

/// Shows [screen] between the bars that MainScreen puts around it, and
/// returns the setting so that a test can switch it.
///
/// With [compact] null there is no setting above the page at all.
Future<CompactLayoutProvider> pumpDayScreen(
  WidgetTester tester,
  DayScreen screen, {
  Size size = const Size(393, 852),
  double textScale = 1,
  bool? compact = false,
  Locale? locale,
  Map<IntakeTypeEntity, List<String>>? meals,
}) async {
  final shown = meals ?? typicalDay;
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearAllTestValues);

  List<IntakeEntity> of(IntakeTypeEntity type) => [
    for (final (index, name) in (shown[type] ?? const <String>[]).indexed)
      _intake(type, index, name),
  ];
  final activities = shown.isEmpty
      ? const <UserActivityEntity>[]
      : [
          UserActivityEntity(
            'ride',
            30,
            150,
            _day,
            PhysicalActivityFixtures.moderateBicycling,
          ),
        ];

  await locator.reset();
  locator
    ..registerSingleton<HomeBloc>(
      _FakeHomeBloc(
        HomeLoadedState(
          showDisclaimerDialog: false,
          totalKcalDaily: 2150,
          totalKcalLeft: 350,
          totalKcalSupplied: 1800,
          totalKcalBurned: 150,
          totalCarbsIntake: 180,
          totalFatsIntake: 60,
          totalProteinsIntake: 90,
          totalCarbsGoal: 322,
          totalFatsGoal: 60,
          totalProteinsGoal: 81,
          userActivityList: activities,
          breakfastIntakeList: of(IntakeTypeEntity.breakfast),
          lunchIntakeList: of(IntakeTypeEntity.lunch),
          dinnerIntakeList: of(IntakeTypeEntity.dinner),
          snackIntakeList: of(IntakeTypeEntity.snack),
          usesImperialUnits: false,
          bodyWeightUnit: BodyWeightUnit.kg,
          userWeightKg: 80,
          breakfastKcalTarget: 645,
          lunchKcalTarget: 860,
          dinnerKcalTarget: 430,
          snackKcalTarget: 215,
          breakfastSharePct: 30,
          lunchSharePct: 40,
          dinnerSharePct: 20,
          snackSharePct: 10,
          userGender: UserGenderEntity.male,
          userCaloriesProfile: null,
          waterMlToday: 750,
          waterGoalMl: 2000,
          waterIntakes: const [],
        ),
      ),
    )
    ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
    ..registerSingleton<CalendarDayBloc>(
      _FakeCalendarDayBloc(
        CalendarDayLoaded(
          TrackedDayEntity(
            day: _day,
            calorieGoal: 2150,
            caloriesTracked: 1800,
            carbsGoal: 322,
            carbsTracked: 180,
            fatGoal: 60,
            fatTracked: 60,
            proteinGoal: 81,
            proteinTracked: 90,
          ),
          activities,
          of(IntakeTypeEntity.breakfast),
          of(IntakeTypeEntity.lunch),
          of(IntakeTypeEntity.dinner),
          of(IntakeTypeEntity.snack),
          645,
          860,
          430,
          215,
          30,
          40,
          20,
          10,
        ),
      ),
    )
    ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
    ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
    ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
    ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
    ..registerFactory<ActivityDetailBloc>(_FakeActivityDetailBloc.new)
    ..registerFactory<FastingBloc>(_FakeFastingBloc.new);
  addTearDown(locator.reset);

  final layout = CompactLayoutProvider(isCompact: compact ?? false);
  addTearDown(layout.dispose);
  await tester.pumpWidget(
    MultiProvider(
      // A new page each time, also when one test shows two screens.
      key: UniqueKey(),
      providers: [
        ChangeNotifierProvider(create: (_) => EnergyUnitProvider()),
        if (compact != null) ChangeNotifierProvider.value(value: layout),
      ],
      child: MaterialApp(
        theme: buildAppTheme(AppPalette.light),
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          appBar: AppBar(),
          body: switch (screen) {
            DayScreen.home => const HomePage(),
            DayScreen.diary => const DiaryPage(),
          },
          floatingActionButton: FloatingActionButton(onPressed: () {}),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerDocked,
          bottomNavigationBar: const BottomAppBar(height: 78),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return layout;
}

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// How far the day scrolls. A list only knows its height once it has laid out
/// its last child, so this scrolls to the end.
Future<double> scrollDistance(WidgetTester tester) async {
  final position = _position(tester);
  for (var i = 0; i < 20 && position.extentAfter > 0; i++) {
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
  }
  expect(position.extentAfter, 0);
  final distance = position.maxScrollExtent;
  position.jumpTo(0);
  await tester.pumpAndSettle();
  return distance;
}
