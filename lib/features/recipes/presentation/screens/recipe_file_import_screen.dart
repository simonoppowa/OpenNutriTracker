import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_import_review_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

class RecipeFileImportArguments {
  final List<SchemaOrgRecipe> recipes;
  const RecipeFileImportArguments(this.recipes);
}

/// The recipes of another app's file. Each is opened, checked and saved on
/// its own, so a file with hundreds of them starts no search by itself.
class RecipeFileImportScreen extends StatefulWidget {
  const RecipeFileImportScreen({super.key});

  @override
  State<RecipeFileImportScreen> createState() => _RecipeFileImportScreenState();
}

class _RecipeFileImportScreenState extends State<RecipeFileImportScreen> {
  final _recipesBloc = locator<RecipesBloc>();

  @override
  void initState() {
    super.initState();
    _recipesBloc.add(const LoadRecipesEvent());
  }

  // The review reloads the bloc after a save, which updates the marks here.
  @override
  Widget build(BuildContext context) => BlocBuilder<RecipesBloc, RecipesState>(
    bloc: _recipesBloc,
    buildWhen: (_, state) => state is RecipesLoaded,
    builder: (context, state) =>
        _buildList(context, state is RecipesLoaded ? state.recipes : const []),
  );

  Widget _buildList(BuildContext context, List<RecipeEntity> saved) {
    final s = S.of(context);
    final args =
        ModalRoute.of(context)!.settings.arguments as RecipeFileImportArguments;
    // Looked up per row: comparing every recipe of the file with every saved
    // one would make a large file slow to scroll.
    final savedIds = {for (final recipe in saved) recipe.id};
    final savedNames = {
      for (final recipe in saved) recipe.name.trim().toLowerCase(),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.recipeFileImportTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Semantics(
        identifier: 'recipe-file-import-list',
        child: ListView.builder(
          itemCount: args.recipes.length,
          itemBuilder: (context, index) {
            final recipe = args.recipes[index];
            final isSaved =
                savedNames.contains(recipe.name.toLowerCase()) ||
                savedIds.contains(recipe.contentId);
            return ListTile(
              title: Text(
                recipe.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  s.recipeIngredientCountLabel(recipe.ingredients.length),
                  if (isSaved) s.recipeFileImportAlreadySaved,
                ].join(' · '),
              ),
              trailing: Icon(
                isSaved ? Icons.check_circle_outline : Icons.chevron_right,
              ),
              onTap: () => Navigator.of(context).pushNamed(
                NavigationOptions.recipeImportReviewRoute,
                arguments: RecipeImportReviewArguments(recipe),
              ),
            );
          },
        ),
      ),
    );
  }
}
