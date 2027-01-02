import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_activity_template_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/activity_detail/activity_detail_screen.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/test_l10n.dart';

/// Add on the activity page stores an amount above zero or nothing, and a
/// template only along with its activity.
void main() {
  final user = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  const custom = PhysicalActivityEntity.custom;
  final bicycling = PhysicalActivityFixtures.moderateBicycling;

  late _Activities activities;
  late _TrackedDays days;
  late _Templates templates;
  late _User users;
  late ReloadRecorder reloads;

  setUp(() {
    activities = _Activities();
    days = _TrackedDays();
    templates = _Templates();
    users = _User(user);
    locator.registerFactory<ActivityDetailBloc>(
      () => ActivityDetailBloc(
        users,
        activities,
        days,
        _KcalGoal(),
        _MacroGoal(),
        templates,
        _SavedTemplates(templates),
        getTrackedDay: _TrackedDay(),
        deleteUserActivity: _Delete(activities),
      ),
    );
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
  });

  tearDown(() async => locator.reset());

  Future<void> open(
    WidgetTester tester,
    PhysicalActivityEntity activity, {
    EnergyUnit unit = EnergyUnit.kcal,
    bool showEnergy = true,
  }) async {
    _ignoreListTileInkAssertion();
    tester.view.physicalSize = const Size(2400, 2700);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<EnergyUnitProvider>(
            create: (_) => EnergyUnitProvider(energyUnit: unit),
          ),
          ChangeNotifierProvider<EnergyMacrosVisibilityProvider>(
            create: (_) => EnergyMacrosVisibilityProvider(shown: showEnergy),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: Text('main screen')),
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: RouteSettings(
              arguments: ActivityDetailScreenArguments(
                activity,
                DateTime(2026, 10, 14),
              ),
            ),
            builder: (_) => const ActivityDetailScreen(),
          ),
        ),
      ),
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('detail');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> type(WidgetTester tester, String amount) async {
    await tester.enterText(_field('activity-detail-quantity-input'), amount);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> asTemplate(WidgetTester tester, String name) async {
    await tester.enterText(_field('activity-detail-template-name-input'), name);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
  }

  Finder addButton() => find.byIcon(Icons.add_rounded);

  Future<void> settleSave(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tapAdd(WidgetTester tester) async {
    await tester.tap(addButton());
    await settleSave(tester);
  }

  /// The snackbar lies over Add until it times out.
  Future<void> waitOutSnackBar(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(SnackBar), findsNothing);
  }

  void expectRefused() {
    expect(activities.stored, isEmpty);
    expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsOneWidget);
    expect(find.text(l10nEn.infoAddedActivityLabel), findsNothing);
    expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsNothing);
    expect(find.byType(ActivityDetailScreen), findsOneWidget);
    expect(reloads.log, isEmpty);
  }

  void expectAdded() {
    expect(find.text(l10nEn.infoAddedActivityLabel), findsOneWidget);
    expect(find.byType(ActivityDetailScreen), findsNothing);
    expect(reloads.diaryReloaded, isTrue);
  }

  for (final activity in [custom, bicycling]) {
    for (final unit in EnergyUnit.values) {
      group('${activity.code}, ${unit.name}:', () {
        testWidgets('Add with the untouched 0 is refused, and works once an '
            'amount is typed', (tester) async {
          await open(tester, activity, unit: unit);
          await tapAdd(tester);
          expectRefused();

          await waitOutSnackBar(tester);
          await type(tester, '30');
          await tapAdd(tester);
          expectAdded();
          expect(activities.stored, hasLength(1));
        });

        // The field lets no minus through; the page checks for one anyway.
        for (final (name, text) in [
          ('empty', ''),
          ('zero with decimals', '0.00'),
          ('unreadable', '.'),
          ('negative', '-30'),
          ('not a number', 'NaN'),
          ('infinite', 'Infinity'),
          ('too long to be finite', '9' * 400),
        ]) {
          testWidgets('an amount that is $name is refused', (tester) async {
            await open(tester, activity, unit: unit);
            // An earlier amount must not be stored in its place.
            await type(tester, '30');
            tester
                    .widget<EditableText>(
                      _field('activity-detail-quantity-input'),
                    )
                    .controller
                    .text =
                text;
            await tester.pump(const Duration(seconds: 1));
            await tapAdd(tester);
            expectRefused();
          });
        }

        testWidgets('a decimal comma is stored as typed', (tester) async {
          await open(tester, activity, unit: unit);
          await type(tester, '12,5');
          await tapAdd(tester);

          expectAdded();
          final stored = activities.stored.single;
          if (activity.isCustom) {
            final kcal = unit.toKcal(12.5);
            expect(stored.userKcal, closeTo(kcal, 1e-9));
            expect(stored.burnedKcal, closeTo(kcal, 1e-9));
          } else {
            expect(stored.duration, 12.5);
            expect(
              stored.burnedKcal,
              closeTo(METCalc.getTotalBurnedKcal(user, activity, 12.5)!, 1e-9),
            );
          }
        });

        testWidgets('a double tap stores one entry', (tester) async {
          await open(tester, activity, unit: unit);
          await type(tester, '30');
          await tester.tap(addButton());
          await tester.tap(addButton(), warnIfMissed: false);
          await settleSave(tester);

          expect(activities.stored, hasLength(1));
        });

        testWidgets('a double tap without an amount stores none', (
          tester,
        ) async {
          await open(tester, activity, unit: unit);
          await tester.tap(addButton());
          await tester.tap(addButton(), warnIfMissed: false);
          await settleSave(tester);
          expectRefused();
        });
      });
    }
  }

  testWidgets('minutes whose energy is not finite are refused', (tester) async {
    await open(tester, bicycling);
    await type(tester, '1${'0' * 308}');
    await tapAdd(tester);
    expectRefused();
  });

  testWidgets('minutes typed while the page loads get their energy', (
    tester,
  ) async {
    users.ready = Completer<void>();
    await open(tester, bicycling);
    await type(tester, '30');
    users.ready!.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tapAdd(tester);

    expect(
      activities.stored.single.burnedKcal,
      closeTo(METCalc.getTotalBurnedKcal(user, bicycling, 30)!, 1e-9),
    );
  });

  group('Save as template:', () {
    for (final unit in EnergyUnit.values) {
      testWidgets('a refused activity leaves the template of the same name '
          'alone (${unit.name})', (tester) async {
        templates.saved['Boxing'] = 300;
        await open(tester, custom, unit: unit);
        await asTemplate(tester, 'Boxing');
        await tapAdd(tester);
        expectRefused();
        expect(templates.saved, {'Boxing': 300});

        // Nor one with the amount typed before.
        await waitOutSnackBar(tester);
        await type(tester, '450');
        await type(tester, '');
        await tapAdd(tester);
        expectRefused();
        expect(templates.saved, {'Boxing': 300});
      });

      testWidgets('it is stored with the amount of the activity '
          '(${unit.name})', (tester) async {
        templates.saved['Boxing'] = 300;
        await open(tester, custom, unit: unit);
        await type(tester, '400');
        await asTemplate(tester, 'Boxing');
        await tapAdd(tester);

        expectAdded();
        final kcal = activities.stored.single.burnedKcal;
        expect(kcal, closeTo(unit.toKcal(400), 1e-9));
        expect(templates.saved, {'Boxing': kcal});
      });
    }

    // 300 kcal fills the field with 349 Wh, which is 300.3 kcal.
    for (final (stored, unit, shown) in [
      (300.0, EnergyUnit.wh, '349'),
      (300.4, EnergyUnit.kJ, '1257'),
    ]) {
      testWidgets('$stored kcal picked as $shown ${unit.name} is logged '
          'exactly', (tester) async {
        templates.saved['Boxing'] = stored;
        await open(tester, custom, unit: unit);
        await tester.tap(find.byIcon(Icons.bookmark_rounded));
        await settleSave(tester);
        await tester.tap(find.text('Boxing'));
        await settleSave(tester);
        expect(
          tester
              .widget<EditableText>(_field('activity-detail-quantity-input'))
              .controller
              .text,
          shown,
        );
        await tapAdd(tester);

        expectAdded();
        expect(activities.stored.single.burnedKcal, stored);
      });
    }

    testWidgets('an amount typed after picking a template is the one logged', (
      tester,
    ) async {
      templates.saved['Boxing'] = 300;
      await open(tester, custom, unit: EnergyUnit.wh);
      await tester.tap(find.byIcon(Icons.bookmark_rounded));
      await settleSave(tester);
      await tester.tap(find.text('Boxing'));
      await settleSave(tester);
      await type(tester, '350');
      await tapAdd(tester);

      expect(
        activities.stored.single.burnedKcal,
        closeTo(1260 / 4.184, 1e-9),
      );
    });

    testWidgets('a failed activity stores none; the retry stores both', (
      tester,
    ) async {
      templates.saved['Boxing'] = 300;
      activities.fail = true;
      await open(tester, custom);
      await type(tester, '400');
      await asTemplate(tester, 'Boxing');
      await tapAdd(tester);

      expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
      expect(activities.stored, isEmpty);
      expect(templates.saved, {'Boxing': 300});

      activities.fail = false;
      await waitOutSnackBar(tester);
      await tapAdd(tester);
      expectAdded();
      expect(activities.stored, hasLength(1));
      expect(templates.saved, {'Boxing': 400});
    });

    testWidgets('an activity taken back out stores none', (tester) async {
      days.fail = true;
      await open(tester, custom);
      await type(tester, '400');
      await asTemplate(tester, 'Boxing');
      await tapAdd(tester);

      expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
      expect(activities.stored, isEmpty);
      expect(templates.saved, isEmpty);
    });

    testWidgets('an activity dropped by a profile switch stores none', (
      tester,
    ) async {
      await open(tester, custom);
      await type(tester, '400');
      await asTemplate(tester, 'Boxing');
      final otherWrite = Completer<void>();
      unawaited(withTrackedDayLock(() => otherWrite.future));
      final switched = withProfileSwitchLock(() async {});
      await tapAdd(tester);
      otherWrite.complete();
      await switched;
      await settleSave(tester);

      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      expect(activities.stored, isEmpty);
      expect(templates.saved, isEmpty);
    });

    testWidgets('a profile switch right behind the activity keeps the '
        'template out of the other profile', (tester) async {
      await open(tester, custom);
      await type(tester, '400');
      await asTemplate(tester, 'Boxing');
      activities.gate = Completer<void>();
      await tester.tap(addButton());
      await tester.pump();
      final switched = withProfileSwitchLock(() async {
        templates.profile = 'other';
      });
      activities.gate!.complete();
      await switched;
      await settleSave(tester);

      expect(activities.stored, hasLength(1));
      expect(templates.savedIn, isNot(contains('other')));
    });

    testWidgets('one that fails leaves the activity stored and added', (
      tester,
    ) async {
      templates.fail = true;
      await open(tester, custom);
      await type(tester, '400');
      await asTemplate(tester, 'Boxing');
      // Nothing catches the failure, so that it reaches crash reports.
      final uncaught = <Object>[];
      await runZonedGuarded(
        () => tester.tap(addButton()),
        (error, _) => uncaught.add(error),
      );
      await settleSave(tester);

      expectAdded();
      expect(activities.stored, hasLength(1));
      expect(uncaught, [isStateError]);
    });
  });

  group('without a weight (#1754)', () {
    final prompt = find.text(l10nEn.activityNeedsWeightLabel);

    setUp(() {
      users.user = UserEntity.withoutBodyData();
      locator
        ..registerSingleton<GetUserUsecase>(users)
        ..registerSingleton<GetConfigUsecase>(_Config())
        ..registerSingleton<AddWeightLogUsecase>(_WeightLog(users))
        ..registerSingleton<ProfileBloc>(_ProfileBloc());
    });

    testWidgets('it is asked for before the activity can be logged', (
      tester,
    ) async {
      await open(tester, bicycling);
      expect(prompt, findsOneWidget);
      await type(tester, '30');

      // Add asks for it too, and Cancel logs nothing.
      await tapAdd(tester);
      expect(find.byType(SetWeightDialog), findsOneWidget);
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await settleSave(tester);
      expect(activities.stored, isEmpty);
      expect(prompt, findsOneWidget);

      await tester.tap(find.text(l10nEn.addWeightLabel));
      await settleSave(tester);
      await tester.enterText(
        find.descendant(
          of: find.byType(SetWeightDialog),
          matching: find.byType(TextField),
        ),
        '80',
      );
      await tester.pump();
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await settleSave(tester);
      await settleSave(tester);
      expect(prompt, findsNothing);

      await tapAdd(tester);
      expect(activities.stored.single.duration, 30);
      expect(
        activities.stored.single.burnedKcal,
        closeTo(METCalc.getTotalBurnedKcal(users.user, bicycling, 30)!, 1e-9),
      );
    });

    testWidgets('it is asked for with calories hidden too, as they are stored '
        'all the same (#1312)', (tester) async {
      await open(tester, bicycling, showEnergy: false);
      expect(prompt, findsOneWidget);
    });

    testWidgets('a Custom activity needs none', (tester) async {
      await open(tester, custom);
      expect(prompt, findsNothing);
      await type(tester, '400');
      await tapAdd(tester);
      expect(activities.stored.single.burnedKcal, 400);
    });
  });
}

