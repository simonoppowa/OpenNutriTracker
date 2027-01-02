import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/extra_meal_section.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/presentation/widgets/low_kcal_warning_card.dart';
import 'package:opennutritracker/core/presentation/widgets/page_load_error.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_vertial_list.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_activity_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/entry_change_snack_bar.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/disclaimer_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/try_entry_change.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_active_energy_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/dashboard_widget.dart';
import 'package:opennutritracker/features/home/presentation/widgets/home_overview_layout.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/home/presentation/widgets/fasting_home_chip.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_water_widget.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';
import 'package:opennutritracker/features/kept_barcodes/presentation/widgets/kept_barcodes_home_tile.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final log = Logger('HomePage');

  late HomeBloc _homeBloc;
  bool _isIntakeDragging = false;
  bool _isActivityDragging = false;

  /// Whether the disclaimer is open or about to be. Home is built again for
  /// more than new data, for example on every frame of a theme change.
  bool _disclaimerOpen = false;
  bool get _isDragging => _isIntakeDragging || _isActivityDragging;

  /// Whether the next load of Home is there to show a new active energy.
  bool _loadsNewActiveEnergy = false;

  @override
  void initState() {
    WidgetsBinding.instance.addObserver(this);
    _homeBloc = locator<HomeBloc>();
    // Workouts that landed in the health store while the app was closed. Run
    // from here rather than from bootstrap so a launch import reaches the
    // same diary refresh a resume import does.
    unawaited(_importHealthWorkouts());
    unawaited(locator<ExportDiaryToHealthUsecase>().exportIfDue());
    // Loaded before this page was there to hear of it, as after a profile
    // switch.
    if (_homeBloc.state is HomeLoadedState) unawaited(_refreshActiveEnergy());
    super.initState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HomeViewport(child: _getContent());

  Widget _getContent() {
    return BlocConsumer<HomeBloc, HomeState>(
      bloc: _homeBloc,
      listenWhen: (_, state) => state is HomeLoadedState,
      listener: (_, _) => unawaited(_refreshActiveEnergy()),
      builder: (context, state) {
        if (state is HomeInitial) {
          _homeBloc.add(const LoadItemsEvent());
          return _getLoadingContent();
        } else if (state is HomeLoadingState) {
          return _getLoadingContent();
        } else if (state is HomeFailedState) {
          return PageLoadError(
            onRetry: () => _homeBloc.add(const LoadItemsEvent()),
            retryIdentifier: 'home-retry',
          );
        } else if (state is HomeLoadedState) {
          return _getLoadedContent(
            context,
            state.showDisclaimerDialog,
            state.totalKcalDaily,
            state.kcalTargetWeekday,
            state.userGender,
            state.userCaloriesProfile,
            state.totalKcalLeft,
            state.totalKcalSupplied,
            state.totalKcalBurned,
            state.totalCarbsIntake,
            state.totalFatsIntake,
            state.totalProteinsIntake,
            state.totalCarbsGoal,
            state.totalFatsGoal,
            state.totalProteinsGoal,
            state.breakfastIntakeList,
            state.lunchIntakeList,
            state.dinnerIntakeList,
            state.snackIntakeList,
            state.extraMeals,
            state.userActivityList,
            state.usesImperialUnits,
            state.bodyWeightUnit,
            state.showActivityTracking,
            state.showMealMacros,
            state.userWeightKg,
            state.breakfastKcalTarget,
            state.lunchKcalTarget,
            state.dinnerKcalTarget,
            state.snackKcalTarget,
            state.breakfastSharePct,
            state.lunchSharePct,
            state.dinnerSharePct,
            state.snackSharePct,
            state.waterMlToday,
            state.waterGoalMl,
          );
        } else {
          return _getLoadingContent();
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      log.info('App resumed');
      _refreshPageOnDayChange();
      unawaited(_importHealthWorkouts());
    }
    // On pause too, so a meal logged just before switching to the health app
    // is there when it opens.
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.paused) {
      unawaited(locator<ExportDiaryToHealthUsecase>().exportIfDue());
    }
    super.didChangeAppLifecycleState(state);
  }

  Widget _getLoadingContent() {
    return const Center(child: CircularProgressIndicator());
  }

  Widget _getLoadedContent(
    BuildContext context,
    bool showDisclaimerDialog,
    double totalKcalDaily,
    int? kcalTargetWeekday,
    UserGenderEntity userGender,
    CaloriesProfileEntity? userCaloriesProfile,
    double totalKcalLeft,
    double totalKcalSupplied,
    double totalKcalBurned,
    double totalCarbsIntake,
    double totalFatsIntake,
    double totalProteinsIntake,
    double totalCarbsGoal,
    double totalFatsGoal,
    double totalProteinsGoal,
    List<IntakeEntity> breakfastIntakeList,
    List<IntakeEntity> lunchIntakeList,
    List<IntakeEntity> dinnerIntakeList,
    List<IntakeEntity> snackIntakeList,
    List<ExtraMealSection> extraMeals,
    List<UserActivityEntity> userActivities,
    bool usesImperialUnits,
    BodyWeightUnit bodyWeightUnit,
    bool showActivityTracking,
    bool showMealMacros,
    double userWeightKg,
    double breakfastKcalTarget,
    double lunchKcalTarget,
    double dinnerKcalTarget,
    double snackKcalTarget,
    int breakfastSharePct,
    int lunchSharePct,
    int dinnerSharePct,
    int snackSharePct,
    int waterMlToday,
    int waterGoalMl,
  ) {
    if (showDisclaimerDialog) {
      _showDisclaimerDialog(context);
    }
    final extraMealTypes = [
      for (final meal in extraMeals) AddMealType(meal.type),
    ];
    return Stack(
      children: [
        ListView(
          children: [
            HomeOverviewLayout(
              fasting: const FastingHomeChip(),
              dashboard: DashboardWidget(
                totalKcalDaily: totalKcalDaily,
                kcalTargetWeekday: kcalTargetWeekday,
                totalKcalLeft: totalKcalLeft,
                totalKcalSupplied: totalKcalSupplied,
                totalKcalBurned: totalKcalBurned,
                totalCarbsIntake: totalCarbsIntake,
                totalFatsIntake: totalFatsIntake,
                totalProteinsIntake: totalProteinsIntake,
                totalCarbsGoal: totalCarbsGoal,
                totalFatsGoal: totalFatsGoal,
                totalProteinsGoal: totalProteinsGoal,
                intakes: [
                  ...breakfastIntakeList,
                  ...lunchIntakeList,
                  ...dinnerIntakeList,
                  ...snackIntakeList,
                  for (final meal in extraMeals) ...meal.intakes,
                ],
                usesImperialUnits: usesImperialUnits,
              ),
              quickLog: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Dimens.spacing16,
                  Dimens.spacing8,
                  Dimens.spacing16,
                  Dimens.spacing4,
                ),
                // Wrap rather than Row so the water button drops onto a second
                // line beside a wide weight or at large text scale, instead of
                // cutting off its total.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Dimens.spacing8,
                  runSpacing: Dimens.spacing8,
                  children: [
                    QuickWeightWidget(
                      weightKg: userWeightKg,
                      bodyWeightUnit: bodyWeightUnit,
                    ),
                    QuickWaterWidget(
                      waterMlToday: waterMlToday,
                      waterGoalMl: waterGoalMl,
                      usesImperialUnits: usesImperialUnits,
                    ),
                  ],
                ),
              ),
            ),
            const KeptBarcodesHomeTile(),
            // Day-one / empty-day guidance: when nothing is logged yet, point
            // the way to the centre + rather than leaving a silent dashboard.
            if (breakfastIntakeList.isEmpty &&
                lunchIntakeList.isEmpty &&
                dinnerIntakeList.isEmpty &&
                snackIntakeList.isEmpty &&
                extraMeals.every((meal) => meal.intakes.isEmpty) &&
                userActivities.isEmpty)
              EmptyHint(
                icon: Icons.add_circle_outline_rounded,
                title: S.of(context).homeFirstMealHint,
              ),
            if (CalorieGoalCalc.isBelowRecommendedDailyKcalFloor(
              goalKcal: totalKcalDaily,
              gender: userGender,
              caloriesProfile: userCaloriesProfile,
            ))
              LowKcalWarningCard(
                thresholdKcal: CalorieGoalCalc.recommendedDailyKcalFloor(
                  gender: userGender,
                  caloriesProfile: userCaloriesProfile,
                ),
              ),
            if (showActivityTracking)
              ActivityVerticalList(
                day: DateTime.now(),
                title: S.of(context).activityLabel,
                userActivityList: userActivities,
                onItemLongPressedCallback: onActivityItemLongPressed,
                onItemTappedCallback: onActivityItemTapped,
                onItemDragCallback: onActivityItemDrag,
              ),
            // #150 follow-up: a 0% share (e.g. OMAD sets snack to 0) hides an
            // empty section so the home view doesn't carry a header the user
            // explicitly opted out of. A section that holds intakes always
            // shows, so they stay editable and deletable (#1305).
            if (IntakeVerticalList.isShown(
              sharePct: breakfastSharePct,
              intakes: breakfastIntakeList,
            ))
              IntakeVerticalList(
                day: DateTime.now(),
                title: S.of(context).breakfastLabel,
                listIcon: IntakeTypeEntity.breakfast.getIconData(),
                addMealType: AddMealType.breakfastType,
                intakeList: breakfastIntakeList,
                onDeleteIntakeCallback: onDeleteIntake,
                onItemDragCallback: onIntakeItemDrag,
                onItemTappedCallback: onIntakeItemTapped,
                usesImperialUnits: usesImperialUnits,
                showMealMacros: showMealMacros,
                extraMealTypes: extraMealTypes,
                mealKcalTarget: breakfastKcalTarget,
              ),
            if (IntakeVerticalList.isShown(
              sharePct: lunchSharePct,
              intakes: lunchIntakeList,
            ))
              IntakeVerticalList(
                day: DateTime.now(),
                title: S.of(context).lunchLabel,
                listIcon: IntakeTypeEntity.lunch.getIconData(),
                addMealType: AddMealType.lunchType,
                intakeList: lunchIntakeList,
                onDeleteIntakeCallback: onDeleteIntake,
                onItemDragCallback: onIntakeItemDrag,
                onItemTappedCallback: onIntakeItemTapped,
                usesImperialUnits: usesImperialUnits,
                showMealMacros: showMealMacros,
                extraMealTypes: extraMealTypes,
                mealKcalTarget: lunchKcalTarget,
              ),
            if (IntakeVerticalList.isShown(
              sharePct: dinnerSharePct,
              intakes: dinnerIntakeList,
            ))
              IntakeVerticalList(
                day: DateTime.now(),
                title: S.of(context).dinnerLabel,
                addMealType: AddMealType.dinnerType,
                listIcon: IntakeTypeEntity.dinner.getIconData(),
                intakeList: dinnerIntakeList,
                onDeleteIntakeCallback: onDeleteIntake,
                onItemDragCallback: onIntakeItemDrag,
                onItemTappedCallback: onIntakeItemTapped,
                usesImperialUnits: usesImperialUnits,
                showMealMacros: showMealMacros,
                extraMealTypes: extraMealTypes,
                mealKcalTarget: dinnerKcalTarget,
              ),
            if (IntakeVerticalList.isShown(
              sharePct: snackSharePct,
              intakes: snackIntakeList,
            ))
              IntakeVerticalList(
                day: DateTime.now(),
                title: S.of(context).snackLabel,
                listIcon: IntakeTypeEntity.snack.getIconData(),
                addMealType: AddMealType.snackType,
                intakeList: snackIntakeList,
                onDeleteIntakeCallback: onDeleteIntake,
                onItemDragCallback: onIntakeItemDrag,
                onItemTappedCallback: onIntakeItemTapped,
                usesImperialUnits: usesImperialUnits,
                showMealMacros: showMealMacros,
                extraMealTypes: extraMealTypes,
                mealKcalTarget: snackKcalTarget,
              ),
            for (final meal in extraMeals)
              IntakeVerticalList(
                key: ValueKey(meal.type),
                day: DateTime.now(),
                title: meal.name,
                listIcon: meal.type.getIconData(),
                addMealType: AddMealType(meal.type),
                intakeList: meal.intakes,
                onDeleteIntakeCallback: onDeleteIntake,
                onItemDragCallback: onIntakeItemDrag,
                onItemTappedCallback: onIntakeItemTapped,
                usesImperialUnits: usesImperialUnits,
                showMealMacros: showMealMacros,
                extraMealTypes: extraMealTypes,
              ),
            const SizedBox(height: 48.0),
          ],
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Visibility(
            visible: _isDragging,
            child: SizedBox(
              height: 70,
              child: Stack(
                children: [
                  DragTarget<IntakeEntity>(
                    onAcceptWithDetails: (data) {
                      _confirmDelete(context, data.data);
                    },
                    onLeave: (data) {
                      setState(() {
                        _isIntakeDragging = false;
                      });
                    },
                    builder: (context, candidateData, rejectedData) {
                      return Container(
                        margin: const EdgeInsets.fromLTRB(
                          Dimens.spacing16,
                          0,
                          Dimens.spacing16,
                          Dimens.spacing12,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.error,
                          borderRadius: Dimens.borderRadiusL,
                        ),
                        child: Center(
                          child: Icon(
                            Icons.delete_rounded,
                            size: 32,
                            color: Theme.of(context).colorScheme.onError,
                          ),
                        ),
                      );
                    },
                  ),
                  DragTarget<UserActivityEntity>(
                    onAcceptWithDetails: (data) {
                      _confirmDeleteActivity(context, data.data);
                    },
                    onLeave: (data) {
                      setState(() {
                        _isActivityDragging = false;
                      });
                    },
                    builder: (context, candidateData, rejectedData) {
                      return const SizedBox.expand();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void onActivityItemLongPressed(
    BuildContext context,
    UserActivityEntity activityEntity,
  ) async {
    final startedOn = ProfileStamp.now();
    final deleteIntake = await showDialog<bool>(
      context: context,
      builder: (context) => const DeleteDialog(),
    );

    // A profile switch replaced the page while the question was open.
    if (!mounted) return;
    if (deleteIntake != null) {
      final stored = await tryEntryChange(
        this.context,
        () async =>
            startedOn.isCurrent &&
            await _homeBloc.deleteUserActivityItem(activityEntity),
      );
      _homeBloc.add(const LoadItemsEvent());
      if (stored != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          entryChangeSnackBar(
            S.of(context),
            stored: stored,
            startedOn: startedOn,
            done: S.of(context).itemDeletedSnackbar,
          ),
        );
      }
    }
  }

  void onIntakeItemLongPressed(
    BuildContext context,
    IntakeEntity intakeEntity,
  ) async {
    final startedOn = ProfileStamp.now();
    final deleteIntake = await showDialog<bool>(
      context: context,
      builder: (context) => const DeleteDialog(),
    );

    if (!mounted) return;
    if (deleteIntake != null) {
      // The write can wait for the tracked-day lock (#1317), and Home
      // reloads only once it is stored, so it does not show the old totals.
      final stored = await tryEntryChange(
        this.context,
        () async =>
            startedOn.isCurrent &&
            await _homeBloc.deleteIntakeItem(intakeEntity),
      );
      _homeBloc.add(const LoadItemsEvent());
      if (stored != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          entryChangeSnackBar(
            S.of(context),
            stored: stored,
            startedOn: startedOn,
            done: S.of(context).itemDeletedSnackbar,
          ),
        );
      }
    }
  }

  void onIntakeItemDrag(bool isDragging) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() {
        _isIntakeDragging = isDragging;
      });
    });
  }

  void onActivityItemDrag(bool isDragging) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() {
        _isActivityDragging = isDragging;
      });
    });
  }

  void onActivityItemTapped(
    BuildContext context,
    UserActivityEntity activityEntity,
  ) async {
    final startedOn = ProfileStamp.now();
    final newDuration = await showDialog<double>(
      context: context,
      builder: (context) => EditActivityDialog(activityEntity: activityEntity),
    );
    if (newDuration == EditActivityDialog.deleteResult) {
      // As in onIntakeItemTapped.
      if (mounted) onActivityItemLongPressed(this.context, activityEntity);
      return;
    }
    if (!mounted) return;
    if (newDuration != null) {
      final stored = await tryEntryChange(
        this.context,
        () async =>
            startedOn.isCurrent &&
            await _homeBloc.updateUserActivityItem(activityEntity, newDuration),
      );
      _homeBloc.add(const LoadItemsEvent());
      if (stored != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          entryChangeSnackBar(
            S.of(context),
            stored: stored,
            startedOn: startedOn,
            done: S.of(context).itemUpdatedSnackbar,
          ),
        );
      }
    }
  }

  void onIntakeItemTapped(
    BuildContext context,
    IntakeEntity intakeEntity,
    bool usesImperialUnits,
  ) async {
    final startedOn = ProfileStamp.now();
    final edit = await showDialog<IntakeEdit>(
      context: context,
      builder: (context) => EditDialog(
        intakeEntity: intakeEntity,
        usesImperialUnits: usesImperialUnits,
      ),
    );
    if (edit == EditDialog.deleteResult) {
      // Asked and confirmed as a long-press delete. From the page, not the
      // tapped card: a reload behind the dialog drops it.
      if (mounted) onIntakeItemLongPressed(this.context, intakeEntity);
      return;
    }
    if (!mounted) return;
    if (edit != null) {
      // A new date can move the entry to another day; the bloc says which.
      DateTime? movedTo;
      final stored = await tryEntryChange(this.context, () async {
        if (!startedOn.isCurrent) return false;
        final result = await _homeBloc.updateIntakeItem(
          intakeEntity.id,
          edit.fieldsFor(intakeEntity),
        );
        movedTo = result.movedTo;
        return result.stored;
      });
      _homeBloc.add(const LoadItemsEvent());
      if (stored != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          entryChangeSnackBar(
            S.of(context),
            stored: stored,
            startedOn: startedOn,
            done: intakeEditedMessage(context, movedTo),
          ),
        );
      }
    }
  }

  /// A section's "delete all" deletes on the day it was listed under, so
  /// the callback is bound to that day per build.
  Function(List<IntakeEntity>, ProfileStamp) get onDeleteIntake {
    final day = _homeBloc.currentDay;
    return (intakes, startedOn) => _deleteSection(intakes, day, startedOn);
  }

  /// Deletes a whole meal section: all of its entries or none.
  Future<void> _deleteSection(
    List<IntakeEntity> intakes,
    DateTime day,
    ProfileStamp startedOn,
  ) async {
    // A profile switch replaced the page while the question was open.
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    var stored = false;
    try {
      stored = await _homeBloc.deleteSection(
        intakes,
        day,
        startedOn: startedOn,
      );
    } catch (error, stackTrace) {
      log.severe('Deleting the meal section failed', error, stackTrace);
      Sentry.captureException(error, stackTrace: stackTrace);
    }
    if (stored) {
      _homeBloc.add(const LoadItemsEvent());
    } else {
      _showNotChanged(messenger, s, startedOn);
    }
  }

  /// Says why a delete that has no message of its own changed nothing.
  void _showNotChanged(
    ScaffoldMessengerState messenger,
    S s,
    ProfileStamp startedOn,
  ) {
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        entryChangeSnackBar(
          s,
          stored: false,
          startedOn: startedOn,
          done: s.itemDeletedSnackbar,
        ),
      );
  }

  Future<void> _deleteDroppedIntake(
    IntakeEntity intake,
    ProfileStamp startedOn,
  ) async {
    // A profile switch replaced the page while the question was open.
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    final stored = await tryEntryChange(
      context,
      () async =>
          startedOn.isCurrent && await _homeBloc.deleteIntakeItem(intake),
    );
    _homeBloc.add(const LoadItemsEvent());
    if (stored == false) _showNotChanged(messenger, s, startedOn);
  }

  void _confirmDelete(BuildContext context, IntakeEntity intake) async {
    final startedOn = ProfileStamp.now();
    bool? delete = await showDialog<bool>(
      context: context,
      builder: (context) => const DeleteDialog(),
    );

    if (delete == true) {
      _deleteDroppedIntake(intake, startedOn);
    }
    if (!mounted) return;
    setState(() {
      _isIntakeDragging = false;
    });
  }

  void _confirmDeleteActivity(
    BuildContext context,
    UserActivityEntity activity,
  ) async {
    final startedOn = ProfileStamp.now();
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => const DeleteDialog(),
    );
    if (!mounted) return;
    if (delete == true) {
      final stored = await tryEntryChange(
        this.context,
        () async =>
            startedOn.isCurrent &&
            await _homeBloc.deleteUserActivityItem(activity),
      );
      _homeBloc.add(const LoadItemsEvent());
      if (stored == false) _showNotChanged(messenger, s, startedOn);
    }
    if (!mounted) return;
    setState(() {
      _isActivityDragging = false;
    });
  }

  /// Show disclaimer dialog after build method
  void _showDisclaimerDialog(BuildContext context) async {
    if (_disclaimerOpen) return;
    _disclaimerOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final dialogConfirmed = await showDialog<bool>(
        context: context,
        builder: (context) {
          return const DisclaimerDialog();
        },
      );
      _disclaimerOpen = false;
      if (dialogConfirmed != null) {
        _homeBloc.saveConfigData(dialogConfirmed);
        _homeBloc.add(const LoadItemsEvent());
      }
    });
  }

  /// Refresh page when day changes
  ///
  /// #139: HomeBloc.currentDay is the logical "today" (midnight of the
  /// configured day boundary). Comparing against a fresh logical "today"
  /// from the same wall clock requires knowing the offset, which we'd
  /// have to fetch from config asynchronously. Letting LoadItemsEvent
  /// re-resolve the offset and reload unconditionally on resume is the
  /// honest cheap path: it costs one config read plus a few Hive scans,
  /// and it is correct under any boundary setting.
  void _refreshPageOnDayChange() {
    _homeBloc.add(const LoadItemsEvent());
  }

  /// Reads the active energy today's goal goes by, when it does (#1756), after
  /// every load of Home: at the start, on a resume, after a profile switch and
  /// on a new day. Shows the new goal when there is one.
  ///
  /// The load that shows it does not read again. The energy grows with every
  /// step, so that could go on for as long as the user walks.
  Future<void> _refreshActiveEnergy() async {
    if (_loadsNewActiveEnergy) {
      _loadsNewActiveEnergy = false;
      return;
    }
    if (!locator.isRegistered<RefreshActiveEnergyUsecase>()) return;
    final changed = await locator<RefreshActiveEnergyUsecase>().refresh();
    if (!changed || !mounted) return;
    _loadsNewActiveEnergy = true;
    _homeBloc.add(const LoadItemsEvent());
    reloadDiaryAndTrends();
  }

  /// Picks up workouts that landed in the platform health store while the app
  /// was away — at launch and on every resume. Debounced, serialized and
  /// opt-in inside the use case, so this costs nothing on an ordinary resume;
  /// the diary only reloads when a row came in or changed. Failures are
  /// swallowed by [ImportWorkoutsUsecase.importIfDue]: there is no user
  /// waiting on this and nowhere to show an error.
  Future<void> _importHealthWorkouts() async {
    final changed = await locator<ImportWorkoutsUsecase>().importIfDue();
    if (changed == 0 || !mounted) return;
    _homeBloc.add(const LoadItemsEvent());
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());
  }
}
