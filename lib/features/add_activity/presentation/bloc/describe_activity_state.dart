part of 'describe_activity_bloc.dart';

enum MinutesError { invalid, tooSmall, tooLarge }

/// One activity of the description, as the user reviews it.
class DescribedActivityRow extends Equatable {
  /// Becomes the id of the logged entry, so every attempt to save this row
  /// is an attempt to save the same entry.
  final String id;

  /// The words this row was read from.
  final String source;

  final PhysicalActivityEntity? activity;
  final ActivityMatchKind match;

  /// The user picked [activity] from the list, so AI leaves it alone.
  final bool isActivityChosen;

  /// What the picker lists first while no activity is chosen.
  final List<PhysicalActivityEntity> candidates;

  final String minutesText;

  /// The user typed them into the field, so AI leaves them alone.
  final bool areMinutesTyped;

  /// Why no time was read. Gone once the user edits the field.
  final ActivityTimeIssue? timeIssue;
  final bool readAsClock;

  /// The time rests on what a model answered, not on the app's own reading.
  final bool isTimeFromAi;

  /// The distance and intensity a model found in the text. Shown, and used
  /// for nothing.
  final String? stated;

  /// The result of the last attempt to save, null before the first.
  final ActivityLogOutcome? outcome;

  const DescribedActivityRow({
    required this.id,
    required this.source,
    required this.activity,
    required this.match,
    this.candidates = const [],
    this.minutesText = '',
    this.isActivityChosen = false,
    this.areMinutesTyped = false,
    this.timeIssue,
    this.readAsClock = false,
    this.isTimeFromAi = false,
    this.stated,
    this.outcome,
  });

  bool get isSaved =>
      outcome == ActivityLogOutcome.saved ||
      outcome == ActivityLogOutcome.savedWithoutGoal;

  double? get _enteredMinutes => _minutesPattern.hasMatch(minutesText.trim())
      ? minutesText.toLenientDoubleOrNull()
      : null;

  /// What is wrong with the entered minutes. An empty field is no error: it
  /// is incomplete, and [timeIssue] says why.
  MinutesError? get minutesError {
    if (minutesText.trim().isEmpty) return null;
    final minutes = _enteredMinutes;
    if (minutes == null) return MinutesError.invalid;
    if (minutes <= 0) return MinutesError.tooSmall;
    if (minutes > maxActivityMinutes) return MinutesError.tooLarge;
    return null;
  }

  /// The time to log, or null while the row is not complete.
  double? get minutes => minutesError == null ? _enteredMinutes : null;

  bool get isComplete => activity != null && minutes != null;

  DescribedActivityRow withActivity(PhysicalActivityEntity chosen) => _copy(
    activity: chosen,
    // Chosen by the user, so there is nothing left to check.
    match: ActivityMatchKind.exact,
    isActivityChosen: true,
  );

  DescribedActivityRow withMinutesText(String text) => DescribedActivityRow(
    id: id,
    source: source,
    activity: activity,
    match: match,
    isActivityChosen: isActivityChosen,
    candidates: candidates,
    minutesText: text,
    areMinutesTyped: text.trim().isNotEmpty,
    stated: stated,
    outcome: outcome,
  );

  DescribedActivityRow withOutcome(ActivityLogOutcome? outcome) =>
      _copy(outcome: outcome);

  DescribedActivityRow _copy({
    PhysicalActivityEntity? activity,
    ActivityMatchKind? match,
    bool? isActivityChosen,
    ActivityLogOutcome? outcome,
  }) => DescribedActivityRow(
    id: id,
    source: source,
    activity: activity ?? this.activity,
    match: match ?? this.match,
    isActivityChosen: isActivityChosen ?? this.isActivityChosen,
    candidates: candidates,
    minutesText: minutesText,
    areMinutesTyped: areMinutesTyped,
    timeIssue: timeIssue,
    readAsClock: readAsClock,
    isTimeFromAi: isTimeFromAi,
    stated: stated,
    outcome: outcome ?? this.outcome,
  );

