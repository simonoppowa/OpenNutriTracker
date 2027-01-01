import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/test_l10n.dart';

class _FakeAddIntakeUsecase extends Fake implements AddIntakeUsecase {}

class _FakeAddTrackedDayUsecase extends Fake implements AddTrackedDayUsecase {}

class _FakeGetKcalGoalUsecase extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoalUsecase extends Fake implements GetMacroGoalUsecase {}

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeProductsRepository extends Fake implements ProductsRepository {}

class _FakeRemoteSearchCacheDataSource extends Fake
    implements RemoteSearchCacheDataSource {}

/// Nothing logged yet; keeps the days the duplicate check asked about.
class _NothingLoggedGetIntakeUsecase extends Fake implements GetIntakeUsecase {
  final asked = <DateTime>[];

  @override
  Future<List<IntakeEntity>> getSnackIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    asked.add(day);
    return [];
  }

  @override
  Future<List<IntakeEntity>> getExtraMealIntakesByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    asked.add(day);
    return [];
  }
}

class _DefaultConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// Keeps the day each intake is logged with instead of storing it.
class _RecordingMealDetailBloc extends MealDetailBloc {
  _RecordingMealDetailBloc()
    : super(
        _FakeAddIntakeUsecase(),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        _FakeProductsRepository(),
        _FakeRemoteSearchCacheDataSource(),
      );

  final days = <DateTime>[];

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) async {
    days.add(day);
    return true;
  }
}

final _bar = MealEntity(
  code: 'bar',
  name: 'Chocolate bar',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 500,
    carbohydrates100: 60,
    fat100: 30,
    proteins100: 5,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

/// Opened at 01:04 on the 13th, for a bar eaten the evening before.
final _openedAt = DateTime(2026, 12, 13, 1, 4);

Widget _app(
  MealDetailBloc bloc, {
  LogTime? logTime,
  IntakeTypeEntity type = IntakeTypeEntity.snack,
}) => MaterialApp(
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: S.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
    child: child!,
  ),
  home: Scaffold(
    body: MealDetailBottomSheet(
      product: _bar,
      day: _openedAt,
      logTime: logTime,
      intakeTypeEntity: type,
      quantityTextController: TextEditingController(text: '40'),
      mealDetailBloc: bloc,
      selectedUnit: 'g',
      onQuantityOrUnitChanged: (_, _) {},
    ),
  ),
);

/// Picks the 12th in the date picker the sheet's date chip opens.
Future<void> _pickThe12th(WidgetTester tester) async {
  await tester.tap(find.bySemanticsIdentifier('meal-detail-date'));
  await tester.pumpAndSettle();
  final picker = find.byType(DatePickerDialog);
  await tester.tap(find.descendant(of: picker, matching: find.text('12')));
  await tester.tap(find.descendant(of: picker, matching: find.text('OK')));
  await tester.pumpAndSettle();
}

/// The sheet a food is added from says when it was eaten, and logs it then.
void main() {
  late _NothingLoggedGetIntakeUsecase intakes;

  setUp(() {
    DayBoundaryCalc.clock = () => DateTime(2026, 12, 13, 1, 5);
    intakes = _NothingLoggedGetIntakeUsecase();
    GetIt.instance
      ..registerFactory<GetConfigUsecase>(_DefaultConfig.new)
      ..registerSingleton<GetIntakeUsecase>(intakes)
      ..registerFactory<HomeBloc>(_FakeHomeBloc.new)
      ..registerFactory<DiaryBloc>(_FakeDiaryBloc.new)
      ..registerFactory<CalendarDayBloc>(_FakeCalendarDayBloc.new);
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await GetIt.instance.reset();
  });

  testWidgets('untouched, the food is logged for when the sheet was opened', (
    tester,
  ) async {
    final bloc = _RecordingMealDetailBloc();
    addTearDown(bloc.close);
    await tester.pumpWidget(_app(bloc));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.intakeDateTodayLabel), findsOneWidget);
    expect(find.text('01:04'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('meal-detail-add'));
    await tester.pumpAndSettle();

    expect(bloc.days, [_openedAt]);
  });

  testWidgets('a day picked on the sheet is the day the food is logged on', (
    tester,
  ) async {
    final bloc = _RecordingMealDetailBloc();
    addTearDown(bloc.close);
    await tester.pumpWidget(_app(bloc));
    await tester.pumpAndSettle();

    await _pickThe12th(tester);
    expect(find.text(l10nEn.intakeDateYesterdayLabel), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('meal-detail-add'));
    await tester.pumpAndSettle();

    final eaten = DateTime(2026, 12, 12, 1, 4);
    expect(bloc.days, [eaten]);
    // "Already added to this meal" is asked about the day it goes to.
    expect(intakes.asked, [DateTime(2026, 12, 12)]);
  });

  testWidgets('a day picked for an extra meal is asked about too', (
    tester,
  ) async {
    final bloc = _RecordingMealDetailBloc();
    addTearDown(bloc.close);
    await tester.pumpWidget(
      _app(bloc, type: IntakeTypeEntity.extra('Second breakfast')),
    );
    await tester.pumpAndSettle();

    await _pickThe12th(tester);
    await tester.tap(find.bySemanticsIdentifier('meal-detail-add'));
    await tester.pumpAndSettle();

    expect(intakes.asked, [DateTime(2026, 12, 12)]);
    expect(bloc.days, [DateTime(2026, 12, 12, 1, 4)]);
  });

  testWidgets('the add-food screen\'s date and time is shown and changed', (
    tester,
  ) async {
    // Shared, so a food sent to the "To log" list is written with the
    // day picked here.
    final logTime = LogTime(DateTime(2026, 12, 12, 20));
    addTearDown(logTime.dispose);
    final bloc = _RecordingMealDetailBloc();
    addTearDown(bloc.close);
    await tester.pumpWidget(_app(bloc, logTime: logTime));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.intakeDateYesterdayLabel), findsOneWidget);
    expect(find.text('20:00'), findsOneWidget);

    // Changed from outside, as the add-food screen's own control does.
    logTime.value = DateTime(2026, 12, 13, 0, 30);
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.intakeDateTodayLabel), findsOneWidget);
    expect(find.text('00:30'), findsOneWidget);

    await _pickThe12th(tester);
    expect(logTime.value, DateTime(2026, 12, 12, 0, 30));

    await tester.tap(find.bySemanticsIdentifier('meal-detail-add'));
    await tester.pumpAndSettle();
    expect(bloc.days, [DateTime(2026, 12, 12, 0, 30)]);
  });
}
