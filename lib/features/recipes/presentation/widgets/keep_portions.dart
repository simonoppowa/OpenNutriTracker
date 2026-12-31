import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/prepared_food_dialogs.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Puts portions of a recipe or custom meal on the Prepared list (#745).
/// Nothing is logged; that happens when a portion is eaten.
Future<void> keepPortionsForLater(
  BuildContext context,
  MealEntity meal, {
  int? recipeServings,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final s = S.of(context);
  final startedOn = ProfileStamp.now();
  final cooked = await showDialog<({double portions, double portionSize})>(
    context: context,
    builder: (_) =>
        PrepareFoodDialog(meal: meal, recipeServings: recipeServings),
  );
  if (cooked == null) return;

  var kept = false;
  try {
    kept =
        await withTrackedDayLockOnProfile(() async {
          await locator<PreparedFoodRepository>().addPreparedFood(
            meal,
            portions: cooked.portions,
            portionSize: cooked.portionSize,
          );
          return true;
        }, startedOn: startedOn) ??
        false;
  } catch (e, st) {
    Logger('PreparedFood').severe('Could not keep portions', e, st);
  }
  locator<PreparedFoodBloc>().add(const LoadPreparedFoodEvent());
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        kept ? s.preparedFoodKeptLabel : s.preparedFoodSaveErrorLabel,
      ),
    ),
  );
}