  @override
  List<Object?> get props => [
    id,
    activity,
    match,
    isActivityChosen,
    minutesText,
    areMinutesTyped,
    timeIssue,
    readAsClock,
    isTimeFromAi,
    stated,
    outcome,
  ];
}

/// Keeps the rows apart in the text that is sent.
const _aiSeparator = '\n';

/// Where the optional AI reading stands.
class ActivityAiState extends Equatable {
  final ActivityAiDestination destination;
  final bool isReading;

  /// Why the last attempt gave nothing.
  final ActivityAiFailure? failure;

  /// What was sent, once it has been read into rows. Shown with them, so
  /// that something the model left out can be noticed.
  final String? readText;

  /// The rows from before that reading.
  final List<DescribedActivityRow>? rowsBefore;

  /// Which of [rowsBefore] it replaced.
  final Set<String> replacedIds;

  const ActivityAiState(
    this.destination, {
    this.isReading = false,
    this.failure,
    this.readText,
    this.rowsBefore,
    this.replacedIds = const {},
  });

  @override
  List<Object?> get props => [
    destination,
    isReading,
    failure,
    readText,
    rowsBefore,
    replacedIds,
  ];
}

abstract class DescribeActivityState extends Equatable {
  const DescribeActivityState();

  @override
  List<Object?> get props => [];
}

class DescribeActivityLoadingState extends DescribeActivityState {}

class DescribeActivityFailedState extends DescribeActivityState {}

class DescribeActivityReviewState extends DescribeActivityState {
  final List<DescribedActivityRow> rows;

  /// Every activity the picker offers, with its texts.
  final List<NamedActivity> activities;

  /// Whose weight the calories are for.
  final UserEntity user;
  final bool isSaving;

  /// Null while AI is not offered: hidden, off, or not set up.
  final ActivityAiState? ai;

  const DescribeActivityReviewState({
    required this.rows,
    required this.activities,
    required this.user,
    this.isSaving = false,
    this.ai,
  });

  bool get isReadingWithAi => ai?.isReading ?? false;

  /// The rows do not change under a save or an AI reading.
  bool get isBusy => isSaving || isReadingWithAi;

  /// The rows AI is asked about: the open ones, or all when none is open.
  List<DescribedActivityRow> get rowsForAi {
    final open = [
      for (final row in rows)
        if (!row.isComplete) row,
    ];
    return open.isEmpty ? rows : open;
  }

  /// Exactly what is sent about the user's activities.
  String get textForAi => rowsForAi.map((row) => row.source).join(_aiSeparator);

  /// Replacing a row after an attempt to save it would give it a new id, and
  /// a retry could then log it twice.
  bool get _hasTriedToSave => rows.any((row) => row.outcome != null);

  /// Once per description: a second reading would see only the words the
  /// first one kept.
  bool get canReadWithAi =>
      ai != null &&
      ai!.rowsBefore == null &&
      !isBusy &&
      !_hasTriedToSave &&
      rows.isNotEmpty;

  bool get canUndoAi => ai?.rowsBefore != null && !isBusy && !_hasTriedToSave;

  List<DescribedActivityRow> get unsavedRows => [
    for (final row in rows)
      if (!row.isSaved) row,
  ];

  /// An open row is completed or removed, never left out unseen.
  bool get canSave =>
      !isBusy &&
      unsavedRows.isNotEmpty &&
      unsavedRows.every((row) => row.isComplete);

  double? burnedKcal(DescribedActivityRow row) => row.isComplete
      ? METCalc.getTotalBurnedKcal(user, row.activity!, row.minutes!)
      : null;

  DescribeActivityReviewState copyWith({
    List<DescribedActivityRow>? rows,
    bool? isSaving,
    ActivityAiState? ai,
  }) => DescribeActivityReviewState(
    rows: rows ?? this.rows,
    activities: activities,
    user: user,
    isSaving: isSaving ?? this.isSaving,
    ai: ai ?? this.ai,
  );

  @override
  List<Object?> get props => [rows, activities, user, isSaving, ai];
}
