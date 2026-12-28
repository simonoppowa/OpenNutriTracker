import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/add_item_bottom_sheet.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/quick_snack/presentation/widgets/quick_snack_panel.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

// #1677 on the real main screen: a tap on + still opens the add sheet, and a
// long press opens the shares. test/features/quick_snack has the rest.

class _IdleHomeBloc extends Cubit<HomeState> implements HomeBloc {
  _IdleHomeBloc() : super(HomeLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleDiaryBloc extends Cubit<DiaryState> implements DiaryBloc {
  _IdleDiaryBloc() : super(DiaryLoadingState());

  @override
  DateTime currentDay = DateTime.now();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleProfileBloc extends Cubit<ProfileState> implements ProfileBloc {
  _IdleProfileBloc() : super(ProfileLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleTrendsBloc extends Cubit<TrendsState> implements TrendsBloc {
  _IdleTrendsBloc() : super(TrendsLoading());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  CalendarDayState get state => CalendarDayInitial();

  @override
  void add(CalendarDayEvent event) {}
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _NoWeightExport extends Fake implements ExportWeightsToHealthUsecase {
  @override
  Future<void> writePending() async {}
}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(0);
}

class _FakeConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

void main() {
  late List<ScannerScreenArguments> scanners;

  setUp(() {
    scanners = [];
    locator
      ..registerSingleton<GetConfigUsecase>(_FakeConfig())
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(_IdleDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(_NoWeightExport())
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

  Future<void> pumpMainScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          routes: {
            NavigationOptions.scannerRoute: (context) {
              scanners.add(
                ModalRoute.of(context)!.settings.arguments!
                    as ScannerScreenArguments,
              );
              return const Scaffold(body: Text('scanner'));
            },
          },
          home: const MainScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  final fab = find.byType(FloatingActionButton);

  testWidgets('a tap on + still opens the add sheet', (tester) async {
    await pumpMainScreen(tester);
    await tester.tap(fab);
    await settle(tester);

    expect(find.byType(AddItemBottomSheet), findsOneWidget);
    expect(find.byType(QuickSnackPanel), findsNothing);
  });

  testWidgets('a long press on + leads to the scanner, on every tab', (
    tester,
  ) async {
    await pumpMainScreen(tester);
    for (final tab in ['nav-home', 'nav-diary', 'nav-trends', 'nav-you']) {
      scanners.clear();
      await tester.tap(find.bySemanticsIdentifier(tab));
      await settle(tester);
      await tester.longPress(fab);
      await settle(tester);
      expect(find.byType(AddItemBottomSheet), findsNothing);
      expect(find.byType(QuickSnackPanel), findsOneWidget);

      await tester.tap(find.text('½'));
      await settle(tester);
      expect(find.text('scanner'), findsOneWidget);
      // The scanner hands the food back and logs nothing itself.
      expect(scanners.last.pickMode, isTrue);

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await settle(tester);
    }
  });
}
