import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/widgets/macro_nutriments_widget.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/home/presentation/widgets/dashboard_widget.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

// Pins what the calorie gauge on Home and the macro rings in the Diary draw,
// and how they animate. The tests read the drawing calls, so they do not
// depend on which widget draws the ring.

typedef _Arc = ({
  Offset centre,
  double radius,
  double start,
  double sweep,
  int argb,
  double width,
  StrokeCap cap,
});

/// Records the track (a full circle) and the progress arc of one ring.
class _RingCanvas extends Fake implements Canvas {
  _Arc? track;
  _Arc? progress;

  @override
  void drawCircle(Offset c, double radius, Paint paint) {
    expect(track, isNull);
    expect(progress, isNull, reason: 'the track lies below the progress');
    expect(paint.style, PaintingStyle.stroke);
    track = (
      centre: c,
      radius: radius,
      start: 0,
      sweep: 2 * math.pi,
      argb: paint.color.toARGB32(),
      width: paint.strokeWidth,
      cap: paint.strokeCap,
    );
  }

  @override
  void drawArc(
    Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    Paint paint,
  ) {
    expect(progress, isNull);
    expect(useCenter, isFalse);
    expect(paint.style, PaintingStyle.stroke);
    expect(rect.width, rect.height);
    progress = (
      centre: rect.center,
      radius: rect.width / 2,
      start: startAngle,
      sweep: sweepAngle,
      argb: paint.color.toARGB32(),
      width: paint.strokeWidth,
      cap: paint.strokeCap,
    );
  }
}

final _gauge = find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.identifier == 'home-kcal-gauge',
  ),
  matching: find.byType(CustomPaint),
);

final _macroRings = find.descendant(
  of: find.byType(MacroNutrientsView),
  matching: find.byType(CustomPaint),
);

_RingCanvas _paint(WidgetTester tester, Finder ring) {
  final box = tester.renderObject<RenderCustomPaint>(ring);
  final canvas = _RingCanvas();
  box.painter!.paint(canvas, box.size);
  return canvas;
}

/// How full the ring is drawn, from 0 to 1.
double _filled(WidgetTester tester, Finder ring) =>
    _paint(tester, ring).progress!.sweep / (2 * math.pi);

List<double> _macrosFilled(WidgetTester tester) => [
  for (var i = 0; i < 3; i++) _filled(tester, _macroRings.at(i)),
];

Matcher _near(double value) => closeTo(value, 1e-6);

Widget _app(
  Widget child, {
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
}) => ChangeNotifierProvider(
  create: (_) => EnergyUnitProvider(usesKilojoules: false),
  child: MaterialApp(
    theme: ThemeData(brightness: brightness),
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    builder: (context, app) =>
        Directionality(textDirection: direction, child: app!),
    home: Scaffold(body: child),
  ),
);

Widget _dashboard({required double goal, required double left}) =>
    DashboardWidget(
      totalKcalSupplied: goal - left,
      totalKcalBurned: 0,
      totalKcalDaily: goal,
      totalKcalLeft: left,
      totalCarbsIntake: 0,
      totalFatsIntake: 0,
      totalProteinsIntake: 0,
      totalCarbsGoal: 375,
      totalFatsGoal: 69,
      totalProteinsGoal: 93,
    );

Widget _home(
  double left, {
  double goal = 2000,
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
}) => _app(
  SingleChildScrollView(
    child: _dashboard(goal: goal, left: left),
  ),
  brightness: brightness,
  direction: direction,
);

/// Three rings, each with its own intake and goal.
Widget _macros(
  List<(double, double)> values, {
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
}) => _app(
  MacroNutrientsView(
    totalCarbsIntake: values[0].$1,
    totalCarbsGoal: values[0].$2,
    totalFatsIntake: values[1].$1,
    totalFatsGoal: values[1].$2,
    totalProteinsIntake: values[2].$1,
    totalProteinsGoal: values[2].$2,
  ),
  brightness: brightness,
  direction: direction,
);

