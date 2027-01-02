import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/test_l10n.dart';

class _FakeProfileBloc extends Bloc<ProfileEvent, ProfileState>
    implements ProfileBloc {
  final List<DateTime> savedBirthdays = [];

  _FakeProfileBloc(super.initialState) {
    on<LoadProfileEvent>((event, emit) => emit(state));
  }

  @override
  Future<UserEntity> getUser() async =>
      (state as ProfileLoadedState).userEntity;

  @override
  Future<void> setCaloriesTaperEnabled(bool enabled) async {}

  @override
  Future<void> updateUser(UserEntity userEntity) async =>
      savedBirthdays.add(userEntity.birthday!);
}

class _FakeGetProfilesUsecase implements GetProfilesUsecase {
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

/// Editing the year of birth on the You tab (#1313). Profiles from before it
/// hold a full date, which must survive everything but a different year.
void main() {
  // As far from the middle of the year as a birthday gets.
  final fullDate = DateTime(1990, 12, 31);
  late _FakeProfileBloc bloc;
  late UserEntity user;

  Future<void> openDialog(WidgetTester tester, {DateTime? birthday}) async {
    final base = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
    user = UserEntity(
      birthday: birthday ?? fullDate,
      heightCM: base.heightCM,
      weightKG: base.weightKG,
      gender: base.gender,
      goal: base.goal,
      pal: base.pal,
    );
    bloc = _FakeProfileBloc(
      ProfileLoadedState(
        userBMI: const UserBMIEntity(
          bmiValue: 24.7,
          nutritionalStatus: UserNutritionalStatus.normalWeight,
        ),
        userEntity: user,
        bodyWeightUnit: BodyWeightUnit.kg,
        usesImperialHeightUnits: false,
        effectiveWaterGoalMl: 2000,
      ),
    );
    locator.registerSingleton<ProfileBloc>(bloc);
    locator.registerSingleton<GetProfilesUsecase>(_FakeGetProfilesUsecase());

    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const Scaffold(body: ProfilePage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('profile-age'));
    await tester.pumpAndSettle();
  }

  tearDown(() async {
    await bloc.close();
    await locator.reset();
  });

  testWidgets('the age tile counts one year in the singular', (tester) async {
    await openDialog(
      tester,
      birthday: DateTime.now().subtract(const Duration(days: 500)),
    );
    expect(find.text('1 year'), findsOneWidget);
  });

  testWidgets('the age tile counts several years in the plural', (
    tester,
  ) async {
    await openDialog(
      tester,
      birthday: DateTime.now().subtract(const Duration(days: 21 * 365 + 100)),
    );
    expect(find.text('21 years'), findsOneWidget);
  });

  testWidgets('OK without a change keeps the full date and the calorie goal', (
    tester,
  ) async {
    await openDialog(tester);
    final goal = CalorieGoalCalc.getTotalKcalGoal(user, 0);

    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(bloc.savedBirthdays, isEmpty);
    expect(user.birthday, fullDate);
    expect(CalorieGoalCalc.getTotalKcalGoal(user, 0), goal);
  });

  testWidgets('OK without a change also keeps a date that is too late for a '
      'new profile', (tester) async {
    // An older build had no minimum age. They are 12 or, on the last day of
    // the year, just 13.
    final young = DateTime(DateTime.now().year - 13, 12, 31);
    await openDialog(tester, birthday: young);

    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(bloc.savedBirthdays, isEmpty);
    expect(user.birthday, young);
  });

  testWidgets('OK replaces a date in the future', (tester) async {
    await openDialog(tester, birthday: DateTime(2099, 5, 6));

    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(bloc.savedBirthdays, [DateTime(DateTime.now().year - 14, 7, 1)]);
  });

  testWidgets('Cancel after tapping another year changes nothing', (
    tester,
  ) async {
    await openDialog(tester);

    await tester.tap(find.text('1992'));
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(bloc.savedBirthdays, isEmpty);
    expect(user.birthday, fullDate);
  });

  testWidgets('another year is saved as the middle of that year', (
    tester,
  ) async {
    await openDialog(tester);

    await tester.tap(find.text('1992'));
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(bloc.savedBirthdays, [DateTime(1992, 7, 1)]);
  });
}
