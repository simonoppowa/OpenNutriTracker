import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/usecase/delete_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/search_text.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_detail_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/custom_meals_tab.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/prepared_food_tab.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/recipe_list_item.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class RecipesPageArguments {
  /// The day a recipe opened from the page is logged to.
  final DateTime day;

  const RecipesPageArguments({required this.day});
}

/// Opened without [RecipesPageArguments], as from You, it logs to now.
class RecipesPage extends StatefulWidget {
  const RecipesPage({super.key});

  @override
  State<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends State<RecipesPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late RecipesBloc _bloc;
  late CustomMealsBloc _customMealsBloc;
  late TabController _tabController;
  late TextEditingController _searchController;
  String _searchQuery = '';
  String? _activeTag;
  bool _usesImperialUnits = false;
  // Multi-select state. Empty set = normal mode.
  final Set<String> _selectedIds = {};
  bool get _selectionMode => _selectedIds.isNotEmpty;

  DateTime? get _day {
    final args = ModalRoute.of(context)?.settings.arguments;
    return args is RecipesPageArguments ? args.day : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bloc = locator<RecipesBloc>();
    _customMealsBloc = locator<CustomMealsBloc>()..add(LoadCustomMealsEvent());
    _tabController = TabController(length: 3, vsync: this);
    _searchController = TextEditingController();
    _bloc.add(const LoadRecipesEvent());
    locator<PreparedFoodBloc>().add(const LoadPreparedFoodEvent());
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (mounted) {
      setState(() => _usesImperialUnits = config.usesImperialFoodUnits);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _bloc.add(const LoadRecipesEvent());
      _customMealsBloc.add(LoadCustomMealsEvent());
      locator<PreparedFoodBloc>().add(const LoadPreparedFoodEvent());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Standalone pushed screen (reached from Add and from You): it owns its
    // Scaffold + AppBar, so the title bar clears the status bar / notch on
    // iPhone and the create/import actions live where you'd expect them.
    return Scaffold(
      appBar: AppBar(
        title: Text(S.of(context).recipesLabel),
        actions: [
          PopupMenuButton<_RecipesAction>(
            tooltip: S.of(context).addLabel,
            icon: const Icon(Icons.add),
            onSelected: (action) => _onAddSelected(context, action),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _RecipesAction.newRecipe,
                child: Row(
                  children: [
                    const Icon(Icons.menu_book_outlined),
                    const SizedBox(width: Dimens.spacing12),
                    Text(S.of(context).createRecipeTitle),
                  ],
                ),
              ),
              PopupMenuItem(
                value: _RecipesAction.newCustomMeal,
                child: Row(
                  children: [
                    const Icon(Icons.restaurant_outlined),
                    const SizedBox(width: Dimens.spacing12),
                    Text(S.of(context).newCustomMealLabel),
                  ],
                ),
              ),
              PopupMenuItem(
                value: _RecipesAction.importRecipe,
                child: Row(
                  children: [
                    const Icon(Icons.qr_code_scanner_outlined),
                    const SizedBox(width: Dimens.spacing12),
                    Text(S.of(context).importRecipeLabel),
                  ],
                ),
              ),
              PopupMenuItem(
                value: _RecipesAction.mealie,
                child: Semantics(
                  identifier: 'recipes-import-mealie',
                  child: Row(
                    children: [
                      const Icon(Icons.dns_outlined),
                      const SizedBox(width: Dimens.spacing12),
                      Flexible(
                        child: Text(
                          S.of(context).mealieLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      body: BlocProvider.value(
        value: _customMealsBloc,
        child: Column(
          children: [
            TabBar(
              controller: _tabController,
              tabs: [
                Tab(text: S.of(context).recipesLabel),
                Tab(text: S.of(context).settingsCustomMealsLabel),
                Tab(text: S.of(context).preparedFoodTabLabel),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildRecipesTab(),
                  CustomMealsTab(usesImperialUnits: _usesImperialUnits),
                  const PreparedFoodTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onAddSelected(
    BuildContext context,
    _RecipesAction action,
  ) async {
    switch (action) {
      case _RecipesAction.newRecipe:
        await Navigator.of(context).pushNamed(NavigationOptions.recipeBuilderRoute);
        _bloc.add(const LoadRecipesEvent());
      case _RecipesAction.newCustomMeal:
        await Navigator.of(context).pushNamed(
          NavigationOptions.editMealRoute,
          arguments: EditMealScreenArguments(
            DateTime.now(),
            MealEntity.empty(),
            IntakeTypeEntity.breakfast,
            _usesImperialUnits,
            editOnly: true,
          ),
        );
        _customMealsBloc.add(LoadCustomMealsEvent());
      case _RecipesAction.importRecipe:
        await Navigator.of(context)
            .pushNamed(NavigationOptions.importRecipeScannerRoute);
        _bloc.add(const LoadRecipesEvent());
      case _RecipesAction.mealie:
        // Its review reloads the list after a save.
        await Navigator.of(
          context,
        ).pushNamed(NavigationOptions.mealieRecipesRoute);
    }
  }

  Widget _buildRecipesTab() {
    return BlocBuilder<RecipesBloc, RecipesState>(
      bloc: _bloc,
      builder: (context, state) {
        if (state is RecipesLoading || state is RecipesInitial) {
          return const Center(child: CircularProgressIndicator());
        } else if (state is RecipesFailed) {
          // Don't expose raw exception text to users; show a friendly label.
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                S.of(context).recipesLoadErrorLabel,
                textAlign: TextAlign.center,
              ),
            ),
          );
        } else if (state is RecipesLoaded) {
          if (state.recipes.isEmpty) return _buildEmptyState(context);
          final typed = SearchText(_searchQuery);
          // Build the union of all tags across recipes (sorted) for the
          // filter chip row. Skipped entirely when no recipe has tags.
          final allTags = state.recipes
              .expand((r) => r.tags)
              .toSet()
              .toList()
            ..sort();
          // Reset _activeTag if the chosen tag no longer exists (e.g. user
          // removed it from every recipe).
          if (_activeTag != null && !allTags.contains(_activeTag)) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => setState(() => _activeTag = null),
            );
          }
          final tagged = state.recipes
              .where((r) => _activeTag == null || r.tags.contains(_activeTag))
              .toList();
          final filtered = typed.isEmpty
              ? tagged
              : exactFirst(tagged, (r) => SearchText(r.name).contains(typed));
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final palette = isDark ? AppPalette.dark : AppPalette.light;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Dimens.spacing16, Dimens.spacing12, Dimens.spacing16, Dimens.spacing4),
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: palette.surfaceMuted,
                    hintText: S.of(context).searchLabel,
                    prefixIcon: Icon(Icons.search_rounded, color: palette.textMuted),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: MaterialLocalizations.of(
                              context,
                            ).clearButtonTooltip,
                            icon: Icon(Icons.clear_rounded, color: palette.textMuted),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: Dimens.borderRadiusM,
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: Dimens.borderRadiusM,
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              if (allTags.isNotEmpty)
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing12),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing4),
                        child: ChoiceChip(
                          label: Text(S.of(context).recipesFilterAllLabel),
                          selected: _activeTag == null,
                          onSelected: (_) =>
                              setState(() => _activeTag = null),
                        ),
                      ),
                      for (final tag in allTags)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing4),
                          child: ChoiceChip(
                            label: Text(tag),
                            selected: _activeTag == tag,
                            onSelected: (selected) => setState(
                              () => _activeTag = selected ? tag : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: Column(
                  children: [
                    // Stays while nothing matches, so the count always covers
                    // what the delete button removes.
                    if (_selectionMode) _buildSelectionBar(context, filtered),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                S.of(context).noResultsFound,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(color: palette.textMuted),
                              ),
                            )
                          : ListView.builder(
                              // The list draws under the navigation bar
                              // (edge-to-edge), so its end clears the bar for
                              // the last recipe to be reachable.
                              padding: EdgeInsets.only(
                                top: Dimens.spacing8,
                                bottom:
                                    Dimens.spacing8 +
                                    MediaQuery.paddingOf(context).bottom,
                              ),
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final recipe = filtered[index];
                                final isSelected =
                                    _selectedIds.contains(recipe.id);
                                return RecipeListItem(
                                  recipe: recipe,
                                  isSelected: isSelected,
                                  onTap: () async {
                                    if (_selectionMode) {
                                      setState(() {
                                        if (isSelected) {
                                          _selectedIds.remove(recipe.id);
                                        } else {
                                          _selectedIds.add(recipe.id);
                                        }
                                      });
                                      return;
                                    }
                                    await Navigator.of(context).pushNamed(
                                      NavigationOptions.recipeDetailRoute,
                                      arguments: RecipeDetailArguments(
                                        recipeId: recipe.id,
                                        day: _day,
                                      ),
                                    );
                                    if (mounted) {
                                      _bloc.add(const LoadRecipesEvent());
                                    }
                                  },
                                  onLongPress: () {
                                    setState(() => _selectedIds.add(recipe.id));
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  Widget _buildSelectionBar(BuildContext context, List<RecipeEntity> shown) {
    final s = S.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Container(
      margin: const EdgeInsets.fromLTRB(Dimens.spacing16, Dimens.spacing4, Dimens.spacing16, Dimens.spacing4),
      padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing8, vertical: Dimens.spacing4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: Dimens.borderRadiusM,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: s.dialogCancelLabel,
            icon: Icon(Icons.close_rounded, color: accent),
            onPressed: () => setState(_selectedIds.clear),
          ),
          Expanded(
            child: Text(
              s.selectionCountLabel(_selectedIds.length),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          Semantics(
            identifier: 'recipes-selection-all',
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).selectAllButtonLabel,
              icon: Icon(Icons.select_all_rounded, color: accent),
              onPressed: () =>
                  setState(() => _selectedIds.addAll(shown.map((r) => r.id))),
            ),
          ),
          IconButton(
            tooltip: s.dialogDeleteLabel,
            icon: Icon(Icons.delete_outline_rounded, color: accent),
            onPressed: _onBulkDelete,
          ),
        ],
      ),
    );
  }

  Future<void> _onBulkDelete() async {
    final s = S.of(context);
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deleteSelectedRecipesConfirmTitle(count)),
        content: Text(s.recipeDeleteConfirmContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.dialogDeleteLabel),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final deleteUseCase = locator<DeleteRecipeUseCase>();
    // A copy: a row tapped meanwhile changes the selection.
    for (final id in _selectedIds.toList()) {
      await deleteUseCase.delete(id);
    }
    if (!mounted) return;
    setState(_selectedIds.clear);
    _bloc.add(const LoadRecipesEvent());
  }

  Widget _buildEmptyState(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Dimens.spacing32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(Dimens.spacing24),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.menu_book_rounded, size: 56, color: accent),
            ),
            const SizedBox(height: Dimens.spacing24),
            Text(
              S.of(context).recipesEmptyLabel,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Dimens.spacing8),
            Text(
              S.of(context).recipesEmptyHint,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: palette.textMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

enum _RecipesAction { newRecipe, newCustomMeal, importRecipe, mealie }
