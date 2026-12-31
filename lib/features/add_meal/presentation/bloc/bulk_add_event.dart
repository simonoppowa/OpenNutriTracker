part of 'bulk_add_bloc.dart';

abstract class BulkAddEvent extends Equatable {
  const BulkAddEvent();

  @override
  List<Object?> get props => [];
}

class ParseBulkTextEvent extends BulkAddEvent {
  final String text;
  final bool usesImperialUnits;

  /// The app's language, passed to the model so food names come back in the
  /// language the food search is querying. Null leaves the model to infer it
  /// from the input.
  final String? localeCode;

  const ParseBulkTextEvent({
    required this.text,
    required this.usesImperialUnits,
    this.localeCode,
  });

  @override
  List<Object?> get props => [text, usesImperialUnits, localeCode];
}

/// Read an already-encoded photo.
///
/// Carries bytes rather than a path because picking and encoding are the
/// screen's job — they need a picker, a platform encoder and a
/// `BuildContext` — which keeps this bloc testable with a plain object and
/// keeps the photo out of any file the app owns.
class ReadMealPhotoEvent extends BulkAddEvent {
  final MealPhoto photo;
  final bool usesImperialUnits;

  /// The app's language, passed to the model so food names come back in the
  /// language the food search is querying.
  final String? localeCode;

  /// What the user had typed in the box, sent with the photo; null when the
  /// box was empty.
  final String? note;

  const ReadMealPhotoEvent({
    required this.photo,
    required this.usesImperialUnits,
    this.localeCode,
    this.note,
  });

  // The bytes are deliberately not compared: equality on a megabyte of image
  // would run on every rebuild to answer a question nothing asks.
  @override
  List<Object?> get props => [
    photo.mediaType,
    photo.bytes.length,
    usesImperialUnits,
    localeCode,
    note,
  ];
}

/// The photo never made it as far as the model — the picker threw, or the
/// encoder could not produce something sendable.
///
/// Routed through the bloc rather than shown as a snackbar from the screen so
/// that every way a photo can fail arrives in one place and reads the same.
/// A snackbar would also vanish while the previous batch of rows sat
/// underneath it, implying they came from the photo.
class ReadMealPhotoFailedEvent extends BulkAddEvent {
  final BulkAddPhotoError error;

  const ReadMealPhotoFailedEvent(this.error);

  @override
  List<Object?> get props => [error];
}

/// Stop waiting for the read in flight.
///
/// **Nothing is aborted.** Neither interpreter can abort a request it has
/// sent — `package:http` has no per-request cancel, and closing the shared
/// client would take every other request with it. So this leaves the loading
/// state and discards the result when it lands, which is the whole of what
/// the user sees: the screen stops waiting, and rows from a request they
/// gave up on never appear under something they typed later. The server
/// finishes the work regardless, and for a model that was loading that is
/// no loss — the next request finds it warm. #1148.
class CancelBulkReadEvent extends BulkAddEvent {
  const CancelBulkReadEvent();
}

class ChangeRowCandidateEvent extends BulkAddEvent {
  final int rowIndex;
  final int candidateIndex;

  const ChangeRowCandidateEvent(this.rowIndex, this.candidateIndex);

  @override
  List<Object?> get props => [rowIndex, candidateIndex];
}

class ChangeRowAmountEvent extends BulkAddEvent {
  final int rowIndex;
  final String amountText;

  const ChangeRowAmountEvent(this.rowIndex, this.amountText);

  @override
  List<Object?> get props => [rowIndex, amountText];
}

class ChangeRowUnitEvent extends BulkAddEvent {
  final int rowIndex;
  final String unit;

  const ChangeRowUnitEvent(this.rowIndex, this.unit);

  @override
  List<Object?> get props => [rowIndex, unit];
}

/// Use [estimate] for a row no database matched: the model's own, or the
/// user's edit of it. Nothing estimated is logged without this (#1640).
class UseRowEstimateEvent extends BulkAddEvent {
  final int rowIndex;
  final MealEstimate estimate;

  const UseRowEstimateEvent(this.rowIndex, this.estimate);

  @override
  List<Object?> get props => [rowIndex, estimate];
}

/// Put a food the user searched for in place of whatever the row holds.
class ReplaceRowFoodEvent extends BulkAddEvent {
  final int rowIndex;
  final MealEntity meal;

  const ReplaceRowFoodEvent(this.rowIndex, this.meal);

  @override
  List<Object?> get props => [rowIndex, meal];
}

/// Take back a [ReplaceRowFoodEvent]: the row is a miss again, with its
/// estimate.
class UndoReplaceRowFoodEvent extends BulkAddEvent {
  final int rowIndex;

  const UndoReplaceRowFoodEvent(this.rowIndex);

  @override
  List<Object?> get props => [rowIndex];
}

/// Takes the rows that reached the diary off the list when the rest of the
/// batch did not, so logging again cannot store them twice.
///
/// Matched by [BulkAddRow.resolved] rather than by index: the rows can be
/// edited or matched anew while the batch is written.
class RemoveLoggedRowsEvent extends BulkAddEvent {
  final List<BulkAddRow> logged;

  const RemoveLoggedRowsEvent(this.logged);

  @override
  List<Object?> get props => [logged];
}

class ToggleRowSkippedEvent extends BulkAddEvent {
  final int rowIndex;

  const ToggleRowSkippedEvent(this.rowIndex);

  @override
  List<Object?> get props => [rowIndex];
}
