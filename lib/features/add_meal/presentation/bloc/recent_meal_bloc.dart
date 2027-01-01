import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/mix_in_shared_recent_foods_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_search_match.dart';

part 'recent_meal_event.dart';

part 'recent_meal_state.dart';

class RecentMealBloc extends Bloc<RecentMealEvent, RecentMealState> {
  final log = Logger('RecentMealBloc');

  final Future<List<MealEntity>> Function() _loadRecentMeals;
  final GetConfigUsecase _getConfigUsecase;
  final MixInSharedRecentFoodsUsecase? _mixInSharedFoods;
  final Future<bool Function(MealEntity meal)> Function()? _removedFromRecent;

  /// The recent history and unit preference from the last read of storage.
  /// Loading recents copies and sorts the whole intake box, so keystrokes
  /// filter this snapshot in memory instead of re-reading it per character.
  /// Kept as a future so a keystroke that arrives while a load is still
  /// running waits for that load rather than starting a second one.
  Future<_RecentSnapshot>? _snapshot;

  /// Counts the loads and searches, so that one overtaken by a later one, such
  /// as the reload on the way back from an edit, does not show its older list.
  int _generation = 0;

  /// The add-meal Recently list: the foods this profile logged, less those
  /// it removed from the list (#1198).
  RecentMealBloc(
    GetIntakeUsecase getIntakeUsecase,
    GetConfigUsecase getConfigUsecase, {
    MixInSharedRecentFoodsUsecase? mixInSharedFoods,
  }) : this.fromSource(
         () async => [
           for (final intake in await getIntakeUsecase.getRecentIntake())
             intake.meal,
         ],
         getConfigUsecase,
         mixInSharedFoods: mixInSharedFoods,
         removedFromRecent: getIntakeUsecase.getRemovedFromRecent,
       );

  /// A recent list read from [loadRecentMeals] instead of the intake log,
  /// such as the recipe ingredient picker's (#516). It is called once per
  /// load, with the newest food first. [mixInSharedFoods] adds the foods other
  /// profiles share (#1250); [removedFromRecent] says which of those to
  /// leave out, as foods this profile removed from its own list.
  RecentMealBloc.fromSource(
    Future<List<MealEntity>> Function() loadRecentMeals,
    this._getConfigUsecase, {
    MixInSharedRecentFoodsUsecase? mixInSharedFoods,
    Future<bool Function(MealEntity meal)> Function()? removedFromRecent,
  }) : _loadRecentMeals = loadRecentMeals,
       _mixInSharedFoods = mixInSharedFoods,
       _removedFromRecent = removedFromRecent,
       super(RecentMealInitial()) {
    on<LoadRecentMealEvent>((event, emit) async {
      _snapshot = null;
      await _emitFiltered(event.searchString, emit);
    });
    // Newest keystroke wins: an older one still waiting on the first load
    // must not overwrite the newer filter when that load completes.
    on<RecentMealSearchChangedEvent>(
      (event, emit) => _emitFiltered(event.searchString, emit),
      transformer: restartable(),
    );
  }

  Future<void> _emitFiltered(
    String searchString,
    Emitter<RecentMealState> emit,
  ) async {
    final run = ++_generation;
    // Only blank to the spinner when storage actually has to be read; an
    // in-memory filter is instant and would just flicker.
    if (_snapshot == null) emit(RecentMealLoadingState());
    try {
      final snapshot = await (_snapshot ??= _loadSnapshot());
      if (emit.isDone || run != _generation) return;
      final matches = searchString.trim().isEmpty
          ? snapshot.meals
          : mealsMatchingSearch(snapshot.meals, searchString);
      emit(
        RecentMealLoadedState(
          recentMeals: matches,
          usesImperialUnits: snapshot.usesImperialUnits,
          historyIsEmpty: snapshot.meals.isEmpty,
          sharedMeals: snapshot.sharedMeals,
        ),
      );
    } catch (error) {
      if (emit.isDone || run != _generation) return;
      log.severe(error);
      // Forget the failed read so Retry (or the next keystroke) tries again.
      _snapshot = null;
      if (!emit.isDone) emit(RecentMealFailedState());
    }
  }

  Future<_RecentSnapshot> _loadSnapshot() async {
    final config = await _getConfigUsecase.getConfig();
    final ownFoods = await _loadRecentMeals();
    final mixed = await _mixInSharedFoods?.call(ownFoods) ?? ownFoods;
    if (mixed.length == ownFoods.length) {
      return _RecentSnapshot(mixed, config.usesImperialFoodUnits, const {});
    }
    // By identity: a shared food is never one of the profile's own objects,
    // even where it equals one.
    final own = Set<MealEntity>.identity()..addAll(ownFoods);
    final removed = await _removedFromRecent?.call();
    final recentMeals = [
      for (final meal in mixed)
        if (own.contains(meal) || removed == null || !removed(meal)) meal,
    ];
    return _RecentSnapshot(
      recentMeals,
      config.usesImperialFoodUnits,
      Set<MealEntity>.identity()
        ..addAll(recentMeals.where((meal) => !own.contains(meal))),
    );
  }
}

class _RecentSnapshot {
  final List<MealEntity> meals;
  final bool usesImperialUnits;
  final Set<MealEntity> sharedMeals;

  const _RecentSnapshot(this.meals, this.usesImperialUnits, this.sharedMeals);
}