Finder _field(String id) => find.descendant(
  of: find.bySemanticsIdentifier(id),
  matching: find.byType(EditableText),
);

/// The "Save as template" tile trips a debug-only ink assertion on the
/// sheet's coloured container; see activity_detail_custom_name_test.dart.
void _ignoreListTileInkAssertion() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains(
      'ListTile background color or ink splashes may be invisible',
    )) {
      return;
    }
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

class _User extends Fake implements GetUserUsecase {
  _User(this.user);

  UserEntity user;
  Completer<void>? ready;

  @override
  Future<UserEntity> getUserData() async {
    await ready?.future;
    return user;
  }
}

class _Activities extends Fake implements AddUserActivityUsecase {
  final stored = <UserActivityEntity>[];
  bool fail = false;
  Completer<void>? gate;

  @override
  Future<void> addUserActivity(UserActivityEntity activity) async {
    await gate?.future;
    if (fail) throw StateError('disk full');
    stored.add(activity);
  }
}

class _Delete extends Fake implements DeleteUserActivityUsecase {
  _Delete(this.activities);

  final _Activities activities;

  @override
  Future<UserActivityEntity?> deleteUserActivity(
    UserActivityEntity activityEntity,
  ) async {
    activities.stored.remove(activityEntity);
    return activityEntity;
  }
}

