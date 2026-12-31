import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/toggle_favourite_meal_usecase.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/portion_unit.dart';
import 'package:opennutritracker/features/meal_detail/util/hydrate_off_meal.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

part 'meal_detail_event.dart';

part 'meal_detail_state.dart';

/// A [MealDetailBloc.copyIntakes] that failed and left some of its copies
/// behind.
class CopyNotUndoneException implements Exception {
  final Object cause;

  CopyNotUndoneException(this.cause);

  @override
  String toString() => 'CopyNotUndoneException: $cause';
}

class MealDetailBloc extends Bloc<MealDetailEvent, MealDetailState> {
  final log = Logger('MealDetailBloc');
  final AddIntakeUsecase _addIntakeUseCase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;
  final GetTrackedDayUsecase _getTrackedDayUsecase;
  final ProductsRepository _productsRepository;
  final RemoteSearchCacheDataSource _remoteSearchCacheDataSource;

  /// Stores the entries of [copyIntakes]. Left out where a test copies none.
  final AddIntakesUsecase? _addIntakesUsecase;

  /// Takes the background refresh's fresh record onto a favourite of the
  /// food (#1307). Left out where a test does not log a starred food.
  final ToggleFavouriteMealUsecase? _favourites;

  /// Takes a stored intake back out when the tracked-day update after it
  /// fails (#1461). Left out where a test never fails that update.
  final DeleteIntakeUsecase? _deleteIntakeUsecase;

  /// Finds the last time a food was logged, for the screen to open on that
  /// amount (#1265). Left out where a test does not need it; the screen
  /// then opens on its usual default.
  final GetIntakeUsecase? _getIntakeUsecase;

  MealDetailBloc(
    this._addIntakeUseCase,
    this._addTrackedDayUsecase,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase,
    this._getTrackedDayUsecase,
    this._productsRepository,
    this._remoteSearchCacheDataSource, {
    AddIntakesUsecase? addIntakes,
    ToggleFavouriteMealUsecase? favourites,
    DeleteIntakeUsecase? deleteIntake,
    GetIntakeUsecase? getIntake,
  }) : _favourites = favourites,
       _addIntakesUsecase = addIntakes,
       _deleteIntakeUsecase = deleteIntake,
       _getIntakeUsecase = getIntake,
       super(
          MealDetailInitial(
            totalQuantityConverted: '100',
            selectedUnit: UnitDropdownItem.gml.toString(),
          ),
        ) {
    on<UpdateKcalEvent>((event, emit) async {
      try {
        final selectedTotalQuantity =
            event.totalQuantity ?? state.totalQuantityConverted;
        final selectedUnit = event.selectedUnit ?? state.selectedUnit;

        if (selectedUnit.isEmpty || selectedTotalQuantity.isEmpty) {
          // A unit picked while the amount is blank is the one the amount
          // typed next is in, so keep it.
          if (event.selectedUnit != null) {
            emit(state.copyWith(selectedUnit: event.selectedUnit));
          }
          return;
        }

        final energyPerUnit = (event.meal.nutriments.energyPerUnit ?? 0);
        final carbsPerUnit = (event.meal.nutriments.carbohydratesPerUnit ?? 0);
        final fatPerUnit = (event.meal.nutriments.fatPerUnit ?? 0);
        final proteinPerUnit = (event.meal.nutriments.proteinsPerUnit ?? 0);

        final quantity = double.parse(
          selectedTotalQuantity.replaceAll(',', '.'),
        );

        // Shared with the bulk-add screen so the two paths cannot drift.
        final convertedQuantity = convertQuantityToBaseUnit(
          quantity,
          selectedUnit,
          event.meal,
        );

        emit(
          state.copyWith(
            totalQuantityConverted: convertedQuantity.toString(),
            totalKcal: convertedQuantity * energyPerUnit,
            totalCarbs: convertedQuantity * carbsPerUnit,
            totalFat: convertedQuantity * fatPerUnit,
            totalProtein: convertedQuantity * proteinPerUnit,
            selectedUnit: selectedUnit,
          ),
        );
      } catch (e) {
        log.severe('Error calculating kcal: $e');
        Sentry.captureException(e);
      }
    });

    on<LoadDailyTotalsEvent>((event, emit) async {
      try {
        final tracked = await _getTrackedDayUsecase.getTrackedDay(event.day);
        if (tracked != null) {
          emit(
            state.copyWith(
              dayKcalConsumed: tracked.caloriesTracked,
              dayKcalGoal: tracked.calorieGoal,
            ),
          );
        } else {
          // A day with no row has no activity: logging one creates the row.
          final goal = await _getKcalGoalUsecase.getKcalGoal(
            totalKcalActivitiesParam: 0,
            day: event.day,
          );
          emit(
            state.copyWith(
              dayKcalConsumed: 0,
              dayKcalGoal: goal,
            ),
          );
        }
      } catch (e) {
        log.severe('Error loading daily totals: $e');
        Sentry.captureException(e);
      }
    });

    on<HydrateMealEvent>((event, emit) async {
      final meal = event.meal;
      final code = meal.code;
      if (meal.source != MealSourceEntity.off ||
          meal.detailed ||
          code == null ||
          code.isEmpty) {
        return;
      }

      emit(state.copyWith(isHydrating: true));
      try {
        // A full cache entry (from an earlier scan/hydration) lets us skip the
        // network entirely and works offline; otherwise fetch and cache it.
        // Shared with the + on a search result, which has to pick its default
        // amount from the same record.
        final full = await fetchDetailedOffMeal(
          meal,
          _remoteSearchCacheDataSource,
          _productsRepository,
        );
        emit(state.copyWith(hydratedMeal: full, isHydrating: false));
      } catch (e, st) {
        // Soft failure: keep the thin result so the user can still log
        // macros-only. The Add button is never blocked on hydration.
        log.warning('OFF hydration failed for $code', e, st);
        emit(state.copyWith(isHydrating: false));
      }
    });

    on<RefreshMealEvent>((event, emit) async {
      final meal = event.meal;
      if (state.isRefreshing || !meal.hasOffBarcode) return;

      emit(state.copyWith(isRefreshing: true));
      MealRefreshResult result;
      try {
        // Named the way a scan names it, not with the old name standing in:
        // the name may be what was corrected.
        result = MealRefreshed(await _fetchAndStoreFreshOffMeal(meal));
      } catch (e, st) {
        log.warning('OFF refresh failed for ${meal.code}', e, st);
        result = e is ProductNotFoundException
            ? MealRefreshNotFound()
            : MealRefreshFailed();
      }
      // Leaving the page does not stop the fetch: the cache has the fresh
      // record for the next time either way.
      emit(state.copyWith(isRefreshing: false, refreshResult: result));
    });
  }

