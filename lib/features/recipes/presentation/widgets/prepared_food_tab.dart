import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/prepared_food_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/recipes/domain/usecase/eat_prepared_food_usecase.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/prepared_food_dialogs.dart';
import 'package:opennutritracker/features/recipes/util/portion_amount.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Food cooked ahead, with the portions left (#745). Eating a portion logs
/// it like any other food; until then nothing here counts towards a day.
class PreparedFoodTab extends StatelessWidget {
  const PreparedFoodTab({super.key});

  static final _log = Logger('PreparedFoodTab');

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return BlocBuilder<PreparedFoodBloc, PreparedFoodState>(
      bloc: locator<PreparedFoodBloc>(),
      builder: (context, state) {
        final s = S.of(context);
        if (state is PreparedFoodLoaded && state.foods.isNotEmpty) {
          return Semantics(
            identifier: 'prepared-food-list',
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(
                horizontal: Dimens.spacing16,
                vertical: Dimens.spacing8,
              ),
              itemCount: state.foods.length,
              itemBuilder: (context, index) =>
                  _buildRow(context, state.foods[index], palette),
            ),
          );
        }
        if (state is PreparedFoodInitial) {
          return const Center(child: CircularProgressIndicator());
        }
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(Dimens.spacing32),
            child: Text(
              state is PreparedFoodFailed
                  ? s.preparedFoodLoadErrorLabel
                  : s.preparedFoodEmptyLabel,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(color: palette.textMuted),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRow(
    BuildContext context,
    PreparedFoodEntity food,
    AppPalette palette,
  ) {
    final s = S.of(context);
    final textTheme = Theme.of(context).textTheme;
    final left = s.preparedFoodPortionsLeftLabel(
      food.portionsLeft,
      formatPortionAmount(food.portionsLeft),
    );
    final shownSize = food.portionSize / portionSizeFactor(food.meal);
    final size = s.preparedFoodPortionSizeValue(
      formatPortionAmount(shownSize),
      portionUnitLabel(s, food.meal, size: shownSize),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Dimens.spacing4),
      child: AppCard(
        padding: const EdgeInsets.all(Dimens.spacing12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AutoSizeText(
                    food.meal.name ?? '',
                    maxLines: 2,
                    minFontSize: 12,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: Dimens.spacing4),
                  Text(
                    '$left · $size',
                    style: textTheme.bodyMedium?.copyWith(
                      color: palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Dimens.spacing8),
            FilledButton.tonal(
              onPressed: () => _eat(context, food),
              child: Text(s.preparedFoodEatLabel),
            ),
            IconButton(
              tooltip: s.preparedFoodRemoveLabel,
              icon: Icon(
                Icons.delete_outline_rounded,
                color: palette.textMuted,
              ),
              onPressed: () => _remove(context, food),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _eat(BuildContext context, PreparedFoodEntity food) async {
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    final startedOn = ProfileStamp.now();
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!context.mounted) return;
    final eaten = await showDialog<({double portions, IntakeTypeEntity type})>(
      context: context,
      builder: (_) => EatPreparedFoodDialog(
        food: food,
        initialType: MealTypeSuggester.suggestFromTime(
          DateTime.now(),
          mealSharesPct: config.mealKcalSharesPct,
        ),
        meals: config.meals,
      ),
    );
    if (eaten == null || !context.mounted) return;

    final mealName = AddMealExtension.fromIntakeTypeEntity(
      eaten.type,
    ).getTypeName(context);
    String? intakeId;
    try {
      intakeId = await locator<EatPreparedFoodUsecase>().eat(
        food,
        portions: eaten.portions,
        type: eaten.type,
        startedOn: startedOn,
      );
    } catch (e, st) {
      _log.severe('Could not log a prepared portion', e, st);
    }
    _reload();
    if (intakeId == null) {
      return _show(messenger, s.preparedFoodSaveErrorLabel);
    }
    final loggedId = intakeId;
    _show(
      messenger,
      s.quickAddAddedSnack(mealName),
      action: SnackBarAction(
        label: s.undoLabel,
        onPressed: () => _undo(
          messenger,
          s,
          () => locator<UndoIntakeUsecase>().undoIntake(
            loggedId,
            loggedOn: startedOn,
          ),
        ),
      ),
    );
  }

  Future<void> _remove(BuildContext context, PreparedFoodEntity food) async {
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    final startedOn = ProfileStamp.now();
    final repository = locator<PreparedFoodRepository>();
    try {
      final restore = await withTrackedDayLockOnProfile(
        () => repository.removePreparedFood(food.id),
        startedOn: startedOn,
      );
      _reload();
      if (restore == null) return;
      _show(
        messenger,
        s.preparedFoodRemovedLabel,
        action: SnackBarAction(
          label: s.undoLabel,
          onPressed: () => _undo(messenger, s, () async {
            final restored = await withTrackedDayLockOnProfile(() async {
              await restore();
              return true;
            }, startedOn: startedOn);
            return restored ?? false;
          }),
        ),
      );
    } catch (e, st) {
      _log.severe('Could not remove prepared food', e, st);
      _show(messenger, s.preparedFoodSaveErrorLabel);
    }
  }

  static Future<void> _undo(
    ScaffoldMessengerState messenger,
    S s,
    Future<bool> Function() undo,
  ) async {
    var undone = false;
    try {
      undone = await undo();
    } catch (e, st) {
      _log.severe('Could not undo', e, st);
    }
    _reload();
    if (!undone) _show(messenger, s.preparedFoodUndoErrorLabel);
  }

  /// The snackbar outlives this page, so nothing here uses its context.
  static void _reload() {
    locator<PreparedFoodBloc>().add(const LoadPreparedFoodEvent());
    locator<HomeBloc>().add(const LoadItemsEvent());
    reloadDiaryAndTrends();
  }

  static void _show(
    ScaffoldMessengerState messenger,
    String text, {
    SnackBarAction? action,
  }) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          // With an action a snackbar would otherwise stay until dismissed.
          persist: false,
          action: action,
        ),
      );
  }
}