/// Replaces by name, as the real store does.
class _Templates extends Fake implements AddCustomActivityTemplateUsecase {
  final saved = <String, double>{};
  final savedIn = <String>[];
  String profile = 'first';
  bool fail = false;

  @override
  Future<void> addTemplate(CustomActivityTemplateEntity entity) async {
    if (fail) throw StateError('disk full');
    saved[entity.name] = entity.typicalKcal;
    savedIn.add(profile);
  }
}

class _SavedTemplates extends Fake
    implements GetCustomActivityTemplatesUsecase {
  _SavedTemplates(this.templates);

  final _Templates templates;

  @override
  Future<List<CustomActivityTemplateEntity>> getAllTemplates() async => [
    for (final MapEntry(key: name, value: kcal) in templates.saved.entries)
      CustomActivityTemplateEntity(name: name, typicalKcal: kcal),
  ];
}

/// Only the calorie goal matters here; any other write does nothing.
class _TrackedDays implements AddTrackedDayUsecase {
  bool fail = false;

  @override
  Future<bool> hasTrackedDay(DateTime day) async => true;

  @override
  Future<void> increaseDayCalorieGoal(DateTime day, double amount) async {
    if (fail) throw StateError('disk full');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _TrackedDay extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => null;
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {}

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      ConfigEntity.fromConfigDBO(ConfigDBO.empty());
}

class _WeightLog extends Fake implements AddWeightLogUsecase {
  _WeightLog(this._users);

  final _User _users;

  @override
  Future<void> changeWeight(DateTime day, double weightKg) async =>
      _users.user = UserEntity.withoutBodyData()..weightKG = weightKg;
}

class _ProfileBloc extends Fake implements ProfileBloc {
  @override
  Future<void> updateUser(UserEntity userEntity) async {}
}