  /// The last time [meal] was logged in the active profile, or null when it
  /// never was or the lookup fails. Only reads: nothing logged changes.
  Future<IntakeEntity?> lastIntakeOf(MealEntity meal) async {
    try {
      return await _getIntakeUsecase?.getLastIntakeOfMeal(meal);
    } catch (e, st) {
      // The usual default is a fine place to start; not worth an error.
      log.warning('Could not look up the last intake of a food', e, st);
      return null;
    }
  }

  /// Whether a logged OFF food is requested once more for the cache. Off for
  /// a food from the "look up later" list, which paces its own requests.
  bool readsAgainAfterLog = true;

  /// Returns a future so callers writing more than one intake can await
  /// each in turn. The tracked-day totals are accumulated with a
  /// read-modify-write (`TrackedDayDataSource.addDayCaloriesTracked`), so
  /// overlapping calls interleave their reads and silently lose updates —
  /// a batch logged concurrently under-counts the day.
  ///
  /// Completes with false when a profile switch overtook the write and
  /// nothing was stored, so the caller does not report the food as added.
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) async {
    final quantity = double.parse(amountText.replaceAll(',', '.'));

    return storeIntake(
      IntakeEntity(
        id: IdGenerator.getUniqueID(),
        unit: storedUnit(unit),
        amount: quantity,
        type: type,
        meal: meal,
        dateTime: day,
      ),
    );
  }

  /// The write behind [addIntake], for a caller that keeps the intake's id to
  /// take it back later (#745). The amount is already in the meal's base unit.
  Future<bool> storeIntake(IntakeEntity intakeEntity) async {
    final day = intakeEntity.dateTime;
    // Write the intake immediately so the Home/Diary refresh that
    // follows on the caller side picks it up. The cache refresh happens
    // in the background — the user shouldn't wait for an OFF round-trip
    // (up to 60 s timeout) before seeing their item logged. Stale meal
    // data in the intake is fine; nutrition values rarely change, and
    // the cache update means the next search shows the freshest data.
    // The entry and its row together, so no reconciliation counts the
    // entry before the row has it (#1317).
    //
    // All or nothing (#1461): a failure after the intake is stored takes it
    // back out and puts the day's totals back to what they were, so the
    // caller's retry starts from where the first attempt did instead of
    // logging the food a second time.
    final written = await withTrackedDayLockOnProfile(() async {
      await _addIntakeUseCase.addIntake(intakeEntity);
      TrackedDayEntity? before;
      try {
        await _updateTrackedDay(
          intakeEntity,
          day,
          onBefore: (totals) => before = totals,
        );
      } catch (e, st) {
        await _rollBackIntake(intakeEntity, day, before, e, st);
        rethrow;
      }
      return true;
    });
    unawaited(_refreshCacheForSelectedMeal(intakeEntity.meal));
    return written ?? false;
  }

  /// Copies [intakes] into the [target] meal (#842), each on the day it is
  /// logged on, so a meal's entries reach another meal of that same day.
  /// Returns how many were copied.
  ///
  /// Each copy is logged through [addIntake], the path "Copy to today"
  /// takes: a new id, the source's unit, amount and food, and the day's
  /// totals raised with it. The source entries are left as they are.
  ///
  /// All copies run under one tracked-day lock, so a profile switch either
  /// waits for every one of them or, when it got there first, the copy is
  /// abandoned and returns 0: the entries of one profile never land in
  /// another. [startedOn] is the profile the user started the copy on.
  ///
  /// A failed write stops the copy. The entries copied before it stay,
  /// each whole with its totals, and [CopyIntakesToMealException] says how
  /// many there were.
  Future<int> copyIntakesToMeal(
    BuildContext context,
    List<IntakeEntity> intakes,
    IntakeTypeEntity target, {
    ProfileStamp? startedOn,
  }) async {
    var copied = 0;
    try {
      await withTrackedDayLockOnProfile(() async {
        for (final intake in intakes) {
          await addIntake(
            context,
            intake.unit,
            intake.amount.toString(),
            target,
            intake.meal,
            intake.dateTime,
          );
          copied++;
        }
      }, startedOn: startedOn);
    } catch (e, st) {
      throw CopyIntakesToMealException(copied, e, st);
    }
    return copied;
  }

  /// Best-effort cache refresh after the user logs a meal. For OFF items
  /// with a barcode, attempts a fresh lookup and overwrites the cache
  /// entry with the result. For everything else (FDC, custom, no
  /// barcode, or [readsAgainAfterLog] off), just touches the cache timestamp so
  /// the entry doesn't age out of the 90-day TTL window.
  Future<void> _refreshCacheForSelectedMeal(MealEntity meal) async {
    final code = meal.code;
    if (code == null || code.isEmpty) return;

    if (!readsAgainAfterLog || meal.source != MealSourceEntity.off) {
      await _remoteSearchCacheDataSource.touch(code);
      return;
    }
    try {
      // The logged name stands in where OFF has none in the app's
      // language, so the cache and a favourite keep it (#1475).
      await _fetchAndStoreFreshOffMeal(meal, preferOldName: true);
    } catch (e, st) {
      log.warning(
        'Background OFF refresh failed for $code; touching cache instead',
        e,
        st,
      );
      await _remoteSearchCacheDataSource.touch(code);
    }
  }

  /// Looks [meal] up at Open Food Facts again and puts the fresh record in
  /// place of the cached one and of a favourite's snapshot. Entries already
  /// logged keep the figures they were logged with.
  ///
  /// Throws, with the cached copy as it was, when the lookup fails, or when
  /// the fresh record lacks a figure a food needs to be logged and [meal] has
  /// them all: a record emptied there must not cost the user a food they can
  /// log. Throws too when the cache write fails. A favourite that cannot be
  /// updated is only logged.
  /// With [preferOldName], [meal]'s name stands in for one OFF lacks in the
  /// app's language; a product without any name always keeps it.
  Future<MealEntity> _fetchAndStoreFreshOffMeal(
    MealEntity meal, {
    bool preferOldName = false,
  }) async {
    final code = meal.code!;
    var fresh = await _productsRepository.getOFFProductByBarcode(
      code,
      knownName: preferOldName ? meal.name : null,
    );
    if (_hasRequiredFigures(meal) && !_hasRequiredFigures(fresh)) {
      throw StateError('The fresh record of $code lacks required figures');
    }
    if ((fresh.name ?? '').isEmpty) fresh = fresh.withName(meal.name);
    await _remoteSearchCacheDataSource.cache(MealDBO.fromMealEntity(fresh));
    // A favourite on the food would otherwise keep logging and exporting
    // the figures it was starred with, when the app has just fetched newer
    // ones — as the scanner's live lookup does.
    try {
      await _favourites?.refreshDetailedSnapshot(fresh);
    } catch (e, st) {
      log.warning('Could not refresh a favourite on $code', e, st);
    }
    return fresh;
  }

  /// Whether [meal] has the figures the page requires to log it.
  static bool _hasRequiredFigures(MealEntity meal) {
    final n = meal.nutriments;
    return n.energyKcal100 != null &&
        n.carbohydrates100 != null &&
        n.fat100 != null &&
        n.proteins100 != null;
  }

  /// Undoes a half-written [addIntake]: the day's totals back to [before],
  /// then the intake itself. Inside the same lock as the write, so nothing
  /// else saw the half-written state.
  ///
  /// The totals are written back whole rather than subtracted step by step.
  /// The data source changes the cached day record before it saves, so a
  /// save that throws can leave the increment in memory, where the next
  /// save (a subtraction included) would persist it. Writing back the values
  /// read before the update does not depend on how far the update got.
  ///
  /// Best effort. A rollback that fails too is logged and left; the caller
  /// still gets the original error, which is the one that explains what
  /// happened.
  Future<void> _rollBackIntake(
    IntakeEntity intakeEntity,
    DateTime day,
    TrackedDayEntity? before,
    Object error,
    StackTrace stackTrace,
  ) async {
    log.warning(
      'Tracked-day update failed; rolling back the intake',
      error,
      stackTrace,
    );
    try {
      if (before != null) {
        await _addTrackedDayUsecase.restoreDayTracked(day, before);
      }
      await _deleteIntakeUsecase?.deleteIntake(intakeEntity);
    } catch (e, st) {
      log.severe('Rolling back a failed intake save failed', e, st);
    }
  }

  /// Copies [intakes] into the [type] meal of [day] as one step: all of
  /// them with their totals, or none.
  ///
  /// The entries are stored in one write, so a write that fails leaves
  /// nothing to undo. When the totals fail after it, the entries are deleted
  /// and the totals put back. [CopyNotUndoneException] says that some of the
  /// entries could not be deleted; after any other error none is left, and
  /// the copy can be tried again.
  ///
  /// Completes with false when the profile [startedOn] is no longer the
  /// active one, and nothing was stored.
  Future<bool> copyIntakes(
    List<IntakeEntity> intakes,
    IntakeTypeEntity type,
    DateTime day, {
    required ProfileStamp startedOn,
  }) async {
    final copies = [
      for (final intake in intakes)
        IntakeEntity(
          id: IdGenerator.getUniqueID(),
          unit: intake.unit,
          amount: intake.amount,
          type: type,
          meal: intake.meal,
          dateTime: day,
        ),
    ];
    final written = await withTrackedDayLockOnProfile(() async {
      await _addIntakesUsecase!.addIntakes(copies);
      TrackedDayEntity? before;
      try {
        for (final copy in copies) {
          await _updateTrackedDay(
            copy,
            day,
            onBefore: (totals) => before ??= totals,
          );
        }
      } catch (e, st) {
        if (await _undoCopies(copies, day, before)) rethrow;
        Error.throwWithStackTrace(CopyNotUndoneException(e), st);
      }
      return true;
    }, startedOn: startedOn);
    if (written == null) return false;
    for (final copy in copies) {
      unawaited(_refreshCacheForSelectedMeal(copy.meal));
    }
    return true;
  }

  /// Takes [copies] back out of [day], whose totals were [before]. Returns
  /// whether all of them are gone. One that could not be deleted stays
  /// counted, so the totals still match what the day lists.
  Future<bool> _undoCopies(
    List<IntakeEntity> copies,
    DateTime day,
    TrackedDayEntity? before,
  ) async {
    final left = <IntakeEntity>[];
    for (final copy in copies) {
      try {
        await _deleteIntakeUsecase!.deleteIntake(copy);
      } catch (e, st) {
        log.severe('Taking back a copied intake failed', e, st);
        left.add(copy);
      }
    }
    if (before != null) {
      double plus(double? total, double Function(IntakeEntity) of) =>
          left.fold(total ?? 0, (sum, copy) => sum + of(copy));
      try {
        await _addTrackedDayUsecase.reconcileDayTracked(
          day,
          plus(before.caloriesTracked, (copy) => copy.totalKcal),
          plus(before.carbsTracked, (copy) => copy.totalCarbsGram),
          plus(before.fatTracked, (copy) => copy.totalFatsGram),
          plus(before.proteinTracked, (copy) => copy.totalProteinsGram),
        );
      } catch (e, st) {
        log.severe('Putting back the totals after a failed copy failed', e, st);
      }
    }
    return left.isEmpty;
  }

  /// Adds [intakeEntity] to the day's totals, handing [onBefore] the totals
  /// as they stood before anything was added. Creating the day's row comes
  /// first and is not undone: an empty row is what the day would have had
  /// anyway.
  Future<void> _updateTrackedDay(
    IntakeEntity intakeEntity,
    DateTime day, {
    required void Function(TrackedDayEntity totals) onBefore,
  }) async {
    final hasTrackedDay = await _addTrackedDayUsecase.hasTrackedDay(day);
    if (!hasTrackedDay) {
      // A day with no row has no activity: logging one creates the row.
      final totalKcalGoal = await _getKcalGoalUsecase.getKcalGoal(
        totalKcalActivitiesParam: 0,
        day: day,
      );
      final totalCarbsGoal = await _getMacroGoalUsecase.getCarbsGoal(
        totalKcalGoal,
      );
      final totalFatGoal = await _getMacroGoalUsecase.getFatsGoal(
        totalKcalGoal,
      );
      final totalProteinGoal = await _getMacroGoalUsecase.getProteinsGoal(
        totalKcalGoal,
      );

      await _addTrackedDayUsecase.addNewTrackedDayIfAbsent(
        day,
        totalKcalGoal,
        totalCarbsGoal,
        totalFatGoal,
        totalProteinGoal,
      );
    }

    final totals = await _getTrackedDayUsecase.getTrackedDay(day);
    if (totals != null) onBefore(totals);

    await _addTrackedDayUsecase.addDayCaloriesTracked(
      day,
      intakeEntity.totalKcal,
    );
    await _addTrackedDayUsecase.addDayMacrosTracked(
      day,
      carbsTracked: intakeEntity.totalCarbsGram,
      fatTracked: intakeEntity.totalFatsGram,
      proteinTracked: intakeEntity.totalProteinsGram,
    );
  }
}

