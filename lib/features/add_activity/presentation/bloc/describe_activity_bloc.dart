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
import 'package:opennutritracker/features/add_activity/domain/usecase/read_activity_text_usecase.dart';
import 'package:opennutritracker/features/add_activity/util/activity_matcher.dart';
import 'package:opennutritracker/features/add_activity/util/activity_text_parser.dart';
import 'package:opennutritracker/features/add_activity/util/interpreted_activity_check.dart';

part 'describe_activity_event.dart';

part 'describe_activity_state.dart';

final _minutesPattern = RegExp(r'^\d+([.,]\d{0,2})?$');

/// Turns a typed description into rows the user reviews, and logs them
/// (#1757). The text is read on the device and goes nowhere, unless the user
/// asks for AI on the review.
class DescribeActivityBloc
    extends Bloc<DescribeActivityEvent, DescribeActivityState> {
  final log = Logger('DescribeActivityBloc');

  final GetPhysicalActivityUsecase _getPhysicalActivityUsecase;
  final GetUserUsecase _getUserUsecase;
  final LogDescribedActivitiesUsecase _logDescribedActivitiesUsecase;

  /// Null leaves AI out altogether.
  final ReadActivityTextUseCase? _readActivityText;

  /// The unit names of the last description that was read.
  var _minuteLabels = const <String>[];
  var _hourLabels = const <String>[];

  /// Counts the requests, so that an answer nobody waits for is ignored.
  var _aiRun = 0;

  DescribeActivityBloc(
    this._getPhysicalActivityUsecase,
    this._getUserUsecase,
    this._logDescribedActivitiesUsecase, {
    ReadActivityTextUseCase? readActivityText,
  }) : _readActivityText = readActivityText,
       super(DescribeActivityLoadingState()) {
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
    on<SaveRowsEvent>(_onSave);
    on<ReadWithAiEvent>(_onReadWithAi);
    on<CancelAiEvent>(_onCancelAi);
    on<UndoAiEvent>(_onUndoAi);
  }

  Future<void> _onRead(
    ReadDescriptionEvent event,
    Emitter<DescribeActivityState> emit,
  ) async {
    emit(DescribeActivityLoadingState());
    _minuteLabels = event.minuteLabels;
    _hourLabels = event.hourLabels;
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
      return;
    }

    // After the rows, which never wait for it.
    final destination = await _readActivityText?.destination();
    final current = state;
    if (destination != null && current is DescribeActivityReviewState) {
      emit(current.copyWith(ai: ActivityAiState(destination)));
    }
  }

  /// Sends the words of the open rows, or of all rows when none is open, and
  /// replaces those rows by what comes back. Every failure leaves them as
  /// they were.
  Future<void> _onReadWithAi(
    ReadWithAiEvent event,
    Emitter<DescribeActivityState> emit,
  ) async {
    final useCase = _readActivityText;
    final current = state;
    if (useCase == null ||
        current is! DescribeActivityReviewState ||
        !current.canReadWithAi) {
      return;
    }
    final run = ++_aiRun;
    var destination = current.ai!.destination;
    final text = current.textForAi;
    final activities = [for (final a in current.activities) a.activity];
    emit(current.copyWith(ai: ActivityAiState(destination, isReading: true)));

    ActivityTextReading reading;
    try {
      if (event.hasJustAgreed) {
        await useCase.agree(destination);
        // Cancelled before anything was sent, so nothing is.
        if (run != _aiRun) return;
        destination = await useCase.destination() ?? destination;
        final asked = state;
        if (run != _aiRun || asked is! DescribeActivityReviewState) return;
        emit(asked.copyWith(ai: ActivityAiState(destination, isReading: true)));
      }
      reading = await useCase.read(
        text,
        activities,
        isWanted: () => run == _aiRun,
      );
    } catch (error, stackTrace) {
      // The type alone: a message could quote what the user typed.
      log.severe('Reading with AI: ${error.runtimeType}', null, stackTrace);
      reading = const ActivityTextReading.failed(ActivityAiFailure.unavailable);
    }
    // Looked up again: the user agreed a moment ago, or the settings changed.
    destination = await useCase.destination() ?? destination;
    final latest = state;
    if (run != _aiRun || latest is! DescribeActivityReviewState) return;

    final found = checkInterpretedActivities(
      reading.items,
      input: text,
      activities: activities,
      minuteLabels: _minuteLabels,
      hourLabels: _hourLabels,
    );
    final rows = _mergeAiRows(latest, found);
    final kept = {for (final row in rows) row.id};
    final replaced = {
      for (final row in latest.rows)
        if (!kept.contains(row.id)) row.id,
    };
    if (replaced.isEmpty) {
      emit(
        latest.copyWith(
          ai: ActivityAiState(
            destination,
            failure: reading.failure ?? ActivityAiFailure.unusableAnswer,
          ),
        ),
      );
      return;
    }
    emit(
      latest.copyWith(
        rows: rows,
        ai: ActivityAiState(
          destination,
          readText: text,
          rowsBefore: latest.rows,
          replacedIds: replaced,
        ),
      ),
    );
  }

  /// Puts [found] where the rows they were read from stand.
  ///
  /// A sent row whose words are in none of [found] stays: the model leaving
  /// something out must not make it vanish. So does one where the user has
  /// entered something that would be lost, because the model splits the row or
  /// joins it with another.
  List<DescribedActivityRow> _mergeAiRows(
    DescribeActivityReviewState state,
    List<CheckedActivity> found,
  ) {
    final spans = <String, QuoteSpan>{};
    var start = 0;
    for (final row in state.rowsForAi) {
      final end = start + row.source.length;
      spans[row.id] = (start: start, end: end);
      start = end + _aiSeparator.length;
    }
    bool cameFrom(CheckedActivity item, QuoteSpan span) =>
        item.span.start < span.end && span.start < item.span.end;

    bool isOneForOne(CheckedActivity item) {
      final from = spans.values.where((span) => cameFrom(item, span));
      return from.length == 1 &&
          found.where((other) => cameFrom(other, from.single)).length == 1;
    }

    final settled = [
      for (final row in state.rowsForAi)
        if (row.areMinutesTyped || row.isActivityChosen) spans[row.id]!,
    ];
    final usable = [
      for (final item in found)
        if (isOneForOne(item) || !settled.any((span) => cameFrom(item, span)))
          item,
    ];

    final placed = <CheckedActivity>{};
    final rows = <DescribedActivityRow>[];
    for (final row in state.rows) {
      final span = spans[row.id];
      final items = span == null
          ? const <CheckedActivity>[]
          : [
              for (final item in usable)
                if (cameFrom(item, span)) item,
            ];
      if (items.isEmpty) {
        rows.add(row);
        continue;
      }
      for (final item in items) {
        if (!placed.add(item)) continue;
        rows.add(
          _aiRow(item, state.activities, isOneForOne(item) ? row : null),
        );
      }
    }
    return rows;
  }

  /// [before] is the one row this one replaces. What the user settled there,
  /// or the text named exactly, is not for the model to change.
  DescribedActivityRow _aiRow(
    CheckedActivity item,
    List<NamedActivity> activities,
    DescribedActivityRow? before,
  ) {
    final keepsActivity =
        before?.activity != null && before!.match == ActivityMatchKind.exact;
    final keepsMinutes = before != null && before.areMinutesTyped;
    final activity = keepsActivity ? before.activity : item.activity;
    final words = parseActivityText(
      item.source,
      minuteLabels: _minuteLabels,
      hourLabels: _hourLabels,
    );
    return DescribedActivityRow(
      id: IdGenerator.getUniqueID(),
      // Words from several rows, as one line: a card shows only two.
      source: _oneLine(item.source),
      activity: activity,
      match: keepsActivity
          ? ActivityMatchKind.exact
          : activity != null
          ? ActivityMatchKind.likely
          : ActivityMatchKind.none,
      isActivityChosen: before?.isActivityChosen ?? false,
      candidates: activity != null || words.isEmpty
          ? const []
          : matchActivity(words.first.query, activities).activities,
      minutesText: keepsMinutes
          ? before.minutesText
          : _minutesText(item.minutes),
      areMinutesTyped: keepsMinutes,
      timeIssue: keepsMinutes ? null : item.timeIssue,
      readAsClock: !keepsMinutes && item.readAsClock,
      isTimeFromAi: !keepsMinutes && item.isTimeFromAi,
      stated: item.stated == null ? null : _oneLine(item.stated!),
    );
  }

  static String _oneLine(String text) => text.replaceAll(_aiSeparator, ', ');

  /// Leaving the page ends a reading like Cancel does. Here and not through
  /// [isClosed], which stays false until everything pending has wound down.
  @override
  Future<void> close() {
    _aiRun++;
    return super.close();
  }

  /// Stops waiting. What was sent cannot be called back.
  void _onCancelAi(CancelAiEvent event, Emitter<DescribeActivityState> emit) {
    final current = state;
    if (current is! DescribeActivityReviewState || !current.isReadingWithAi) {
      return;
    }
    _aiRun++;
    emit(current.copyWith(ai: ActivityAiState(current.ai!.destination)));
  }

  /// Puts back what the reading replaced. The other rows keep what the user
  /// did with them since.
  void _onUndoAi(UndoAiEvent event, Emitter<DescribeActivityState> emit) {
    final current = state;
    if (current is! DescribeActivityReviewState || !current.canUndoAi) return;
    final ai = current.ai!;
    final now = {for (final row in current.rows) row.id: row};
    emit(
      current.copyWith(
        rows: [
          for (final row in ai.rowsBefore!)
            if (ai.replacedIds.contains(row.id)) row else ?now[row.id],
        ],
        ai: ActivityAiState(ai.destination),
      ),
    );
  }

  DescribedActivityRow _toRow(
    ParsedActivityItem item,
    List<NamedActivity> activities,
  ) {
    final match = matchActivity(item.query, activities);
    return DescribedActivityRow(
      id: IdGenerator.getUniqueID(),
      source: item.source,
      activity: match.activity,
      match: match.kind,
      candidates: match.activity == null ? match.activities : const [],
      minutesText: _minutesText(item.minutes),
      timeIssue: item.timeIssue,
      readAsClock: item.readAsClock,
    );
  }

  static String _minutesText(double? minutes) => minutes == null
      ? ''
      : minutes
            .roundToPrecision(2)
            .toString()
            .replaceFirst(RegExp(r'\.0$'), '');

  /// Replaces a row, or drops it when [edit] returns null. Saved rows are
  /// in the diary and no longer change here.
  void _editRow(
    String rowId,
    Emitter<DescribeActivityState> emit,
    DescribedActivityRow? Function(DescribedActivityRow) edit,
  ) {
    final current = state;
    if (current is! DescribeActivityReviewState || current.isBusy) return;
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
