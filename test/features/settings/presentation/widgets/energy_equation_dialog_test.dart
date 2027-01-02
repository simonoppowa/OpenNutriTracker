import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/energy_equation_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/fake_reload_blocs.dart';
import '../../../../helpers/test_l10n.dart';

final _logicalDay = DateTime(2026, 10, 10);

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  final List<String> calls;
  bool failWrite = false;
  bool failDayUpdate = false;

  /// Holds the write open while a test looks at the dialog mid-save.
  Completer<void>? writeGate;

  _FakeSettingsBloc(this.calls);

  @override
  Future<void> setEnergyEquation(EnergyEquationEntity equation) async {
    await writeGate?.future;
    if (failWrite) throw StateError('disk full');
    calls.add('set ${equation.name}');
  }

  @override
  Future<DateTime> getCurrentLogicalDay() async => _logicalDay;

  @override
  Future<void> updateTrackedDay(DateTime day) async {
    await Future<void>.delayed(Duration.zero);
    if (failDayUpdate) throw StateError('no row');
    expect(day, _logicalDay);
    calls.add('updateTrackedDay');
  }

  @override
  void add(SettingsEvent event) {}
}

class _FakeProfileBloc extends Fake implements ProfileBloc {
  /// Null for a profile that cannot be read.
  final int? age;
  final bool hasBodyData;

  _FakeProfileBloc(this.age, {this.hasBodyData = true});

