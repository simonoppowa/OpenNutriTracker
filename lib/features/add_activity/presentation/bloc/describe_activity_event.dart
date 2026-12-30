part of 'describe_activity_bloc.dart';

abstract class DescribeActivityEvent extends Equatable {
  const DescribeActivityEvent();

  @override
  List<Object?> get props => [];
}

/// Reads [text] into rows. The screen supplies the texts of the app's
/// language, so the bloc itself needs no `BuildContext`.
class ReadDescriptionEvent extends DescribeActivityEvent {
  final String text;
  final String Function(PhysicalActivityEntity) nameOf;
  final String Function(PhysicalActivityEntity) descriptionOf;
  final List<String> minuteLabels;
  final List<String> hourLabels;

  const ReadDescriptionEvent({
    required this.text,
    required this.nameOf,
    required this.descriptionOf,
    this.minuteLabels = const [],
    this.hourLabels = const [],
  });

  @override
  List<Object?> get props => [text, minuteLabels, hourLabels];
}

class ChooseRowActivityEvent extends DescribeActivityEvent {
  final String rowId;
  final PhysicalActivityEntity activity;

  const ChooseRowActivityEvent(this.rowId, this.activity);

  @override
  List<Object?> get props => [rowId, activity];
}

class ChangeRowMinutesEvent extends DescribeActivityEvent {
  final String rowId;
  final String minutesText;

  const ChangeRowMinutesEvent(this.rowId, this.minutesText);

  @override
  List<Object?> get props => [rowId, minutesText];
}

class RemoveRowEvent extends DescribeActivityEvent {
  final String rowId;

  const RemoveRowEvent(this.rowId);

  @override
  List<Object?> get props => [rowId];
}

/// Sends the words of the open rows to the user's AI provider. Only ever
/// added after a tap.
class ReadWithAiEvent extends DescribeActivityEvent {
  /// The user has just agreed to it. Recorded before anything is sent.
  final bool hasJustAgreed;

  const ReadWithAiEvent({this.hasJustAgreed = false});

  @override
  List<Object?> get props => [hasJustAgreed];
}

class CancelAiEvent extends DescribeActivityEvent {
  const CancelAiEvent();
}

/// Puts back the rows from before the AI reading.
class UndoAiEvent extends DescribeActivityEvent {
  const UndoAiEvent();
}

/// Logs every row that is not saved yet.
class SaveRowsEvent extends DescribeActivityEvent {
  final DateTime day;

  const SaveRowsEvent(this.day);

  @override
  List<Object?> get props => [day];
}
