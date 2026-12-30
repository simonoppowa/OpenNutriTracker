import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_activity_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/no_weight_export.dart';
import '../../helpers/test_l10n.dart';

final _ride = UserActivityEntity(
  'ride',
  12.5,
  150,
  DateTime(2026, 10, 4, 18),
  PhysicalActivityFixtures.moderateBicycling,
);

/// The amounts the pages handed on to be stored.
final _stored = <double>[];

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  DateTime get currentDay => DateTime(2026, 10, 4);

  @override
  HomeState get state => HomeLoadedState(
    showDisclaimerDialog: false,
    totalKcalDaily: 2000,
    totalKcalLeft: 1500,
    totalKcalSupplied: 500,
    totalKcalBurned: 150,
    totalCarbsIntake: 0,
    totalFatsIntake: 0,
    totalProteinsIntake: 0,
    totalCarbsGoal: 250,
    totalFatsGoal: 70,
    totalProteinsGoal: 90,
    userActivityList: [_ride],
    breakfastIntakeList: const [],
    lunchIntakeList: const [],
    dinnerIntakeList: const [],
    snackIntakeList: const [],
    usesImperialUnits: false,
    bodyWeightUnit: BodyWeightUnit.kg,
    userWeightKg: 80,
    breakfastKcalTarget: 500,
    lunchKcalTarget: 500,
    dinnerKcalTarget: 500,
    snackKcalTarget: 500,
    breakfastSharePct: 25,
    lunchSharePct: 25,
    dinnerSharePct: 25,
    snackSharePct: 25,
    userGender: UserGenderEntity.male,
    userCaloriesProfile: null,
    waterMlToday: 0,
    waterGoalMl: 1900,
    waterIntakes: const [],
  );

  @override
  Stream<HomeState> get stream => const Stream.empty();

  @override
  void add(HomeEvent event) {}

  @override
  Future<bool> updateUserActivityItem(
    UserActivityEntity activityEntity,
    double newDuration,
  ) async {
    _stored.add(newDuration);
    return true;
  }
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  CalendarDayState get state => CalendarDayLoaded(
    null,
    [_ride],
    const [],
    const [],
    const [],
    const [],
    500,
    500,
    500,
    500,
    25,
    25,
    25,
    25,
  );

  @override
  Stream<CalendarDayState> get stream => const Stream.empty();

  @override
  void add(CalendarDayEvent event) {}

  @override
  Future<bool> updateUserActivityItem(
    UserActivityEntity activityEntity,
    double newDuration,
    DateTime day,
  ) async {
    _stored.add(newDuration);
    return true;
  }
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  DateTime get currentDay => DateTime(2026, 10, 4);

  @override
  DiaryState get state => const DiaryLoadedState({}, false);

  @override
  Stream<DiaryState> get stream => const Stream.empty();

  @override
  void add(DiaryEvent event) {}

  @override
  void updateHomePage() {}
}

class _FakeFastingBloc extends Fake implements FastingBloc {
  @override
  FastingState get state => FastingInitial();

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

/// Home and the Diary both store what the dialog closes with.
void main() {
  setUp(() {
    _stored.clear();
    locator
      ..registerSingleton<HomeBloc>(_FakeHomeBloc())
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerFactory<FastingBloc>(_FakeFastingBloc.new)
      ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
      ..registerFactory<ActivityDetailBloc>(_FakeActivityDetailBloc.new);
  });

  tearDown(() async => locator.reset());

  // Not pumpAndSettle: the pages can hold animations that never end.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  for (final (name, page) in const [
    ('Home', HomePage()),
    ('the Diary', DiaryPage()),
  ]) {
    Future<void> openDialog(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: Scaffold(body: page),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.byType(ActivityCard));
      await settle(tester);
      expect(find.byType(EditActivityDialog), findsOneWidget);
    }

    Future<void> tapOk(WidgetTester tester) async {
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await settle(tester);
    }

    testWidgets('$name: OK without a change stores nothing and reports no '
        'update', (tester) async {
      await openDialog(tester);
      await tapOk(tester);

      expect(find.byType(EditActivityDialog), findsNothing);
      expect(_stored, isEmpty);
      expect(find.text(l10nEn.itemUpdatedSnackbar), findsNothing);
    });

    testWidgets('$name: an amount corrected after an error is stored once '
        'and reported', (tester) async {
      await openDialog(tester);
      await tester.enterText(find.byType(TextField).last, '');
      await tapOk(tester);
      expect(find.text(l10nEn.bulkAddRowQuantityInvalid), findsOneWidget);
      expect(_stored, isEmpty);

      await tester.enterText(find.byType(TextField).last, '20,5');
      await tapOk(tester);

      expect(find.byType(EditActivityDialog), findsNothing);
      expect(_stored, [20.5]);
      expect(find.text(l10nEn.itemUpdatedSnackbar), findsOneWidget);
    });
  }
}