  @override
  Future<UserEntity> getUser() async {
    final age = this.age;
    if (age == null) throw StateError('box closed');
    if (!hasBodyData) return UserEntity.withoutBodyData();
    return UserEntity(
      birthday: DateTime(DateTime.now().year - age),
      heightCM: 170,
      weightKG: 60,
      gender: UserGenderEntity.female,
      goal: UserWeightGoalEntity.maintainWeight,
      pal: UserPALEntity.sedentary,
    );
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

void main() {
  late ReloadRecorder recorder;
  late _FakeSettingsBloc settingsBloc;

  setUp(() {
    recorder = ReloadRecorder()..register();
    settingsBloc = _FakeSettingsBloc(recorder.log);
  });

  tearDown(() async => locator.reset());

  Future<void> open(
    WidgetTester tester, {
    EnergyEquationEntity initial = EnergyEquationEntity.iom2005,
    int? age = 30,
    bool hasBodyData = true,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => EnergyEquationDialog(
                  initialEquation: initial,
                  settingsBloc: settingsBloc,
                  profileBloc: _FakeProfileBloc(age, hasBodyData: hasBodyData),
                  homeBloc: _FakeHomeBloc(),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('shows both equations with their citations', (tester) async {
    await open(tester);

    for (final equation in EnergyEquationEntity.values) {
      expect(equation.citations, isNotEmpty);
      for (final citation in equation.citations) {
        expect(find.text(citation), findsOneWidget);
      }
    }
    expect(find.text(l10nEn.onboardingAdultEquationNotice), findsNothing);
  });

  testWidgets("saves the choice, then today's goal, then reloads the views", (
    tester,
  ) async {
    await open(tester);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(recorder.log.take(2), ['set mifflinStJeor', 'updateTrackedDay']);
    expect(recorder.diaryReloaded, isTrue);
    expect(find.byType(EnergyEquationDialog), findsNothing);
  });

  testWidgets('switches back to IOM 2005', (tester) async {
    await open(tester, initial: EnergyEquationEntity.mifflinStJeor);
    await pick(
      tester,
      '${l10nEn.calculationsTDEEIOM2006Label} '
      '${l10nEn.calculationsRecommendedLabel}',
    );
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(recorder.log.first, 'set iom2005');
  });

  testWidgets('Cancel, and OK without a change, write nothing', (tester) async {
    await open(tester);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    await open(tester);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(recorder.log, isEmpty);
    expect(find.byType(EnergyEquationDialog), findsNothing);
  });

  testWidgets('a failed write keeps the dialog open and can be retried', (
    tester,
  ) async {
    await open(tester);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    expect(find.text(l10nEn.energyEquationSaveFailedLabel), findsNothing);
    settingsBloc.failWrite = true;
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(find.byType(EnergyEquationDialog), findsOneWidget);
    expect(find.text(l10nEn.energyEquationSaveFailedLabel), findsOneWidget);
    expect(recorder.log, isEmpty);

    settingsBloc.failWrite = false;
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(recorder.log.first, 'set mifflinStJeor');
    expect(find.byType(EnergyEquationDialog), findsNothing);
  });

  testWidgets("when only today's goal fails to update, going back to the "
      'first choice is still written', (tester) async {
    await open(tester);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    settingsBloc.failDayUpdate = true;
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(recorder.log, ['set mifflinStJeor']);
    expect(find.text(l10nEn.energyEquationSaveFailedLabel), findsOneWidget);

    settingsBloc.failDayUpdate = false;
    await pick(
      tester,
      '${l10nEn.calculationsTDEEIOM2006Label} '
      '${l10nEn.calculationsRecommendedLabel}',
    );
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(recorder.log.sublist(1, 3), ['set iom2005', 'updateTrackedDay']);
  });

  testWidgets('the choice cannot change while it is being saved', (
    tester,
  ) async {
    await open(tester);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    settingsBloc.writeGate = Completer<void>();
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    await pick(
      tester,
      '${l10nEn.calculationsTDEEIOM2006Label} '
      '${l10nEn.calculationsRecommendedLabel}',
    );

    final tile = tester.widget<RadioListTile<EnergyEquationEntity>>(
      find.byType(RadioListTile<EnergyEquationEntity>).first,
    );
    // ignore: deprecated_member_use
    expect(tile.groupValue, EnergyEquationEntity.mifflinStJeor);

    settingsBloc.writeGate!.complete();
    await tester.pumpAndSettle();
    expect(recorder.log.take(2), ['set mifflinStJeor', 'updateTrackedDay']);
    expect(find.byType(EnergyEquationDialog), findsNothing);
  });

  testWidgets('Cancel while the save finishes closes the dialog only', (
    tester,
  ) async {
    await open(tester);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    settingsBloc.writeGate = Completer<void>();
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pump();
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    // The dialog still fades out when the write is done.
    await tester.pump();
    settingsBloc.writeGate!.complete();
    await tester.pumpAndSettle();

    expect(recorder.log.take(2), ['set mifflinStJeor', 'updateTrackedDay']);
    expect(find.byType(EnergyEquationDialog), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a profile that cannot be read leaves the choice working', (
    tester,
  ) async {
    await open(tester, age: null);
    expect(tester.takeException(), isNull);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(recorder.log.first, 'set mifflinStJeor');
  });

  testWidgets('under 19 the adult-equation notice shows for both', (
    tester,
  ) async {
    await open(tester, age: 15);
    expect(find.text(l10nEn.onboardingAdultEquationNotice), findsOneWidget);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    expect(find.text(l10nEn.onboardingAdultEquationNotice), findsOneWidget);
  });

  testWidgets('without body data (#1754) it says what a calculation needs, '
      'and the choice is kept for then', (tester) async {
    final hint = find.text(l10nEn.kcalGoalNeedsBodyDataLabel(l10nEn.youLabel));
    await open(tester);
    expect(hint, findsNothing);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    await open(tester, hasBodyData: false);
    expect(hint, findsOneWidget);
    expect(find.text(l10nEn.energyEquationDialogIntro), findsNothing);
    expect(find.text(l10nEn.onboardingAdultEquationNotice), findsNothing);
    await pick(tester, l10nEn.calculationsTDEEMifflinLabel);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(recorder.log.first, 'set mifflinStJeor');
  });

  testWidgets('the sources button opens the linked references', (tester) async {
    await open(tester);
    await pick(tester, l10nEn.settingsSourcesLabel);
    expect(find.byType(SourcesScreen), findsOneWidget);
    expect(find.text(l10nEn.sourcesEnergyMifflinTitle), findsOneWidget);
  });

  testWidgets('fits a small phone at a large text size', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, age: 15, textScale: 2);
    expect(tester.takeException(), isNull);

    // A failed save scrolls to its message. The option's name is taller than
    // the visible part here, so tap its first line.
    final mifflin = find.text(l10nEn.calculationsTDEEMifflinLabel);
    await tester.ensureVisible(mifflin);
    await tester.tapAt(tester.getTopLeft(mifflin) + const Offset(8, 8));
    await tester.pumpAndSettle();
    settingsBloc.failWrite = true;
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find
          .text(l10nEn.energyEquationSaveFailedLabel)
          .hitTestable(at: Alignment.topLeft),
      findsOneWidget,
    );
  });
}
