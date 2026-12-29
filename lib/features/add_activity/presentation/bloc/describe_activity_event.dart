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

/// Reads the user again, whose weight was added on the review (#1754).
class ReloadUserEvent extends DescribeActivityEvent {
  const ReloadUserEvent();
}

/// Logs every row that is not saved yet.
class SaveRowsEvent extends DescribeActivityEvent {
  final DateTime day;

  const SaveRowsEvent(this.day);

  @override
  List<Object?> get props => [day];
}
