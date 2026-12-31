import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/nutrient_goals_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

// Without goals of their own, the user has to see the same reference values
// in Settings -> Nutrient goals as in the Diary. #1365 did this for fibre;
// these tests hold every nutrient to what the Diary panel prints.

/// The nutrients in the order the goals screen lists them, with the label
/// and unit of their Diary row.
final _nutrients = [
  (key: NutrientGoalKeys.fibre, diaryLabel: l10nEn.fiberLabel, unit: 'g'),
  (
    key: NutrientGoalKeys.satFat,
    diaryLabel: l10nEn.saturatedFatLabel,
    unit: 'g',
  ),
  (key: NutrientGoalKeys.sugars, diaryLabel: l10nEn.sugarLabel, unit: 'g'),
  (key: NutrientGoalKeys.sodium, diaryLabel: l10nEn.sodiumLabel, unit: 'mg'),
  (key: NutrientGoalKeys.calcium, diaryLabel: l10nEn.calciumLabel, unit: 'mg'),
  (key: NutrientGoalKeys.iron, diaryLabel: l10nEn.ironLabel, unit: 'mg'),
  (
    key: NutrientGoalKeys.potassium,
    diaryLabel: l10nEn.potassiumLabel,
    unit: 'mg',
  ),
  (
    key: NutrientGoalKeys.magnesium,
    diaryLabel: l10nEn.magnesiumLabel,
    unit: 'mg',
  ),
  (
    key: NutrientGoalKeys.vitaminD,
    diaryLabel: l10nEn.vitaminDLabel,
    unit: 'µg',
  ),
  (
    key: NutrientGoalKeys.vitaminB12,
    diaryLabel: l10nEn.vitaminB12Label,
    unit: 'µg',
  ),
];

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  Map<String, double> goals = {};
  Map<String, double?>? savedGoals;
  bool? savedClearAll;

  @override
  Future<Map<String, double>> getNutrientGoalsToEdit(DateTime day) async =>
      goals;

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
    savedClearAll = clearAll;
    savedGoals = {
      NutrientGoalKeys.fibre: fibreGoal,
      NutrientGoalKeys.satFat: satFatGoal,
      NutrientGoalKeys.sugars: sugarsGoal,
      NutrientGoalKeys.sodium: sodiumGoal,
      NutrientGoalKeys.calcium: calciumGoal,
      NutrientGoalKeys.iron: ironGoal,
      NutrientGoalKeys.potassium: potassiumGoal,
      NutrientGoalKeys.magnesium: magnesiumGoal,
      NutrientGoalKeys.vitaminD: vitaminDGoal,
      NutrientGoalKeys.vitaminB12: vitaminB12Goal,
    };
  }

  @override
  void add(SettingsEvent event) {}
}

class _FakeProfileBloc extends Fake implements ProfileBloc {
  final UserEntity user;

  _FakeProfileBloc(this.user);