/// A "Copy to other meal" that stopped partway; see
/// [MealDetailBloc.copyIntakesToMeal].
class CopyIntakesToMealException implements Exception {
  /// How many entries were copied before the failure.
  final int copied;
  final Object cause;
  final StackTrace stackTrace;

  CopyIntakesToMealException(this.copied, this.cause, this.stackTrace);

  @override
  String toString() =>
      'CopyIntakesToMealException: $copied copied before $cause';
}

enum UnitDropdownItem {
  g,
  ml,
  gml,
  oz,
  flOz,
  serving;

  UnitDropdownItem fromString(String value) {
    switch (value) {
      case 'g':
        return UnitDropdownItem.g;
      case 'ml':
        return UnitDropdownItem.ml;
      case 'g/ml':
        return UnitDropdownItem.gml;
      case 'oz':
        return UnitDropdownItem.oz;
      case 'fl oz' || 'fl.oz':
        return UnitDropdownItem.flOz;
      case 'serving':
        return UnitDropdownItem.serving;
      default:
        return UnitDropdownItem.gml;
    }
  }

  @override
  String toString() {
    switch (this) {
      case UnitDropdownItem.g:
        return 'g';
      case UnitDropdownItem.ml:
        return 'ml';
      case UnitDropdownItem.gml:
        return 'g/ml';
      case UnitDropdownItem.oz:
        return 'oz';
      case UnitDropdownItem.flOz:
        return 'fl.oz';
      case UnitDropdownItem.serving:
        return 'serving';
    }
  }
}
