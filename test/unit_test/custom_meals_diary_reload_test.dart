import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';

// #1689: deleting or merging a custom meal changes diary entries and the
// totals of their days, so the Diary and the streak have to reload.

class _FakeCustomMeals extends Fake implements CustomMealDataSource {
  bool throws = false;

  @override
  List<MealDBO> getAllCustomMeals() => [];

  @override
  Future<void> deleteCustomMeal(String key) async {
    if (throws) throw Exception('boom');
  }
}

class _FakeFavourites extends Fake implements FavouriteMealRepository {
  @override
  Future<void> keepLatestCustomMealSnapshot(String key) async {}
}

class _FakeGetIntake extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getCustomMealIntakes() async => [];
}

class _FakeDeleteIntake extends Fake implements DeleteIntakeUsecase {}

class _FakeAddTrackedDay extends Fake implements AddTrackedDayUsecase {}

/// The only profile there is.
class _FakeOtherProfiles extends Fake implements OtherProfileDiariesUsecase {
  @override
  Future<void> forEachLoggingCustomMeal(
    String mealKey,
    Future<void> Function(
      IntakeRepository intakeRepository,
      AddTrackedDayUsecase addTrackedDayUsecase,
    )
    action, {
    required Future<void> Function() onActive,
  }) => onActive();
}

class _FakeMerge extends Fake implements MergeCustomMealsUseCase {
  bool throws = false;

  @override
  Future<MergeCustomMealsResult> merge({
    required String loserKey,
    required String winnerKey,
  }) async {
    if (throws) throw Exception('boom');
    return const MergeCustomMealsResult(
      rewrittenIntakeCount: 1,
      winnerDisplayName: 'Soup',
    );
  }
}

void main() {
  late _FakeCustomMeals meals;
  late _FakeMerge merge;
  late CustomMealsBloc bloc;
  late int reloads;

  setUp(() {
    meals = _FakeCustomMeals();
    merge = _FakeMerge();
    reloads = 0;
    bloc = CustomMealsBloc(
      meals,
      _FakeGetIntake(),
      _FakeDeleteIntake(),
      _FakeAddTrackedDay(),
      merge,
      _FakeFavourites(),
      _FakeOtherProfiles(),
      onDiaryEntriesChanged: () => reloads++,
    );
  });

  tearDown(() => bloc.close());

  test('a delete reloads once it is done, loading the list does not', () async {
    bloc.add(LoadCustomMealsEvent());
    await bloc.stream.firstWhere((s) => s is CustomMealsLoadedState);
    expect(reloads, 0);

    bloc.add(DeleteCustomMealEvent('soup'));
    await bloc.stream.firstWhere((s) => s is CustomMealsLoadedState);
    expect(reloads, 1);
  });

  test('a merge reloads once it is done', () async {
    bloc.add(MergeCustomMealsEvent(loserKey: 'a', winnerKey: 'b'));
    await bloc.stream.firstWhere((s) => s is CustomMealsMergedState);
    expect(reloads, 1);
  });

  test('a delete or merge that fails is still reported as failed', () async {
    meals.throws = true;
    merge.throws = true;
    bloc.add(DeleteCustomMealEvent('soup'));
    await bloc.stream.firstWhere((s) => s is CustomMealsChangeFailedState);
    bloc.add(MergeCustomMealsEvent(loserKey: 'a', winnerKey: 'b'));
    await bloc.stream.firstWhere((s) => s is CustomMealsChangeFailedState);
    expect(reloads, 0);
  });
}
