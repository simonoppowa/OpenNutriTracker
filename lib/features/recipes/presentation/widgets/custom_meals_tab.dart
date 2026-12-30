import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_search_match.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/keep_portions.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Embeddable list of user-created custom meals (formerly the body of
/// CustomMealsScreen in Settings). Hosted inside RecipesPage's TabBarView.
///
/// A long press selects meals to delete together, as on the Recipes tab.
class CustomMealsTab extends StatefulWidget {
  final bool usesImperialUnits;

  const CustomMealsTab({super.key, required this.usesImperialUnits});

  @override
  State<CustomMealsTab> createState() => _CustomMealsTabState();
}

class _CustomMealsTabState extends State<CustomMealsTab> {
  final _searchController = TextEditingController();

  /// Keys ([_keyFor]) of the selected meals. Empty set = normal mode.
  final Set<String> _selectedKeys = {};
  bool get _selectionMode => _selectedKeys.isNotEmpty;

  static String _keyFor(MealEntity meal) => meal.code ?? meal.name ?? '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// The [meals] that fit what is typed: all of them while that is nothing.
  List<MealEntity> _searched(List<MealEntity> meals) =>
      _searchController.text.trim().isEmpty
      ? meals
      : mealsMatchingSearch(meals, _searchController.text);

  void _toggleSelected(MealEntity meal) => setState(() {
    final key = _keyFor(meal);
    if (!_selectedKeys.remove(key)) _selectedKeys.add(key);
  });

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<CustomMealsBloc, CustomMealsState>(
      listenWhen: (prev, curr) => curr is CustomMealsLoadedState,
      listener: (context, state) {
        if (state is CustomMealsLoadedState && _selectionMode) {
          // A selected meal may be gone: deleted, merged or renamed. After a
          // bulk delete that failed in part, what is left stays selected.
          final keys = state.meals.map(_keyFor).toSet();
          setState(() => _selectedKeys.retainAll(keys));
        }
        if (state is CustomMealsPartlyDeletedState) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                S
                    .of(context)
                    .customMealsPartlyDeletedSnackbar(
                      state.deletedCount,
                      state.selectedCount,
                    ),
              ),
            ),
          );
        }
        if (state is CustomMealsChangeFailedState) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(S.of(context).customMealsChangeFailedSnackbar),
            ),
          );
        }
        if (state is CustomMealsMergedState) {
          final s = S.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                state.rewrittenIntakeCount == 1
                    ? s.customMealsMergeSuccessSnackbarOne(
                        state.winnerDisplayName,
                      )
                    : s.customMealsMergeSuccessSnackbarOther(
                        state.rewrittenIntakeCount,
                        state.winnerDisplayName,
                      ),
              ),
            ),
          );
        }
      },
      builder: (context, state) {
        if (state is CustomMealsLoadingState ||
            state is CustomMealsInitial) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state is CustomMealsLoadedState) {
          if (state.meals.isEmpty) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final palette = isDark ? AppPalette.dark : AppPalette.light;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(Dimens.spacing32),
                child: Text(
                  S.of(context).customMealsEmptyLabel,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: palette.textMuted),
                ),
              ),
            );
          }
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final palette = isDark ? AppPalette.dark : AppPalette.light;
          final textTheme = Theme.of(context).textTheme;
          final filtered = _searched(state.meals);
          final list = ListView.builder(
            // The list draws under the navigation bar (edge-to-edge), so
            // its end clears the bar for the last meal to be reachable.
            padding: EdgeInsets.only(
              top: Dimens.spacing8,
              bottom: Dimens.spacing8 + MediaQuery.paddingOf(context).bottom,
            ),
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final meal = filtered[index];
              final canMerge = state.meals.length >= 2;
              final isSelected = _selectedKeys.contains(_keyFor(meal));
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing16, vertical: Dimens.spacing4),
                child: AppCard(
                  color: isSelected
                      ? Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.12)
                      : null,
                  padding: EdgeInsets.zero,
                  child: InkWell(
                    borderRadius: Dimens.borderRadiusL,
                    onTap: () => _selectionMode
                        ? _toggleSelected(meal)
                        : _openEditMeal(context, meal),
                    onLongPress: () => _toggleSelected(meal),
                    child: Padding(
                      padding: const EdgeInsets.all(Dimens.spacing12),
                      child: Row(
                        children: [
                          _MealLeadingThumbnail(meal: meal),
                          const SizedBox(width: Dimens.spacing12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  meal.name ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                if (meal.brands != null) ...[
                                  const SizedBox(height: Dimens.spacing4),
                                  Text(
                                    meal.brands!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodyMedium?.copyWith(color: palette.textMuted),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (_selectionMode) ...[
                            const SizedBox(width: Dimens.spacing8),
                            _SelectionMark(isSelected: isSelected),
                          ],
                          if (!_selectionMode)
                            Semantics(
                              identifier: 'custom-foods-merge-open',
                              child: PopupMenuButton<String>(
                                icon: Icon(Icons.more_vert_rounded, color: palette.textMuted),
                                tooltip: S.of(context).customMealsRowMoreTooltip,
                                onSelected: (value) {
                                  if (value == 'merge') {
                                    _startMerge(context, meal, state.meals);
                                  } else if (value == 'keep-portions') {
                                    keepPortionsForLater(context, meal);
                                  }
                                },
                                itemBuilder: (ctx) => [
                                  PopupMenuItem<String>(
                                    value: 'keep-portions',
                                    child: Text(
                                      S.of(context).preparedFoodKeepLabel,
                                    ),
                                  ),
                                  if (canMerge)
                                    PopupMenuItem<String>(
                                      value: 'merge',
                                      child: Text(
                                        S.of(context).customMealsMergeAction,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          if (!_selectionMode)
                            IconButton(
                              tooltip: [
                                S.of(context).dialogDeleteLabel,
                                if (meal.name?.isNotEmpty ?? false) meal.name,
                              ].join(': '),
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                color: palette.textMuted,
                              ),
                              onPressed: () => _confirmDelete(context, meal),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
          return Column(
            children: [
              _buildSearchField(context, palette),
              if (_selectionMode)
                _buildSelectionBar(context, state.meals, filtered),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          S.of(context).noResultsFound,
                          style: textTheme.bodyLarge?.copyWith(
                            color: palette.textMuted,
                          ),
                        ),
                      )
                    : Semantics(
                        identifier: 'custom-foods-list',
                        child: list,
                      ),
              ),
            ],
          );
        }
        return SingleChildScrollView(
          child: Center(
            child: ErrorDialog(
              errorText: S.of(context).errorLoadingCustomMeals,
              onRefreshPressed: () =>
                  context.read<CustomMealsBloc>().add(LoadCustomMealsEvent()),
              retryIdentifier: 'custom-foods-retry',
            ),
          ),
        );
      },
    );
  }

  Widget _buildSearchField(BuildContext context, AppPalette palette) {
    final border = OutlineInputBorder(
      borderRadius: Dimens.borderRadiusM,
      borderSide: BorderSide.none,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing12,
        Dimens.spacing16,
        Dimens.spacing4,
      ),
      child: Semantics(
        identifier: 'custom-foods-search',
        child: TextField(
          controller: _searchController,
          onChanged: (_) => setState(() {}),
          // A focused field keeps its tab alive, and would take what is typed
          // while the other tab is shown.
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: palette.surfaceMuted,
            hintText: S.of(context).searchLabel,
            prefixIcon: Icon(Icons.search_rounded, color: palette.textMuted),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : Semantics(
                    identifier: 'custom-foods-search-clear',
                    child: IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).clearButtonTooltip,
                      icon: Icon(Icons.clear_rounded, color: palette.textMuted),
                      onPressed: () => setState(_searchController.clear),
                    ),
                  ),
            border: border,
            enabledBorder: border,
          ),
        ),
      ),
    );
  }

  /// Stays above the list while a search hides selected meals, so the count
  /// always covers what the delete button removes.
  Widget _buildSelectionBar(
    BuildContext context,
    List<MealEntity> meals,
    List<MealEntity> shown,
  ) {
    final s = S.of(context);
    // Not the number of keys: meals saved by older versions can share one.
    final count = meals.where((m) => _selectedKeys.contains(_keyFor(m))).length;
    final accent = Theme.of(context).colorScheme.primary;
    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: Dimens.spacing4,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing8,
        vertical: Dimens.spacing4,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: Dimens.borderRadiusM,
      ),
      child: Row(
        children: [
          Semantics(
            identifier: 'custom-foods-selection-cancel',
            child: IconButton(
              tooltip: s.dialogCancelLabel,
              icon: Icon(Icons.close_rounded, color: accent),
              onPressed: () => setState(_selectedKeys.clear),
            ),
          ),
          Expanded(
            child: Text(
              s.selectionCountLabel(count),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Semantics(
            identifier: 'custom-foods-selection-all',
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).selectAllButtonLabel,
              icon: Icon(Icons.select_all_rounded, color: accent),
              onPressed: () =>
                  setState(() => _selectedKeys.addAll(shown.map(_keyFor))),
            ),
          ),
          Semantics(
            identifier: 'custom-foods-selection-delete',
            child: IconButton(
              tooltip: s.dialogDeleteLabel,
              icon: Icon(Icons.delete_outline_rounded, color: accent),
              onPressed: () => _confirmBulkDelete(context, count),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmBulkDelete(BuildContext context, int count) async {
    final s = S.of(context);
    final bloc = context.read<CustomMealsBloc>();
    final keys = Set.of(_selectedKeys);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deleteSelectedCustomMealsConfirmTitle(count)),
        content: Text(s.deleteSelectedCustomMealsConfirmContent),
        actions: [
          Semantics(
            identifier: 'custom-foods-bulk-delete-cancel',
            child: TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.dialogCancelLabel),
            ),
          ),
          Semantics(
            identifier: 'custom-foods-bulk-delete-confirm',
            child: FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.dialogDeleteLabel),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) bloc.add(RemoveCustomMealsFromLibraryEvent(keys));
  }

  Future<void> _openEditMeal(BuildContext context, MealEntity meal) async {
    final bloc = context.read<CustomMealsBloc>();
    await Navigator.of(context).pushNamed(
      NavigationOptions.editMealRoute,
      arguments: EditMealScreenArguments(
        DateTime.now(),
        meal,
        IntakeTypeEntity.breakfast,
        widget.usesImperialUnits,
        editOnly: true,
      ),
    );
    bloc.add(LoadCustomMealsEvent());
  }

  Future<void> _confirmDelete(BuildContext context, MealEntity meal) async {
    final bloc = context.read<CustomMealsBloc>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.of(context).customMealsDeleteConfirmTitle),
        content: Text(
          S.of(context).customMealsDeleteConfirmEveryProfileContent,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.of(context).dialogCancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.of(context).dialogDeleteLabel),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      bloc.add(DeleteCustomMealEvent(meal.code ?? meal.name ?? ''));
    }
  }

  /// Two-step flow: pick the partner to merge with, then choose which of
  /// the two stays as the survivor. The row the menu was opened from is
  /// pre-selected as the survivor so the default behaviour matches the
  /// gesture (you tapped the "good" entry, then picked the duplicate).
  Future<void> _startMerge(
    BuildContext context,
    MealEntity tappedFrom,
    List<MealEntity> allMeals,
  ) async {
    final bloc = context.read<CustomMealsBloc>();
    final candidates = allMeals
        .where((m) => _keyFor(m) != _keyFor(tappedFrom))
        .toList();
    if (candidates.isEmpty) return;

    final partner = await showModalBottomSheet<MealEntity>(
      context: context,
      builder: (ctx) {
        return Semantics(
          identifier: 'custom-foods-merge-picker',
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      Dimens.spacing16, Dimens.spacing24, Dimens.spacing16, Dimens.spacing8),
                  child: Text(
                    S.of(context).customMealsMergePickerTitle,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: candidates.length,
                    itemBuilder: (ctx2, i) {
                      final m = candidates[i];
                      return ListTile(
                        leading: _MealLeadingThumbnail(meal: m),
                        title: Text(
                          m.name ?? '',
                          style: Theme.of(ctx2).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        subtitle: m.brands != null ? Text(m.brands!) : null,
                        onTap: () => Navigator.of(ctx).pop(m),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (partner == null || !context.mounted) return;

    final winner = await _chooseSurvivor(context, tappedFrom, partner);
    if (winner == null || !context.mounted) return;
    final loser = _keyFor(winner) == _keyFor(tappedFrom) ? partner : tappedFrom;

    final confirmed = await _confirmMerge(context, loser: loser, winner: winner);
    if (confirmed != true) return;

    bloc.add(
      MergeCustomMealsEvent(
        loserKey: _keyFor(loser),
        winnerKey: _keyFor(winner),
      ),
    );
  }

  Future<MealEntity?> _chooseSurvivor(
    BuildContext context,
    MealEntity a,
    MealEntity b,
  ) async {
    MealEntity selected = a;
    return showDialog<MealEntity>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx2, setState) => AlertDialog(
            title: Text(S.of(context).customMealsMergeChooseSurvivorTitle),
            // Flutter 3.32 deprecated the per-tile `groupValue` / `onChanged`
            // pattern in favour of a single `RadioGroup` ancestor that owns
            // the selected value and the change callback. The tiles now
            // just declare their `value`.
            content: RadioGroup<MealEntity>(
              groupValue: selected,
              onChanged: (v) => setState(() => selected = v ?? selected),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    identifier: 'custom-foods-merge-successor-a',
                    child: RadioListTile<MealEntity>(
                      title: Text(a.name ?? ''),
                      value: a,
                    ),
                  ),
                  Semantics(
                    identifier: 'custom-foods-merge-successor-b',
                    child: RadioListTile<MealEntity>(
                      title: Text(b.name ?? ''),
                      value: b,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              Semantics(
                identifier: 'custom-foods-merge-cancel',
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(S.of(context).dialogCancelLabel),
                ),
              ),
              Semantics(
                identifier: 'custom-foods-merge-confirm',
                child: FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(selected),
                  child: Text(S.of(context).customMealsMergeContinueAction),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<bool?> _confirmMerge(
    BuildContext context, {
    required MealEntity loser,
    required MealEntity winner,
  }) {
    final s = S.of(context);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.customMealsMergeConfirmTitle),
        content: Text(
          s.customMealsMergeConfirmEveryProfileContent(
            loser.name ?? '',
            winner.name ?? '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.customMealsMergeConfirmAction),
          ),
        ],
      ),
    );
  }
}

/// Trailing mark of a row while meals are being selected, in place of the
/// row's own actions.
class _SelectionMark extends StatelessWidget {
  final bool isSelected;

  const _SelectionMark({required this.isSelected});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: isSelected,
      child: Icon(
        isSelected
            ? Icons.check_circle_rounded
            : Icons.radio_button_unchecked_rounded,
        color: Theme.of(context).colorScheme.primary,
        size: 24,
      ),
    );
  }
}

/// Leading avatar for a custom meal row. Shows the user-attached photo
/// when one exists, otherwise a soft fallback icon matching the recipe
/// list's visual rhythm. Resolution is async because the absolute path
/// is recomposed against the documents directory at render time —
/// see [UserImageStorage.absolutePath] for the reasoning.
class _MealLeadingThumbnail extends StatelessWidget {
  final MealEntity meal;

  const _MealLeadingThumbnail({required this.meal});

  static const double _size = 52;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final relative = meal.localImagePath;
    final fallback = Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: Dimens.borderRadiusS,
      ),
      child: Icon(Icons.restaurant_rounded, color: accent, size: 24),
    );
    if (relative == null) return fallback;
    return FutureBuilder<String>(
      future: UserImageStorage.absolutePath(relative),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return fallback;
        final file = File(snapshot.data!);
        if (!file.existsSync()) return fallback;
        return ClipRRect(
          borderRadius: Dimens.borderRadiusS,
          child: Image.file(file, width: _size, height: _size, fit: BoxFit.cover),
        );
      },
    );
  }
}
