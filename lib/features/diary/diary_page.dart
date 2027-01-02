import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/page_load_error.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_activity_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/entry_change_snack_bar.dart';
import 'package:opennutritracker/core/presentation/widgets/try_entry_change.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/period_summary_screen.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_selection_bar.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class DiaryPage extends StatefulWidget {
  /// How far the calendar goes back and ahead of today.
  // #292: Extended from 356 days (~1 year) to 5 years so old entries are never truncated
  static const calendarDuration = Duration(days: 365 * 5);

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
        } else if (state is DiaryFailedState) {
          return _getFailedContent(context);
        } else if (state is DiaryLoadedState) {
          return _getLoadedContent(
            context,
            state.trackedDayMap,
            state.usesImperialUnits,
            state.showMealMacros,
            state.showActivityTracking,
            state.showCustomTrackers,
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

  Widget _getFailedContent(BuildContext context) {
    // The + button still logs to a picked day, and without the calendar
    // nothing else says which one that is.
    final pickedDay = _pickedDay.value;
    return PageLoadError(
      title: pickedDay == null
          ? null
          : DateFormat.yMMMMEEEEd(
              Localizations.localeOf(context).toLanguageTag(),
            ).format(pickedDay),
      // The day view too: what broke the calendar's load often broke its.
      onRetry: _refreshPageOnDayChange,
      retryIdentifier: 'diary-retry',
    );
  }

  Widget _getLoadedContent(
    BuildContext context,
    Map<String, TrackedDayEntity> trackedDaysMap,
    bool usesImperialUnits,
    bool showMealMacros,
    bool showActivityTracking,
    bool showCustomTrackers,
    Set<String> daysWithEntries,
  ) {
    final list = ListView(
      padding: const EdgeInsets.only(bottom: Dimens.spacing16),
      children: [
        DiaryTableCalendar(
          trackedDaysMap: trackedDaysMap,
          daysWithEntries: daysWithEntries,
          onDateSelected: _onDateSelected,
          calendarDurationDays: DiaryPage.calendarDuration,
          currentDate: _currentDate,
          selectedDate: _selectedDate,
          focusedDate: _focusedDate,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing8),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Semantics(
                    identifier: 'diary-period-summary',
                    child: TextButton.icon(
                      onPressed: _openPeriodSummary,
                      icon: const Icon(Icons.date_range_rounded),
                      label: Text(
                        S.of(context).periodSummaryLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
              if (!DateUtils.isSameDay(_selectedDate, _currentDate))
                IconButton(
                  icon: const Icon(Icons.today_rounded),
                  tooltip: S.of(context).diaryGoToTodayLabel,
                  onPressed: () =>
                      _onDateSelected(_currentDate, trackedDaysMap),
                ),
            ],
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
              } else if (state is CalendarDayFailed) {
                return Padding(
                  // The bottom keeps Retry clear of the + button.
                  padding: const EdgeInsets.fromLTRB(
                    Dimens.spacing16,
                    0,
                    Dimens.spacing16,
                    Dimens.spacing32,
                  ),
                  child: ErrorDialog(
                    errorText: S.of(context).errorLoadingData,
                    onRefreshPressed: () => _calendarDayBloc.add(
                      LoadCalendarDayEvent(_selectedDate),
                    ),
                    retryIdentifier: 'diary-day-retry',
                  ),
                );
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
                extraMeals: state.extraMeals,
                onDeleteIntake: _onDeleteIntakeItem,
                onDeleteIntakes: _onDeleteIntakeItems,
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
                showCustomTrackers: showCustomTrackers,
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

  void _openPeriodSummary() => Navigator.of(context).pushNamed(
    NavigationOptions.periodSummaryRoute,
    arguments: PeriodSummaryScreenArguments(
      today: _currentDate,
      selectedDay: _selectedDate,
    ),
  );

  void _onDaySwipe(
    DragEndDetails details,
    Map<String, TrackedDayEntity> trackedDaysMap,
  ) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity == 0) return;
    final today =
        DateTime(_currentDate.year, _currentDate.month, _currentDate.day);
    // Swipe left advances a day, swipe right goes back: one day, or none at
    // all where that day is out of reach. Back ends at the calendar's first
    // day, forward at today. A day further ahead is picked in the calendar;
    // from there a swipe only leads back, day by day.
    final delta = velocity < 0 ? 1 : -1;
    final next = DateUtils.addDaysToDate(_selectedDate, delta);
    // The date only: the hours can be off by a clock change in between.
    final first = DateUtils.dateOnly(today.subtract(DiaryPage.calendarDuration));
    final outOfReach =
        delta > 0 ? next.isAfter(today) : next.isBefore(first);
    if (!outOfReach) _onDateSelected(next, trackedDaysMap);
  }

  void _onDeleteIntakeItem(IntakeEntity intakeEntity, DateTime day) async {
    // A profile switch replaced the page while the question was open.
    if (!mounted) return;
    // The day the entry was listed under when it was long-pressed, not
    // `trackedDayEntity?.day ?? DateTime.now()`: on a past day with no
    // tracked-day row that fallback debited today's row for an entry of
    // another day (#1317). Not the current selection either, which moves
    // on with "today" if the boundary passes while the dialog is open
    // (#1360).
    final startedOn = ProfileStamp.now();
    final stored = await tryEntryChange(
      context,
      () => _calendarDayBloc.deleteIntakeItem(context, intakeEntity, day),
    );
    _diaryBloc.add(const LoadDiaryYearEvent());
    _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    _diaryBloc.updateHomePage();
    if (stored != null && mounted) {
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

  /// Deletes a whole meal section: all of its entries or none, with one
  /// message and one reload.
  void _onDeleteIntakeItems(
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
      stored = await _calendarDayBloc.deleteSection(
        intakes,
        day,
        startedOn: startedOn,
      );
    } catch (error, stackTrace) {
      log.severe('Deleting the meal section failed', error, stackTrace);
      Sentry.captureException(error, stackTrace: stackTrace);
    }
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        entryChangeSnackBar(
          s,
          stored: stored,
          startedOn: startedOn,
          done: s.itemDeletedSnackbar,
        ),
      );
    if (!stored) return;
    _diaryBloc.add(const LoadDiaryYearEvent());
    if (mounted) _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    _diaryBloc.updateHomePage();
  }

  void _onDeleteActivityItem(
    UserActivityEntity userActivityEntity,
    DateTime day,
  ) async {
    if (!mounted) return;
    // The entry's day, for the same reasons as _onDeleteIntakeItem: the
    // fallback lowered today's goal for a past day's activity (#1317).
    final startedOn = ProfileStamp.now();
    final stored = await tryEntryChange(
      context,
      () => _calendarDayBloc.deleteUserActivityItem(
        context,
        userActivityEntity,
        day,
      ),
    );
    _diaryBloc.add(const LoadDiaryYearEvent());
    _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    _diaryBloc.updateHomePage();
    if (stored != null && mounted) {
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
      stored = _calendarDayBloc.showsActiveProfile &&
          await _mealDetailBloc.copyIntakes(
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
      final written = _calendarDayBloc.showsActiveProfile &&
          await _mealDetailBloc.addIntake(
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
      stored = _calendarDayBloc.showsActiveProfile &&
          await _activityDetailBloc.copyActivities(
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
      final bool written;
      if (!_calendarDayBloc.showsActiveProfile) {
        written = false;
      } else if (activity.isCustom) {
        // Custom activities (#70) keep the kcal the user entered, and the
        // minutes, which `persistActivity` has no place for.
        written = await _activityDetailBloc.copyActivities([
          userActivityEntity,
        ], DateTime.now());
      } else {
        final user = await locator<GetUserUsecase>().getUserData();
        // Without a weight (#1754) the copy keeps the calories on file.
        final burnedKcal =
            METCalc.getTotalBurnedKcal(
              user,
              activity,
              userActivityEntity.duration,
            ) ??
            userActivityEntity.effectiveBurnedKcal;
        written =
            startedOn.isCurrent &&
            _calendarDayBloc.showsActiveProfile &&
            await _activityDetailBloc.persistActivity(
              userActivityEntity.duration.toString(),
              burnedKcal,
              activity,
              DateTime.now(),
              sourceReportedKcal: userActivityEntity.sourceReportedKcal,
            );
      }
      if (!written) {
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
    final startedOn = ProfileStamp.now();
    final edit = await showDialog<IntakeEdit>(
      context: context,
      builder: (context) => EditDialog(
        intakeEntity: intakeEntity,
        usesImperialUnits: usesImperialUnits,
      ),
    );
    if (edit == EditDialog.deleteResult) {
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
    if (!mounted) return;
    if (edit != null) {
      // A new date can move the entry to another day; the bloc says which.
      DateTime? movedTo;
      final stored = await tryEntryChange(this.context, () async {
        if (!startedOn.isCurrent) return false;
        final result = await _calendarDayBloc.updateIntakeItem(
          intakeEntity.id,
          edit.fieldsFor(intakeEntity),
          day,
        );
        movedTo = result.movedTo;
        return result.stored;
      });
      _diaryBloc.add(const LoadDiaryYearEvent());
      _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
      _diaryBloc.updateHomePage();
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

  void _onEditActivityItem(
    BuildContext context,
    UserActivityEntity activityEntity,
  ) async {
    // As in _onEditIntakeItem: the entry's day, captured before the dialog.
    final day = _selectedDate;
    final startedOn = ProfileStamp.now();
    final newDuration = await showDialog<double>(
      context: context,
      builder: (context) =>
          EditActivityDialog(activityEntity: activityEntity),
    );
    if (newDuration == EditActivityDialog.deleteResult) {
      // As in _onEditIntakeItem.
      if (!mounted) return;
      final delete = await showDialog<bool>(
        context: this.context,
        builder: (context) => const DeleteDialog(),
      );
      if (delete == true && mounted) _onDeleteActivityItem(activityEntity, day);
      return;
    }
    if (!mounted) return;
    if (newDuration != null) {
      final stored = await tryEntryChange(
        this.context,
        () async =>
            startedOn.isCurrent &&
            await _calendarDayBloc.updateUserActivityItem(
              activityEntity,
              newDuration,
              day,
            ),
      );
      _diaryBloc.add(const LoadDiaryYearEvent());
      _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
      _diaryBloc.updateHomePage();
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
      // In place of the last one: swiping over planned days shows one each.
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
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
    // Null in a Diary that never loaded: [_followToday] has to move the day
    // view loaded here if the calendar's load finds another today.
    _loadedToday ??= _currentDate;
    // #139: refresh unconditionally on resume so any day-boundary
    // setting change while the app was backgrounded is picked up.
    // The cost is one extra LoadDiaryYearEvent (already cheap) plus a
    // single CalendarDay refresh; keeping the original isSameDay check
    // would miss the offset case entirely.
    _calendarDayBloc.add(LoadCalendarDayEvent(_selectedDate));
    _diaryBloc.add(const LoadDiaryYearEvent());
  }
}
