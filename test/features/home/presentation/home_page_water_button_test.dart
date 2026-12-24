import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_vertial_list.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/dashboard_widget.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_water_widget.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

class _FakeHomeBloc extends Fake implements HomeBloc {
  _FakeHomeBloc(this.state);

  final List<int> addedMl = [];
  int undoCalls = 0;
  bool hasEntryToUndo = true;

  @override
  final HomeState state;

  @override
  Stream<HomeState> get stream => const Stream.empty();

  @override
  void add(HomeEvent event) {}

  @override
  Future<void> addWaterIntake(int amountMl) async => addedMl.add(amountMl);

  @override
  Future<bool> undoLastWaterIntake() async {
    undoCalls++;
    return hasEntryToUndo;
  }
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

HomeLoadedState _state({
  int waterMlToday = 750,
  int waterGoalMl = 1900,
  bool usesImperialUnits = false,
  double userWeightKg = 80,
  BodyWeightUnit bodyWeightUnit = BodyWeightUnit.kg,
}) => HomeLoadedState(
  showDisclaimerDialog: false,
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
  usesImperialUnits: usesImperialUnits,
  bodyWeightUnit: bodyWeightUnit,
  userWeightKg: userWeightKg,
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
  waterMlToday: waterMlToday,
  waterGoalMl: waterGoalMl,
  waterIntakes: const [],
);

final _waterButton = find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == 'home-water-chip',
);

