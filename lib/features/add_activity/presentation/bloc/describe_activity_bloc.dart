import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/log_described_activities_usecase.dart';
import 'package:opennutritracker/features/add_activity/util/activity_matcher.dart';
import 'package:opennutritracker/features/add_activity/util/activity_text_parser.dart';

part 'describe_activity_event.dart';

part 'describe_activity_state.dart';

final _minutesPattern = RegExp(r'^\d+([.,]\d{0,2})?$');

/// Turns a typed description into rows the user reviews, and logs them
/// (#1757). Offline: the text is read on the device and goes nowhere.
class DescribeActivityBloc
    extends Bloc<DescribeActivityEvent, DescribeActivityState> {
  final log = Logger('DescribeActivityBloc');

  final GetPhysicalActivityUsecase _getPhysicalActivityUsecase;
  final GetUserUsecase _getUserUsecase;
  final LogDescribedActivitiesUsecase _logDescribedActivitiesUsecase;

  DescribeActivityBloc(
    this._getPhysicalActivityUsecase,
    this._getUserUsecase,
    this._logDescribedActivitiesUsecase,
  ) : super(DescribeActivityLoadingState()) {
    on<ReadDescriptionEvent>(_onRead);
    on<ChooseRowActivityEvent>(
      (event, emit) => _editRow(
        event.rowId,
        emit,
        (row) => row.withActivity(event.activity),
      ),
    );
    on<ChangeRowMinutesEvent>(
      (event, emit) => _editRow(
        event.rowId,
        emit,
        (row) => row.withMinutesText(event.minutesText),
      ),
    );
    on<RemoveRowEvent>(
      (event, emit) => _editRow(event.rowId, emit, (_) => null),
    );
    on<ReloadUserEvent>((event, emit) async {
      final user = await _getUserUsecase.getUserData();
      final current = state;
      if (current is DescribeActivityReviewState && !current.isSaving) {
        emit(current.copyWith(user: user));
      }
    });
    on<SaveRowsEvent>(_onSave);
  }

  Future<void> _onRead(
    ReadDescriptionEvent event,
    Emitter<DescribeActivityState> emit,
  ) async {
    emit(DescribeActivityLoadingState());
    try {
      final activities = [
        for (final activity
            in await _getPhysicalActivityUsecase.getAllPhysicalActivities())
          NamedActivity(
            activity: activity,
            name: event.nameOf(activity),
            description: event.descriptionOf(activity),
          ),
      ];
      final items = parseActivityText(
        event.text,
        minuteLabels: event.minuteLabels,
        hourLabels: event.hourLabels,
      );
      emit(
        DescribeActivityReviewState(
          rows: [for (final item in items) _toRow(item, activities)],
          activities: activities,
          user: await _getUserUsecase.getUserData(),
        ),
      );
    } catch (error, stackTrace) {
      log.severe('Reading the description failed', error, stackTrace);
      emit(DescribeActivityFailedState());
    }
  }

  DescribedActivityRow _toRow(
    ParsedActivityItem item,
    List<NamedActivity> activities,
  ) {
    final match = matchActivity(item.query, activities);
    final minutes = item.minutes;
    return DescribedActivityRow(
      id: IdGenerator.getUniqueID(),
      source: item.source,
      activity: match.activity,
      match: match.kind,
      candidates: match.activity == null ? match.activities : const [],
      minutesText: minutes == null
          ? ''
          : minutes
                .roundToPrecision(2)
                .toString()
                .replaceFirst(RegExp(r'\.0$'), ''),
      timeIssue: item.timeIssue,
      readAsClock: item.readAsClock,
    );
  }

  /// Replaces a row, or drops it when [edit] returns null. Saved rows are
  /// in the diary and no longer change here.
  void _editRow(
    String rowId,
    Emitter<DescribeActivityState> emit,
    DescribedActivityRow? Function(DescribedActivityRow) edit,
  ) {
    final current = state;
    if (current is! DescribeActivityReviewState || current.isSaving) return;
    emit(
      current.copyWith(
        rows: [
          for (final row in current.rows)
            if (row.id != rowId || row.isSaved) row else ?edit(row),
        ],
      ),
    );
  }

  Future<void> _onSave(
    SaveRowsEvent event,
    Emitter<DescribeActivityState> emit,
  ) async {
    final current = state;
    // Also stops a second tap: the state below is emitted before any await.
    if (current is! DescribeActivityReviewState || !current.canSave) return;
    emit(current.copyWith(isSaving: true));

    final activities = [
      for (final row in current.unsavedRows)
        UserActivityEntity(
          row.id,
          row.minutes!,
          current.burnedKcal(row)!,
          event.day,
          row.activity!,
        ),
    ];
    var outcomes = <String, ActivityLogOutcome>{};
    try {
      outcomes = await _logDescribedActivitiesUsecase.logActivities(
        activities,
        day: event.day,
      );
    } catch (error, stackTrace) {
      log.severe('Logging the described activities failed', error, stackTrace);
      outcomes = {for (final a in activities) a.id: ActivityLogOutcome.failed};
    }
    emit(
      current.copyWith(
        rows: [
          for (final row in current.rows)
            row.withOutcome(outcomes[row.id] ?? row.outcome),
        ],
        isSaving: false,
      ),
    );
  }
}
