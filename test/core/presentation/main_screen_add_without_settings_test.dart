import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/add_item_bottom_sheet.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/quick_snack/presentation/widgets/quick_snack_panel.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/no_weight_export.dart';
import '../../helpers/test_l10n.dart';

// The + button did nothing at all when the settings could not be read.

class _IdleHomeBloc extends Cubit<HomeState> implements HomeBloc {
  _IdleHomeBloc() : super(HomeLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleProfileBloc extends Cubit<ProfileState> implements ProfileBloc {
  _IdleProfileBloc() : super(ProfileLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleTrendsBloc extends Cubit<TrendsState> implements TrendsBloc {
  _IdleTrendsBloc() : super(const TrendsLoading());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LoadedDiaryBloc extends Cubit<DiaryState> implements DiaryBloc {
  _LoadedDiaryBloc() : super(const DiaryLoadedState({}, false));

  @override
  DateTime currentDay = DateUtils.dateOnly(DateTime.now());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleCalendarDayBloc extends Cubit<CalendarDayState>
    implements CalendarDayBloc {
  _IdleCalendarDayBloc() : super(CalendarDayInitial());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(0);
}

class _Config extends Fake implements GetConfigUsecase {
  bool fails = false;

  /// Holds the next reads up until completed.
  Completer<void>? gate;

  // Nothing here is what the sheet falls back to: only Snack is switched on.
  @override
  Future<ConfigEntity> getConfig() async {
    await gate?.future;
    if (fails) throw StateError('box closed');
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      showActivityTracking: false,
      usesImperialFoodUnits: true,
      mealKcalSharesPct: {
        for (final key in [
          ConfigEntity.mealKeyBreakfast,
          ConfigEntity.mealKeyLunch,
          ConfigEntity.mealKeyDinner,
        ])
          key: 0,
        ConfigEntity.mealKeySnack: 100,
      },
    );
  }
}

void main() {
  late _Config config;
  late List<LogRecord> errors;
  late List<RouteSettings> opened;

  setUp(() {
    config = _Config();
    opened = [];
    errors = [];
    final subscription = Logger.root.onRecord
        .where((record) => record.error != null)
        .listen(errors.add);
    addTearDown(subscription.cancel);
    locator
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(_LoadedDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_IdleCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
      ..registerSingleton<ProfileBloc>(_IdleProfileBloc())
      ..registerSingleton<TrendsBloc>(_IdleTrendsBloc());
  });

  tearDown(() async => locator.reset());

  // The idle tabs show a spinner that never ends, so nothing can settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpMainScreen(WidgetTester tester, {Key? key}) async {
    tester.view.physicalSize = const Size(540, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: MainScreen(key: key),
          onGenerateRoute: (settings) {
            opened.add(settings);
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const Scaffold(),
            );
          },
        ),
      ),
    );
    await settle(tester);
  }

  Finder id(String identifier) => find.bySemanticsIdentifier(identifier);
  final fab = find.byType(FloatingActionButton);
  final sheet = find.byType(AddItemBottomSheet);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('a tap opens the sheet with its defaults and logs the error '
      'once', (tester) async {
    await pumpMainScreen(tester);
    config.fails = true;
    await tap(tester, fab);

    final shown = tester.widget<AddItemBottomSheet>(sheet);
    expect(shown.showActivityTracking, isTrue);
    expect(shown.usesImperialUnits, isFalse);
    // It could name a meal the user has switched off.
    expect(shown.suggestedType, isNull);
    expect(id('add-item-suggested-chip'), findsNothing);
    expect(errors.single.error, isA<StateError>());
    expect(errors.single.stackTrace, isNotNull);

    await tap(tester, id('add-item-breakfast'));
    final arguments = opened.single.arguments! as AddMealScreenArguments;
    expect(opened.single.name, NavigationOptions.addMealRoute);
    expect(arguments.mealType, AddMealType.breakfastType);
    expect(DateUtils.isSameDay(arguments.day, DateTime.now()), isTrue);
  });

  testWidgets('it still opens the second time, and follows the settings once '
      'they can be read', (tester) async {
    await pumpMainScreen(tester);
    config.fails = true;
    for (var i = 0; i < 2; i++) {
      await tap(tester, fab);
      expect(sheet, findsOneWidget);
      await tap(tester, id('add-item-close'));
      expect(sheet, findsNothing);
    }

    config.fails = false;
    await tap(tester, fab);
    final shown = tester.widget<AddItemBottomSheet>(sheet);
    expect(shown.showActivityTracking, isFalse);
    expect(shown.usesImperialUnits, isTrue);
    expect(shown.suggestedType, IntakeTypeEntity.snack);
  });

  testWidgets('the picked day of the Diary is kept', (tester) async {
    await pumpMainScreen(tester);
    await tap(tester, id('nav-diary'));
    final pastDay = DateUtils.addDaysToDate(
      DateUtils.dateOnly(DateTime.now()),
      -3,
    );
    tester
        .widget<DiaryTableCalendar>(find.byType(DiaryTableCalendar))
        .onDateSelected(pastDay, const {});
    await settle(tester);

    config.fails = true;
    await tap(tester, fab);
    await tap(tester, id('add-item-lunch'));
    expect((opened.single.arguments! as AddMealScreenArguments).day, pastDay);
  });

  testWidgets('a read that fails after a profile switch opens nothing on the '
      'new screen', (tester) async {
    await pumpMainScreen(tester, key: const ValueKey('first profile'));
    final gate = config.gate = Completer();
    await tap(tester, fab);
    expect(sheet, findsNothing);

    // The switch replaces the main screen.
    config.gate = null;
    await pumpMainScreen(tester, key: const ValueKey('second profile'));
    config.fails = true;
    gate.complete();
    await settle(tester);
    expect(errors, hasLength(1));
    expect(sheet, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long press opens the quick snack', (tester) async {
    await pumpMainScreen(tester);
    config.fails = true;
    await tester.longPress(fab);
    await settle(tester);
    expect(find.byType(QuickSnackPanel), findsOneWidget);
    expect(sheet, findsNothing);

    await tap(tester, find.text('½'));
    expect(opened.single.name, NavigationOptions.scannerRoute);
    expect(errors, isEmpty);
  });

  testWidgets('a screen reader opens both', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpMainScreen(tester);
    config.fails = true;
    final node = find.semantics
        .byPredicate(
          (node) =>
              !node.isMergedIntoParent &&
              node.getSemanticsData().identifier == 'fab-add-item',
        )
        .evaluate()
        .single;

    node.owner!.performAction(node.id, SemanticsAction.tap);
    await settle(tester);
    expect(sheet, findsOneWidget);
    await tap(tester, id('add-item-close'));

    node.owner!.performAction(
      node.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(
        CustomSemanticsAction(label: l10nEn.quickSnackTitle),
      ),
    );
    await settle(tester);
    expect(find.byType(QuickSnackPanel), findsOneWidget);
    handle.dispose();
  });
}
