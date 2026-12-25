import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/domain/entity/prepared_food_entity.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

part 'prepared_food_event.dart';
part 'prepared_food_state.dart';

/// The list of prepared food (#745).
class PreparedFoodBloc extends Bloc<PreparedFoodEvent, PreparedFoodState> {
  final _log = Logger('PreparedFoodBloc');
  final PreparedFoodRepository _preparedFoodRepository;

  PreparedFoodBloc(this._preparedFoodRepository)
    : super(const PreparedFoodInitial()) {
    on<LoadPreparedFoodEvent>((event, emit) async {
      try {
        // Locked, so an entry being logged or rolled back is seen either
        // with its portion or not at all.
        final foods = await withTrackedDayLockOnProfile(() async {
          await _preparedFoodRepository.deleteLongUsedUp();
          return _preparedFoodRepository.getPreparedFood();
        });
        if (foods != null) emit(PreparedFoodLoaded(foods));
      } catch (e, st) {
        _log.severe('Could not load prepared food', e, st);
        emit(const PreparedFoodFailed());
      }
    });
  }
}
