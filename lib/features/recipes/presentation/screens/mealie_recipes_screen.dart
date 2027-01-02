import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/search_debounce.dart';
import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/mealie_recipes_cubit.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_import_review_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/mealie_error_text.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The recipes on the user's own Mealie server (#503). Each is opened,
/// checked and saved on its own, in the review the file import uses.
class MealieRecipesScreen extends StatefulWidget {
  const MealieRecipesScreen({super.key});

  @override
  State<MealieRecipesScreen> createState() => _MealieRecipesScreenState();
}

class _MealieRecipesScreenState extends State<MealieRecipesScreen> {
  final _cubit = locator<MealieRecipesCubit>();
  final _recipesBloc = locator<RecipesBloc>();
  final _search = TextEditingController();
  Timer? _typingPause;

  /// The recipe that is being fetched. One at a time.
  String? _openingSlug;

  @override
  void initState() {
    super.initState();
    _recipesBloc.add(const LoadRecipesEvent());
    unawaited(_cubit.connect());
  }

  @override
  void dispose() {
    _typingPause?.cancel();
    _search.dispose();
    _cubit.close();
    super.dispose();
  }

  void _onTyped(String text) {
    _typingPause?.cancel();
    _typingPause = Timer(searchDebounceDuration, () => _cubit.search(text));
  }

  void _onSubmitted(String text) {
    _typingPause?.cancel();
    unawaited(_cubit.search(text));
  }

  void _openConnection() =>
      Navigator.of(context).pushNamed(NavigationOptions.mealieConnectionRoute);

