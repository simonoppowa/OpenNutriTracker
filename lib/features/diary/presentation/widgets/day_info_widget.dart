import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/extra_meal_section.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_vertial_list.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_or_delete_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/macro_nutriments_widget.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/day_rating_info_button.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_dialog.dart';
import 'package:opennutritracker/core/styles/day_spacing.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/custom_icons.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/highlighted_nutrients.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_day_section.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

class DayInfoWidget extends StatefulWidget {
  final DateTime selectedDay;

  /// The Diary's "today": the logical day under the "Day starts at"
  /// boundary, which is yesterday's date while the boundary is still
  /// ahead (#1360). Copying an entry goes to this day, so it is offered
  /// only on the other days; on this one a copy would land on the same
  /// day as a duplicate.
  final DateTime currentDay;
  final TrackedDayEntity? trackedDayEntity;
  final List<UserActivityEntity> userActivities;
  final List<IntakeEntity> breakfastIntake;
  final List<IntakeEntity> lunchIntake;
  final List<IntakeEntity> dinnerIntake;
  final List<IntakeEntity> snackIntake;

  /// The extra meals listed below snack (#1562). They have no kcal target:
  /// the per-meal shares split the daily goal between the other four.
  final List<ExtraMealSection> extraMeals;
  // #150: per-meal recommended kcal targets for the selected calendar day.
  // 0 means no target should be shown for that section (e.g. days with no
  // tracked daily goal).
  final double breakfastKcalTarget;
  final double lunchKcalTarget;
  final double dinnerKcalTarget;
  final double snackKcalTarget;
  // #150 follow-up: per-meal share percentages. A 0% share hides the section
  // while it is empty — useful for OMAD / two-meal users who don't want an
  // empty meal slot they've explicitly opted out of staring back at them.
  final int breakfastSharePct;
  final int lunchSharePct;
  final int dinnerSharePct;
  final int snackSharePct;

  final bool usesImperialUnits;
  final bool showMealMacros;
  // When the user disables Show Activity Tracking in Settings, the diary's
  // per-day Activity section is hidden alongside the home one.
  final bool showActivityTracking;
  // #1304: off by default. While off, the section is not built at all.
  final bool showCustomTrackers;
  // Persisted per-meal sort preference loaded by [CalendarDayBloc]. Keys are
  // meal-type strings (breakfast / lunch / dinner / snack) and values are
  // [DiarySortType] enum indices. Null when the user has never picked a
  // sort, in which case every section starts on [DiarySortType.timeAdded].
  final Map<String, int>? diarySortPreferences;
  // The delete callbacks get the day the entry was listed under when the
  // user long-pressed it. [selectedDay] can move while the dialogs are
  // open (the Diary follows "today" across a day boundary, #1360), and the
  // row to debit is the entry's day, not the one shown afterwards.
  final Function(IntakeEntity intake, DateTime day) onDeleteIntake;

  /// Deletes a whole meal section, as one step. See
  /// [IntakeVerticalList.onDeleteIntakeCallback].
  final Function(
    List<IntakeEntity> intakes,
    DateTime day,
    ProfileStamp startedOn,
  ) onDeleteIntakes;
  final Function(UserActivityEntity userActivityEntity, DateTime day)
      onDeleteActivity;
  final Function(
    IntakeEntity intake,
    TrackedDayEntity? trackedDayEntity,
    AddMealType? type,
  ) onCopyIntake;

  /// Copies a whole meal section, as one step. See
  /// [IntakeVerticalList.onCopyIntakeCallback].
  final Function(
    List<IntakeEntity> intakes,
    AddMealType type,
    ProfileStamp startedOn,
  ) onCopyIntakes;
  final Function(
    UserActivityEntity userActivityEntity,
    TrackedDayEntity? trackedDayEntity,
  ) onCopyActivity;

  /// Copies the whole activity section, as one step.
  final Function(List<UserActivityEntity> activities) onCopyActivities;
  final Function(BuildContext context, IntakeEntity intake, bool usesImperialUnits)?
      onEditIntake;
  final Function(BuildContext context, UserActivityEntity activity)?
      onEditActivity;

