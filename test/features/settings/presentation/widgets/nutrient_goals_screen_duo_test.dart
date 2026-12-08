import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/nutrient_goals_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/test_l10n.dart';

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  int setNutrientGoalsCalls = 0;
  double? savedFibre;
  double? savedVitaminB12;

  @override
  Future<TrackedDayEntity?> getTodayTrackedDay(DateTime day) async => null;

  @override
  Future<DateTime> getCurrentLogicalDay() async => DateTime(2026, 10, 10);

  @override
  Future<void> updateTrackedDay(DateTime day) async {}

  @override
  Future<void> setTodayNutrientGoals(
    DateTime day, {
    double? fibreGoal,
    double? satFatGoal,
    double? sugarsGoal,
    double? sodiumGoal,
    double? calciumGoal,
    double? ironGoal,
    double? potassiumGoal,
    double? vitaminDGoal,
    double? vitaminB12Goal,
    double? magnesiumGoal,
    bool clearAll = false,
  }) async {
    setNutrientGoalsCalls++;
    savedFibre = fibreGoal;
    savedVitaminB12 = vitaminB12Goal;
  }

  @override
  void add(SettingsEvent event) {}
}

class _FakeProfileBloc extends Fake implements ProfileBloc {
  @override
  Future<UserEntity> getUser() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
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

// iPhone Duo open like a book, as the Xcode 27.2 simulator reports it: the
// strip on the right, 84 pt wide, and the fold down the middle of the
// 867 pt beside it.
const _stripLeft = 867.0;
const _foldLeft = 455.5;
const _foldRight = 495.5;

const _book = DeviceLayout(
  verticalBarSide: VerticalBarSide.right,
  folds: [
    DeviceFold(bounds: Rect.fromLTWH(_foldLeft, 0, 40, 669), active: false),
  ],
  occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
);

// The same window with no fold reported, i.e. one column.
const _noFold = DeviceLayout(
  verticalBarSide: VerticalBarSide.right,
  folds: [],
  occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
);

void _bookWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(951, 669);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
  addTearDown(tester.view.reset);
}

/// The app as main.dart builds it on iOS, with [page] pushed over a home.
Future<void> _pushInApp(
  WidgetTester tester,
  Widget page, {
  required ValueNotifier<DeviceLayout> layout,
}) async {
  final observer = VerticalBarRoutes();
  addTearDown(observer.dispose);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      navigatorObservers: [observer],
      builder: (context, child) => DeviceLayoutScope(
        layout: layout,
        child: VerticalBarHost(routes: observer, child: child!),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => page)),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

NutrientGoalsScreen _screen(_FakeSettingsBloc bloc) => NutrientGoalsScreen(
  settingsBloc: bloc,
  profileBloc: _FakeProfileBloc(),
  diaryBloc: _FakeDiaryBloc(),
  calendarDayBloc: _FakeCalendarDayBloc(),
  homeBloc: _FakeHomeBloc(),
);

bool _inStrip(WidgetTester tester, Finder finder) =>
    tester.getRect(finder).left >= _stripLeft;

void _expectLeading(WidgetTester tester, Finder finder) =>
    expect(tester.getRect(finder).right, lessThanOrEqualTo(_foldLeft));

void _expectTrailing(WidgetTester tester, Finder finder) {
  final rect = tester.getRect(finder);
  expect(rect.left, greaterThanOrEqualTo(_foldRight));
  expect(rect.right, lessThanOrEqualTo(_stripLeft));
}

/// The text field in the same goal row as the slider [sliderId].
Finder _fieldOf(String sliderId) => find.descendant(
  of: find
      .ancestor(
        of: find.bySemanticsIdentifier(sliderId),
        matching: find.byType(Column),
      )
      .first,
  matching: find.byType(TextField),
);

