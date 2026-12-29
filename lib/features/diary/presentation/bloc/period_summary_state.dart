part of 'period_summary_bloc.dart';

abstract class PeriodSummaryState extends Equatable {
  const PeriodSummaryState();

  @override
  List<Object?> get props => [];
}

class PeriodSummaryLoading extends PeriodSummaryState {
  const PeriodSummaryLoading();
}

class PeriodSummaryFailed extends PeriodSummaryState {
  const PeriodSummaryFailed();
}

class PeriodSummaryLoaded extends PeriodSummaryState {
  final PeriodSummaryEntity summary;

  const PeriodSummaryLoaded(this.summary);

  @override
  List<Object?> get props => [summary];
}