void main() {
  late _FakeHomeBloc homeBloc;

  // Label widths only mean something in the app's own font.
  setUpAll(() async {
    final font = File('fonts/Nunito.ttf').readAsBytes();
    await (FontLoader(
      'Nunito',
    )..addFont(font.then(ByteData.sublistView))).load();
  });

  tearDown(() async => locator.reset());

  /// Home between an app bar and the bottom bar, as MainScreen lays it out.
  Future<void> pumpHome(
    WidgetTester tester, {
    Size size = const Size(360, 640),
    double textScale = 1,
    HomeLoadedState? state,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    homeBloc = _FakeHomeBloc(state ?? _state());
    locator
      ..registerSingleton<HomeBloc>(homeBloc)
      ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerFactory<FastingBloc>(_FakeFastingBloc.new);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          theme: buildAppTheme(AppPalette.light),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            appBar: AppBar(),
            body: const HomePage(),
            bottomNavigationBar: const SizedBox(height: 78),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openDialog(WidgetTester tester) async {
    await tester.tap(_waterButton);
    await tester.pumpAndSettle();
    expect(find.byType(LogWaterDialog), findsOneWidget);
  }

  testWidgets('sits between the dashboard and the meals', (tester) async {
    await pumpHome(tester, size: const Size(400, 900));

    final button = tester.getRect(_waterButton);
    expect(
      button.top,
      greaterThanOrEqualTo(tester.getRect(find.byType(DashboardWidget)).bottom),
    );
    expect(
      button.bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byType(ActivityVerticalList).first).top,
      ),
    );
    expect(button.center.dy, greaterThan(900 / 2));
    expect(_waterButton.hitTestable(), findsOneWidget);
  });

  testWidgets('is a full touch target that reaches the screen margin', (
    tester,
  ) async {
    await pumpHome(tester, size: const Size(400, 900));

    final button = tester.getRect(_waterButton);
    final weight = tester.getRect(find.byType(QuickWeightWidget));
    expect(button.height, greaterThanOrEqualTo(Dimens.minTouchTarget));
    expect(button.right, 400 - Dimens.spacing16);
    expect(button.left, greaterThanOrEqualTo(weight.right + Dimens.spacing12));
    expect(button.width, greaterThan(168), reason: 'its width as a chip');
  });

  testWidgets('is one tappable node as large as the button', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpHome(tester, size: const Size(400, 900));

    final node = tester.getSemantics(
      find.text(l10nEn.waterChipLabel(750, 1900)),
    );
    expect(node.identifier, 'home-water-chip');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(node.rect.size, tester.getSize(_waterButton));
    semantics.dispose();
  });

  testWidgets('every part of the button opens the dialog', (tester) async {
    await pumpHome(tester, size: const Size(400, 900));
    final button = tester.getRect(_waterButton);

    for (final at in [
      button.centerLeft + const Offset(8, 0),
      button.centerRight - const Offset(8, 0),
      button.topCenter + const Offset(0, 4),
      button.bottomCenter - const Offset(0, 4),
    ]) {
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(find.byType(LogWaterDialog), findsOneWidget, reason: '$at');
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
    }
    expect(homeBloc.addedMl, isEmpty);
  });

  // There is no setting that turns water off, so someone who does not track
  // it is someone with nothing logged.
  testWidgets('takes no more than one row when no water is logged', (
    tester,
  ) async {
    await pumpHome(
      tester,
      size: const Size(400, 900),
      state: _state(waterMlToday: 0),
    );

    expect(find.text(l10nEn.waterChipLabel(0, 1900)), findsOneWidget);
    final dashboard = tester.getRect(find.byType(DashboardWidget));
    final below = tester.getRect(find.byType(EmptyHint));
    expect(dashboard.top, 56, reason: 'the old chip row above it is gone');
    expect(below.top - dashboard.bottom, lessThanOrEqualTo(64));
  });

  testWidgets('works on a small phone', (tester) async {
    await pumpHome(tester, size: const Size(320, 568));

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(_waterButton, 50);
    await tester.pumpAndSettle();
    await openDialog(tester);
  });

  // The total used to shrink and lose its unit beside a wide weight chip.
  for (final (width, textScale, unit) in [
    (320.0, 1.0, BodyWeightUnit.kg),
    (320.0, 1.0, BodyWeightUnit.st),
    (360.0, 1.0, BodyWeightUnit.st),
    (393.0, 1.15, BodyWeightUnit.st),
    (393.0, 1.3, BodyWeightUnit.kg),
    (320.0, 1.3, BodyWeightUnit.st),
  ]) {
    testWidgets('shows the whole total at $width wide, ${textScale}x text, '
        'weight in ${unit.name}', (tester) async {
      await pumpHome(
        tester,
        size: Size(width, 900),
        textScale: textScale,
        state: _state(
          waterMlToday: 1750,
          waterGoalMl: 1900,
          userWeightKg: 88.1,
          bodyWeightUnit: unit,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(_waterButton, 50);

      final label = find.text(l10nEn.waterChipLabel(1750, 1900));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: label, matching: find.byType(RichText)),
      );
      final themed = Theme.of(tester.element(label)).textTheme.labelLarge!;
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        tester.widget<Text>(label).style!.fontSize,
        themed.fontSize! * textScale,
      );

      final button = tester.getRect(_waterButton);
      expect(button.left, greaterThanOrEqualTo(Dimens.spacing16));
      expect(button.right, lessThanOrEqualTo(width - Dimens.spacing16));
      expect(
        button.overlaps(tester.getRect(find.byType(QuickWeightWidget))),
        isFalse,
      );
    });
  }

  // On its own: the dashboard's calorie number overflows at this size.
  testWidgets('fits a line of a small phone at 2x text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppPalette.light),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(Dimens.spacing16),
            child: Align(
              child: QuickWaterWidget(waterMlToday: 12500, waterGoalMl: 10000),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(l10nEn.waterChipLabel(12500, 10000)),
        matching: find.byType(RichText),
      ),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  group('the dialog it opens', () {
    testWidgets('logs the chosen amount', (tester) async {
      await pumpHome(tester, size: const Size(400, 900));
      await openDialog(tester);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(homeBloc.addedMl, [250]);
      expect(find.byType(LogWaterDialog), findsNothing);
    });

    testWidgets('undoes the last entry', (tester) async {
      await pumpHome(tester, size: const Size(400, 900));
      await openDialog(tester);
      await tester.tap(find.text(l10nEn.logWaterUndoLabel));
      await tester.pumpAndSettle();

      expect(homeBloc.undoCalls, 1);
      expect(find.text(l10nEn.logWaterNothingToUndoLabel), findsNothing);
    });

    testWidgets('says so when there is nothing to undo', (tester) async {
      await pumpHome(tester, size: const Size(400, 900));
      homeBloc.hasEntryToUndo = false;
      await openDialog(tester);
      await tester.tap(find.text(l10nEn.logWaterUndoLabel));
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.logWaterNothingToUndoLabel), findsOneWidget);
    });

    testWidgets('uses fluid ounces with imperial food units', (tester) async {
      await pumpHome(
        tester,
        size: const Size(400, 900),
        state: _state(usesImperialUnits: true),
      );
      expect(find.text(l10nEn.waterChipLabelFlOz(25, 64)), findsOneWidget);
      await openDialog(tester);

      expect(find.text(l10nEn.logWaterAmountLabelFlOz(8)), findsOneWidget);
    });
  });
}
