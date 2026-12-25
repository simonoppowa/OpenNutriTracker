part of 'prepared_food_bloc.dart';

abstract class PreparedFoodEvent extends Equatable {
  const PreparedFoodEvent();

  @override
  List<Object?> get props => [];
}

class LoadPreparedFoodEvent extends PreparedFoodEvent {
  const LoadPreparedFoodEvent();
}