  /// See the fields of the same names on [IntakeVerticalList].
  final Set<String>? selectedIds;
  final ValueChanged<IntakeEntity>? onToggleSelected;
  final VoidCallback? onStartSelecting;

  const DayInfoWidget({
    super.key,
    required this.selectedDay,
    required this.currentDay,
    required this.trackedDayEntity,
    required this.userActivities,
    required this.breakfastIntake,
    required this.lunchIntake,
    required this.dinnerIntake,
    required this.snackIntake,
    this.extraMeals = const [],
    required this.usesImperialUnits,
    this.showMealMacros = true,
    this.showActivityTracking = true,
    this.showCustomTrackers = false,
    this.diarySortPreferences,
    required this.onDeleteIntake,
    required this.onDeleteIntakes,
    required this.onDeleteActivity,
    required this.onCopyIntake,
    required this.onCopyIntakes,
    required this.onCopyActivity,
    required this.onCopyActivities,
    this.onEditIntake,
    this.onEditActivity,
    this.selectedIds,
    this.onToggleSelected,
    this.onStartSelecting,
    this.breakfastKcalTarget = 0,
    this.lunchKcalTarget = 0,
    this.dinnerKcalTarget = 0,
    this.snackKcalTarget = 0,
    this.breakfastSharePct = 30,
    this.lunchSharePct = 40,
    this.dinnerSharePct = 20,
    this.snackSharePct = 10,
  });

  @override
  State<DayInfoWidget> createState() => _DayInfoWidgetState();
}

class _DayInfoWidgetState extends State<DayInfoWidget> {
  // Per-meal sort selection. Seeded from the persisted preferences on
  // [ConfigDBO] (via [CalendarDayBloc]) so the choice survives navigation
  // and app restart, and falls back to [DiarySortType.timeAdded] for any
  // meal type the user has not yet customised. We keep a local widget-state
  // copy so the picker updates optimistically without waiting for the next
  // calendar-day reload.
  late Map<String, DiarySortType> _storedSortByMeal;

  /// For the goals of the nutrients at a glance, which depend on age and
  /// gender. Only read while there are any.
  Future<UserEntity?>? _user;

  /// The order as applied: one by a nutrient that is hidden reads as "time
  /// added" (#1312). The stored choice stays, so it is back once the nutrient
  /// is shown again.
  DiarySortType _sortFor(IntakeTypeEntity mealType) {
    final stored = _storedSortByMeal[mealType.key] ?? DiarySortType.timeAdded;
    return stored.isShownBy(shownNutrients(context))
        ? stored
        : DiarySortType.timeAdded;
  }

  @override
  void initState() {
    super.initState();
    _storedSortByMeal = _seedFromPreferences(widget.diarySortPreferences);
  }

  @override
  void didUpdateWidget(covariant DayInfoWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another day, or another profile.
    _user = null;
    // If the bloc emits an updated preference map (for example because the
    // user switched days and the freshly loaded config has a different
    // breakfast sort), reseed so the picker reflects what's persisted.
    if (oldWidget.diarySortPreferences != widget.diarySortPreferences) {
      _storedSortByMeal = _seedFromPreferences(widget.diarySortPreferences);
    }
  }

  Map<String, DiarySortType> _seedFromPreferences(
    Map<String, int>? persisted,
  ) => {
    for (final MapEntry(:key, :value) in (persisted ?? const {}).entries)
      // Defensive bound check — if a future build ever removes a sort
      // option, an older index might land here. Falling back to the default
      // keeps the diary from crashing on stale data.
      if (value >= 0 && value < DiarySortType.values.length)
        key: DiarySortType.values[value],
  };

  void _setSortFor(IntakeTypeEntity mealType, DiarySortType sortType) {
    setState(() {
      _storedSortByMeal[mealType.key] = sortType;
    });
    // Persist asynchronously — we don't block the UI on the write. The
    // optimistic widget-state update above means the picker reflects the
    // user's choice immediately even if the disk write is still in flight.
    locator<CalendarDayBloc>()
        .setDiarySortPreference(mealType.key, sortType.index);
  }

