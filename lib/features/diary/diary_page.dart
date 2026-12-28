import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_activity_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_selection_bar.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class DiaryPage extends StatefulWidget {
  /// Holds the day the user picked, null while the Diary is on "today". The
  /// main screen passes its own, so its + button logs to the day shown.
  final ValueNotifier<DateTime?>? pickedDay;

  const DiaryPage({super.key, this.pickedDay});

  @override
  State<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends State<DiaryPage> with WidgetsBindingObserver {
  final log = Logger('DiaryPage');

  late DiaryBloc _diaryBloc;
  late CalendarDayBloc _calendarDayBloc;
  late MealDetailBloc _mealDetailBloc;
  late ActivityDetailBloc _activityDetailBloc;

  // #292: Extended from 356 days (~1 year) to 5 years so old entries are never truncated
  static const _calendarDurationDays = Duration(days: 365 * 5);
  // Derive today from the DiaryBloc so the "jump to today" button and swipe
  // clamp honour the configured day-start offset (otherwise between midnight
  // and e.g. 4 am Home and Diary disagree on which day is "today").
  DateTime get _currentDate => _diaryBloc.currentDay;

  // Null while the Diary is on "today", which is then the logical day the
  // bloc resolved, not the calendar date: with "Day starts at" later than
  // the current time, the calendar date is a day nothing is filed under
  // yet, and the Diary opened on it empty while Home showed the food
  // (#1360). A day the user picked stays picked.
  late final ValueNotifier<DateTime?> _pickedDay =
      widget.pickedDay ?? ValueNotifier(null);
  DateTime get _selectedDate => _pickedDay.value ?? _currentDate;
  DateTime get _focusedDate => _selectedDate;

  // The selected day as the calendar spells a tapped one, for what is added
  // on it. "Today" and a day swiped to are local midnights, which stop
  // naming a day without a time in another time zone, or where the clocks
  // skip midnight (#1218).
  DateTime get _selectedDayLabel =>
      DateTime.utc(_selectedDate.year, _selectedDate.month, _selectedDate.day);

  // The activities of the sections being copied right now, by id.
  final _copyingActivities = <String>{};

  // The "today" the day view was last loaded for, so a reload that moves
  // it (a day-boundary change, or a resume past the boundary) moves the
  // day view along with it.
  DateTime? _loadedToday;

  // The ids of the entries selected to be deleted together (#546), or null
  // while not selecting. They are entries of [_selectedDate] and are dropped
  // with it.
  Set<String>? _selectedIds;

  @override
  void initState() {
    WidgetsBinding.instance.addObserver(this);
    _diaryBloc = locator<DiaryBloc>();
    _calendarDayBloc = locator<CalendarDayBloc>();
    _mealDetailBloc = locator<MealDetailBloc>();
    _activityDetailBloc = locator<ActivityDetailBloc>();
    if (_diaryBloc.state is! DiaryInitial) _loadedToday = _currentDate;
    // The bloc outlives the page: one built anew, as on a profile switch,
    // opens on today while the bloc is still on the day last looked at.
    if (_calendarDayBloc.state is! CalendarDayInitial) {
      _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    }
    super.initState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.pickedDay == null) _pickedDay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<DiaryBloc, DiaryState>(
      bloc: _diaryBloc,
      listener: (context, state) {
        if (state is DiaryLoadedState) _followToday();
      },
      builder: (context, state) {
        if (state is DiaryInitial) {
          _diaryBloc.add(const LoadDiaryYearEvent());
        } else if (state is DiaryLoadingState) {
          return _getLoadingContent();
        } else if (state is DiaryLoadedState) {
          return _getLoadedContent(
            context,
            state.trackedDayMap,
            state.usesImperialUnits,
            state.showMealMacros,
            state.showActivityTracking,
            state.daysWithEntries,
          );
        }
        return const SizedBox();
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      log.info('App resumed');
      _refreshPageOnDayChange();
    }
    super.didChangeAppLifecycleState(state);
  }

  Widget _getLoadingContent() =>
      const Center(child: CircularProgressIndicator());

  Widget _getLoadedContent(
    BuildContext context,
    Map<String, TrackedDayEntity> trackedDaysMap,
    bool usesImperialUnits,
    bool showMealMacros,
    bool showActivityTracking,
    Set<String> daysWithEntries,
  ) {
    final list = ListView(
      padding: const EdgeInsets.only(bottom: Dimens.spacing16),
      children: [
        DiaryTableCalendar(
          trackedDaysMap: trackedDaysMap,
          daysWithEntries: daysWithEntries,
          onDateSelected: _onDateSelected,
          calendarDurationDays: _calendarDurationDays,
          currentDate: _currentDate,
          selectedDate: _selectedDate,
          focusedDate: _focusedDate,
        ),
        if (!DateUtils.isSameDay(_selectedDate, _currentDate))
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: Dimens.spacing8),
              child: IconButton(
                icon: const Icon(Icons.today_rounded),
                tooltip: S.of(context).diaryGoToTodayLabel,
                onPressed: () => _onDateSelected(_currentDate, trackedDaysMap),
              ),
            ),
          ),
        const SizedBox(height: Dimens.spacing8),
        // Swipe horizontally on the day's detail to step a day back / forward.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Not while selecting: it would drop the selection.
          onHorizontalDragEnd: _selectedIds == null
              ? (d) => _onDaySwipe(d, trackedDaysMap)
              : null,
          child: BlocBuilder<CalendarDayBloc, CalendarDayState>(
            bloc: _calendarDayBloc,
            builder: (context, state) {
              if (state is CalendarDayInitial) {
                _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
              } else if (state is CalendarDayLoading) {
                return _getLoadingContent();
              } else if (state is CalendarDayLoaded) {
                return DayInfoWidget(
                trackedDayEntity: state.trackedDayEntity,
                selectedDay: _selectedDayLabel,
                currentDay: _currentDate,
                userActivities: state.userActivityList,
                breakfastIntake: state.breakfastIntakeList,
                lunchIntake: state.lunchIntakeList,
                dinnerIntake: state.dinnerIntakeList,
                snackIntake: state.snackIntakeList,
                onDeleteIntake: _onDeleteIntakeItem,
                onDeleteActivity: _onDeleteActivityItem,
                onCopyIntake: _onCopyIntakeItem,
                onCopyIntakes: _onCopyIntakeItems,
                onCopyActivity: _onCopyActivityItem,
                onCopyActivities: _onCopyActivityItems,
                onEditIntake: _onEditIntakeItem,
                onEditActivity: _onEditActivityItem,
                selectedIds: _selectedIds,
                onToggleSelected: _onToggleSelected,
                onStartSelecting: () => setState(() => _selectedIds = {}),
                usesImperialUnits: usesImperialUnits,
                showMealMacros: showMealMacros,
                showActivityTracking: showActivityTracking,
                breakfastKcalTarget: state.breakfastKcalTarget,
                lunchKcalTarget: state.lunchKcalTarget,
                dinnerKcalTarget: state.dinnerKcalTarget,
                snackKcalTarget: state.snackKcalTarget,
                breakfastSharePct: state.breakfastSharePct,
                lunchSharePct: state.lunchSharePct,
                dinnerSharePct: state.dinnerSharePct,
                snackSharePct: state.snackSharePct,
                diarySortPreferences: state.diarySortPreferences,
              );
            }
            return const SizedBox();
          },
          ),
        ),
      ],
    );
    // The bar stays above the list, so the count and the delete button are
    // in reach at every meal of the day.
    return Column(
      children: [
        if (_selectedIds case final selectedIds?)
          BlocBuilder<CalendarDayBloc, CalendarDayState>(
            bloc: _calendarDayBloc,
            builder: (context, state) {
              final entries = state is CalendarDayLoaded
                  ? [
                      ...state.breakfastIntakeList,
                      ...state.lunchIntakeList,
                      ...state.dinnerIntakeList,
                      ...state.snackIntakeList,
                    ]
                  : const <IntakeEntity>[];
              // Counted in the day's entries: a selected one can have been
              // deleted on another screen.
              final selected = entries
                  .where((entry) => selectedIds.contains(entry.id))
                  .toList();
              return DiarySelectionBar(
                count: selected.length,
                onCancel: () => setState(() => _selectedIds = null),
                onSelectAll: () => setState(
                  () => _selectedIds = {for (final entry in entries) entry.id},
                ),
                onDelete: selected.isEmpty
                    ? null
                    : () => _onDeleteSelected(selected),
              );
            },
          ),
        Expanded(child: list),
      ],
    );
  }

  void _onToggleSelected(IntakeEntity intake) => setState(() {
    final selected = {...?_selectedIds};
    if (!selected.remove(intake.id)) selected.add(intake.id);
    _selectedIds = selected;
  });

  Future<void> _onDeleteSelected(List<IntakeEntity> selected) async {
    // The day the entries are listed under now, as in _onDeleteIntakeItem.
    final day = _selectedDate;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => DeleteSelectedEntriesDialog(count: selected.length),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _selectedIds = null);
    final result = await _calendarDayBloc.deleteIntakeItems(selected, day);
    _diaryBloc.add(const LoadDiaryYearEvent());
    _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    _diaryBloc.updateHomePage();
    if (!mounted) return;
    if (result.left > 0 && DateUtils.isSameDay(day, _selectedDate)) {
      // The deleted ones are not listed any more, so what is left of these
      // are the ones to try again.
      setState(
        () => _selectedIds = {for (final entry in selected) entry.id},
      );
    }
    final l10n = S.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.left == 0
              ? l10n.diaryEntriesDeletedSnackbar(result.deleted)
              : l10n.diaryEntriesPartlyDeletedSnackbar(
                  result.deleted,
                  result.deleted + result.left,
                ),
        ),
      ),
    );
  }

  void _onDaySwipe(
    DragEndDetails details,
    Map<String, TrackedDayEntity> trackedDaysMap,
  ) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity == 0) return;
    final today =
        DateTime(_currentDate.year, _currentDate.month, _currentDate.day);
    // Swipe left advances a day, swipe right goes back. Clamp to the calendar's
    // range (no further back than 5 years, no further forward than today).
    final delta = velocity < 0 ? 1 : -1;
    var next = DateUtils.addDaysToDate(_selectedDate, delta);
    final first = today.subtract(_calendarDurationDays);
    if (next.isBefore(first)) next = first;
    if (next.isAfter(today)) next = today;
    if (!DateUtils.isSameDay(next, _selectedDate)) {
      _onDateSelected(next, trackedDaysMap);
    }
  }

  void _onDeleteIntakeItem(IntakeEntity intakeEntity, DateTime day) async {
    // The day the entry was listed under when it was long-pressed, not
    // `trackedDayEntity?.day ?? DateTime.now()`: on a past day with no
    // tracked-day row that fallback debited today's row for an entry of
    // another day (#1317). Not the current selection either, which moves
    // on with "today" if the boundary passes while the dialog is open
    // (#1360).
    await _calendarDayBloc.deleteIntakeItem(context, intakeEntity, day);
    _diaryBloc.add(const LoadDiaryYearEvent());
    _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    _diaryBloc.updateHomePage();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).itemDeletedSnackbar)),
      );
    }
  }

  void _onDeleteActivityItem(
    UserActivityEntity userActivityEntity,
    DateTime day,
  ) async {
    // The entry's day, for the same reasons as _onDeleteIntakeItem: the
    // fallback lowered today's goal for a past day's activity (#1317).
    await _calendarDayBloc.deleteUserActivityItem(
      context,
      userActivityEntity,
      day,
    );
    _diaryBloc.add(const LoadDiaryYearEvent());
    _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    _diaryBloc.updateHomePage();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).itemDeletedSnackbar)),
      );
    }
  }

  /// Copies a whole meal section to today: all of its entries or none, with
  /// one message and one reload.
  void _onCopyIntakeItems(
    List<IntakeEntity> intakes,
    AddMealType type,
    ProfileStamp startedOn,
  ) async {
    // A profile switch replaced the page while the meal was being picked.
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    String? message;
    var stored = false;
    try {
      stored = await _mealDetailBloc.copyIntakes(
        intakes,
        type.getIntakeType(),
        DateTime.now(),
        startedOn: startedOn,
      );
      if (!stored) message = s.infoIntakeProfileChangedLabel;
    } catch (error, stackTrace) {
      log.severe('Copying the meal section failed', error, stackTrace);
      Sentry.captureException(error, stackTrace: stackTrace);
      stored = error is CopyNotUndoneException;
      message = stored
          ? s.copyToProfileFailedSnackbar
          : s.infoIntakeNotSavedLabel;
    }
    if (message != null) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    if (!stored) return;
    _diaryBloc.add(const LoadDiaryYearEvent());
    _diaryBloc.updateHomePage();
  }

  void _onCopyIntakeItem(
    IntakeEntity intakeEntity,
    TrackedDayEntity? trackedDayEntity,
    AddMealType? type,
  ) async {
    IntakeTypeEntity finalType;
    if (type == null) {
      finalType = intakeEntity.type;
    } else {
      finalType = type.getIntakeType();
    }
    // As the food page does: a copy that was not stored says so.
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    String? notAdded;
    try {
      final written = await _mealDetailBloc.addIntake(
        context,
        intakeEntity.unit,
        intakeEntity.amount.toString(),
        finalType,
        intakeEntity.meal,
        DateTime.now(),
      );
      if (!written) notAdded = s.infoIntakeProfileChangedLabel;
    } catch (error, stackTrace) {
      log.severe('Copying the intake failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      notAdded = s.infoIntakeNotSavedLabel;
    }
    if (notAdded != null) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(notAdded)));
      return;
    }
    _diaryBloc.add(const LoadDiaryYearEvent());
    _diaryBloc.updateHomePage();
  }

  /// Copies the whole activity section to today: all of its entries or none,
  /// with one message and one reload.
  void _onCopyActivityItems(List<UserActivityEntity> activities) async {
    final ids = [for (final activity in activities) activity.id];
    // Picked again before the first copy was stored: that one will do.
    if (ids.any(_copyingActivities.contains)) return;
    _copyingActivities.addAll(ids);
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    String? message;
    var stored = false;
    try {
      stored = await _activityDetailBloc.copyActivities(
        activities,
        DateTime.now(),
      );
      if (!stored) message = s.infoIntakeProfileChangedLabel;
    } catch (error, stackTrace) {
      log.severe('Copying the activity section failed', error, stackTrace);
      Sentry.captureException(error, stackTrace: stackTrace);
      stored = error is ActivityNotUndoneException;
      message = stored
          ? s.copyToProfileFailedSnackbar
          : s.infoIntakeNotSavedLabel;
    } finally {
      _copyingActivities.removeAll(ids);
    }
    if (message != null) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    if (!stored) return;
    _diaryBloc.add(const LoadDiaryYearEvent());
    _diaryBloc.updateHomePage();
  }

  void _onCopyActivityItem(
    UserActivityEntity userActivityEntity,
    TrackedDayEntity? trackedDayEntity,
  ) async {
    final activity = userActivityEntity.physicalActivityEntity;
    // Taken before the user is read: the calories are theirs, and a switch
    // that ends during that read would let the write into the other profile.
    final startedOn = ProfileStamp.now();
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    String? message;
    var stored = true;
    try {
      final String quantity;
      final double burnedKcal;
      if (activity.isCustom) {
        // Custom activities (#70) store the user-entered kcal directly — the
        // MET formula would just return zero for them, so we pass the saved
        // kcal figure through unchanged so a copied entry keeps its calories.
        burnedKcal =
            userActivityEntity.userKcal ?? userActivityEntity.burnedKcal;
        quantity = burnedKcal.toString();
      } else {
        final user = await locator<GetUserUsecase>().getUserData();
        burnedKcal = METCalc.getTotalBurnedKcal(
          user,
          activity,
          userActivityEntity.duration,
        );
        quantity = userActivityEntity.duration.toString();
      }
      if (!startedOn.isCurrent ||
          !await _activityDetailBloc.persistActivity(
            quantity,
            burnedKcal,
            activity,
            DateTime.now(),
          )) {
        stored = false;
        message = s.infoIntakeProfileChangedLabel;
      }
    } catch (error, stackTrace) {
      log.severe('Copying the activity failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      stored = error is ActivityNotUndoneException;
      message = stored
          ? s.copyToProfileFailedSnackbar
          : s.infoIntakeNotSavedLabel;
    }
    if (message != null) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    if (!stored) return;
    _diaryBloc.add(const LoadDiaryYearEvent());
    _diaryBloc.updateHomePage();
  }

  void _onEditIntakeItem(
    BuildContext context,
    IntakeEntity intakeEntity,
    bool usesImperialUnits,
  ) async {
    // The day the entry is listed under now: "today" can move on while
    // the dialog is open (#1360), and the row to adjust is this one.
    final day = _selectedDate;
    final changeIntakeAmount = await showDialog<double>(
      context: context,
      builder: (context) => EditDialog(
        intakeEntity: intakeEntity,
        usesImperialUnits: usesImperialUnits,
      ),
    );
    if (changeIntakeAmount == EditDialog.deleteResult) {
      // Asked as a long-press delete asks, and deleted on the same day. From
      // the page, not the tapped card: a reload behind the dialog drops it.
      if (!mounted) return;
      final delete = await showDialog<bool>(
        context: this.context,
        builder: (context) => const DeleteDialog(),
      );
      if (delete == true) _onDeleteIntakeItem(intakeEntity, day);
      return;
    }
    if (changeIntakeAmount != null) {
      await _calendarDayBloc.updateIntakeItem(
        intakeEntity.id,
        {'amount': changeIntakeAmount},
        day,
      );
      _diaryBloc.add(const LoadDiaryYearEvent());
      _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
      _diaryBloc.updateHomePage();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).itemUpdatedSnackbar)),
        );
      }
    }
  }

  void _onEditActivityItem(
    BuildContext context,
    UserActivityEntity activityEntity,
  ) async {
    // As in _onEditIntakeItem: the entry's day, captured before the dialog.
    final day = _selectedDate;
    final newDuration = await showDialog<double>(
      context: context,
      builder: (context) =>
          EditActivityDialog(activityEntity: activityEntity),
    );
    if (newDuration != null) {
      await _calendarDayBloc.updateUserActivityItem(
        activityEntity,
        newDuration,
        day,
      );
      _diaryBloc.add(const LoadDiaryYearEvent());
      _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
      _diaryBloc.updateHomePage();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).itemUpdatedSnackbar)),
        );
      }
    }
  }

  void _onDateSelected(
    DateTime newDate,
    Map<String, TrackedDayEntity> trackedDaysMap,
  ) {
    setState(() {
      if (!DateUtils.isSameDay(newDate, _selectedDate)) _selectedIds = null;
      _pickedDay.value =
          DateUtils.isSameDay(newDate, _currentDate) ? null : newDate;
      _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    });
    if (newDate.isAfter(_currentDate) && !DateUtils.isSameDay(newDate, _currentDate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).diaryFutureDateWarning)),
      );
    }
  }

  /// Keeps the day view on "today" when today moves under it, unless the
  /// user has picked a day of their own.
  void _followToday() {
    final today = _currentDate;
    final previous = _loadedToday;
    _loadedToday = today;
    if (previous == null || DateUtils.isSameDay(previous, today)) return;
    if (_pickedDay.value != null) {
      // The picked day may be the new today; stop treating it as picked.
      if (DateUtils.isSameDay(_pickedDay.value, today)) {
        _pickedDay.value = null;
      }
      return;
    }
    if (_selectedIds != null) setState(() => _selectedIds = null);
    _calendarDayBloc.add(LoadCalendarDayEvent(today));
  }

  void _refreshPageOnDayChange() {
    // #139: refresh unconditionally on resume so any day-boundary
    // setting change while the app was backgrounded is picked up.
    // The cost is one extra LoadDiaryYearEvent (already cheap) plus a
    // single CalendarDay refresh; keeping the original isSameDay check
    // would miss the offset case entirely.
    _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    _diaryBloc.add(const LoadDiaryYearEvent());
  }
}
