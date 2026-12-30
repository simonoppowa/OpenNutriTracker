import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_item_card.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipes_page.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Opens the sheet the centre "+" shows.
///
/// `useSafeArea` keeps a tall sheet (four recent foods, or a large font)
/// below the status bar and the Dynamic Island (#812).
Future<void> showAddItemBottomSheet(
  BuildContext context, {
  required DateTime day,
  bool showActivityTracking = true,
  bool usesImperialUnits = false,
  IntakeTypeEntity? suggestedType,
  VoidCallback? onAddWeight,
  List<String> extraMeals = const [],
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (BuildContext context) => AddItemBottomSheet(
    day: day,
    showActivityTracking: showActivityTracking,
    usesImperialUnits: usesImperialUnits,
    suggestedType: suggestedType,
    onAddWeight: onAddWeight,
    extraMeals: extraMeals,
  ),
);

class AddItemBottomSheet extends StatelessWidget {
  final DateTime day;
  final bool showActivityTracking;
  final bool usesImperialUnits;

  /// Meal type to visually highlight as a suggested default (e.g. based on
  /// the current time). Null keeps every tile unhighlighted — used when the
  /// sheet is launched from a specific meal section, where the caller has
  /// already committed to a meal type.
  final IntakeTypeEntity? suggestedType;

  /// Opens the weight entry. When set, a Weight tile leads the list; the
  /// sheet closes before this is called. Set only on the Trends tab (#531).
  final VoidCallback? onAddWeight;

  /// The names of the meals the user added in Settings (#1562).
  final List<String> extraMeals;

  const AddItemBottomSheet({
    super.key,
    required this.day,
    this.showActivityTracking = true,
    this.usesImperialUnits = false,
    this.suggestedType,
    this.onAddWeight,
    this.extraMeals = const [],
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The close button is the one way out that is visible: the
            // scrim, a drag and system back close the sheet too, but nothing
            // on screen said so (#812).
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
              child: Row(
                children: [
                  Expanded(
                    child: AutoSizeText(
                      S.of(context).addItemLabel,
                      maxLines: 1,
                      minFontSize: 14,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                    ),
                  ),
                  Semantics(
                    identifier: 'add-item-close',
                    child: IconButton(
                      tooltip:
                          MaterialLocalizations.of(context).closeButtonTooltip,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
            ),
            if (onAddWeight != null) ...[
              Semantics(
                identifier: 'add-item-weight',
                child: ListTile(
                  title: Text(
                    S.of(context).weightHistoryWeightLabel,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                  ),
                  leading: const Icon(Icons.monitor_weight_outlined),
                  onTap: () {
                    Navigator.of(context).pop();
                    onAddWeight!();
                  },
                ),
              ),
              const Divider(indent: 16, endIndent: 16),
            ],
            _buildRecentSection(context),
          if (showActivityTracking) ...[
            Semantics(
              identifier: 'add-item-activity',
              child: ListTile(
                title: Text(
                  S.of(context).activityLabel,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                ),
                subtitle: Text(
                  S.of(context).activityExample,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                ),
                // ignore: sized_box_for_whitespace
                leading: Container(
                  height: double.infinity,
                  child: Icon(
                    UserActivityEntity.getIconData(),
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                onTap: () {
                  _showAddActivityScreen(context);
                },
              ),
            ),
            const Divider(indent: 16, endIndent: 16),
          ],
          Semantics(
            identifier: 'add-item-breakfast',
            child: ListTile(
              title: Text(
                S.of(context).breakfastLabel,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
              ),
              subtitle: Text(
                S.of(context).breakfastExample,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
              ),
              // ignore: sized_box_for_whitespace
              leading: Container(
                height: double.infinity,
                child: Icon(IntakeTypeEntity.breakfast.getIconData()),
              ),
              trailing: _suggestedChip(context, IntakeTypeEntity.breakfast),
              onTap: () {
                _showAddItemScreen(context, AddMealType.breakfastType);
              },
            ),
          ),
          Semantics(
            identifier: 'add-item-lunch',
            child: ListTile(
              title: Text(
                S.of(context).lunchLabel,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
              ),
              subtitle: Text(
                S.of(context).lunchExample,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
              ),
              // ignore: sized_box_for_whitespace
              leading: Container(
                height: double.infinity,
                child: Icon(IntakeTypeEntity.lunch.getIconData()),
              ),
              trailing: _suggestedChip(context, IntakeTypeEntity.lunch),
              onTap: () {
                _showAddItemScreen(context, AddMealType.lunchType);
              },
            ),
          ),
          Semantics(
            identifier: 'add-item-dinner',
            child: ListTile(
              title: Text(
                S.of(context).dinnerLabel,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
              ),
              subtitle: Text(
                S.of(context).dinnerExample,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
              ),
              // ignore: sized_box_for_whitespace
              leading: Container(
                height: double.infinity,
                child: Icon(IntakeTypeEntity.dinner.getIconData()),
              ),
              trailing: _suggestedChip(context, IntakeTypeEntity.dinner),
              onTap: () {
                _showAddItemScreen(context, AddMealType.dinnerType);
              },
            ),
          ),
          Semantics(
            identifier: 'add-item-snack',
            child: ListTile(
              title: Text(
                S.of(context).snackLabel,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
              ),
              subtitle: Text(
                S.of(context).snackExample,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
              ),
              // ignore: sized_box_for_whitespace
              leading: Container(
                height: double.infinity,
                child: Icon(IntakeTypeEntity.snack.getIconData()),
              ),
              trailing: _suggestedChip(context, IntakeTypeEntity.snack),
              onTap: () {
                _showAddItemScreen(context, AddMealType.snackType);
              },
            ),
          ),
          for (final (index, type)
              in extraMeals.map(IntakeTypeEntity.extra).indexed)
            Semantics(
              identifier: 'add-item-extra-meal-${index + 1}',
              child: ListTile(
                title: Text(
                  type.extraMeal!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                ),
                leading: Icon(type.getIconData()),
                onTap: () => _showAddItemScreen(context, AddMealType(type)),
              ),
            ),
          const Divider(indent: 16, endIndent: 16),
          Semantics(
            identifier: 'add-item-recipes',
            child: ListTile(
              title: Text(
                S.of(context).recipesLabel,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
              ),
              // ignore: sized_box_for_whitespace
              leading: Container(
                height: double.infinity,
                child: const Icon(Icons.menu_book_outlined),
              ),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).pushNamed(
                  NavigationOptions.recipesRoute,
                  arguments: RecipesPageArguments(day: day),
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildRecentSection(BuildContext context) {
    // Guard for widget tests / early startup where the use case isn't wired.
    if (!locator.isRegistered<GetIntakeUsecase>()) {
      return const SizedBox.shrink();
    }
    return FutureBuilder<List<IntakeEntity>>(
      future: locator<GetIntakeUsecase>().getRecentIntake(),
      builder: (context, snapshot) {
        final intakes = snapshot.data;
        if (intakes == null || intakes.isEmpty) return const SizedBox.shrink();
        // getRecentIntake() already returns the most-recent *unique* foods
        // (the data source dedupes by meal), so take the first few for quick
        // re-logging. Tapping a card opens its detail pre-filled.
        final recent = intakes.take(4).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                S.of(context).recentlyAddedLabel,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
            // The same side margins as the add-food screen's lists; the
            // card itself only pads above and below (#812).
            for (final (index, intake) in recent.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Dimens.spacing16,
                ),
                child: MealItemCard(
                  day: day,
                  mealEntity: intake.meal,
                  addMealType: _recentMealType(intake.type),
                  usesImperialUnits: usesImperialUnits,
                  favouriteSemanticsIdentifier:
                      'add-item-recent-favourite-${index + 1}',
                ),
              ),
            const Divider(indent: 16, endIndent: 16),
          ],
        );
      },
    );
  }

  /// The meal a recent food is logged to: the one it was last in, except for
  /// an extra meal that is no longer in Settings, which would come back on
  /// today's lists.
  AddMealType _recentMealType(IntakeTypeEntity lastType) {
    final isGone = lastType.isExtra &&
        !extraMeals.map(IntakeTypeEntity.extra).contains(lastType);
    return AddMealType(
      isGone ? suggestedType ?? IntakeTypeEntity.snack : lastType,
    );
  }

  /// Returns a compact "Suggested" chip for the tile matching [suggestedType],
  /// or null for every other tile (so no trailing space is reserved).
  Widget? _suggestedChip(BuildContext context, IntakeTypeEntity tileType) {
    if (suggestedType != tileType) return null;
    final scheme = Theme.of(context).colorScheme;
    // The chip is its own semantics node, so a screen reader stops on it.
    // Without excluding the child, this label and the Text below it both
    // reach that node and the word is announced twice in a row.
    return Semantics(
      identifier: 'add-item-suggested-chip',
      label: S.of(context).suggestedLabel,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          S.of(context).suggestedLabel,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSecondaryContainer,
                fontWeight: FontWeight.w600,
              ),
        ),
      ),
    );
  }

  void _showAddItemScreen(BuildContext context, AddMealType itemType) {
    Navigator.of(context).pop(); // Close bottom sheet
    Navigator.of(context).pushNamed(
      NavigationOptions.addMealRoute,
      arguments: AddMealScreenArguments(itemType, day),
    );
  }

  void _showAddActivityScreen(BuildContext context) {
    Navigator.of(context).pop();
    Navigator.of(context).pushNamed(
      NavigationOptions.addActivityRoute,
      arguments: AddActivityScreenArguments(day: day),
    );
  }
}
