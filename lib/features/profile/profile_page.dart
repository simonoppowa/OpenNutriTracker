import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/page_load_error.dart';
import 'package:opennutritracker/core/presentation/widgets/section_group.dart';
import 'package:opennutritracker/core/presentation/widgets/calories_profile_info_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/year_of_birth_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_overview.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/profile_switcher_header.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_gender_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_goal_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_height_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weekly_weight_goal_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_pal_category_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_target_weight_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/waist_to_height_ratio_label.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/water_goal_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  /// Room below the last row for the centre-docked Add button, which rides
  /// half of its height above the bottom bar and so over the end of this list.
  /// The old 32 dp left the last row 5 dp above the button, close enough that
  /// a tap meant for it could open the Add sheet instead (#1368).
  static const double _fabClearance =
      Dimens.addButtonSize / 2 + Dimens.spacing32;

  static final _log = Logger('ProfilePage');

  late ProfileBloc _profileBloc;

  /// The message about a change that failed, while it is shown.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _failure;

  @override
  void initState() {
    _profileBloc = locator<ProfileBloc>();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ProfileBloc, ProfileState>(
      bloc: _profileBloc,
      builder: (context, state) {
        if (state is ProfileInitial) {
          _profileBloc.add(LoadProfileEvent());
          return _getLoadingContent();
        } else if (state is ProfileLoadingState) {
          return _getLoadingContent();
        } else if (state is ProfileFailedState) {
          return PageLoadError(
            onRetry: () => _profileBloc.add(LoadProfileEvent()),
            retryIdentifier: 'profile-retry',
          );
        } else if (state is ProfileLoadedState) {
          return _getLoadedContent(context, state);
        } else {
          return _getLoadingContent();
        }
      },
    );
  }

  Widget _getLoadingContent() {
    return const Center(child: CircularProgressIndicator());
  }

  Widget _getLoadedContent(BuildContext context, ProfileLoadedState state) {
    // Null when it is hidden (#1753) or can't be worked out (#1754).
    final userBMIEntity = state.showBmiCard ? state.userBMI : null;
    final user = state.userEntity;
    final bodyWeightUnit = state.bodyWeightUnit;
    final usesImperialHeightUnits = state.usesImperialHeightUnits;
    final effectiveWaterGoalMl = state.effectiveWaterGoalMl;
    final usesImperialFoodUnits = state.usesImperialFoodUnits;
    final waistToHeightRatio = state.waistToHeightRatio;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    // For what the user hasn't entered yet (#1754). Tapping the row adds it.
    final notSet = S.of(context).profileTargetWeightNotSetLabel;
    final weightKG = user.weightKG;
    final heightCM = user.heightCM;
    final age = user.age;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing12,
        Dimens.spacing16,
        _fabClearance,
      ),
      children: [
        const ProfileSwitcherHeader(),
        const SizedBox(height: Dimens.spacing24),
        // One slot whether shown or not (#1753), as for the ratio below. The
        // rows after them keep their index, so the inline Settings stays open
        // while its switch is used.
        if (userBMIEntity != null)
          BMIOverview(
            bmiValue: userBMIEntity.bmiValue,
            nutritionalStatus: userBMIEntity.nutritionalStatus,
          )
        else
          const SizedBox.shrink(),
        if (waistToHeightRatio != null)
          WaistToHeightRatioLabel(ratio: waistToHeightRatio)
        else
          const SizedBox.shrink(),
        if (userBMIEntity != null || waistToHeightRatio != null)
          const SizedBox(height: Dimens.spacing32)
        else
          const SizedBox.shrink(),
        SectionHeader(label: S.of(context).goalLabel, palette: palette),
        const SizedBox(height: Dimens.spacing12),
        SectionGroup(
          palette: palette,
          tiles: [
            _ProfileTile(
              identifier: 'profile-activity',
              palette: palette,
              icon: Icons.directions_walk_rounded,
              title: S.of(context).activityLabel,
              subtitle: user.pal?.getName(context) ?? notSet,
              onTap: () => _showSetPALCategoryDialog(context),
            ),
            _ProfileTile(
              identifier: 'profile-goal',
              palette: palette,
              icon: Icons.flag_rounded,
              title: S.of(context).goalLabel,
              subtitle: user.goal?.getName(context) ?? notSet,
              onTap: () => _showSetGoalDialog(context),
            ),
            _ProfileTile(
              identifier: 'profile-weekly-goal',
              palette: palette,
              icon: Icons.trending_down_rounded,
              title: S.of(context).weeklyWeightGoalLabel,
              subtitle: _weeklyGoalSubtitle(context, user, bodyWeightUnit),
              onTap: () => _showSetWeeklyWeightGoalDialog(
                context,
                user,
                bodyWeightUnit,
              ),
            ),
          ],
        ),
        const SizedBox(height: Dimens.spacing24),
        SectionHeader(label: S.of(context).weightLabel, palette: palette),
        const SizedBox(height: Dimens.spacing12),
        SectionGroup(
          palette: palette,
          tiles: [
            _ProfileTile(
              identifier: 'profile-weight',
              palette: palette,
              icon: Icons.monitor_weight_rounded,
              title: S.of(context).weightLabel,
              subtitleWidget: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    weightKG == null
                        ? notSet
                        : formatBodyWeight(
                            weightKG,
                            bodyWeightUnit,
                            kgLabel: S.of(context).kgLabel,
                            lbLabel: S.of(context).lbsLabel,
                            stLabel: S.of(context).stLabel,
                          ),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: palette.textMuted,
                        ),
                  ),
                  // #119: When the user has set a concrete target weight, surface
                  // the distance to it directly below the current weight. The
                  // delta is signed-agnostic — the message holds whether the
                  // target is above or below current (cut or gain).
                  if (weightKG != null && user.targetWeightKg != null)
                    Text(
                      _targetWeightSubLabel(
                        context,
                        weightKG,
                        user.targetWeightKg!,
                        bodyWeightUnit,
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: palette.textMuted,
                          ),
                    ),
                ],
              ),
              onTap: () {
                _showSetWeightDialog(context, user, bodyWeightUnit);
              },
            ),
            _ProfileTile(
              identifier: 'profile-target-weight',
              palette: palette,
              icon: Icons.flag_rounded,
              title: S.of(context).profileTargetWeightLabel,
              subtitle: user.targetWeightKg == null
                  ? notSet
                  : formatBodyWeight(
                      user.targetWeightKg!,
                      bodyWeightUnit,
                      kgLabel: S.of(context).kgLabel,
                      lbLabel: S.of(context).lbsLabel,
                      stLabel: S.of(context).stLabel,
                    ),
              onTap: () =>
                  _showSetTargetWeightDialog(context, user, bodyWeightUnit),
            ),
            // The opt-in linear taper scales the daily kcal deficit down
            // as current weight approaches the target. Surfaced here only
            // once a target weight is set, since without one the toggle
            // has nothing to scale against.
            if (user.targetWeightKg != null)
              _ProfileSwitchTile(
                identifier: 'profile-calorie-taper',
                palette: palette,
                icon: Icons.trending_down_rounded,
                title: S.of(context).settingsCaloriesTaperLabel,
                subtitle: S.of(context).settingsCaloriesTaperDescription,
                value: user.caloriesTaperEnabled,
                onChanged: (v) =>
                    _save(() => _profileBloc.setCaloriesTaperEnabled(v)),
              ),
            _ProfileTile(
              identifier: 'profile-weight-history',
              palette: palette,
              icon: Icons.show_chart_rounded,
              title: S.of(context).profileWeightHistoryTitle,
              showChevron: true,
              onTap: () => Navigator.of(
                context,
              ).pushNamed(NavigationOptions.weightHistoryRoute),
            ),
            _ProfileTile(
              identifier: 'profile-waist-history',
              palette: palette,
              icon: Icons.straighten_rounded,
              title: S.of(context).waistHistoryTitle,
              showChevron: true,
              onTap: () => Navigator.of(
                context,
              ).pushNamed(NavigationOptions.waistHistoryRoute),
            ),
            _ProfileTile(
              identifier: 'profile-body-fat-history',
              palette: palette,
              icon: Icons.percent_rounded,
              title: S.of(context).bodyFatHistoryTitle,
              showChevron: true,
              onTap: () => Navigator.of(
                context,
              ).pushNamed(NavigationOptions.bodyFatHistoryRoute),
            ),
            _ProfileTile(
              identifier: 'profile-fasting-entry',
              palette: palette,
              icon: Icons.timer_rounded,
              title: S.of(context).profileFastingEntry,
              showChevron: true,
              onTap: () =>
                  Navigator.of(context).pushNamed(NavigationOptions.fastingRoute),
            ),
          ],
        ),
        const SizedBox(height: Dimens.spacing24),
        SectionHeader(
          label: S.of(context).settingsWaterGoalLabel,
          palette: palette,
        ),
        const SizedBox(height: Dimens.spacing12),
        SectionGroup(
          palette: palette,
          tiles: [
            _ProfileTile(
              identifier: 'profile-water-goal',
              palette: palette,
              icon: Icons.water_drop_rounded,
              title: S.of(context).settingsWaterGoalLabel,
              subtitle: usesImperialFoodUnits
                  ? '${UnitCalc.mlToFlOz(effectiveWaterGoalMl.toDouble()).round()} ${S.of(context).flOzUnit}'
                  : '$effectiveWaterGoalMl ${S.of(context).mlLabel}',
              onTap: () => _showWaterGoalDialog(context, usesImperialFoodUnits),
            ),
          ],
        ),
        const SizedBox(height: Dimens.spacing24),
        SectionHeader(
          label: S.of(context).profileLabel,
          palette: palette,
        ),
        const SizedBox(height: Dimens.spacing12),
        SectionGroup(
          palette: palette,
          tiles: [
            _ProfileTile(
              identifier: 'profile-height',
              palette: palette,
              icon: Icons.height_rounded,
              title: S.of(context).heightLabel,
              subtitle: heightCM == null
                  ? notSet
                  : formatHeight(
                      heightCM,
                      usesImperialHeightUnits,
                      cmLabel: S.of(context).cmLabel,
                      ftLabel: S.of(context).ftLabel,
                      inLabel: S.of(context).inLabel,
                    ),
              onTap: () {
                _showSetHeightDialog(context, user, usesImperialHeightUnits);
              },
            ),
            _ProfileTile(
              identifier: 'profile-age',
              palette: palette,
              icon: Icons.cake_rounded,
              title: S.of(context).ageLabel,
              subtitle: age == null ? notSet : S.of(context).yearsLabel(age),
              onTap: () {
                _showSetBirthdayDialog(context, user);
              },
            ),
            _ProfileTile(
              identifier: 'profile-gender',
              palette: palette,
              icon: Icons.person_outline_rounded,
              iconWidget: user.gender?.getIcon(),
              title: S.of(context).genderLabel,
              subtitle: user.gender?.getName(context) ?? notSet,
              onTap: () {
                _showSetGenderDialog(context, user);
              },
            ),
            if (user.gender == UserGenderEntity.nonBinary)
              _ProfileTile(
                identifier: 'profile-calories-profile',
                palette: palette,
                icon: Icons.tune_rounded,
                title: S.of(context).caloriesProfileInfoTitle,
                subtitle: (user.caloriesProfile ?? CaloriesProfileEntity.averaged)
                    .getName(context),
                onTap: () {
                  _showCaloriesProfileDialog(context, user);
                },
              ),
          ],
        ),
        const SizedBox(height: Dimens.spacing24),
        SectionHeader(label: S.of(context).recipesLabel, palette: palette),
        const SizedBox(height: Dimens.spacing12),
        SectionGroup(
          palette: palette,
          tiles: [
            _ProfileTile(
              identifier: 'profile-recipes',
              palette: palette,
              icon: Icons.menu_book_rounded,
              title: S.of(context).recipesLabel,
              showChevron: true,
              onTap: () =>
                  Navigator.of(context).pushNamed(NavigationOptions.recipesRoute),
            ),
          ],
        ),
        const SizedBox(height: Dimens.spacing24),
        // The full settings surface lives inline so You is the single home for
        // identity, goals and app preferences — but collapsed by default so the
        // tab stays scannable. Reuses SettingsScreen unchanged; the pushed route
        // still works for any other caller.
        AppCard(
          padding: EdgeInsets.zero,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              tilePadding: const EdgeInsets.symmetric(
                horizontal: Dimens.spacing16,
                vertical: Dimens.spacing4,
              ),
              leading: Icon(Icons.settings_rounded, color: palette.textMuted),
              title: Text(
                S.of(context).settingsLabel,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              childrenPadding: const EdgeInsets.only(bottom: Dimens.spacing8),
              children: const [SettingsScreen(embedded: true)],
            ),
          ),
        ),
      ],
    );
  }

  /// Runs [write], which saves one change. If any part of it fails, the
  /// profile is put back as it was, today's goal with it, and one message
  /// says so; trying again starts from what is stored.
  ///
  /// Nothing is saved once a profile switch has overtaken the change.
  Future<void> _save(Future<void> Function() write) async {
    if (!mounted) return;
    // Looked up first: the user can leave the page during the write.
    final messenger = ScaffoldMessenger.of(context);
    final message = S.of(context).customMealsChangeFailedSnackbar;
    // Tried again: the message about the last try is out of date.
    if (_failure != null) messenger.removeCurrentSnackBar();
    try {
      // One lock for all of it, so a second change waits until this one is
      // stored or put back.
      await withTrackedDayLockOnProfile(() async {
        final before = await _profileBloc.getUser();
        try {
          await write();
        } catch (_) {
          await _putBack(before);
          rethrow;
        }
      });
    } catch (error, stackTrace) {
      _log.severe('Saving a profile change failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      messenger.removeCurrentSnackBar();
      final failure = messenger.showSnackBar(SnackBar(content: Text(message)));
      _failure = failure;
      unawaited(
        failure.closed.whenComplete(() {
          if (identical(_failure, failure)) _failure = null;
        }),
      );
    }
  }

  /// Stores [before] again and works out today's goal from it. That can fail
  /// too, on a full disk for example; the page then shows what is stored.
  Future<void> _putBack(UserEntity before) async {
    try {
      await _profileBloc.updateUser(before);
    } catch (error, stackTrace) {
      _log.severe('Putting the profile back failed', error, stackTrace);
      _profileBloc.add(LoadProfileEvent());
    }
  }

  /// Saves [change], made to the stored user and not to the instance the
  /// tiles show, which must keep the stored values if the write fails.
  Future<void> _saveUser(void Function(UserEntity user) change) =>
      _save(() async {
        final user = await _profileBloc.getUser();
        change(user);
        await _profileBloc.updateUser(user);
      });

  Future<void> _showSetPALCategoryDialog(BuildContext context) async {
    final selectedPalCategory = await showDialog<UserPALEntity>(
      context: context,
      builder: (BuildContext context) => const SetPALCategoryDialog(),
    );
    if (selectedPalCategory != null) {
      await _saveUser((user) => user.pal = selectedPalCategory);
    }
  }

  String _weeklyGoalSubtitle(
    BuildContext context,
    UserEntity user,
    BodyWeightUnit bodyWeightUnit,
  ) {
    final goal = user.weeklyWeightGoalKg;
    if (goal == null) return S.of(context).weeklyWeightGoalNoneLabel;
    if (goal == 0.0) return S.of(context).goalMaintainWeight;
    switch (bodyWeightUnit) {
      case BodyWeightUnit.kg:
        final sign = goal > 0 ? '+' : '';
        return S.of(context).weeklyWeightGoalKgPerWeek('$sign${goal.toStringAsFixed(2)}');
      case BodyWeightUnit.lb:
        final displayLb = goal * 2.20462;
        final sign = displayLb > 0 ? '+' : '';
        return S.of(context).weeklyWeightGoalLbsPerWeek('$sign${displayLb.toStringAsFixed(2)}');
      case BodyWeightUnit.st:
        final displaySt = goal * 2.20462 / 14;
        final sign = displaySt > 0 ? '+' : '';
        return '$sign${displaySt.toStringAsFixed(2)} ${S.of(context).stLabel}'
            '${S.of(context).trendsPerWeekSuffix}';
    }
  }

  Future<void> _showSetWeeklyWeightGoalDialog(
    BuildContext context,
    UserEntity userEntity,
    BodyWeightUnit bodyWeightUnit,
  ) async {
    final result = await showDialog<WeeklyWeightGoalResult>(
      context: context,
      builder: (context) => SetWeeklyWeightGoalDialog(
        currentGoalKg: userEntity.weeklyWeightGoalKg,
        bodyWeightUnit: bodyWeightUnit,
      ),
    );
    switch (result) {
      // null when the framework returns from a back-button pop, treated
      // as cancellation alongside the explicit Cancel case.
      case null:
      case WeeklyWeightGoalCancelled():
        return;
      case WeeklyWeightGoalCleared():
        await _saveUser((user) => user.weeklyWeightGoalKg = null);
      case WeeklyWeightGoalSet(:final kgPerWeek):
        await _saveUser((user) => user.weeklyWeightGoalKg = kgPerWeek);
    }
  }

  Future<void> _showSetGoalDialog(BuildContext context) async {
    final selectedGoal = await showDialog<UserWeightGoalEntity>(
      context: context,
      builder: (BuildContext context) => const SetWeightGoalDialog(),
    );
    if (selectedGoal == null) return;
    await _saveUser((user) {
      user.goal = selectedGoal;
      // A weekly rate decides the calories over the goal, so one that goes
      // another way would leave the new goal without any effect.
      final rate = user.weeklyWeightGoalKg;
      if (rate != null && !_rateFitsGoal(rate, selectedGoal)) {
        user.weeklyWeightGoalKg = null;
      }
    });
  }

  bool _rateFitsGoal(double kgPerWeek, UserWeightGoalEntity goal) =>
      switch (goal) {
        UserWeightGoalEntity.loseWeight => kgPerWeek < 0,
        UserWeightGoalEntity.maintainWeight => kgPerWeek == 0,
        UserWeightGoalEntity.gainWeight => kgPerWeek > 0,
      };

  Future<void> _showSetHeightDialog(
    BuildContext context,
    UserEntity userEntity,
    bool usesImperialUnits,
  ) async {
    final selectedHeightCm = await showDialog<double>(
      context: context,
      builder: (context) => SetHeightDialog(
        userHeightCm: userEntity.heightCM,
        usesImperialUnits: usesImperialUnits,
      ),
    );
    if (selectedHeightCm != null) {
      await _saveUser((user) => user.heightCM = selectedHeightCm);
    }
  }

  Future<void> _showSetWeightDialog(
    BuildContext context,
    UserEntity userEntity,
    BodyWeightUnit bodyWeightUnit,
  ) async {
    final newKg = await showDialog<double>(
      context: context,
      builder: (context) => SetWeightDialog(
        initialKg: userEntity.weightKG,
        unit: bodyWeightUnit,
      ),
    );
    if (newKg != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final addWeightLog = locator<AddWeightLogUsecase>();
      await _save(
        () => addWeightLog.putBackOnFailure(today, () async {
          await addWeightLog.changeWeight(today, newKg);

          // changeWeight already persisted today's weight onto the user record, so
          // reload it and route through ProfileBloc.updateUser purely so the
          // profile screen, diary, and home all refresh in one go — mirrors
          // QuickWeightWidget._showWeightDialog on the home screen.
          final updatedUser = await locator<GetUserUsecase>().getUserData();
          await _profileBloc.updateUser(updatedUser);
        }),
      );
    }
  }

  Future<void> _showSetTargetWeightDialog(
    BuildContext context,
    UserEntity userEntity,
    BodyWeightUnit bodyWeightUnit,
  ) async {
    // Seed the picker from the existing target if set, otherwise from the
    // user's current weight so the wheel doesn't snap to a wildly different
    // value on first use. The dialog returns a TargetWeightDialogResult so
    // we can distinguish "user cancelled" (null) from "user picked a value"
    // (set) and from "user explicitly cleared the target" (clear flag).
    final seedKg = userEntity.targetWeightKg ?? userEntity.weightKG;
    final result = await showDialog<TargetWeightDialogResult>(
      context: context,
      builder: (context) => SetTargetWeightDialog(
        initialKg: seedKg,
        hasExistingTarget: userEntity.targetWeightKg != null,
        unit: bodyWeightUnit,
      ),
    );
    if (result == null) return;
    await _saveUser((user) {
      if (result.clear) {
        user.targetWeightKg = null;
      } else if (result.value != null) {
        // The dialog now returns kg directly.
        user.targetWeightKg = result.value;
      }
    });
  }

  Future<void> _showSetBirthdayDialog(
    BuildContext context,
    UserEntity userEntity,
  ) async {
    final birthday = await YearOfBirthDialog.show(
      context,
      birthday: userEntity.birthday,
      suggestsYear: false,
    );
    if (birthday == null) return;
    await _saveUser((user) => user.birthday = birthday);
  }

  Future<void> _showSetGenderDialog(
    BuildContext context,
    UserEntity userEntity,
  ) async {
    final selectedGender = await showDialog<UserGenderEntity>(
      context: context,
      builder: (BuildContext context) => const SetGenderDialog(),
    );
    if (selectedGender == null) return;

    // Switching to non-binary: prompt for hormone profile and persist BOTH
    // fields in a single updateUser call. Issuing two saves (one for the
    // gender, one for the profile) used to race — by the time the home
    // recomputed kcal, only the gender write had landed and the profile
    // was still null, so every choice rendered as "averaged".
    CaloriesProfileEntity? selected;
    if (selectedGender == UserGenderEntity.nonBinary) {
      if (context.mounted) {
        selected = await showDialog<CaloriesProfileEntity>(
          context: context,
          builder: (BuildContext context) => CaloriesProfileInfoDialog(
            initialProfile:
                userEntity.caloriesProfile ?? CaloriesProfileEntity.averaged,
          ),
        );
      }
    }

    await _saveUser((user) {
      user.gender = selectedGender;
      if (selectedGender == UserGenderEntity.nonBinary) {
        // If the user cancelled the picker but is now non-binary, store the
        // implicit default explicitly so reads don't keep falling back.
        user.caloriesProfile =
            selected ?? user.caloriesProfile ?? CaloriesProfileEntity.averaged;
      } else {
        // Switching back to binary — drop any previously set hormone profile.
        // The field is meaningless outside of nonBinary.
        user.caloriesProfile = null;
      }
    });
  }

  void _showWaterGoalDialog(BuildContext context, bool usesImperialUnits) {
    showDialog(
      context: context,
      builder: (context) => WaterGoalDialog(
        settingsBloc: locator<SettingsBloc>(),
        homeBloc: locator<HomeBloc>(),
        usesImperialUnits: usesImperialUnits,
      ),
    );
  }

  Future<void> _showCaloriesProfileDialog(
    BuildContext context,
    UserEntity userEntity,
  ) async {
    final selected = await showDialog<CaloriesProfileEntity>(
      context: context,
      builder: (BuildContext context) => CaloriesProfileInfoDialog(
        initialProfile:
            userEntity.caloriesProfile ?? CaloriesProfileEntity.averaged,
      ),
    );
    if (selected == null) return;
    await _saveUser((user) => user.caloriesProfile = selected);
  }

  String _targetWeightSubLabel(
    BuildContext context,
    double weightKG,
    double targetWeightKg,
    BodyWeightUnit bodyWeightUnit,
  ) {
    final deltaKg = (targetWeightKg - weightKG).abs();
    // Treat "close enough" as reached — under 0.1 kg the noise in body
    // weight measurements outweighs the difference and a "you've reached
    // your target" message lands better than "0.0 kg to go".
    if (deltaKg < 0.1) {
      return S.of(context).profileTargetWeightReached;
    }
    final String formatted;
    switch (bodyWeightUnit) {
      case BodyWeightUnit.kg:
        formatted = '${deltaKg.toStringAsFixed(1)} ${S.of(context).kgLabel}';
      case BodyWeightUnit.lb:
        formatted =
            '${(deltaKg * 2.20462).toStringAsFixed(1)} ${S.of(context).lbsLabel}';
      case BodyWeightUnit.st:
        // Split at the one decimal this line prints, so a remainder that
        // rounds to 14 lb lands as the next whole stone instead.
        final (stones, pounds) = UnitCalc.kgToStLb(deltaKg, poundsDecimals: 1);
        formatted =
            '$stones ${S.of(context).stLabel} ${pounds.toStringAsFixed(1)} ${S.of(context).lbsLabel}';
    }
    return S.of(context).profileTargetWeightToGo(formatted);
  }
}