void main() {
  group('NutrientGoalsScreen on iPhone Duo open like a book', () {
    testWidgets('puts Back, Save and Reset in the strip, in that order', (
      tester,
    ) async {
      _bookWindow(tester);
      final layout = ValueNotifier(_book);
      addTearDown(layout.dispose);
      final bloc = _FakeSettingsBloc();
      await _pushInApp(tester, _screen(bloc), layout: layout);

      final back = find.byType(BackButton);
      final save = find.byTooltip(l10nEn.buttonSaveLabel);
      final reset = find.byTooltip(l10nEn.buttonResetLabel);
      expect(_inStrip(tester, back), isTrue);
      expect(_inStrip(tester, save), isTrue);
      expect(_inStrip(tester, reset), isTrue);
      expect(tester.getRect(back).top, lessThan(tester.getRect(save).top));
      expect(tester.getRect(save).top, lessThan(tester.getRect(reset).top));
      // The text buttons give way to their symbols.
      expect(find.text(l10nEn.buttonSaveLabel), findsNothing);
      expect(find.text(l10nEn.buttonResetLabel), findsNothing);
      // Each id once, on the symbol now.
      for (final id in ['nutrient-goals-save', 'nutrient-goals-reset']) {
        expect(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.identifier == id,
          ),
          findsOneWidget,
        );
      }

      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(bloc.setNutrientGoalsCalls, 1);
    });

    testWidgets('splits the goals either side of the fold', (tester) async {
      _bookWindow(tester);
      final layout = ValueNotifier(_book);
      addTearDown(layout.dispose);
      await _pushInApp(tester, _screen(_FakeSettingsBloc()), layout: layout);

      // Each side scrolls on its own; scroll it to bring a row into view.
      Future<Finder> reveal(String id, String firstId) async {
        final finder = find.bySemanticsIdentifier(id);
        await tester.scrollUntilVisible(
          finder,
          100,
          scrollable: find
              .ancestor(
                of: find.bySemanticsIdentifier(firstId),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        return finder;
      }

      _expectLeading(tester, find.text(l10nEn.settingsNutrientGoalsHint));
      for (final id in [
        'nutrient-fibre-slider',
        'nutrient-sat-fat-slider',
        'nutrient-sugars-slider',
        'nutrient-sodium-slider',
        'nutrient-calcium-slider',
      ]) {
        _expectLeading(tester, await reveal(id, 'nutrient-fibre-slider'));
      }
      for (final id in [
        'nutrient-iron-slider',
        'nutrient-potassium-slider',
        'nutrient-magnesium-slider',
        'nutrient-vitamin-d-slider',
        'nutrient-vitamin-b12-slider',
      ]) {
        _expectTrailing(tester, await reveal(id, 'nutrient-iron-slider'));
      }
    });

    testWidgets('keeps a typed goal when the fold comes and goes', (
      tester,
    ) async {
      _bookWindow(tester);
      final layout = ValueNotifier(_book);
      addTearDown(layout.dispose);
      final bloc = _FakeSettingsBloc();
      await _pushInApp(tester, _screen(bloc), layout: layout);

      // The last goal: on the trailing side, and far below the screen once
      // the goals are one list again.
      const b12 = 'nutrient-vitamin-b12-slider';
      await tester.scrollUntilVisible(
        find.bySemanticsIdentifier(b12),
        100,
        scrollable: find
            .ancestor(
              of: find.bySemanticsIdentifier('nutrient-iron-slider'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.enterText(_fieldOf(b12), '3.5');
      await tester.pump();

      layout.value = _noFold;
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsIdentifier(b12),
        findsNothing,
        reason: 'one column now: the row is unmounted',
      );
      layout.value = _book;
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(l10nEn.buttonSaveLabel));
      await tester.pumpAndSettle();
      expect(bloc.savedVitaminB12, 3.5);
    });

    testWidgets('Reset in the strip resets the goals', (tester) async {
      _bookWindow(tester);
      final layout = ValueNotifier(_book);
      addTearDown(layout.dispose);
      final bloc = _FakeSettingsBloc();
      await _pushInApp(tester, _screen(bloc), layout: layout);

      const fibre = 'nutrient-fibre-slider';
      final defaultText = tester
          .widget<TextField>(_fieldOf(fibre))
          .controller!
          .text;
      await tester.enterText(_fieldOf(fibre), '42');
      await tester.pump();

      await tester.tap(find.byTooltip(l10nEn.buttonResetLabel));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(_fieldOf(fibre)).controller!.text,
        defaultText,
      );
      expect(bloc.setNutrientGoalsCalls, 0, reason: 'Reset does not save');
    });
  });

  testWidgets('NutrientGoalsScreen on a phone keeps Reset then Save in the '
      'bar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => _screen(_FakeSettingsBloc()),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final reset = find.text(l10nEn.buttonResetLabel);
    final save = find.text(l10nEn.buttonSaveLabel);
    expect(reset, findsOneWidget);
    expect(save, findsOneWidget);
    expect(find.byTooltip(l10nEn.buttonSaveLabel), findsNothing);
    expect(tester.getRect(reset).right, lessThan(tester.getRect(save).left));
  });

  testWidgets('SourcesScreen splits its cards either side of the fold', (
    tester,
  ) async {
    _bookWindow(tester);
    final layout = ValueNotifier(_book);
    addTearDown(layout.dispose);
    await _pushInApp(tester, const SourcesScreen(), layout: layout);

    expect(_inStrip(tester, find.byType(BackButton)), isTrue);
    _expectLeading(tester, find.text(l10nEn.sourcesScreenIntro));
    _expectLeading(tester, find.text(l10nEn.sourcesEnergyTitle));
    _expectTrailing(tester, find.text(l10nEn.sourcesEnergyCompensationTitle));
  });
}
