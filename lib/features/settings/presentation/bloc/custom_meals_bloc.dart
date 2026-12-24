import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

part 'custom_meals_event.dart';
part 'custom_meals_state.dart';

class CustomMealsBloc extends Bloc<CustomMealsEvent, CustomMealsState> {
  final log = Logger('CustomMealsBloc');

  final CustomMealDataSource _customMealDataSource;
  final GetIntakeUsecase _getIntakeUsecase;
  final DeleteIntakeUsecase _deleteIntakeUsecase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final MergeCustomMealsUseCase _mergeCustomMealsUseCase;
  final FavouriteMealRepository _favouriteMealRepository; // #1307

  bool _bulkDeleting = false;

  CustomMealsBloc(
    this._customMealDataSource,
    this._getIntakeUsecase,
    this._deleteIntakeUsecase,
    this._addTrackedDayUsecase,
    this._mergeCustomMealsUseCase,
    this._favouriteMealRepository,
  ) : super(CustomMealsInitial()) {
    on<LoadCustomMealsEvent>((event, emit) async {
      // The bulk delete shows the list itself once it is done.
      if (_bulkDeleting) return;
      emit(CustomMealsLoadingState());
      try {
        final meals = _customMealDataSource
            .getAllCustomMeals()
            .map(MealEntity.fromMealDBO)
            .toList();
        emit(CustomMealsLoadedState(meals: meals));
      } catch (error) {
        log.severe(error);
        emit(CustomMealsFailedState());
      }
    });

    on<DeleteCustomMealEvent>((event, emit) async {
      emit(CustomMealsLoadingState());
      try {
        final deleted = await withTrackedDayLockOnProfile(() async {
          // A starred meal stays on Favourites as its snapshot; bring that
          // up to the version being deleted first.
          await _favouriteMealRepository.keepLatestCustomMealSnapshot(
            event.mealKey,
          );
          await _customMealDataSource.deleteCustomMeal(event.mealKey);

          final allCustom = await _getIntakeUsecase.getCustomMealIntakes();
          final toDelete = allCustom
              .where(
                (intake) =>
                    (intake.meal.code ?? intake.meal.name) == event.mealKey,
              )
              .toList();
          for (final intake in toDelete) {
            await _deleteIntakeUsecase.deleteIntake(intake);
            await _addTrackedDayUsecase.removeDayCaloriesTracked(
              intake.dateTime,
              intake.totalKcal,
            );
            await _addTrackedDayUsecase.removeDayMacrosTracked(
              intake.dateTime,
              carbsTracked: intake.totalCarbsGram,
              fatTracked: intake.totalFatsGram,
              proteinTracked: intake.totalProteinsGram,
            );
          }
          return true;
        });
        if (deleted != true) return;
        add(LoadCustomMealsEvent());
      } catch (error) {
        log.severe(error);
        emit(CustomMealsFailedState());
      }
    });

    on<RemoveCustomMealsFromLibraryEvent>((event, emit) async {
      _bulkDeleting = true;
      emit(CustomMealsLoadingState());
      int selectedIn(Iterable<MealDBO> meals) => meals
          .where((m) => event.mealKeys.contains(m.code ?? m.name ?? ''))
          .length;
      try {
        final selectedCount = selectedIn(
          _customMealDataSource.getAllCustomMeals(),
        );
        // The library and the favourites rewritten below belong to every
        // profile, so a profile switch in between changes nothing here.
        await withTrackedDayLock(() async {
          for (final mealKey in event.mealKeys) {
            // One meal that cannot be deleted must not keep the others.
            try {
              // A starred meal stays on Favourites as its snapshot; bring
              // that up to the version being deleted first.
              await _favouriteMealRepository.keepLatestCustomMealSnapshot(
                mealKey,
              );
              await _customMealDataSource.deleteCustomMeal(mealKey);
            } catch (error, stackTrace) {
              log.severe('Could not delete a custom meal', error, stackTrace);
            }
          }
        });
        final library = _customMealDataSource.getAllCustomMeals();
        final meals = library.map(MealEntity.fromMealDBO).toList();
        final leftCount = selectedIn(library);
        emit(
          leftCount == 0
              ? CustomMealsLoadedState(meals: meals)
              : CustomMealsPartlyDeletedState(
                  meals: meals,
                  deletedCount: selectedCount - leftCount,
                  selectedCount: selectedCount,
                ),
        );
      } catch (error) {
        log.severe(error);
        emit(CustomMealsFailedState());
      } finally {
        _bulkDeleting = false;
      }
    });

    on<MergeCustomMealsEvent>((event, emit) async {
      emit(CustomMealsLoadingState());
      try {
        final result = await withTrackedDayLockOnProfile(
          () => _mergeCustomMealsUseCase
              .merge(loserKey: event.loserKey, winnerKey: event.winnerKey)
              .then((result) => result),
        );
        if (result == null) return;
        final meals = _customMealDataSource
            .getAllCustomMeals()
            .map(MealEntity.fromMealDBO)
            .toList();
        emit(
          CustomMealsMergedState(
            meals: meals,
            rewrittenIntakeCount: result.rewrittenIntakeCount,
            winnerDisplayName: result.winnerDisplayName,
          ),
        );
      } catch (error) {
        log.severe(error);
        emit(CustomMealsFailedState());
      }
    });
  }
}
