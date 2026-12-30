import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';

/// Nothing is prepared, and nothing loads.
class FakePreparedFoodBloc extends Cubit<PreparedFoodState>
    implements PreparedFoodBloc {
  FakePreparedFoodBloc() : super(const PreparedFoodLoaded([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