  @override
  Future<UserEntity> getUser() async => user;
}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {
  final UserEntity user;

  _FakeGetUserUsecase(this.user);

  @override
  Future<UserEntity> getUserData() async => user;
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

/// Turned [age] yesterday, so the age is the same whether it is counted in
/// days or on the calendar, on 29 February too.
UserEntity _user(
  int age,
  UserGenderEntity gender, [
  CaloriesProfileEntity? caloriesProfile,
]) {
  final now = DateTime.now();
  return UserEntity(
    birthday: DateTime(now.year - age, now.month, now.day - 1),
    heightCM: 170,
    weightKG: 65,
    gender: gender,
    goal: UserWeightGoalEntity.maintainWeight,
    pal: UserPALEntity.sedentary,
    caloriesProfile: caloriesProfile,
  );
}

Widget _app(Widget home) => MaterialApp(
  // A new app each time, so no state is left from the last one.
  key: UniqueKey(),
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: S.supportedLocales,
  home: home,
);

/// The reference the Diary prints per nutrient, such as "2600mg".
Future<Map<String, String>> _diaryReferences(
  WidgetTester tester,
  UserEntity user,
) async {
  if (locator.isRegistered<GetUserUsecase>()) {
    locator.unregister<GetUserUsecase>();
  }
  locator.registerSingleton<GetUserUsecase>(_FakeGetUserUsecase(user));
  await tester.pumpWidget(
    _app(
      const Scaffold(
        body: SingleChildScrollView(child: DailyNutrientPanel(intakes: [])),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10nEn.diaryNutrientPanelTitle));
  await tester.pumpAndSettle();

  // Each label is followed by its own "value / reference".
  final texts = tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data ?? '')
      .toList();
  return {
    for (final n in _nutrients)
      n.key: texts
          .skip(texts.indexOf(n.diaryLabel) + 1)
          .firstWhere((text) => text.contains(' / '))
          .split(' / ')
          .last,
  };
}

Future<void> _openGoals(
  WidgetTester tester,
  UserEntity user, [
  _FakeSettingsBloc? settingsBloc,
]) async {
  await tester.pumpWidget(
    _app(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => NutrientGoalsScreen(
                settingsBloc: settingsBloc ?? _FakeSettingsBloc(),
                profileBloc: _FakeProfileBloc(user),
                diaryBloc: _FakeDiaryBloc(),
                calendarDayBloc: _FakeCalendarDayBloc(),
                homeBloc: _FakeHomeBloc(),
              ),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

/// What the goals screen's text fields show, per nutrient.
Map<String, String> _fields(WidgetTester tester) => {
  for (final (i, field)
      in tester.widgetList<TextField>(find.byType(TextField)).indexed)
    _nutrients[i].key: field.controller!.text,
};

/// Where the goals screen's sliders stand, per nutrient.
Map<String, double> _sliders(WidgetTester tester) => {
  for (final (i, slider)
      in tester.widgetList<Slider>(find.byType(Slider)).indexed)
    _nutrients[i].key: slider.value,
};

/// [value] as a Diary row prints it: whole from 10 up, else one decimal.
String _asDiaryPrints(double value, String unit) =>
    '${value.toStringAsFixed(value >= 10 ? 0 : 1)}$unit';

Finder _field(String key) =>
    find.byType(TextField).at(_nutrients.indexWhere((n) => n.key == key));

void main() {
  tearDown(() => locator.reset());

  /// Tall enough for the list to build all ten rows.
  Future<void> useTallScreen(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  group('every default is the reference the Diary shows', () {
    const people = [
      (UserGenderEntity.female, null),
      (UserGenderEntity.male, null),
      (UserGenderEntity.nonBinary, null),
      (UserGenderEntity.nonBinary, CaloriesProfileEntity.averaged),
      (UserGenderEntity.nonBinary, CaloriesProfileEntity.estrogenTypical),
      (UserGenderEntity.nonBinary, CaloriesProfileEntity.testosteroneTypical),
    ];
    // Both sides of each age band, and 0: onboarding stores today when it
    // has no birthday.
    const ages = [0, 18, 19, 30, 31, 50, 51, 70, 71];

    for (final (gender, caloriesProfile) in people) {
      final name = [gender.name, ?caloriesProfile?.name].join(', ');
      testWidgets(name, (tester) async {
        await useTallScreen(tester);
        for (final age in ages) {
          final user = _user(age, gender, caloriesProfile);
          final diary = await _diaryReferences(tester, user);

          await _openGoals(tester, user);
          final fields = _fields(tester);
          final sliders = _sliders(tester);

          expect(
            {
              for (final n in _nutrients)
                n.key: _asDiaryPrints(sliders[n.key]!, n.unit),
            },
            diary,
            reason: '$name, age $age: sliders',
          );
          expect(
            fields.map((key, text) => MapEntry(key, double.parse(text))),
            sliders,
            reason: '$name, age $age: fields',
          );
        }
      });
    }
  });

  // The comparison above would also pass if both screens went wrong
  // together, so these name the values of the report.
  testWidgets('a woman of 71 opens at the values for her age', (tester) async {
    await useTallScreen(tester);
    await _openGoals(tester, _user(71, UserGenderEntity.female));

    expect(_fields(tester), {
      NutrientGoalKeys.fibre: '21',
      NutrientGoalKeys.satFat: '20',
      NutrientGoalKeys.sugars: '50',
      NutrientGoalKeys.sodium: '2300',
      NutrientGoalKeys.calcium: '1200',
      NutrientGoalKeys.iron: '8',
      NutrientGoalKeys.potassium: '2600',
      NutrientGoalKeys.magnesium: '320',
      NutrientGoalKeys.vitaminD: '20',
      NutrientGoalKeys.vitaminB12: '2.4',
    });
  });

  testWidgets('Reset puts a changed goal back to the default for the user', (
    tester,
  ) async {
    await useTallScreen(tester);
    final settingsBloc = _FakeSettingsBloc()
      ..goals = {
        NutrientGoalKeys.potassium: 4000,
        NutrientGoalKeys.calcium: 900,
      };
    await _openGoals(tester, _user(60, UserGenderEntity.female), settingsBloc);
    expect(_fields(tester)[NutrientGoalKeys.potassium], '4000');
    expect(_fields(tester)[NutrientGoalKeys.calcium], '900');

    await tester.enterText(_field(NutrientGoalKeys.iron), '12');
    await tester.tap(find.text(l10nEn.buttonResetLabel));
    await tester.pumpAndSettle();

    expect(_fields(tester)[NutrientGoalKeys.potassium], '2600');
    expect(_sliders(tester)[NutrientGoalKeys.potassium], 2600);
    expect(_fields(tester)[NutrientGoalKeys.calcium], '1200');
    expect(_sliders(tester)[NutrientGoalKeys.calcium], 1200);
    expect(_fields(tester)[NutrientGoalKeys.iron], '8');
    expect(_sliders(tester)[NutrientGoalKeys.iron], 8);

    await tester.tap(find.text(l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    expect(settingsBloc.savedClearAll, isTrue);
    expect(settingsBloc.savedGoals!.values, everyElement(isNull));
  });

  testWidgets('Save without a change stores no default as a goal', (
    tester,
  ) async {
    await useTallScreen(tester);
    final settingsBloc = _FakeSettingsBloc();
    await _openGoals(tester, _user(60, UserGenderEntity.female), settingsBloc);

    // Entering and leaving a field is not a change.
    await tester.tap(_field(NutrientGoalKeys.potassium));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();

    expect(settingsBloc.savedGoals, {for (final n in _nutrients) n.key: null});
  });

  testWidgets("the user's own goals stay as they are", (tester) async {
    await useTallScreen(tester);
    // The old flat defaults, chosen on purpose.
    final own = {
      NutrientGoalKeys.calcium: 1000.0,
      NutrientGoalKeys.potassium: 3500.0,
    };
    final settingsBloc = _FakeSettingsBloc()..goals = own;
    await _openGoals(tester, _user(60, UserGenderEntity.female), settingsBloc);

    expect(_fields(tester)[NutrientGoalKeys.calcium], '1000');
    expect(_fields(tester)[NutrientGoalKeys.potassium], '3500');
    await tester.tap(find.text(l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();

    expect(settingsBloc.savedGoals, {
      for (final n in _nutrients) n.key: own[n.key],
    });
  });
}