const _ms = Duration(milliseconds: 1);

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void main() {
  group('calorie gauge', () {
    for (final (name, goal, left, filled) in [
      ('nothing eaten', 2000.0, 2000.0, 0.0),
      ('part of the goal eaten', 2000.0, 1300.0, 0.35),
      ('goal reached', 2000.0, 0.0, 1.0),
      ('over the goal', 2000.0, -500.0, 1.0),
      ('more left than the goal', 2000.0, 2500.0, 0.0),
      // 0 / 0 is NaN, which clamps to the upper limit.
      ('goal of 0, nothing eaten', 0.0, 0.0, 1.0),
      ('goal of 0, something eaten', 0.0, -300.0, 1.0),
    ]) {
      testWidgets('$name: filled to $filled', (tester) async {
        await tester.pumpWidget(_home(left, goal: goal));

        // Right on the first frame, not animated up from 0.
        expect(_filled(tester, _gauge), _near(filled));
        await tester.pump(_ms * 400);
        expect(_filled(tester, _gauge), _near(filled));
        await tester.pumpAndSettle();
        expect(_filled(tester, _gauge), _near(filled));
        expect(tester.takeException(), isNull);
      });
    }

    for (final brightness in Brightness.values) {
      for (final (left, over) in [(1000.0, false), (-1.0, true)]) {
        testWidgets('colours and size in the ${brightness.name} theme, '
            '${over ? 'over' : 'under'} the goal', (tester) async {
          await tester.pumpWidget(_home(left, brightness: brightness));
          await tester.pumpAndSettle();

          final scheme = ThemeData(brightness: brightness).colorScheme;
          final palette = brightness == Brightness.dark
              ? AppPalette.dark
              : AppPalette.light;
          final ring = _paint(tester, _gauge);
          expect(tester.getSize(_gauge), const Size.square(180));
          expect(ring.track, (
            centre: const Offset(90, 90),
            radius: 82.0,
            start: 0.0,
            sweep: 2 * math.pi,
            argb: palette.surfaceMuted.toARGB32(),
            width: 16.0,
            cap: StrokeCap.round,
          ));
          final progress = ring.progress!;
          expect(progress.centre, const Offset(90, 90));
          expect(progress.radius, _near(82));
          expect(progress.start, _near(-math.pi / 2));
          expect(
            progress.argb,
            (over ? scheme.error : scheme.primary).toARGB32(),
          );
          expect(progress.width, 16);
          expect(progress.cap, StrokeCap.round);
        });
      }
    }

    testWidgets('a new value fills up again from 0 in 800 ms', (tester) async {
      await tester.pumpWidget(_home(1000));
      await tester.pumpAndSettle();

      await tester.pumpWidget(_home(500));
      expect(_filled(tester, _gauge), 0);

      for (final t in [0.25, 0.5, 0.75]) {
        await tester.pump(_ms * 200);
        expect(
          _filled(tester, _gauge),
          _near(AppMotion.emphasized.transform(t) * 0.75),
        );
      }
      await tester.pump(_ms * 200);
      expect(_filled(tester, _gauge), _near(0.75));
    });

    testWidgets('a value that changes during the animation starts over', (
      tester,
    ) async {
      await tester.pumpWidget(_home(1000));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_home(500));
      await tester.pump(_ms * 300);
      expect(_filled(tester, _gauge), greaterThan(0));

      await tester.pumpWidget(_home(1500));
      expect(_filled(tester, _gauge), 0);
      await tester.pump(_ms * 400);
      expect(
        _filled(tester, _gauge),
        _near(AppMotion.emphasized.transform(0.5) * 0.25),
      );
      await tester.pump(_ms * 400);
      expect(_filled(tester, _gauge), _near(0.25));
    });

    testWidgets(
      'a rebuild with the same value does not disturb the animation',
      (tester) async {
        await tester.pumpWidget(_home(1000));
        await tester.pumpAndSettle();
        await tester.pumpWidget(_home(500));
        await tester.pump(_ms * 400);

        await tester.pumpWidget(_home(500));
        expect(
          _filled(tester, _gauge),
          _near(AppMotion.emphasized.transform(0.5) * 0.75),
        );
        await tester.pump(_ms * 400);
        expect(_filled(tester, _gauge), _near(0.75));
      },
    );

    testWidgets('disappearing during the animation leaves nothing running', (
      tester,
    ) async {
      await tester.pumpWidget(_home(1000));
      await tester.pumpWidget(_home(500));
      await tester.pump(_ms * 100);

      await tester.pumpWidget(const SizedBox());

      expect(tester.takeException(), isNull);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('Reduce Motion shortens the animation to 5 %', (tester) async {
      _reduceMotion(tester);
      await tester.pumpWidget(_home(1000));
      await tester.pumpAndSettle();

      await tester.pumpWidget(_home(500));
      expect(_filled(tester, _gauge), 0);
      await tester.pump(_ms * 20);
      expect(
        _filled(tester, _gauge),
        _near(AppMotion.emphasized.transform(0.5) * 0.75),
      );
      await tester.pump(_ms * 20);
      expect(_filled(tester, _gauge), _near(0.75));
    });

    // Home is a lazy list. The gauge keeps its place in it, so scrolling back
    // up does not build Home's dashboard anew.
    testWidgets('survives being scrolled out of a list', (tester) async {
      await tester.pumpWidget(
        _app(
          ListView(
            children: [
              _dashboard(goal: 2000, left: 1000),
              const SizedBox(height: 5000),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = tester.state(find.byType(DashboardWidget));

      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byType(DashboardWidget), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pump();

      expect(tester.state(find.byType(DashboardWidget)), same(before));
    });

    testWidgets('gives way on a very narrow screen', (tester) async {
      await tester.binding.setSurfaceSize(const Size(240, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_home(1000));
      await tester.pumpAndSettle();

      // 240 less the card's margins, border and padding.
      expect(tester.getSize(_gauge), const Size(158, 180));
      final ring = _paint(tester, _gauge);
      expect(ring.track!.centre, const Offset(79, 90));
      expect(ring.track!.radius, 82);
    });

    testWidgets('fills clockwise in a right-to-left layout too', (
      tester,
    ) async {
      await tester.pumpWidget(_home(1300, direction: TextDirection.rtl));

      final progress = _paint(tester, _gauge).progress!;
      expect(progress.start, _near(-math.pi / 2));
      expect(progress.sweep, _near(0.35 * 2 * math.pi));
    });

    testWidgets('is announced as one button with its value', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_home(1300));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics && w.properties.identifier == 'home-kcal-gauge',
          ),
        ),
        isSemantics(
          identifier: 'home-kcal-gauge',
          label: '1300 kcal left',
          isButton: true,
          hasTapAction: true,
          children: const [],
        ),
      );
      handle.dispose();
    });
  });

  group('macro rings', () {
    testWidgets('are filled by intake over goal and stop at 0 and 1', (
      tester,
    ) async {
      await tester.pumpWidget(_macros([(0, 100), (35, 100), (100, 100)]));
      await tester.pumpAndSettle();
      expect(_macrosFilled(tester), [_near(0), _near(0.35), _near(1)]);

      await tester.pumpWidget(_macros([(250, 100), (-20, 100), (20, -100)]));
      await tester.pumpAndSettle();
      expect(_macrosFilled(tester), [_near(1), _near(0), _near(0)]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('are empty for a goal of 0, NaN and infinity', (tester) async {
      await tester.pumpWidget(_macros([(0, 0), (50, 0), (double.nan, 100)]));
      await tester.pumpAndSettle();
      expect(_macrosFilled(tester), [0, 0, 0]);

      await tester.pumpWidget(
        _macros([
          (50, double.nan),
          (double.infinity, 100),
          (50, double.infinity),
        ]),
      );
      await tester.pumpAndSettle();
      expect(_macrosFilled(tester), [0, 0, 0]);
      expect(tester.takeException(), isNull);
    });

    for (final brightness in Brightness.values) {
      testWidgets('colours and size in the ${brightness.name} theme', (
        tester,
      ) async {
        await tester.pumpWidget(
          _macros([(50, 100), (50, 100), (50, 100)], brightness: brightness),
        );
        await tester.pumpAndSettle();

        final palette = brightness == Brightness.dark
            ? AppPalette.dark
            : AppPalette.light;
        for (final (i, color) in [
          palette.carbs,
          palette.fat,
          palette.protein,
        ].indexed) {
          final finder = _macroRings.at(i);
          final ring = _paint(tester, finder);
          expect(tester.getSize(finder), const Size.square(30));
          expect(ring.track, (
            centre: const Offset(15, 15),
            radius: 12.0,
            start: 0.0,
            sweep: 2 * math.pi,
            argb: palette.surfaceMuted.toARGB32(),
            width: 6.0,
            cap: StrokeCap.round,
          ));
          final progress = ring.progress!;
          expect(progress.centre, const Offset(15, 15));
          expect(progress.radius, _near(12));
          expect(progress.start, _near(-math.pi / 2));
          expect(progress.argb, color.toARGB32());
          expect(progress.width, 6);
          expect(progress.cap, StrokeCap.round);
        }
      });
    }

    testWidgets('fill up evenly from 0 in 500 ms when they appear', (
      tester,
    ) async {
      await tester.pumpWidget(_macros([(50, 100), (80, 100), (200, 100)]));
      expect(_macrosFilled(tester), [0, 0, 0]);

      await tester.pump(_ms * 250);
      expect(_macrosFilled(tester), [_near(0.25), _near(0.4), _near(0.5)]);
      await tester.pump(_ms * 250);
      expect(_macrosFilled(tester), [_near(0.5), _near(0.8), _near(1)]);
    });

    testWidgets('only the ring whose value changes starts over', (
      tester,
    ) async {
      await tester.pumpWidget(_macros([(50, 100), (80, 100), (100, 100)]));
      await tester.pumpAndSettle();

      await tester.pumpWidget(_macros([(50, 100), (40, 100), (100, 100)]));
      expect(_macrosFilled(tester), [_near(0.5), 0, _near(1)]);
      await tester.pump(_ms * 250);
      expect(_macrosFilled(tester), [_near(0.5), _near(0.2), _near(1)]);
      await tester.pumpAndSettle();
      expect(_macrosFilled(tester), [_near(0.5), _near(0.4), _near(1)]);
    });

    testWidgets('Reduce Motion shortens the animation to 5 %', (tester) async {
      _reduceMotion(tester);
      await tester.pumpWidget(_macros([(50, 100), (80, 100), (100, 100)]));
      expect(_macrosFilled(tester), [0, 0, 0]);
      await tester.pump(const Duration(microseconds: 12500));
      expect(_macrosFilled(tester), [_near(0.25), _near(0.4), _near(0.5)]);
      await tester.pump(const Duration(microseconds: 12500));
      expect(_macrosFilled(tester), [_near(0.5), _near(0.8), _near(1)]);
    });

    testWidgets('do not fill up again after being scrolled out of a list', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          ListView(
            children: const [
              MacroNutrientsView(
                totalCarbsIntake: 50,
                totalFatsIntake: 50,
                totalProteinsIntake: 50,
                totalCarbsGoal: 100,
                totalFatsGoal: 100,
                totalProteinsGoal: 100,
              ),
              SizedBox(height: 5000),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byType(MacroNutrientsView), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pump();

      expect(_macrosFilled(tester), [_near(0.5), _near(0.5), _near(0.5)]);
    });

    testWidgets('stand on the right and still fill clockwise right to left', (
      tester,
    ) async {
      await tester.pumpWidget(
        _macros([
          (25, 100),
          (25, 100),
          (25, 100),
        ], direction: TextDirection.rtl),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getCenter(_macroRings.first).dx,
        greaterThan(tester.getCenter(find.text('carbs')).dx),
      );
      final progress = _paint(tester, _macroRings.first).progress!;
      expect(progress.start, _near(-math.pi / 2));
      expect(progress.sweep, _near(math.pi / 2));
    });

    testWidgets('add nothing to what a screen reader reads', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_macros([(50, 100), (30, 80), (40, 120)]));
      await tester.pumpAndSettle();

      final labels = <String>[];
      void collect(SemanticsNode node) {
        if (node.label.isNotEmpty) labels.add(node.label);
        node.visitChildren((child) {
          collect(child);
          return true;
        });
      }

      collect(tester.getSemantics(find.byType(Scaffold)));
      expect(
        labels,
        unorderedEquals([
          '50/100 g',
          'carbs',
          '30/80 g',
          'fat',
          '40/120 g',
          'protein',
        ]),
      );
      handle.dispose();
    });
  });
}
