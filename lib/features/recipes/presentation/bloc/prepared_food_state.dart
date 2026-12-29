part of 'prepared_food_bloc.dart';

abstract class PreparedFoodState extends Equatable {
  const PreparedFoodState();

  @override
  List<Object?> get props => [];
}

class PreparedFoodInitial extends PreparedFoodState {
  const PreparedFoodInitial();
}

class PreparedFoodLoaded extends PreparedFoodState {
  final List<PreparedFoodEntity> foods;

  const PreparedFoodLoaded(this.foods);

  @override
  List<Object?> get props => [foods];
}

class PreparedFoodFailed extends PreparedFoodState {
  const PreparedFoodFailed();
}
