import 'dart:async';

import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_or_null.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/shared_meal_import_dialogs.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// How an import ended. `failed` leaves something to try again; after
/// `profileChanged` the switch is about to replace the screen.
enum _ImportOutcome { stored, profileChanged, failed }

class SharedMealImporter {
  static final _log = Logger('SharedMealImporter');

  final BuildContext context;
  final IntakeTypeEntity _intakeTypeEntity;
  final AddMealType _addMealType;
  final DateTime _day;
  final MealDetailBloc _mealDetailBloc = locator<MealDetailBloc>();
  final SearchProductByBarcodeUseCase _searchProductByBarcodeUseCase =
      locator<SearchProductByBarcodeUseCase>();

  SharedMealImporter(
    this.context,
    this._intakeTypeEntity,
    this._addMealType,
    this._day,
  );

  Future<bool> importCode(String raw) async {
    try {
      final payload = SharedMealPayload.fromJsonString(raw);
      return await importPayload(payload);
    } on SharedMealParseException {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).importMealErrorLabel)),
        );
      }
      return false;
    }
  }

  bool _busy = false;

  /// Runs [action] behind a progress dialog. A [cancellable] dialog can be
  /// dismissed with Back, a tap outside or its Cancel button; that returns
  /// null at once and the action's eventual result is ignored. Writes are
  /// never cancellable, so a half-imported meal cannot be abandoned.
  Future<T?> _withProgress<T>(
    Future<T> Function() action, {
    bool cancellable = false,
  }) async {
    final navigator = Navigator.of(context);
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: cancellable,
      builder: (dialogContext) => PopScope(
        canPop: cancellable,
        child: AlertDialog(
          content: const SizedBox(
            height: 64,
            child: Center(child: CircularProgressIndicator()),
          ),
          actions: [
            if (cancellable)
              Semantics(
                identifier: 'import-meal-prepare-cancel',
                child: TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(S.of(dialogContext).dialogCancelLabel),
                ),
              ),
          ],
        ),
      ),
    );
    final result = Completer<T?>();
    unawaited(navigator.push(route).then((_) {
      if (!result.isCompleted) result.complete(null);
    }));
    action().then((value) {
      if (!result.isCompleted) result.complete(value);
    }, onError: (Object e, StackTrace st) {
      if (!result.isCompleted) result.completeError(e, st);
    });
    try {
      return await result.future;
    } finally {
      if (route.isActive) navigator.removeRoute(route);
    }
  }

  Future<bool> importPayload(SharedMealPayload payload) async {
    if (_busy || !context.mounted) return false;
    _busy = true;
    try {
      final prepared = await _withProgress(
        () async => (
          await _prepareItems(payload),
          (await locator<GetConfigUsecase>().getConfigOrNull())
                  ?.usesImperialFoodUnits ??
              false,
        ),
        cancellable: true,
      );
      if (prepared == null || !context.mounted) return false;
      var (items, usesImperialUnits) = prepared;
      String? notice;
      // Again after a failure, with only the items that were not stored, so
      // trying again cannot log the others twice.
      while (true) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => SharedMealPreviewDialog(
            items: items,
            mealType: _addMealType.getTypeName(context),
            usesImperialUnits: usesImperialUnits,
            notice: notice,
          ),
        );
        if (confirmed != true || !context.mounted) return false;
        final messenger = ScaffoldMessenger.of(context);
        final s = S.of(context);
        final stored = <SharedMealPreviewItem>[];
        final outcome = await _withProgress(() async {
          final outcome = await _importItems(items, stored);
          // Here rather than below: the switch can take the progress dialog
          // away first, which ends the wait for this action.
          if (outcome == _ImportOutcome.profileChanged) {
            messenger
              ..removeCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(s.infoIntakeProfileChangedLabel)),
              );
          }
          return outcome;
        });
        if (outcome == null || !context.mounted) return false;
        switch (outcome) {
          case _ImportOutcome.stored:
            return true;
          case _ImportOutcome.profileChanged:
            return false;
          case _ImportOutcome.failed:
            items = [
              for (final item in items)
                if (!stored.any((done) => identical(done, item))) item,
            ];
            notice = s.infoIntakeNotSavedLabel;
        }
      }
    } finally {
      _busy = false;
    }
  }

  Future<List<SharedMealPreviewItem>> _prepareItems(
      SharedMealPayload payload) async {
    final items = <SharedMealPreviewItem>[
      for (final item in payload.items)
        SharedMealPreviewItem(
          meal: item.toMealEntity(),
          amount: item.amount,
          unit: item.unit,
        ),
    ];
    for (final item in payload.recipes) {
      final recipe = item.recipe.toRecipeEntity();
      final totalWeightOverridden = item.recipe.totalWeightOverridden;
      // Match SaveRecipeUseCase's calculation before showing the preview,
      // keeping a hand-entered total weight (#1194).
      final nutrition = locator<ComputeRecipeNutritionUseCase>().compute(
        recipe.ingredients,
        totalWeightOverride:
            totalWeightOverridden ? recipe.totalWeightG : null,
      );
      final prepared = recipe.copyWith(
        totalWeightG: nutrition.totalWeightG,
        aggregatedNutrimentsPer100: nutrition.perHundredG,
      );
      items.add(SharedMealPreviewItem(
        meal: prepared.toMealEntity(),
        recipe: prepared,
        totalWeightOverridden: totalWeightOverridden,
        amount: item.amount,
        unit: item.unit,
      ));
    }
    final offItems = await Future.wait(payload.offRefs.map((ref) async {
      MealEntity? meal;
      try {
        // No retry here: OFFDataSource already makes three attempts.
        meal = await _searchProductByBarcodeUseCase
            .searchProductByBarcode(ref.barcode);
      } catch (_) {
        // Keep the failed reference visible so the user can review omissions.
      }
      return SharedMealPreviewItem(
        meal: meal,
        barcode: ref.barcode,
        amount: ref.amount,
        unit: ref.unit,
      );
    }));
    return [...items, ...offItems];
  }

  /// Writes [items] in order, adding each one to [stored] once it is in the
  /// diary, and refreshes the pages if anything was written.
  Future<_ImportOutcome?> _importItems(
    List<SharedMealPreviewItem> items,
    List<SharedMealPreviewItem> stored,
  ) async {
    // One stamp for the whole meal: `addIntake` takes its own per item, so
    // after a switch the items left would go to the other profile.
    final startedOn = ProfileStamp.now();
    var changed = false;
    try {
      for (final item in items) {
        // Before the food or recipe is saved: those are per profile too.
        if (!startedOn.isCurrent) return _ImportOutcome.profileChanged;
        if (!context.mounted) return null;
        final meal = item.meal;
        if (meal == null) continue;
        changed = true;
        if (item.recipe != null) {
          await locator<SaveRecipeUseCase>().save(
            item.recipe!,
            totalWeightOverridden: item.totalWeightOverridden,
          );
        } else if (item.barcode == null) {
          if (meal.source == MealSourceEntity.fdc) {
            await locator<RemoteSearchCacheDataSource>()
                .cache(MealDBO.fromMealEntity(meal));
          } else if (!meal.isAiEstimate) {
            // An estimate is logged and offered again from Recents, but it is
            // not one of the user's own foods, so it stays out of that list.
            await locator<CustomMealDataSource>()
                .saveCustomMeal(MealDBO.fromMealEntity(meal));
          }
        }
        if (!startedOn.isCurrent) return _ImportOutcome.profileChanged;
        if (!context.mounted) return null;
        if (!await _mealDetailBloc.addIntake(
          context,
          item.unit,
          item.amount.toString(),
          _intakeTypeEntity,
          meal,
          _day,
        )) {
          return _ImportOutcome.profileChanged;
        }
        stored.add(item);
      }
      return _ImportOutcome.stored;
    } catch (error, stackTrace) {
      _log.severe('Importing a shared meal failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      return _ImportOutcome.failed;
    } finally {
      if (changed) _refreshPages();
    }
  }

  void _refreshPages() {
    locator<HomeBloc>().add(const LoadItemsEvent());
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());
    // The shared meal may have populated the user's custom-meal box and/or
    // recipe box. Refresh those screens so the new entries surface
    // immediately when the user navigates back.
    locator<CustomMealsBloc>().add(LoadCustomMealsEvent());
    locator<RecipesBloc>().add(const LoadRecipesEvent());
  }
}
