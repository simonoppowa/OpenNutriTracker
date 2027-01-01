import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/profile_switcher_header.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import '../../../helpers/fake_prepared_food_bloc.dart';

import '../../../helpers/test_l10n.dart';

ProfileEntity _profile(String id) =>
    ProfileEntity(id: id, name: id, createdAt: DateTime(2026), boxSuffix: id);

class _Profiles extends Fake implements GetProfilesUsecase {
  List<ProfileEntity> profiles = [
    for (final id in ['Anna', 'Ben', 'Cleo']) _profile(id),
  ];

  @override
  String activeProfileId = 'Anna';

  @override
  List<ProfileEntity> getProfiles() => profiles;

  @override
  ProfileEntity? getActiveProfile() =>
      profiles.where((p) => p.id == activeProfileId).firstOrNull;
}

/// Takes time under the real lock, and cannot open Ben while he is damaged.
class _Switch extends Fake implements SwitchProfileUsecase {
  _Switch(this.profiles);

  final _Profiles profiles;
  bool benIsDamaged = true;
  bool returns = true;
  final tried = <String>[];

  @override
  Future<void> switchProfile(ProfileEntity profile) =>
      withProfileSwitchLock(() async {
        tried.add(profile.id);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (benIsDamaged && profile.id == 'Ben') {
          if (!returns) profiles.activeProfileId = '';
          throw StateError('damaged');
        }
        profiles.activeProfileId = profile.id;
      });
}

/// Like the real boxes, cannot be read during a switch.
class _Users extends Fake implements UserRepository {
  bool failsOnce = false;

  @override
  Future<bool> hasUserData() async {
    if (failsOnce) {
      failsOnce = false;
      throw StateError('cannot read');
    }
    if (!ProfileStamp.now().isCurrent) throw StateError('switching');
    return true;
  }
}

class _Delete extends Fake implements DeleteProfileUsecase {
  _Delete(this.profiles, this.switchProfile);

  final _Profiles profiles;
  final _Switch switchProfile;
  Object? error;

  @override
  Future<bool> deleteProfile(ProfileEntity profile) async {
    final others = profiles.profiles.where((p) => p.id != profile.id).toList();
    if (profiles.activeProfileId == profile.id) {
      await switchProfile.switchProfile(others.first);
    }
    if (error case final error?) throw error;
    profiles.profiles = others;
    return true;
  }
}

class _Widget extends Fake implements CalorieWidgetStore {
  int clears = 0;

  @override
  Future<void> clear() async => clears++;
}

class _Home extends Fake implements HomeBloc {
  int loads = 0;

  @override
  void add(HomeEvent event) => loads++;
}

class _Diary extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _Day extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _ProfileTab extends Fake implements ProfileBloc {
  @override
  void add(ProfileEvent event) {}
}

class _Recipes extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _CustomMeals extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) {}
}

class _Settings extends Fake implements SettingsBloc {
  @override
  void add(SettingsEvent event) {}
}

class _Trends extends Fake implements TrendsBloc {
  int reloads = 0;

  @override
  void add(TrendsEvent event) => reloads++;
}

