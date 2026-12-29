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

  /// What the picker lists first while no activity is chosen.
  final List<PhysicalActivityEntity> candidates;

  final String minutesText;

  /// Why no time was read. Gone once the user edits the field.
  final ActivityTimeIssue? timeIssue;
  final bool readAsClock;

  /// The result of the last attempt to save, null before the first.
  final ActivityLogOutcome? outcome;

  const DescribedActivityRow({
    required this.id,
    required this.source,
    required this.activity,
    required this.match,
    this.candidates = const [],
    this.minutesText = '',
    this.timeIssue,
    this.readAsClock = false,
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
  );

  DescribedActivityRow withMinutesText(String text) => DescribedActivityRow(
    id: id,
    source: source,
    activity: activity,
    match: match,
    candidates: candidates,
    minutesText: text,
    outcome: outcome,
  );

  DescribedActivityRow withOutcome(ActivityLogOutcome? outcome) =>
      _copy(outcome: outcome);

  DescribedActivityRow _copy({
    PhysicalActivityEntity? activity,
    ActivityMatchKind? match,
    ActivityLogOutcome? outcome,
  }) => DescribedActivityRow(
    id: id,
    source: source,
    activity: activity ?? this.activity,
    match: match ?? this.match,
    candidates: candidates,
    minutesText: minutesText,
    timeIssue: timeIssue,
    readAsClock: readAsClock,
    outcome: outcome ?? this.outcome,
  );

  @override
  List<Object?> get props => [
    id,
    activity,
    match,
    minutesText,
    timeIssue,
    readAsClock,
    outcome,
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

  const DescribeActivityReviewState({
    required this.rows,
    required this.activities,
    required this.user,
    this.isSaving = false,
  });

  List<DescribedActivityRow> get unsavedRows => [
    for (final row in rows)
      if (!row.isSaved) row,
  ];

  /// Whether the calories can't be worked out yet, for want of a weight
  /// (#1754).
  bool get needsWeight => user.weightKG == null && unsavedRows.isNotEmpty;

  /// An open row is completed or removed, never left out unseen.
  bool get canSave =>
      !isSaving &&
      !needsWeight &&
      unsavedRows.isNotEmpty &&
      unsavedRows.every((row) => row.isComplete);

  double? burnedKcal(DescribedActivityRow row) => row.isComplete
      ? METCalc.getTotalBurnedKcal(user, row.activity!, row.minutes!)
      : null;

  DescribeActivityReviewState copyWith({
    List<DescribedActivityRow>? rows,
    UserEntity? user,
    bool? isSaving,
  }) => DescribeActivityReviewState(
    rows: rows ?? this.rows,
    activities: activities,
    user: user ?? this.user,
    isSaving: isSaving ?? this.isSaving,
  );

  @override
  List<Object?> get props => [rows, activities, user, isSaving];
}
