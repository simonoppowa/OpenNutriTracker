import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_vertial_list.dart';
import 'package:opennutritracker/core/presentation/widgets/disclaimer_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/dashboard_widget.dart';
import 'package:opennutritracker/features/home/presentation/widgets/fasting_home_chip.dart';
import 'package:opennutritracker/features/home/presentation/widgets/first_log_hint.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_water_widget.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/fake_kept_barcodes.dart';
import '../../../helpers/no_health_export.dart';
import '../../../helpers/test_l10n.dart';

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  DateTime currentDay = DateTime(2026, 1, 1);

  _FakeHomeBloc(this.state);

  final List<int> addedMl = [];
  int undoCalls = 0;
  bool hasEntryToUndo = true;
  final _states = StreamController<HomeState>.broadcast();

  @override
  HomeState state;

  @override
  Stream<HomeState> get stream => _states.stream;

  void show(HomeState next) => _states.add(state = next);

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

/// Idle until its load finishes, like the real one.
class _FakeFastingBloc extends Fake implements FastingBloc {
  _FakeFastingBloc(this._loaded);

  final FastingState _loaded;

  @override
  FastingState state = const FastingIdle();

  @override
  Stream<FastingState> get stream async* {
    yield state = _loaded;
  }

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
  double macroIntake = 0,
  bool showDisclaimerDialog = false,
  BodyWeightUnit bodyWeightUnit = BodyWeightUnit.kg,
  List<IntakeEntity> breakfastIntakeList = const [],
}) => HomeLoadedState(
  showDisclaimerDialog: showDisclaimerDialog,
  totalKcalDaily: 2000,
  totalKcalLeft: 1500,
  totalKcalSupplied: 500,
  totalKcalBurned: 0,
  totalCarbsIntake: macroIntake,
  totalFatsIntake: macroIntake,
  totalProteinsIntake: macroIntake,
  totalCarbsGoal: 250,
  totalFatsGoal: 70,
  totalProteinsGoal: 90,
  userActivityList: const [],
  breakfastIntakeList: breakfastIntakeList,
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

final _porridge = IntakeEntity(
  id: 'porridge',
  unit: 'g',
  amount: 150,
  type: IntakeTypeEntity.breakfast,
  dateTime: DateTime(2026, 1, 1, 8),
  meal: MealEntity(
    code: 'porridge',
    name: 'Porridge',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity.empty(),
    source: MealSourceEntity.custom,
  ),
);

final _fast = FastingActive(
  session: FastingSessionEntity(
    id: 'fast',
    startedAt: DateTime(2026, 1, 1, 20),
    targetDurationMinutes: 36 * 60,
  ),
  now: DateTime(2026, 1, 1, 21),
);

/// What the system takes from the top and the bottom of a phone's screen.
typedef _Bars = ({double top, double bottom});

const _noBars = (top: 0.0, bottom: 0.0);
const _homeButtonIphone = (top: 20.0, bottom: 0.0);
const _notchIphone = (top: 59.0, bottom: 34.0);
const _smallNotchIphone = (top: 50.0, bottom: 34.0);
const _androidGestures = (top: 24.0, bottom: 24.0);
const _androidButtons = (top: 24.0, bottom: 48.0);

final _addButton = find.byType(FloatingActionButton);
final _dashboard = find.byType(DashboardWidget);
final _hint = find.byType(FirstLogHint);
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

  void setScreen(WidgetTester tester, Size size, _Bars bars) {
    final padding = FakeViewPadding(top: bars.top, bottom: bars.bottom);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size
      ..padding = padding
      ..viewPadding = padding;
    addTearDown(tester.view.reset);
  }

  /// Home between the bars that MainScreen puts around it.
  Future<void> pumpHome(
    WidgetTester tester, {
    Size size = const Size(360, 640),
    _Bars bars = _noBars,
    double textScale = 1,
    HomeLoadedState? state,
    FastingState fasting = const FastingIdle(),
    Locale? locale,
  }) async {
    setScreen(tester, size, bars);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    homeBloc = _FakeHomeBloc(state ?? _state());
    await locator.reset();
    locator
      ..registerSingleton<HomeBloc>(homeBloc)
      ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
      ..registerSingleton<ExportDiaryToHealthUsecase>(NoHealthExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerFactory<FastingBloc>(() => _FakeFastingBloc(fasting));

    await tester.pumpWidget(
      ChangeNotifierProvider(
        // A new page each time, also when one test shows two screens.
        key: UniqueKey(),
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          theme: buildAppTheme(AppPalette.light),
          locale: locale,
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            appBar: AppBar(),
            body: const HomePage(),
            floatingActionButton: FloatingActionButton(onPressed: () {}),
            floatingActionButtonLocation:
                FloatingActionButtonLocation.centerDocked,
            bottomNavigationBar: const BottomAppBar(height: 78),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool isUnderDashboard(WidgetTester tester) =>
      tester.getRect(_waterButton).top >= tester.getRect(_dashboard).bottom;

  /// The whole button shows, and the + button is not over it.
  void expectInReach(WidgetTester tester) {
    final button = tester.getRect(_waterButton);
    expect(
      button.top,
      greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
    );
    expect(
      button.bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(BottomAppBar)).top),
    );
    expect(button.overlaps(tester.getRect(_addButton)), isFalse);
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
    expect(button.left, greaterThanOrEqualTo(weight.right + Dimens.spacing8));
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
    final below = tester.getRect(_hint);
    expect(dashboard.top, 56, reason: 'the old chip row above it is gone');
    expect(below.top - dashboard.bottom, lessThanOrEqualTo(64));
  });

  testWidgets('works on a small phone', (tester) async {
    await pumpHome(tester, size: const Size(320, 568));

    expect(tester.takeException(), isNull);
    await openDialog(tester);
  });

  for (final (name, size, bars, textScale, under) in [
    ('393x852', const Size(393, 852), _notchIphone, 1.0, true),
    ('393x852', const Size(393, 852), _notchIphone, 1.3, false),
    ('393x852', const Size(393, 852), _notchIphone, 2.0, false),
    ('375x812', const Size(375, 812), _smallNotchIphone, 1.0, false),
    ('375x667', const Size(375, 667), _homeButtonIphone, 1.0, false),
    ('375x667', const Size(375, 667), _homeButtonIphone, 1.3, false),
    ('360x800', const Size(360, 800), _androidGestures, 1.0, false),
    ('360x800', const Size(360, 800), _androidButtons, 1.0, false),
    ('360x830', const Size(360, 830), _androidButtons, 1.0, true),
    ('412x915', const Size(412, 915), _androidButtons, 1.3, true),
    ('360x640', const Size(360, 640), _androidGestures, 1.0, false),
    ('360x640', const Size(360, 640), _androidButtons, 1.0, false),
    ('320x568', const Size(320, 568), _homeButtonIphone, 1.0, false),
    ('landscape', const Size(852, 393), _noBars, 1.0, false),
    ('tablet', const Size(800, 1280), _androidGestures, 1.0, true),
  ]) {
    for (final fasting in [const FastingIdle(), _fast]) {
      final running = fasting is FastingActive ? ', during a fast' : '';
      testWidgets('is ${under ? 'under' : 'above'} the dashboard and in reach '
          'at $name, ${bars.bottom} bar, ${textScale}x text$running', (
        tester,
      ) async {
        await pumpHome(
          tester,
          size: size,
          bars: bars,
          textScale: textScale,
          fasting: fasting,
        );
        expect(tester.takeException(), isNull);

        expect(isUnderDashboard(tester), under);
        expectInReach(tester);
      });
    }
  }

  testWidgets('keeps its old place at the top, before the dashboard', (
    tester,
  ) async {
    await pumpHome(
      tester,
      fasting: _fast,
      state: _state(breakfastIntakeList: [_porridge]),
    );

    final row = tester.getRect(_waterButton);
    final chip = tester.getRect(find.byType(FastingHomeChip));
    final dashboard = tester.getRect(_dashboard);
    expect(row.top, 56 + Dimens.spacing16);
    expect(chip.top, row.bottom + Dimens.spacing4);
    expect(dashboard.top, chip.bottom + Dimens.spacing8);
  });

  for (final (name, size, bars) in [
    ('402x874', const Size(402, 874), (top: 62.0, bottom: 34.0)),
    ('393x852', const Size(393, 852), _notchIphone),
    ('412x915', const Size(412, 915), _androidGestures),
    ('375x667', const Size(375, 667), _homeButtonIphone),
    ('360x800', const Size(360, 800), _androidButtons),
  ]) {
    testWidgets('the first-log hint shows without scrolling at $name', (
      tester,
    ) async {
      await pumpHome(tester, size: size, bars: bars);

      final hint = tester.getRect(_hint);
      expect(
        hint.top,
        greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
      );
      expect(
        hint.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(BottomAppBar)).top),
      );
      expect(hint.overlaps(tester.getRect(_addButton)), isFalse);
      expectInReach(tester);
    });
  }

  testWidgets('logging the first food does not move the water row', (
    tester,
  ) async {
    for (final (size, bars) in [
      (const Size(393, 852), _notchIphone),
      (const Size(360, 640), _androidButtons),
    ]) {
      await pumpHome(tester, size: size, bars: bars);
      final before = tester.getRect(_waterButton);
      expect(_hint, findsOneWidget);

      homeBloc.show(_state(breakfastIntakeList: [_porridge]));
      await tester.pumpAndSettle();
      expect(_hint, findsNothing);
      expect(tester.getRect(_waterButton), before, reason: '$size');
    }
  });

  testWidgets('the first-log hint leaves no gap once food is logged', (
    tester,
  ) async {
    await pumpHome(
      tester,
      size: const Size(393, 852),
      bars: _notchIphone,
      state: _state(breakfastIntakeList: [_porridge]),
    );

    expect(
      tester.getRect(find.byType(ActivityVerticalList)).top,
      tester.getRect(_waterButton).bottom + Dimens.spacing4,
    );
  });

  testWidgets('the first-log hint is one row right under the water row', (
    tester,
  ) async {
    for (final size in [const Size(393, 852), const Size(360, 640)]) {
      await pumpHome(tester, size: size);

      final hint = tester.getRect(_hint);
      expect(hint.top, tester.getRect(_waterButton).bottom + Dimens.spacing4);
      expect(hint.height, 48);
      expect(hint.width, size.width);
    }
  });

  for (final size in [const Size(393, 852), const Size(320, 568)]) {
    testWidgets('the first-log hint grows with 2x text at $size', (
      tester,
    ) async {
      await pumpHome(tester, size: size, textScale: 2);
      expect(tester.takeException(), isNull);

      final text = tester.getRect(find.text(l10nEn.homeFirstMealHint));
      final hint = tester.getRect(_hint);
      expect(hint.height, greaterThan(48));
      expect(hint.expandToInclude(text), hint);
      expect(tester.getRect(_dashboard).top, greaterThan(hint.bottom));
      expectInReach(tester);
    });
  }

  testWidgets('the first-log hint shows its whole text at 2x in German', (
    tester,
  ) async {
    // On the tall screen the hint is under the dashboard, before the meals.
    for (final (size, under) in [
      (const Size(360, 800), false),
      (const Size(360, 2000), true),
    ]) {
      await pumpHome(
        tester,
        size: size,
        textScale: 2,
        locale: const Locale('de'),
      );
      expect(tester.takeException(), isNull);
      expect(isUnderDashboard(tester), under);

      final text = find.descendant(of: _hint, matching: find.byType(Text));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      final whole = TextPainter(
        text: paragraph.text,
        textDirection: TextDirection.ltr,
        textScaler: paragraph.textScaler,
      )..layout(maxWidth: paragraph.size.width);
      addTearDown(whole.dispose);
      expect(whole.computeLineMetrics().length, greaterThanOrEqualTo(3));
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.size.height, greaterThanOrEqualTo(whole.height));

      final hint = tester.getRect(_hint);
      final lines = tester.getRect(text);
      expect(lines.top - hint.top, greaterThanOrEqualTo(Dimens.spacing4));
      expect(hint.bottom - lines.bottom, greaterThanOrEqualTo(Dimens.spacing4));
    }
  });

  testWidgets('the first-log hint starts at the right in a right-to-left '
      'language', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: FirstLogHint()),
        ),
      ),
    );

    final hint = tester.getRect(_hint);
    final icon = tester.getRect(find.byIcon(Icons.add_circle_outline_rounded));
    final text = tester.getRect(find.text(l10nEn.homeFirstMealHint));
    expect(icon.right, hint.right - Dimens.spacing16);
    expect(text.right, lessThan(icon.left));
    expect(text.left, greaterThanOrEqualTo(hint.left + Dimens.spacing16));
  });

  testWidgets('the first-log hint is read once, right after the water button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    for (final size in [const Size(393, 852), const Size(360, 640)]) {
      await pumpHome(tester, size: size, fasting: _fast);

      final nodes = tester.semantics.simulatedAccessibilityTraversal().toList();
      final water = nodes.indexWhere((n) => n.identifier == 'home-water-chip');
      expect(nodes[water + 1].label, l10nEn.homeFirstMealHint);
      expect(
        nodes.where((n) => n.label.contains(l10nEn.homeFirstMealHint)),
        hasLength(1),
      );
    }
    semantics.dispose();
  });

  group('the limit', () {
    /// The lowest screen on which the row still fits under the dashboard,
    /// read from a tall one with a fast running.
    Future<double> limit(WidgetTester tester, double textScale) async {
      await pumpHome(
        tester,
        size: const Size(393, 2000),
        textScale: textScale,
        fasting: _fast,
      );
      expect(isUnderDashboard(tester), isTrue);
      final rowBottom = tester.getRect(_waterButton).bottom + Dimens.spacing4;
      final addButton = tester.getRect(_addButton);
      return (rowBottom + 2000 - addButton.top).ceilToDouble();
    }

    for (final textScale in [1.0, 1.3]) {
      for (final fasting in [const FastingIdle(), _fast]) {
        testWidgets('is where the button meets the + button at ${textScale}x, '
            '${fasting.runtimeType}', (tester) async {
          final height = await limit(tester, textScale);

          await pumpHome(
            tester,
            size: Size(393, height),
            textScale: textScale,
            fasting: fasting,
          );
          expect(isUnderDashboard(tester), isTrue);
          expectInReach(tester);

          await pumpHome(
            tester,
            size: Size(393, height - 1),
            textScale: textScale,
            fasting: fasting,
          );
          expect(isUnderDashboard(tester), isFalse);
          expectInReach(tester);
        });
      }
    }

    // 1000 ml used to be wide enough to push the button to a second line.
    for (final (width, textScale) in [
      (393.0, 1.0),
      (360.0, 1.15),
      (393.0, 1.3),
    ]) {
      testWidgets('does not depend on the total at $width, ${textScale}x', (
        tester,
      ) async {
        for (final height in [2000.0, 560.0]) {
          await pumpHome(
            tester,
            size: Size(width, height),
            textScale: textScale,
            state: _state(waterMlToday: 0),
          );
          final before = tester.getRect(_waterButton);
          for (final total in [250, 750, 1000, 1750, 9750, 0]) {
            homeBloc.show(_state(waterMlToday: total));
            await tester.pumpAndSettle();
            expect(find.text(l10nEn.waterChipLabel(total, 1900)), findsOne);
            expect(tester.getRect(_waterButton), before, reason: '$total');
          }
        }
      });
    }

    testWidgets('does not depend on the total in fluid ounces', (tester) async {
      await pumpHome(
        tester,
        size: const Size(393, 852),
        state: _state(waterMlToday: 0, usesImperialUnits: true),
      );
      final before = tester.getRect(_waterButton);
      for (final total in [250, 1750, 4000]) {
        homeBloc.show(_state(waterMlToday: total, usesImperialUnits: true));
        await tester.pumpAndSettle();
        expect(tester.getRect(_waterButton), before, reason: '$total');
      }
    });
  });

  group('stays in its place', () {
    // A line more for a longer weight would push the button out of reach here.
    for (final (unit, weightsKg) in [
      (BodyWeightUnit.kg, [80.0, 80.1, 100.5, 200.8]),
      (BodyWeightUnit.lb, [40.0, 80.0, 88.1, 100.5]),
    ]) {
      testWidgets('while the weight in ${unit.name} changes', (tester) async {
        await pumpHome(
          tester,
          size: const Size(360, 830),
          bars: _androidButtons,
          state: _state(userWeightKg: 80, bodyWeightUnit: unit),
        );
        final before = tester.getRect(_waterButton);
        expect(isUnderDashboard(tester), isTrue);

        for (final weightKg in weightsKg) {
          homeBloc.show(_state(userWeightKg: weightKg, bodyWeightUnit: unit));
          await tester.pumpAndSettle();
          expect(tester.getRect(_waterButton), before, reason: '$weightKg');
        }
      });
    }

    // Screens on which a wrapped macro value or weight made the difference.
    for (final (size, bars, textScale, locale, unit, weightsKg) in [
      (
        const Size(360, 800),
        _androidGestures,
        1.15,
        const Locale('en'),
        BodyWeightUnit.kg,
        [80.0, 80.4],
      ),
      (
        const Size(390, 844),
        (top: 47.0, bottom: 34.0),
        1.3,
        const Locale('en'),
        BodyWeightUnit.kg,
        [80.0, 88.1],
      ),
      (
        const Size(384, 832),
        _androidGestures,
        1.3,
        const Locale('de'),
        BodyWeightUnit.kg,
        [80.0, 80.4],
      ),
      (
        const Size(412, 915),
        _androidButtons,
        1.5,
        const Locale('en'),
        BodyWeightUnit.st,
        [80.0, 88.1],
      ),
      (
        const Size(412, 915),
        _androidGestures,
        1.5,
        const Locale('de'),
        BodyWeightUnit.lb,
        [80.0, 80.1],
      ),
    ]) {
      testWidgets('at ${textScale}x text on $size in $locale, whatever food '
          'and weight are logged', (tester) async {
        await pumpHome(
          tester,
          size: size,
          bars: bars,
          textScale: textScale,
          locale: locale,
          state: _state(bodyWeightUnit: unit),
        );
        final before = tester.getRect(_waterButton);
        for (final weightKg in weightsKg) {
          for (final intake in [0.0, 60.0, 120.0, 300.0]) {
            homeBloc.show(
              _state(
                macroIntake: intake,
                userWeightKg: weightKg,
                bodyWeightUnit: unit,
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.getRect(_waterButton),
              before,
              reason: '$intake g, $weightKg kg',
            );
          }
        }
        expectInReach(tester);
      });
    }

    testWidgets('while food is logged', (tester) async {
      for (final (size, bars) in [
        (const Size(393, 852), _notchIphone),
        (const Size(360, 800), _androidButtons),
        (const Size(360, 640), _androidButtons),
      ]) {
        await pumpHome(tester, size: size, bars: bars);
        final before = tester.getRect(_waterButton);

        homeBloc.show(_state(macroIntake: 300));
        await tester.pumpAndSettle();
        expect(tester.getRect(_waterButton), before, reason: '$size');
      }
    });

    testWidgets('while the page scrolls away and back', (tester) async {
      for (final (size, under) in [
        (const Size(393, 852), true),
        (const Size(360, 640), false),
      ]) {
        await pumpHome(tester, size: size, fasting: _fast);
        final before = tester.getRect(_waterButton);
        expect(isUnderDashboard(tester), under);

        await tester.drag(find.byType(ListView).first, const Offset(0, -40));
        await tester.pump();
        expect(isUnderDashboard(tester), under);

        await tester.fling(
          find.byType(ListView).first,
          const Offset(0, -3000),
          3000,
        );
        await tester.pumpAndSettle();
        await tester.fling(
          find.byType(ListView).first,
          const Offset(0, 3000),
          3000,
        );
        // Every frame on the way back, also those before the fast is loaded.
        while (tester.binding.hasScheduledFrame) {
          await tester.pump(const Duration(milliseconds: 16));
          if (_waterButton.evaluate().isNotEmpty) {
            expect(isUnderDashboard(tester), under);
          }
        }
        expect(tester.getRect(_waterButton), before);
      }
    });

    testWidgets('while Home reloads during a fast', (tester) async {
      for (final size in [const Size(393, 852), const Size(360, 640)]) {
        await pumpHome(tester, size: size, fasting: _fast);
        final before = tester.getRect(_waterButton);
        final under = isUnderDashboard(tester);

        homeBloc.show(HomeLoadingState());
        await tester.pump();
        await tester.pump();
        expect(_waterButton, findsNothing);
        homeBloc.show(_state());
        await tester.pump();
        // From the first frame, before the fasting chip has loaded.
        while (_waterButton.evaluate().isEmpty) {
          await tester.pump();
        }
        expect(isUnderDashboard(tester), under);
        while (tester.binding.hasScheduledFrame) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(isUnderDashboard(tester), under);
        }
        expect(tester.getRect(_waterButton), before);
      }
    });

    testWidgets('while the keyboard opens and closes', (tester) async {
      await pumpHome(tester, size: const Size(393, 852), bars: _notchIphone);
      final before = tester.getRect(_waterButton);
      expect(isUnderDashboard(tester), isTrue);

      for (final keyboard in [40.0, 90.0, 150.0, 336.0, 150.0, 90.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pump();
        expect(tester.getRect(_waterButton), before, reason: '$keyboard');
      }
    });

    testWidgets('when Home first shows behind a keyboard, until it closes', (
      tester,
    ) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await pumpHome(tester, size: const Size(393, 852), bars: _notchIphone);
      expect(isUnderDashboard(tester), isFalse);

      // Closing passes a height at which the keyboard no longer covers Home.
      tester.view.viewInsets = const FakeViewPadding(bottom: 20);
      await tester.pump();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(isUnderDashboard(tester), isTrue);
      expectInReach(tester);
    });
  });

  testWidgets('changes place with the screen and the text size', (
    tester,
  ) async {
    await pumpHome(tester, size: const Size(393, 852), bars: _notchIphone);
    expect(isUnderDashboard(tester), isTrue);

    setScreen(tester, const Size(852, 393), _noBars);
    await tester.pumpAndSettle();
    expect(isUnderDashboard(tester), isFalse);

    setScreen(tester, const Size(393, 852), _notchIphone);
    await tester.pumpAndSettle();
    expect(isUnderDashboard(tester), isTrue);

    setScreen(tester, const Size(393, 500), _notchIphone);
    await tester.pumpAndSettle();
    expect(isUnderDashboard(tester), isFalse, reason: 'split screen');

    setScreen(tester, const Size(393, 852), _notchIphone);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await tester.pumpAndSettle();
    expect(isUnderDashboard(tester), isFalse);
  });

  // Home asks for the disclaimer each time its content is built.
  group('a new height does not build Home again', () {
    testWidgets('so rotating keeps one disclaimer', (tester) async {
      await pumpHome(
        tester,
        size: const Size(393, 852),
        state: _state(showDisclaimerDialog: true),
      );
      expect(find.byType(DisclaimerDialog), findsOneWidget);

      setScreen(tester, const Size(852, 393), _noBars);
      await tester.pumpAndSettle();
      setScreen(tester, const Size(393, 852), _noBars);
      await tester.pumpAndSettle();
      expect(find.byType(DisclaimerDialog), findsOneWidget);
    });

    testWidgets('so a dismissed disclaimer stays away', (tester) async {
      await pumpHome(
        tester,
        size: const Size(393, 852),
        state: _state(showDisclaimerDialog: true),
      );
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(DisclaimerDialog), findsNothing);

      for (final keyboard in [150.0, 336.0, 150.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();
      }
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester.pumpAndSettle();
      expect(find.byType(DisclaimerDialog), findsNothing);
    });

    testWidgets('while the keyboard opens and closes', (tester) async {
      await pumpHome(tester, size: const Size(393, 852), bars: _notchIphone);
      final dashboard = tester.widget(_dashboard);

      for (final keyboard in [40.0, 150.0, 336.0, 150.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pump();
        expect(tester.widget(_dashboard), same(dashboard));
      }
    });
  });

  for (final (size, order) in [
    (
      const Size(393, 852),
      [
        'home-fasting-chip',
        'home-kcal-gauge',
        'home-weight-chip',
        'home-water-chip',
      ],
    ),
    (
      const Size(360, 640),
      [
        'home-weight-chip',
        'home-water-chip',
        'home-fasting-chip',
        'home-kcal-gauge',
      ],
    ),
  ]) {
    testWidgets('is read once, in the order on screen, at $size', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpHome(tester, size: size, fasting: _fast);

      expect(
        tester.semantics
            .simulatedAccessibilityTraversal()
            .map((node) => node.identifier)
            .where(order.contains),
        order,
      );
      semantics.dispose();
    });
  }

  testWidgets('opens the dialog from both places', (tester) async {
    for (final size in [const Size(393, 852), const Size(360, 640)]) {
      await pumpHome(tester, size: size);
      final button = tester.getRect(_waterButton);
      expect(button.height, greaterThanOrEqualTo(Dimens.minTouchTarget));
      await openDialog(tester);
    }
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
  });
}
