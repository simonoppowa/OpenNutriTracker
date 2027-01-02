import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_overview.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/page_load_harness.dart';

// When the You tab could not read its data it kept its progress circle for
// good. The real bloc and page run here over sources that fail on demand.

/// Tells one load, or one profile, from the next on screen.
class _User extends Fake implements GetUserUsecase {
  UserEntity user = _firstUser;

  @override
  Future<UserEntity> getUserData() async => user;
}

final _firstUser = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
final _otherUser = UserEntityFixtures.middleAgedActiveFemaleWantingToLoseWeight;

class _SingleProfile implements GetProfilesUsecase {
  static final _profile = ProfileEntity(
    id: 'p1',
    name: 'Me',
    createdAt: DateTime(2026, 1, 1),
    boxSuffix: '',
  );

  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'p1';

  @override
  ProfileEntity? getActiveProfile() => _profile;
}

class _AddUser extends Fake implements AddUserUsecase {}

class _AddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {}

double _bmiOf(UserEntity user) =>
    user.weightKG! / (user.heightCM! * user.heightCM! / 10000);

void main() {
  const retry = 'profile-retry';
  late GatedConfig config;
  late _User users;

  setUp(() {
    config = GatedConfig();
    users = _User();
    // Lazy, so it is created inside the test's fake clock.
    locator
      ..registerLazySingleton<ProfileBloc>(
        () => ProfileBloc(
          users,
          _AddUser(),
          _AddTrackedDay(),
          config,
          _KcalGoal(),
          _MacroGoal(),
        ),
      )
      ..registerSingleton<GetProfilesUsecase>(_SingleProfile());
  });

  tearDown(() async => locator.reset());

  Future<void> reload(WidgetTester tester) async {
    // What every changed value sends.
    locator<ProfileBloc>().add(LoadProfileEvent());
    await settleLoad(tester);
  }

  void expectProfile(WidgetTester tester, UserEntity user) {
    expect(find.byType(ErrorDialog), findsNothing);
    expect(loadSpinner, findsNothing);
    expect(
      tester.widget<BMIOverview>(find.byType(BMIOverview)).bmiValue,
      closeTo(_bmiOf(user), 0.1),
    );
  }

  test('the two users differ on screen', () {
    expect(_bmiOf(_firstUser), isNot(closeTo(_bmiOf(_otherUser), 0.5)));
  });

  testWidgets('a failing first load shows the error and logs it once', (
    tester,
  ) async {
    final errors = recordErrors();
    config.fails = true;
    await pumpLoadingPage(tester, const ProfilePage());

    expectLoadError(retry);
    expect(errors, hasLength(1));
    expect(errors.single.error, isA<StateError>());
    expect(errors.single.stackTrace, isNotNull);
  });

  testWidgets('Retry shows progress, then the tab once the data can be read', (
    tester,
  ) async {
    config
      ..fails = true
      ..gates.addAll([Completer()..complete(), Completer()]);
    await pumpLoadingPage(tester, const ProfilePage());

    config.fails = false;
    await tester.tap(retryButton(retry));
    await settleLoad(tester);
    expect(loadSpinner, findsOneWidget);
    expect(find.byType(ErrorDialog), findsNothing);

    config.gates.last.complete();
    await settleLoad(tester);
    expectProfile(tester, _firstUser);
  });

  testWidgets('a Retry that fails again shows the error again, and the next '
      'one still works', (tester) async {
    config.fails = true;
    await pumpLoadingPage(tester, const ProfilePage());

    await tester.tap(retryButton(retry));
    await settleLoad(tester);
    expect(config.loads, 2);
    expectLoadError(retry);

    config.fails = false;
    await tester.tap(retryButton(retry));
    await settleLoad(tester);
    expectProfile(tester, _firstUser);
  });

  testWidgets('a failing refresh replaces the old values, and the next '
      'reload brings the tab back by itself', (tester) async {
    await pumpLoadingPage(tester, const ProfilePage());
    expectProfile(tester, _firstUser);

    config.fails = true;
    await reload(tester);
    expectLoadError(retry);
    expect(find.byType(BMIOverview), findsNothing);

    config.fails = false;
    users.user = _otherUser;
    await reload(tester);
    expectProfile(tester, _otherUser);
  });

  for (final fails in [false, true]) {
    testWidgets('an old load that ${fails ? 'fails' : 'succeeds'} late does '
        'not replace the newer values', (tester) async {
      config.gates.add(Completer());
      await pumpLoadingPage(tester, const ProfilePage());
      users.user = _otherUser;
      await reload(tester);
      expectProfile(tester, _otherUser);

      config.fails = fails;
      config.gates.single.complete();
      await settleLoad(tester);
      expectProfile(tester, _otherUser);
    });
  }

  testWidgets('an old load that succeeds late does not hide a newer error', (
    tester,
  ) async {
    config.gates.addAll([Completer(), Completer()]);
    await pumpLoadingPage(tester, const ProfilePage());
    await reload(tester);

    config.fails = true;
    config.gates[1].complete();
    await settleLoad(tester);
    expectLoadError(retry);

    config.fails = false;
    config.gates[0].complete();
    await settleLoad(tester);
    expectLoadError(retry);
  });

  testWidgets('after a profile switch a failed load shows nothing of the '
      'previous profile', (tester) async {
    await pumpLoadingPage(tester, const ProfilePage(key: ValueKey('first')));
    expectProfile(tester, _firstUser);

    // The switch reloads the bloc, which stays, and replaces the main screen.
    config.fails = true;
    users.user = _otherUser;
    locator<ProfileBloc>().add(LoadProfileEvent());
    await pumpLoadingPage(tester, const ProfilePage(key: ValueKey('second')));
    expectLoadError(retry);

    config.fails = false;
    await tester.tap(retryButton(retry));
    await settleLoad(tester);
    expectProfile(tester, _otherUser);
  });

  testWidgets('at 320 px and the largest text Retry stays in reach', (
    tester,
  ) async {
    config
      ..fails = true
      ..gates.addAll([Completer()..complete(), Completer()]);
    await pumpLoadingPage(
      tester,
      const ProfilePage(),
      size: const Size(320, 480),
      textScale: 3.2,
    );
    await expectRetryReachable(tester, retry);
    await settleLoad(tester);
    expect(config.loads, 2);
  });
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {}
