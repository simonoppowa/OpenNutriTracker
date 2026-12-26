import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/extra_meals_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  _FakeSettingsBloc(this.stored);

  List<String> stored;
  int saves = 0;

  @override
  Future<List<String>> getExtraMeals() async => stored;

  @override
  Future<void> setExtraMeals(List<String> names) async {
    saves++;
    stored = names;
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
  late _FakeSettingsBloc settings;
  late _FakeHomeBloc home;
  late _FakeCalendarDayBloc diary;

  Future<void> pump(
    WidgetTester tester, {
    List<String> stored = const [],
    double textScale = 1,
  }) async {
    settings = _FakeSettingsBloc(stored);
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
                  settingsBloc: settings,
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
    await tester.tap(find.bySemanticsIdentifier(id));
    await tester.pumpAndSettle();
  }

  testWidgets('adds the meals in the order typed, the pending one included, '
      'and reloads Home and the Diary', (tester) async {
    await pump(tester);

    await tester.enterText(find.byType(TextField), '  Second   breakfast ');
    await tapId(tester, 'extra-meals-add');
    expect(find.text('Second breakfast'), findsOneWidget);
    expect(settings.saves, 0, reason: 'only OK saves');

    await tester.enterText(find.byType(TextField), 'Supper');
    await tapId(tester, 'extra-meals-save');

    expect(settings.stored, ['Second breakfast', 'Supper']);
    expect(home.events, hasLength(1));
    expect(diary.events, hasLength(1));
    expect(find.byType(ExtraMealsDialog), findsNothing);
  });

  testWidgets('removes a meal on OK, and nothing on Cancel', (tester) async {
    await pump(tester, stored: ['Brunch', 'Supper']);
    await tapId(tester, 'extra-meals-remove-1');
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(settings.stored, ['Brunch', 'Supper']);
    expect(settings.saves, 0);

    await pump(tester, stored: ['Brunch', 'Supper']);
    await tapId(tester, 'extra-meals-remove-1');
    await tapId(tester, 'extra-meals-save');
    expect(settings.stored, ['Supper']);
  });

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

    expect(settings.stored, isEmpty);
    expect(find.byType(ExtraMealsDialog), findsNothing);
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
        for (var i = 0; i < 6; i++) '$i${'W' * (ExtraMealName.maxLength - 1)}',
      ],
      textScale: 2,
    );

    expect(tester.takeException(), isNull);
  });
}