  @override
  Widget build(BuildContext context) {
    final trackedDay = widget.trackedDayEntity;
    final textTheme = Theme.of(context).textTheme;
    final spacing = DaySpacing.of(context);
    final shown = shownNutrients(context);
    final hasRings =
        shown.showsAnyMacro || highlightedNutrients(context).isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Dimens.spacing20,
            Dimens.spacing8,
            Dimens.spacing20,
            Dimens.spacing4,
          ),
          child: Text(
            DateFormat.yMMMMEEEEd(
              Localizations.localeOf(context).toLanguageTag(),
            ).format(widget.selectedDay),
            style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: Dimens.spacing8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            trackedDay == null
                ? EmptyHint(
                    icon: Icons.restaurant_rounded,
                    title: S.of(context).nothingAddedLabel,
                  )
                : const SizedBox(),
            // With everything hidden there is no card to show (#1312).
            trackedDay != null && (shown.energy || hasRings)
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing16),
                    child: AppCard(
                      padding: EdgeInsets.symmetric(
                        horizontal: Dimens.spacing20,
                        vertical: spacing.dayCardPadding,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (shown.energy) ...[
                            Row(
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: Dimens.spacing16,
                                      vertical: Dimens.spacing12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: widget.trackedDayEntity
                                          ?.getRatingDayTextBackgroundColor(context),
                                      borderRadius: Dimens.borderRadiusM,
                                    ),
                                    child: AutoSizeText(
                                      _getCaloriesTrackedDisplayString(
                                          context, trackedDay),
                                      maxLines: 1,
                                      minFontSize: 12,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.titleLarge?.copyWith(
                                        color: widget.trackedDayEntity
                                            ?.getRatingDayTextColor(context),
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                                DayRatingInfoButton(
                                  identifier: 'diary-day-rating-info',
                                  trackedDay: trackedDay,
                                  date: widget.selectedDay,
                                  today: widget.currentDay,
                                ),
                              ],
                            ),
                            if (!trackedDay.hasGoal)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: Dimens.spacing8,
                                ),
                                child: Text(
                                  S.of(context).diaryNoGoalForDayLabel,
                                  style: textTheme.bodySmall,
                                ),
                              ),
                            if (hasRings) SizedBox(height: spacing.cardGap),
                          ],
                          if (hasRings) _buildRings(trackedDay, shown),
                        ],
                      ),
                    ),
                  )
                : const SizedBox(),
            // #160 + #173 + #404: Daily micronutrient panel — aggregates
            // ten nutrients (fibre, sodium, saturated fat, sugar, calcium,
            // iron, potassium, vitamin D, vitamin B12, magnesium) across
            // the day's intake list, with a Day/Week toggle that pulls the
            // previous six days' intakes itself via the locator. The
            // tracked-day entity is forwarded so the panel can prefer the
            // user's per-nutrient targets from Settings → Nutrient goals
            // when they've configured any (#173). No-op when there's
            // nothing logged for the current day yet.
            if (_allIntakes.isNotEmpty)
              DailyNutrientPanel(
                intakes: _allIntakes,
                selectedDay: widget.selectedDay,
                trackedDay: widget.trackedDayEntity,
              ),
            if (widget.showActivityTracking) ...[
              const SizedBox(height: Dimens.spacing8),
              ActivityVerticalList(
                day: widget.selectedDay,
                title: S.of(context).activityLabel,
                userActivityList: widget.userActivities,
                onItemLongPressedCallback: onActivityItemLongPressed,
                onItemTappedCallback: widget.onEditActivity,
                onCopyActivitiesCallback:
                    _showsCurrentDay
                        ? null
                        : widget.onCopyActivities,
              ),
            ],
            // #150 follow-up: a 0% share hides an empty section so OMAD users
            // (and anyone else who's set a meal slot to 0%) don't see a meal
            // type they explicitly opted out of. A section that holds intakes
            // always shows, so they stay editable and deletable (#1305).
            if (IntakeVerticalList.isShown(
              sharePct: widget.breakfastSharePct,
              intakes: widget.breakfastIntake,
            ))
              IntakeVerticalList(
                day: widget.selectedDay,
                title: S.of(context).breakfastLabel,
                listIcon: Icons.bakery_dining_outlined,
                addMealType: AddMealType.breakfastType,
                intakeList: _sortFor(IntakeTypeEntity.breakfast)
                    .apply(widget.breakfastIntake),
                onDeleteIntakeCallback: _deleteIntakeOnShownDay,
                selectedIds: widget.selectedIds,
                onToggleSelected: widget.onToggleSelected,
                onStartSelecting: widget.onStartSelecting,
                onItemLongPressedCallback: onIntakeItemLongPressed,
                onItemTappedCallback: widget.onEditIntake,
                onCopyIntakeCallback:
                    _showsCurrentDay
                        ? null
                        : widget.onCopyIntakes,
                extraMealTypes: _extraMealTypes,
                usesImperialUnits: widget.usesImperialUnits,
                showMealMacros: widget.showMealMacros,
                trackedDayEntity: trackedDay,
                mealKcalTarget: widget.breakfastKcalTarget,
                sortType: _sortFor(IntakeTypeEntity.breakfast),
                onSortTypeChanged: (sort) =>
                    _setSortFor(IntakeTypeEntity.breakfast, sort),
              ),
            if (IntakeVerticalList.isShown(
              sharePct: widget.lunchSharePct,
              intakes: widget.lunchIntake,
            ))
              IntakeVerticalList(
                day: widget.selectedDay,
                title: S.of(context).lunchLabel,
                listIcon: Icons.lunch_dining_outlined,
                addMealType: AddMealType.lunchType,
                intakeList: _sortFor(IntakeTypeEntity.lunch)
                    .apply(widget.lunchIntake),
                onDeleteIntakeCallback: _deleteIntakeOnShownDay,
                selectedIds: widget.selectedIds,
                onToggleSelected: widget.onToggleSelected,
                onStartSelecting: widget.onStartSelecting,
                onItemLongPressedCallback: onIntakeItemLongPressed,
                onItemTappedCallback: widget.onEditIntake,
                extraMealTypes: _extraMealTypes,
                usesImperialUnits: widget.usesImperialUnits,
                showMealMacros: widget.showMealMacros,
                onCopyIntakeCallback:
                    _showsCurrentDay
                        ? null
                        : widget.onCopyIntakes,
                trackedDayEntity: trackedDay,
                mealKcalTarget: widget.lunchKcalTarget,
                sortType: _sortFor(IntakeTypeEntity.lunch),
                onSortTypeChanged: (sort) =>
                    _setSortFor(IntakeTypeEntity.lunch, sort),
              ),
            if (IntakeVerticalList.isShown(
              sharePct: widget.dinnerSharePct,
              intakes: widget.dinnerIntake,
            ))
              IntakeVerticalList(
                day: widget.selectedDay,
                title: S.of(context).dinnerLabel,
                listIcon: Icons.dinner_dining_outlined,
                addMealType: AddMealType.dinnerType,
                intakeList: _sortFor(IntakeTypeEntity.dinner)
                    .apply(widget.dinnerIntake),
                onDeleteIntakeCallback: _deleteIntakeOnShownDay,
                selectedIds: widget.selectedIds,
                onToggleSelected: widget.onToggleSelected,
                onStartSelecting: widget.onStartSelecting,
                onItemLongPressedCallback: onIntakeItemLongPressed,
                onItemTappedCallback: widget.onEditIntake,
                onCopyIntakeCallback:
                    _showsCurrentDay
                        ? null
                        : widget.onCopyIntakes,
                extraMealTypes: _extraMealTypes,
                usesImperialUnits: widget.usesImperialUnits,
                showMealMacros: widget.showMealMacros,
                mealKcalTarget: widget.dinnerKcalTarget,
                sortType: _sortFor(IntakeTypeEntity.dinner),
                onSortTypeChanged: (sort) =>
                    _setSortFor(IntakeTypeEntity.dinner, sort),
              ),
            if (IntakeVerticalList.isShown(
              sharePct: widget.snackSharePct,
              intakes: widget.snackIntake,
            ))
              IntakeVerticalList(
                day: widget.selectedDay,
                title: S.of(context).snackLabel,
                listIcon: CustomIcons.food_apple_outline,
                addMealType: AddMealType.snackType,
                intakeList: _sortFor(IntakeTypeEntity.snack)
                    .apply(widget.snackIntake),
                onDeleteIntakeCallback: _deleteIntakeOnShownDay,
                selectedIds: widget.selectedIds,
                onToggleSelected: widget.onToggleSelected,
                onStartSelecting: widget.onStartSelecting,
                onItemLongPressedCallback: onIntakeItemLongPressed,
                onItemTappedCallback: widget.onEditIntake,
                extraMealTypes: _extraMealTypes,
                usesImperialUnits: widget.usesImperialUnits,
                showMealMacros: widget.showMealMacros,
                onCopyIntakeCallback:
                    _showsCurrentDay
                        ? null
                        : widget.onCopyIntakes,
                trackedDayEntity: trackedDay,
                mealKcalTarget: widget.snackKcalTarget,
                sortType: _sortFor(IntakeTypeEntity.snack),
                onSortTypeChanged: (sort) =>
                    _setSortFor(IntakeTypeEntity.snack, sort),
              ),
            for (final meal in widget.extraMeals)
              IntakeVerticalList(
                key: ValueKey(meal.type),
                day: widget.selectedDay,
                title: meal.name,
                listIcon: meal.type.getIconData(),
                addMealType: AddMealType(meal.type),
                intakeList: _sortFor(meal.type).apply(meal.intakes),
                onDeleteIntakeCallback: _deleteIntakeOnShownDay,
                onItemLongPressedCallback: onIntakeItemLongPressed,
                onItemTappedCallback: widget.onEditIntake,
                usesImperialUnits: widget.usesImperialUnits,
                showMealMacros: widget.showMealMacros,
                onCopyIntakeCallback:
                    _showsCurrentDay ? null : widget.onCopyIntakes,
                extraMealTypes: _extraMealTypes,
                trackedDayEntity: trackedDay,
                sortType: _sortFor(meal.type),
                onSortTypeChanged: (sort) => _setSortFor(meal.type, sort),
              ),
            // Below the meals, so switching it on moves nothing else.
            if (widget.showCustomTrackers)
              CustomTrackerDaySection(
                day: widget.selectedDay,
                isToday: _showsCurrentDay,
              ),
            const SizedBox(height: Dimens.spacing16),
          ],
        ),
      ],
    );
  }

  Widget _buildRings(TrackedDayEntity trackedDay, ShownNutrients shown) {
    Widget rings(List<CalorieWidgetNutrient> highlights) => MacroNutrientsView(
      totalCarbsIntake: _allIntakes.fold(0.0, (sum, i) => sum + i.totalCarbsGram),
      totalFatsIntake: _allIntakes.fold(0.0, (sum, i) => sum + i.totalFatsGram),
      totalProteinsIntake: _allIntakes.fold(
        0.0,
        (sum, i) => sum + i.totalProteinsGram,
      ),
      totalCarbsGoal: trackedDay.carbsGoal ?? 0.0,
      totalFatsGoal: trackedDay.fatGoal ?? 0.0,
      totalProteinsGoal: trackedDay.proteinGoal ?? 0.0,
      highlights: highlights,
    );
    if (shown.highlights.isEmpty) return rings(const []);
    return FutureBuilder<UserEntity?>(
      future: _user ??= _loadUser(),
      builder: (context, user) => rings(
        highlightTotals(
          shown.highlights,
          intakes: _allIntakes,
          user: user.data,
          trackedDay: trackedDay,
        ),
      ),
    );
  }

  /// Null when it cannot be read: the general references are used then, as on
  /// the nutrient panel.
  Future<UserEntity?> _loadUser() async {
    try {
      return await locator<GetUserUsecase>().getUserData();
    } catch (_) {
      return null;
    }
  }

  // #182: Compute from actual intakes instead of stale cached values
  List<IntakeEntity> get _allIntakes => [
        ...widget.breakfastIntake,
        ...widget.lunchIntake,
        ...widget.dinnerIntake,
        ...widget.snackIntake,
        for (final meal in widget.extraMeals) ...meal.intakes,
      ];

  List<AddMealType> get _extraMealTypes => [
        for (final meal in widget.extraMeals) AddMealType(meal.type),
      ];

  String _getCaloriesTrackedDisplayString(
      BuildContext context, TrackedDayEntity trackedDay) {
    final actualKcal = _allIntakes.fold(0.0, (sum, i) => sum + i.totalKcal);
    final energyUnit = context.watch<EnergyUnitProvider>().energyUnit;
    final clampedKcal = actualKcal < 0 ? 0.0 : actualKcal;
    final displayActual = energyUnit.fromKcal(clampedKcal).round();
    final unit = energyUnit.label(S.of(context));
    if (!trackedDay.hasGoal) return '$displayActual $unit';
    final displayGoal = energyUnit.fromKcal(trackedDay.calorieGoal).round();
    return '$displayActual/$displayGoal $unit';
  }

  bool get _showsCurrentDay =>
      DateUtils.isSameDay(widget.selectedDay, widget.currentDay);

  /// A section's "delete all" deletes on the day it was listed under, so
  /// the callback is bound to that day per build.
  Function(List<IntakeEntity>, ProfileStamp) get _deleteIntakeOnShownDay {
    final day = widget.selectedDay;
    return (intakes, startedOn) =>
        widget.onDeleteIntakes(intakes, day, startedOn);
  }

  void showCopyOrDeleteIntakeDialog(
    BuildContext context,
    IntakeEntity intakeEntity,
    DateTime day,
  ) async {
    final copyOrDelete = await showDialog<bool>(
      context: context,
      builder: (context) => const CopyOrDeleteDialog(),
    );
    if (context.mounted) {
      if (copyOrDelete != null && !copyOrDelete) {
        showDeleteIntakeDialog(context, intakeEntity, day);
      } else if (copyOrDelete != null && copyOrDelete) {
        showCopyDialog(context, intakeEntity);
      }
    }
  }

  void showCopyDialog(BuildContext context, IntakeEntity intakeEntity) async {
    final copyDialog = CopyDialog(
      initialValue: AddMealType(intakeEntity.type),
      extraMealTypes: _extraMealTypes,
    );
    final selectedMealType = await showDialog<AddMealType>(
      context: context,
      builder: (context) => copyDialog,
    );
    if (selectedMealType != null) {
      widget.onCopyIntake(intakeEntity, null, selectedMealType);
    }
  }

  void showDeleteIntakeDialog(
    BuildContext context,
    IntakeEntity intakeEntity,
    DateTime day,
  ) async {
    final shouldDeleteIntake = await showDialog<bool>(
      context: context,
      builder: (context) => const DeleteDialog(),
    );
    if (shouldDeleteIntake != null) {
      widget.onDeleteIntake(intakeEntity, day);
    }
  }

  void onIntakeItemLongPressed(
    BuildContext context,
    IntakeEntity intakeEntity,
  ) async {
    final day = widget.selectedDay;
    if (DateUtils.isSameDay(day, widget.currentDay)) {
      showDeleteIntakeDialog(context, intakeEntity, day);
    } else {
      showCopyOrDeleteIntakeDialog(context, intakeEntity, day);
    }
  }

  void onActivityItemLongPressed(
    BuildContext context,
    UserActivityEntity activityEntity,
  ) async {
    final day = widget.selectedDay;
    if (DateUtils.isSameDay(day, widget.currentDay)) {
      final shouldDelete = await showDialog<bool>(
        context: context,
        builder: (context) => const DeleteDialog(),
      );
      if (shouldDelete != null) {
        widget.onDeleteActivity(activityEntity, day);
      }
    } else {
      final copyOrDelete = await showDialog<bool>(
        context: context,
        builder: (context) => const CopyOrDeleteDialog(),
      );
      if (context.mounted) {
        if (copyOrDelete == false) {
          widget.onDeleteActivity(activityEntity, day);
        } else if (copyOrDelete == true) {
          widget.onCopyActivity(activityEntity, widget.trackedDayEntity);
        }
      }
    }
  }
}
