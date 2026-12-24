import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Fetches [meal] from Open Food Facts again, so a correction made there
/// shows up without wiping the whole cache (#677). Nothing for a food that
/// has no barcode to look up there.
///
/// The screen reports how it ended, from [MealDetailState.refreshResult].
class MealRefreshButton extends StatelessWidget {
  final MealEntity meal;
  final MealDetailBloc bloc;

  const MealRefreshButton({super.key, required this.meal, required this.bloc});

  @override
  Widget build(BuildContext context) {
    if (!RefreshMealEvent.appliesTo(meal)) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return BlocBuilder<MealDetailBloc, MealDetailState>(
      bloc: bloc,
      builder: (context, state) {
        // Hydration is already fetching the same record.
        final busy = state.isRefreshing || state.isHydrating;
        final color = busy ? theme.disabledColor : theme.colorScheme.primary;
        return Semantics(
          identifier: 'meal-detail-refresh',
          child: TextButton.icon(
            onPressed: busy ? null : () => bloc.add(RefreshMealEvent(meal)),
            icon: state.isRefreshing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.refresh_rounded, size: 20, color: color),
            label: Text(
              S.of(context).mealDetailRefreshOffLabel,
              style: theme.textTheme.titleMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        );
      },
    );
  }
}
