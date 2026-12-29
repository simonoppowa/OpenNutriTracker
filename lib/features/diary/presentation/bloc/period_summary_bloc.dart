import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/features/diary/domain/entity/period_summary_entity.dart';
import 'package:opennutritracker/features/diary/domain/usecase/get_period_summary_usecase.dart';

part 'period_summary_event.dart';

part 'period_summary_state.dart';

class PeriodSummaryBloc extends Bloc<PeriodSummaryEvent, PeriodSummaryState> {
  static final _log = Logger('PeriodSummaryBloc');

  final GetPeriodSummaryUsecase _getPeriodSummaryUsecase;

  DayRange? _requested;

  PeriodSummaryBloc(this._getPeriodSummaryUsecase)
    : super(const PeriodSummaryLoading()) {
    on<LoadPeriodSummaryEvent>((event, emit) async {
      _requested = event.range;
      emit(const PeriodSummaryLoading());
      PeriodSummaryState result;
      try {
        result = PeriodSummaryLoaded(
          await _getPeriodSummaryUsecase.getSummary(event.range),
        );
      } catch (e, stackTrace) {
        _log.severe('Could not load the period summary', e, stackTrace);
        result = const PeriodSummaryFailed();
      }
      // Events run concurrently, so an earlier period can finish last. Only
      // the one asked for last may be shown.
      if (event.range == _requested) emit(result);
    });
  }
}
