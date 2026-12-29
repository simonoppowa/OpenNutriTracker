part of 'period_summary_bloc.dart';

abstract class PeriodSummaryEvent extends Equatable {
  const PeriodSummaryEvent();
}

class LoadPeriodSummaryEvent extends PeriodSummaryEvent {
  final DayRange range;

  const LoadPeriodSummaryEvent(this.range);

  @override
  List<Object?> get props => [range];
}
