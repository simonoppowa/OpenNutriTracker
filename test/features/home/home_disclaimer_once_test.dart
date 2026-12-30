import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/disclaimer_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/no_weight_export.dart';
import '../../helpers/test_l10n.dart';

/// Loads the way the real one does, and asks for the disclaimer until it is
/// accepted.
class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  DateTime get currentDay => DateTime(2026, 10, 4);

  final _states = StreamController<HomeState>.broadcast();
  final saved = <bool>[];

  @override
  late HomeState state = _loaded(showDisclaimer: true);

  @override
  Stream<HomeState> get stream => _states.stream;

  @override
  void add(HomeEvent event) {
    _states.add(state = HomeLoadingState());
    _states.add(state = _loaded(showDisclaimer: !saved.contains(true)));
  }

  @override
  void saveConfigData(bool acceptedDisclaimer) => saved.add(acceptedDisclaimer);
}

class _FakeFastingBloc extends Fake implements FastingBloc {
  @override
  FastingState get state => const FastingInitial();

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

HomeLoadedState _loaded({required bool showDisclaimer}) => HomeLoadedState(
  showDisclaimerDialog: showDisclaimer,
  totalKcalDaily: 2000,
  totalKcalLeft: 1500,
  totalKcalSupplied: 500,
  totalKcalBurned: 0,
  totalCarbsIntake: 0,
  totalFatsIntake: 0,
  totalProteinsIntake: 0,
  totalCarbsGoal: 250,
  totalFatsGoal: 70,
  totalProteinsGoal: 90,
  userActivityList: const [],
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

final _disclaimer = find.byType(DisclaimerDialog, skipOffstage: false);

/// Home is built again for more than new data, for example on every frame of
/// a theme change. The first start must still ask only once.
void main() {
  late _FakeHomeBloc homeBloc;
  late ValueNotifier<ThemeMode> theme;

  setUp(() {
    homeBloc = _FakeHomeBloc();
    theme = ValueNotifier(ThemeMode.light);
    locator
      ..registerSingleton<HomeBloc>(homeBloc)
      ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerFactory<FastingBloc>(_FakeFastingBloc.new);
  });
  tearDown(() async => locator.reset());

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: ValueListenableBuilder(
          valueListenable: theme,
          builder: (_, mode, _) => MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            themeMode: mode,
            home: const Scaffold(body: HomePage()),
          ),
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('a theme change on the first start opens one disclaimer', (
    tester,
  ) async {
    await pumpHome(tester);
    theme.value = ThemeMode.dark;
    await settle(tester);

    expect(_disclaimer, findsOneWidget);

    await tester.tap(find.text(l10nEn.disclaimerAcknowledgeLabel));
    await settle(tester);

    expect(_disclaimer, findsNothing);
    expect(homeBloc.saved, [true]);
  });

  testWidgets('a reload while it is open does not open a second one', (
    tester,
  ) async {
    await pumpHome(tester);
    await settle(tester);
    homeBloc.add(const LoadItemsEvent());
    await settle(tester);

    expect(_disclaimer, findsOneWidget);
  });

  testWidgets('closed without accepting, it comes back with the next load', (
    tester,
  ) async {
    await pumpHome(tester);
    await settle(tester);
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);
    expect(_disclaimer, findsNothing);
    expect(homeBloc.saved, isEmpty);

    homeBloc.add(const LoadItemsEvent());
    await settle(tester);

    expect(_disclaimer, findsOneWidget);
  });
}