  Future<void> _open(MealieRecipeSummary summary) async {
    if (_openingSlug != null) return;
    final s = S.of(context);
    setState(() => _openingSlug = summary.slug);
    String? failure;
    SchemaOrgRecipe? recipe;
    try {
      final content = await _cubit.open(summary);
      recipe = content?.recipes.firstOrNull;
      if (content != null && recipe == null) {
        failure = _problemText(s, summary, content.problems.firstOrNull);
      }
    } on MealieException catch (e) {
      failure = mealieErrorText(s, e.error);
    }
    if (!mounted) return;
    setState(() => _openingSlug = null);
    // The user went on to another page while this one was fetched.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (failure != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failure)));
    }
    if (recipe == null) return;
    await Navigator.of(context).pushNamed(
      NavigationOptions.recipeImportReviewRoute,
      arguments: RecipeImportReviewArguments(recipe),
    );
  }

  static String _problemText(
    S s,
    MealieRecipeSummary summary,
    RecipeFileProblem? problem,
  ) => switch (problem?.kind) {
    RecipeFileProblemKind.noIngredients => s.recipeFileImportNoIngredients(
      summary.name,
    ),
    RecipeFileProblemKind.tooManyIngredients =>
      s.recipeFileImportTooManyIngredients(
        summary.name,
        SchemaOrgRecipeParser.maxIngredients,
      ),
    _ => s.mealieErrorMalformed,
  };

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<MealieRecipesCubit, MealieRecipesState>(
        bloc: _cubit,
        builder: (context, state) {
          final s = S.of(context);
          final isConnected = state.status != MealieListStatus.notConnected;
          return Scaffold(
            appBar: AppBar(
              title: Text(
                s.mealieLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                if (isConnected)
                  Semantics(
                    identifier: 'mealie-connection',
                    child: IconButton(
                      tooltip: s.mealieConnectionLabel,
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: _openConnection,
                    ),
                  ),
              ],
            ),
            body: SafeArea(
              child: isConnected
                  ? Column(
                      children: [
                        _buildSearchField(s),
                        Expanded(child: _buildResults(context, state)),
                      ],
                    )
                  : _message(
                      icon: Icons.menu_book_outlined,
                      title: s.mealieIntro,
                      identifier: 'mealie-connect',
                      action: s.mealieConnectAction,
                      onAction: _openConnection,
                    ),
            ),
          );
        },
      );

  Widget _buildSearchField(S s) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Dimens.spacing16,
      Dimens.spacing8,
      Dimens.spacing16,
      Dimens.spacing8,
    ),
    child: Semantics(
      identifier: 'mealie-search',
      child: TextField(
        controller: _search,
        autocorrect: false,
        textInputAction: TextInputAction.search,
        onChanged: _onTyped,
        onSubmitted: _onSubmitted,
        decoration: InputDecoration(
          isDense: true,
          hintText: s.mealieSearchLabel,
          prefixIcon: const Icon(Icons.search_rounded),
          border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusS),
        ),
      ),
    ),
  );

  Widget _buildResults(BuildContext context, MealieRecipesState state) {
    final s = S.of(context);
    return switch (state.status) {
      MealieListStatus.failed => _message(
        icon: Icons.cloud_off_rounded,
        title: mealieErrorText(s, state.error!),
        identifier: 'mealie-retry',
        action: s.retryLabel,
        onAction: _cubit.retry,
      ),
      // Entries the app cannot open are left out, so a list without any can
      // still have a next page.
      MealieListStatus.ready
          when state.recipes.isEmpty && state.total <= 0 && !state.hasMore =>
        _message(
          icon: Icons.menu_book_outlined,
          title: state.query.isEmpty ? s.mealieEmptyLabel : s.noResultsFound,
        ),
      // The review reloads this bloc after a save, which updates the marks.
      MealieListStatus.ready => BlocBuilder<RecipesBloc, RecipesState>(
        bloc: _recipesBloc,
        buildWhen: (_, saved) => saved is RecipesLoaded,
        builder: (context, saved) => _buildList(context, state, {
          if (saved is RecipesLoaded)
            for (final recipe in saved.recipes)
              recipe.name.trim().toLowerCase(),
        }),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  Widget _buildList(
    BuildContext context,
    MealieRecipesState state,
    Set<String> savedNames,
  ) {
    final s = S.of(context);
    return Semantics(
      identifier: 'mealie-recipes-list',
      child: ListView.builder(
        itemCount: state.recipes.length + 2,
        itemBuilder: (context, position) {
          if (position == 0) {
            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Dimens.spacing16,
                vertical: Dimens.spacing8,
              ),
              child: Text(
                s.recipeFileImportSearchNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          }
          if (position > state.recipes.length) return _buildEnd(context, state);

          final recipe = state.recipes[position - 1];
          final isSaved = savedNames.contains(recipe.name.toLowerCase());
          return ListTile(
            title: Text(
              recipe.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: isSaved ? Text(s.recipeFileImportAlreadySaved) : null,
            trailing: _openingSlug == recipe.slug
                ? const SizedBox.square(
                    dimension: Dimens.spacing24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    isSaved ? Icons.check_circle_outline : Icons.chevron_right,
                  ),
            onTap: () => _open(recipe),
          );
        },
      ),
    );
  }

  Widget _buildEnd(BuildContext context, MealieRecipesState state) {
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        children: [
          Text(
            s.mealieShownLabel(state.recipes.length, state.total),
            textAlign: TextAlign.center,
          ),
          if (state.error case final error?) ...[
            const SizedBox(height: Dimens.spacing8),
            Text(
              mealieErrorText(s, error),
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (state.hasMore) ...[
            const SizedBox(height: Dimens.spacing8),
            state.isLoadingMore
                ? const CircularProgressIndicator()
                : Semantics(
                    identifier: 'mealie-show-more',
                    child: OutlinedButton(
                      onPressed: _cubit.loadMore,
                      child: Text(s.mealieShowMoreLabel),
                    ),
                  ),
          ],
        ],
      ),
    );
  }

  /// Scrolls, because with large text it does not fit a small screen.
  Widget _message({
    required IconData icon,
    required String title,
    String? identifier,
    String? action,
    VoidCallback? onAction,
  }) => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EmptyHint(icon: icon, title: title),
          if (action != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Dimens.spacing32),
              child: Semantics(
                identifier: identifier,
                child: FilledButton(onPressed: onAction, child: Text(action)),
              ),
            ),
        ],
      ),
    ),
  );
}