/// A quiet section label that gives the grouped cards a consistent rhythm —
/// muted, lightly tracked, sitting just above the card it introduces.
/// A single tappable row inside a [_ProfileGroup]. Keeps the underlying
/// [ListTile] (so its role semantics carry through) but dresses the leading
/// icon as a soft, accent-tinted rounded chip in the friendly-flat style.
class _ProfileTile extends StatelessWidget {
  final String identifier;
  final AppPalette palette;
  final IconData? icon;
  final Widget? iconWidget;
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final bool showChevron;
  final VoidCallback onTap;

  const _ProfileTile({
    required this.identifier,
    required this.palette,
    required this.title,
    required this.onTap,
    this.icon,
    this.iconWidget,
    this.subtitle,
    this.subtitleWidget,
    this.showChevron = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final text = Theme.of(context).textTheme;
    return Semantics(
      identifier: identifier,
      child: ListTile(
        leading: _IconChip(palette: palette, icon: icon, iconWidget: iconWidget),
        title: Text(
          title,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: subtitleWidget ??
            (subtitle != null
                ? Text(
                    subtitle!,
                    style: text.bodyMedium?.copyWith(color: palette.textMuted),
                  )
                : null),
        trailing: showChevron
            ? Icon(Icons.chevron_right_rounded, color: accent)
            : null,
        onTap: onTap,
      ),
    );
  }
}

/// Switch variant of [_ProfileTile] for the calorie-taper toggle.
class _ProfileSwitchTile extends StatelessWidget {
  final String identifier;
  final AppPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ProfileSwitchTile({
    required this.identifier,
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      identifier: identifier,
      child: SwitchListTile(
        secondary: _IconChip(palette: palette, icon: icon),
        title: Text(
          title,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          subtitle,
          style: text.bodySmall?.copyWith(color: palette.textMuted),
        ),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

/// The soft rounded leading chip shared by every profile row — a tinted square
/// holding the row's icon in the active accent.
class _IconChip extends StatelessWidget {
  final AppPalette palette;
  final IconData? icon;
  final Widget? iconWidget;

  const _IconChip({required this.palette, this.icon, this.iconWidget});

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: Dimens.borderRadiusS,
      ),
      child: IconTheme(
        data: IconThemeData(color: accent, size: 22),
        child: Center(child: iconWidget ?? Icon(icon, color: accent, size: 22)),
      ),
    );
  }
}
