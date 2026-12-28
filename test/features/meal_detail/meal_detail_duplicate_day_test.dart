import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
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
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';

/// The "already added" warning goes by the day the food would be logged to,
/// which is the day the Diary files it under: "Day starts at" included, and
/// not always today.
///
/// The sheet's `day` is a clock reading when it was opened from Home or the
/// + button, and a midnight label when it was opened from a day in the Diary.

const _todayText =
    'This food has already been added to this meal today. Add it again?';
const _otherDayText =
    'This food has already been added to this meal on the selected day. '
    'Add it again?';

class _FakeAddIntakeUsecase extends Fake implements AddIntakeUsecase {}

class _FakeAddTrackedDayUsecase extends Fake implements AddTrackedDayUsecase {}

class _FakeGetKcalGoalUsecase extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoalUsecase extends Fake implements GetMacroGoalUsecase {}

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeProductsRepository extends Fake implements ProductsRepository {}

class _FakeRemoteSearchCacheDataSource extends Fake
    implements RemoteSearchCacheDataSource {}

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

/// Counts the intakes it is asked to store.
class _CountingMealDetailBloc extends MealDetailBloc {
  _CountingMealDetailBloc()
    : super(
        _FakeAddIntakeUsecase(),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        _FakeProductsRepository(),
        _FakeRemoteSearchCacheDataSource(),
      );

  var saves = 0;

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) async {
    saves++;
    return true;
  }
}