/// What the user sees when a profile cannot be opened.
void main() {
  late _Profiles profiles;
  late _Switch switchProfile;
  late _Delete delete;
  late _Widget widget;
  late _Home home;
  late _Trends trends;
  late _Users users;

  setUp(() {
    profiles = _Profiles();
    switchProfile = _Switch(profiles);
    delete = _Delete(profiles, switchProfile);
    widget = _Widget();
    home = _Home();
    trends = _Trends();
    users = _Users();
    locator
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerSingleton<GetProfilesUsecase>(profiles)
      ..registerSingleton<DeleteProfileUsecase>(delete)
      ..registerSingleton(
        ProfileSwitchCoordinator(
          switchProfile,
          users,
          calorieWidgetStore: widget,
        ),
      )
      ..registerSingleton<HomeBloc>(home)
      ..registerSingleton<DiaryBloc>(_Diary())
      ..registerSingleton<CalendarDayBloc>(_Day())
      ..registerSingleton<ProfileBloc>(_ProfileTab())
      ..registerSingleton<RecipesBloc>(_Recipes())
      ..registerSingleton<CustomMealsBloc>(_CustomMeals())
      ..registerSingleton<SettingsBloc>(_Settings())
      ..registerSingleton<TrendsBloc>(trends);
  });

  tearDown(() async => locator.reset());

  final message = find.text(l10nEn.switchProfileFailedSnackbar);
  // Where a finished switch leads.
  final mainRoute = find.text('main screen');

  Future<void> pump(WidgetTester tester, Widget page) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: page,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('main screen')),
      ),
    ),
  );

  /// Long enough for two switches.
  Future<void> finish(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  Future<void> pickInSheet(WidgetTester tester, String name) async {
    await tester.tap(find.byType(ProfileSwitcherHeader));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, name).last);
    await finish(tester);
  }

  testWidgets('a failed switch stays on the page and says so, and the next '
      'tap tries again', (tester) async {
    await pump(tester, const Scaffold(body: ProfileSwitcherHeader()));
    await pickInSheet(tester, 'Ben');

    expect(message, findsOneWidget);
    expect(mainRoute, findsNothing);
    expect(find.text('Anna'), findsOneWidget);
    expect(home.loads, 1);
    expect(trends.reloads, 1);
    // The home screen widget still shows the right profile.
    expect(widget.clears, 0);

    switchProfile.benIsDamaged = false;
    await pickInSheet(tester, 'Ben');
    expect(switchProfile.tried, ['Ben', 'Ben']);
    expect(mainRoute, findsOneWidget);
    expect(widget.clears, 1);
  });

  testWidgets('without any open profile there is no message: the recovery '
      'screen comes up', (tester) async {
    switchProfile.returns = false;
    await pump(tester, const Scaffold(body: ProfileSwitcherHeader()));
    await pickInSheet(tester, 'Ben');

    expect(message, findsNothing);
    expect(home.loads, 0);
  });

  testWidgets('a failed switch overtaken by another one leaves the rest to '
      'it', (tester) async {
    await pump(tester, const Scaffold(body: ProfileSwitcherHeader()));
    final context = tester.element(find.byType(ProfileSwitcherHeader));
    final coordinator = locator<ProfileSwitchCoordinator>();
    unawaited(coordinator.switchTo(context, _profile('Ben')));
    unawaited(coordinator.switchTo(context, _profile('Cleo')));
    await finish(tester);

    expect(profiles.activeProfileId, 'Cleo');
    expect(mainRoute, findsOneWidget);
    expect(message, findsNothing);
  });

  testWidgets('a switch that fails right after another one worked moves the '
      'screens to where the app is', (tester) async {
    await pump(tester, const Scaffold(body: ProfileSwitcherHeader()));
    final context = tester.element(find.byType(ProfileSwitcherHeader));
    final coordinator = locator<ProfileSwitchCoordinator>();
    unawaited(coordinator.switchTo(context, _profile('Cleo')));
    unawaited(coordinator.switchTo(context, _profile('Ben')));
    await finish(tester);

    expect(profiles.activeProfileId, 'Cleo');
    expect(mainRoute, findsOneWidget);
    expect(widget.clears, greaterThan(0));
    expect(message, findsOneWidget);
  });

  Future<void> deleteAnna(WidgetTester tester) async {
    await pump(tester, const ManageProfilesScreen());
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogDeleteLabel));
    await finish(tester);
  }

  testWidgets('deleting the active profile says so when the next one cannot '
      'be opened, and keeps it', (tester) async {
    await deleteAnna(tester);

    expect(message, findsOneWidget);
    expect(profiles.profiles, hasLength(3));
    expect(find.text('Anna'), findsOneWidget);
    expect(find.text(l10nEn.profileActiveLabel), findsOneWidget);
    // Until they reload, Home and the Diary drop every change, as they do
    // after a switch that worked.
    expect(home.loads, 1);
    expect(trends.reloads, 1);
    expect(mainRoute, findsNothing);
    // What was loading during the attempt could not read the boxes.
    expect(home.loads, 1);
    expect(trends.reloads, 1);
  });

  testWidgets('an error after the new profile was opened still reloads the '
      'tabs, which stay on the page of the old one', (tester) async {
    await pump(tester, const Scaffold(body: ProfileSwitcherHeader()));
    final context = tester.element(find.byType(ProfileSwitcherHeader));
    users.failsOnce = true;
    Object? error;
    unawaited(
      locator<ProfileSwitchCoordinator>()
          .switchTo(context, _profile('Cleo'))
          .catchError((Object e) => error = e),
    );
    await finish(tester);

    expect(error, isStateError);
    expect(profiles.activeProfileId, 'Cleo');
    expect(home.loads, 1);
    expect(trends.reloads, 1);
    // The switch itself worked.
    expect(message, findsNothing);
  });

  testWidgets('another error while deleting is not taken for a failed '
      'switch', (tester) async {
    switchProfile.benIsDamaged = false;
    delete.error = StateError('disk is full');
    final errors = <Object>[];
    await runZonedGuarded(() => deleteAnna(tester), (e, _) => errors.add(e));

    expect(errors, [isStateError]);
    expect(message, findsNothing);
  });
}
