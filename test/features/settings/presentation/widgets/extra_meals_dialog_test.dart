import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/meal_list_draft.dart';
import 'package:opennutritracker/core/domain/entity/meal_order.dart';
import 'package:opennutritracker/core/domain/usecase/edit_meals_usecase.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/extra_meals_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/meals.dart';
import '../../../../helpers/test_l10n.dart';

class _FakeEditMeals extends Fake implements EditMealsUsecase {
  _FakeEditMeals(this.meals, this.inDiary);

  List<IntakeTypeEntity> meals;
  final List<String> inDiary;
  Map<String, String> renames = const {};
  int saves = 0;

  /// How a save ends; stored when null.
  Future<bool> Function()? outcome;

  @override
  Future<MealListDraft> load() async => MealListDraft(meals, inDiary);

  @override
  Future<bool> save(
    List<IntakeTypeEntity> meals, {
    Map<String, String> renames = const {},
    ProfileStamp? startedOn,
  }) async {
    saves++;
    final stored = await outcome?.call() ?? true;
    if (stored) {
      this.meals = meals;
      this.renames = renames;
    }
    return stored;
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  final events = <HomeEvent>[];

  @override
  void add(HomeEvent event) => events.add(event);
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  final events = <CalendarDayEvent>[];

  @override
  void add(CalendarDayEvent event) => events.add(event);
}

void main() {
  late _FakeEditMeals settings;
  late _FakeHomeBloc home;
  late _FakeCalendarDayBloc diary;

  Future<void> pump(
    WidgetTester tester, {
    List<String> stored = const [],
    List<String> inDiary = const [],
    double textScale = 1,
  }) async {
    settings = _FakeEditMeals(mealsWith(stored), inDiary);
    home = _FakeHomeBloc();
    diary = _FakeCalendarDayBloc();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ExtraMealsDialog(
                  editMeals: settings,
                  homeBloc: home,
                  calendarDayBloc: diary,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapId(WidgetTester tester, String id) async {
    await tester.ensureVisible(find.bySemanticsIdentifier(id));
    await tester.tap(find.bySemanticsIdentifier(id));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String action, int number) async {
    await tapId(tester, 'extra-meals-options-$number');
    await tapId(tester, 'extra-meals-$action-$number');
  }

  Finder renameField() => find.descendant(
    of: find.bySemanticsIdentifier('extra-meals-rename-name'),
    matching: find.byType(TextField),
  );

  testWidgets('adds the meals in the order typed, the pending one included, '
      'and reloads Home and the Diary', (tester) async {
    await pump(tester);
    expect(find.text(l10nEn.lunchLabel), findsNothing);

    await tester.enterText(find.byType(TextField), '  Second   breakfast ');
    await tapId(tester, 'extra-meals-add');
    expect(find.text('Second breakfast'), findsOneWidget);
    expect(settings.saves, 0, reason: 'only OK saves');

    await tester.enterText(find.byType(TextField), 'Supper');
    await tapId(tester, 'extra-meals-save');

    expect(settings.meals, mealsWith(['Second breakfast', 'Supper']));
    expect(settings.renames, isEmpty);
    expect(home.events, hasLength(1));
    expect(diary.events, hasLength(1));
    expect(find.byType(ExtraMealsDialog), findsNothing);
  });

  testWidgets('removes a meal on OK, and nothing on Cancel', (tester) async {
    await pump(tester, stored: ['Brunch', 'Supper']);
    await choose(tester, 'remove', 1);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(settings.saves, 0);

    await pump(tester, stored: ['Brunch', 'Supper']);
    await choose(tester, 'remove', 1);
    await tapId(tester, 'extra-meals-save');
    expect(settings.meals, mealsWith(['Supper']));
  });

  testWidgets('moves a meal between the usual ones, up to the top', (
    tester,
  ) async {
    await pump(tester, stored: ['Second breakfast', 'Supper']);
    IconButton button(String id) => tester.widget(
      find.descendant(
        of: find.bySemanticsIdentifier(id),
        matching: find.byType(IconButton),
      ),
    );
    expect(button('extra-meals-move-down-2').onPressed, isNull);

    for (var i = 0; i < 3; i++) {
      await tapId(tester, 'extra-meals-move-up-1');
    }
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(
      [
        l10nEn.breakfastLabel,
        'Second breakfast',
        l10nEn.lunchLabel,
        l10nEn.dinnerLabel,
        l10nEn.snackLabel,
        'Supper',
      ].map(top),
      isSorted<num>(),
    );

    await tapId(tester, 'extra-meals-move-up-1');
    expect(button('extra-meals-move-up-1').onPressed, isNull);
    await tapId(tester, 'extra-meals-move-down-1');
    await tapId(tester, 'extra-meals-save');

    expect(MealOrder.toStored(settings.meals), [
      'breakfast',
      'extra:second breakfast',
      'lunch',
      'dinner',
      'snack',
      'extra:supper',
    ]);
  });

  testWidgets('renames a meal, and says what is wrong with a name', (
    tester,
  ) async {
    await pump(tester, stored: ['Supper', 'Late'], inDiary: ['Gone']);
    await choose(tester, 'rename', 1);
    expect(find.text(l10nEn.settingsExtraMealsRenameHint), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Supper'), findsOneWidget);

    for (final (name, error) in [
      ('  ', l10nEn.customTrackerNameRequiredLabel),
      ('late', l10nEn.settingsExtraMealsDuplicateError),
      (l10nEn.dinnerLabel, l10nEn.settingsExtraMealsDuplicateError),
      ('gone', l10nEn.settingsExtraMealsInDiaryError),
    ]) {
      await tester.enterText(renameField(), name);
      await tapId(tester, 'extra-meals-rename-save');
      expect(find.text(error), findsOneWidget, reason: name);
    }

    await tester.enterText(renameField(), 'W' * 60);
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.settingsExtraMealsInDiaryError), findsNothing);
    await tapId(tester, 'extra-meals-rename-save');
    final cut = 'W' * ExtraMealName.maxLength;
    expect(find.text(cut), findsOneWidget);
    expect(settings.saves, 0, reason: 'only OK saves');

    await tapId(tester, 'extra-meals-save');
    expect(settings.meals, mealsWith([cut, 'Late']));
    expect(settings.renames, {'supper': cut});
    expect(home.events, hasLength(1));
    expect(diary.events, hasLength(1));
  });

  for (final (how, outcome) in [
    ('fails', () async => throw StateError('disk full')),
    ('comes after a profile switch', () async => false),
  ]) {
    testWidgets('a save that $how is said, and keeps the edits', (
      tester,
    ) async {
      await pump(tester, stored: ['Supper']);
      settings.outcome = outcome;
      await choose(tester, 'rename', 1);
      await tester.enterText(renameField(), 'Late');
      await tapId(tester, 'extra-meals-rename-save');
      await tapId(tester, 'extra-meals-save');

      expect(find.text(l10nEn.preparedFoodSaveErrorLabel), findsOneWidget);
      expect(find.text('Late'), findsOneWidget);
      expect(home.events, isEmpty);
      expect(tester.takeException(), isNull);

      settings.outcome = null;
      await tapId(tester, 'extra-meals-save');
      expect(settings.renames, {'supper': 'Late'});
      expect(find.byType(ExtraMealsDialog), findsNothing);
    });
  }

  testWidgets('refuses the name of a meal there already is', (tester) async {
    await pump(tester, stored: ['Supper']);

    for (final taken in ['supper', l10nEn.lunchLabel.toUpperCase()]) {
      await tester.enterText(find.byType(TextField), taken);
      await tapId(tester, 'extra-meals-save');
      expect(
        find.text(l10nEn.settingsExtraMealsDuplicateError),
        findsOneWidget,
      );
      expect(find.byType(ExtraMealsDialog), findsOneWidget);
      expect(settings.saves, 0);
    }

    await tester.enterText(find.byType(TextField), 'Brunch');
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.settingsExtraMealsDuplicateError), findsNothing);
  });

  testWidgets('a blank name adds nothing', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), '   ');
    await tapId(tester, 'extra-meals-save');

    expect(settings.meals, mealsWith([]));
    expect(find.byType(ExtraMealsDialog), findsNothing);
  });

  testWidgets('a screen reader is told where a moved meal is now', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, stored: ['Supper']);
    expect(find.bySemanticsLabel('Supper, 5 of 5'), findsOneWidget);

    await tapId(tester, 'extra-meals-move-up-1');

    expect(tester.takeAnnouncements().single.message, 'Supper, 4 of 5');
    expect(find.bySemanticsLabel('Supper, 4 of 5'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('long names fit a narrow screen with a large font', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pump(
      tester,
      stored: [
        // Longer than the field allows, as a backup can bring it.
        'W' * 80,
        for (var i = 0; i < 6; i++) '$i${'W' * (ExtraMealName.maxLength - 1)}',
      ],
      textScale: 2,
    );
    expect(tester.takeException(), isNull);

    await choose(tester, 'rename', 1);
    expect(tester.takeException(), isNull);
  });
}