const _toast = MealEntity(
  code: 'toast',
  name: 'Toast',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

void main() {
  var boxTag = 0;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  /// Logs Toast at [logged], then taps Add on Toast for [day] at [now].
  Future<_CountingMealDetailBloc> addAgain(
    WidgetTester tester, {
    required DateTime logged,
    required DateTime day,
    required DateTime now,
    int startHours = 0,
    int startMinutes = 0,
    IntakeTypeEntity type = IntakeTypeEntity.snack,
    Locale locale = const Locale('en'),
  }) async {
    DayBoundaryCalc.clock = () => now;
    final tag = boxTag++;
    final db = FakeHiveDBProvider(
      configBox: await Hive.openBox<ConfigDBO>(
        'duplicate_day_config_$tag',
        bytes: Uint8List(0),
      ),
      intakeBox: await Hive.openBox<IntakeDBO>(
        'duplicate_day_intake_$tag',
        bytes: Uint8List(0),
      ),
    );
    final configSource = ConfigDataSource(db);
    await configSource.initializeConfig();
    await configSource.setConfigDayStartOffsetHours(startHours);
    await configSource.setConfigDayStartOffsetMinutes(startMinutes);
    final intakes = IntakeRepository(IntakeDataSource(db));
    await intakes.addIntake(
      IntakeEntity(
        id: 'logged',
        unit: 'g',
        amount: 50,
        type: type,
        meal: _toast,
        dateTime: logged,
      ),
    );
    locator
      ..registerSingleton<GetConfigUsecase>(
        GetConfigUsecase(ConfigRepository(configSource)),
      )
      ..registerSingleton<GetIntakeUsecase>(
        GetIntakeUsecase(
          intakes,
          RecipeRepository(RecipeDataSource(db)),
          HiddenRecentDataSource(db),
        ),
      )
      ..registerFactory<HomeBloc>(_FakeHomeBloc.new)
      ..registerFactory<DiaryBloc>(_FakeDiaryBloc.new)
      ..registerFactory<CalendarDayBloc>(_FakeCalendarDayBloc.new);

    final bloc = _CountingMealDetailBloc();
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: MealDetailBottomSheet(
            product: _toast,
            day: day,
            intakeTypeEntity: type,
            quantityTextController: TextEditingController(text: '100'),
            mealDetailBloc: bloc,
            selectedUnit: 'g',
            onQuantityOrUnitChanged: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    return bloc;
  }

  void expectWarning(_CountingMealDetailBloc bloc, String text) {
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(text), findsOneWidget);
    expect(bloc.saves, 0);
  }

  void expectAdded(_CountingMealDetailBloc bloc) {
    expect(find.byType(AlertDialog), findsNothing);
    expect(bloc.saves, 1);
  }

  group('with the day starting at 04:00', () {
    for (final type in IntakeTypeEntity.values) {
      testWidgets('at 02:00, a ${type.name} food of the evening before is '
          'already in today', (tester) async {
        final now = DateTime(2026, 10, 11, 2);
        final bloc = await addAgain(
          tester,
          logged: DateTime(2026, 10, 10, 21),
          day: now,
          now: now,
          startHours: 4,
          type: type,
        );
        expectWarning(bloc, _todayText);
      });

      testWidgets('in the evening, a ${type.name} food of 02:00 belongs to '
          'the day before', (tester) async {
        final now = DateTime(2026, 10, 11, 20);
        final bloc = await addAgain(
          tester,
          logged: DateTime(2026, 10, 11, 2),
          day: now,
          now: now,
          startHours: 4,
          type: type,
        );
        expectAdded(bloc);
      });
    }

    testWidgets('a food of 02:00 is found on the Diary day it is listed on', (
      tester,
    ) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime(2026, 10, 11, 2),
        day: DateTime.utc(2026, 10, 10),
        now: DateTime(2026, 10, 11, 20),
        startHours: 4,
      );
      expectWarning(bloc, _otherDayText);
    });

    testWidgets('a food of 02:00 is not found on the Diary day after it', (
      tester,
    ) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime(2026, 10, 11, 2),
        day: DateTime.utc(2026, 10, 11),
        now: DateTime(2026, 10, 11, 20),
        startHours: 4,
      );
      expectAdded(bloc);
    });

    testWidgets('a Diary day is not moved back by the day start', (
      tester,
    ) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime.utc(2026, 10, 11),
        day: DateTime(2026, 10, 11),
        now: DateTime(2026, 10, 11, 20),
        startHours: 4,
      );
      expectWarning(bloc, _todayText);
    });

    testWidgets('at 02:00, the day before is still today in the Diary', (
      tester,
    ) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime(2026, 10, 10, 12),
        day: DateTime(2026, 10, 10),
        now: DateTime(2026, 10, 11, 2),
        startHours: 4,
      );
      expectWarning(bloc, _todayText);
    });

    testWidgets('at 02:00, the date on the clock is not today yet', (
      tester,
    ) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime.utc(2026, 10, 11),
        day: DateTime.utc(2026, 10, 11),
        now: DateTime(2026, 10, 11, 2),
        startHours: 4,
      );
      expectWarning(bloc, _otherDayText);
    });
  });

  testWidgets('the minutes of the day start count too', (tester) async {
    final now = DateTime(2026, 10, 11, 4, 15);
    final bloc = await addAgain(
      tester,
      logged: DateTime(2026, 10, 10, 21),
      day: now,
      now: now,
      startHours: 4,
      startMinutes: 30,
    );
    expectWarning(bloc, _todayText);
  });

  group('with the day starting at midnight', () {
    final now = DateTime(2026, 10, 11, 20);

    testWidgets('a food of 02:00 is already in today', (tester) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime(2026, 10, 11, 2),
        day: now,
        now: now,
      );
      expectWarning(bloc, _todayText);
    });

    testWidgets('at 02:00, a food of the evening before is not', (
      tester,
    ) async {
      final night = DateTime(2026, 10, 11, 2);
      final bloc = await addAgain(
        tester,
        logged: DateTime(2026, 10, 10, 21),
        day: night,
        now: night,
      );
      expectAdded(bloc);
    });

    testWidgets('on a past day, the text does not say today', (tester) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime(2026, 10, 8, 12),
        day: DateTime.utc(2026, 10, 8),
        now: now,
      );
      expectWarning(bloc, _otherDayText);
    });

    testWidgets('on a planned day, the text does not say today', (
      tester,
    ) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime.utc(2026, 10, 13),
        day: DateTime.utc(2026, 10, 13),
        now: now,
      );
      expectWarning(bloc, _otherDayText);
    });

    testWidgets('today keeps its translation', (tester) async {
      final bloc = await addAgain(
        tester,
        logged: DateTime(2026, 10, 11, 8),
        day: now,
        now: now,
        locale: const Locale('de'),
      );
      expectWarning(
        bloc,
        'Dieses Lebensmittel wurde heute bereits zu dieser Mahlzeit '
        'hinzugefügt. Erneut hinzufügen?',
      );
    });
  });
}
