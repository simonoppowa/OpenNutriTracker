import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/food_search_tab_view.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_list_item.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/recipe_nutrition_summary.dart';
import 'package:opennutritracker/features/recipes/util/missing_recipe_values.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

class RecipeBuilderArguments {
  final RecipeEntity? existing;

  /// What a new recipe starts with (#843).
  final List<RecipeIngredientEntity> ingredients;
  const RecipeBuilderArguments({this.existing}) : ingredients = const [];
  const RecipeBuilderArguments.withIngredients(this.ingredients)
      : existing = null;
}

class RecipeBuilderScreen extends StatefulWidget {
  const RecipeBuilderScreen({super.key});

  @override
  State<RecipeBuilderScreen> createState() => _RecipeBuilderScreenState();
}

class _RecipeBuilderScreenState extends State<RecipeBuilderScreen> {
  late RecipeBuilderBloc _bloc;
  late TextEditingController _nameController;
  late TextEditingController _descriptionController;
  late TextEditingController _servingsController;
  late TextEditingController _totalWeightController;
  late TextEditingController _tagsController;
  final _totalWeightFocus = FocusNode();

  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _bloc = locator<RecipeBuilderBloc>();
    _nameController = TextEditingController();
    _descriptionController = TextEditingController();
    _servingsController = TextEditingController();
    _totalWeightController = TextEditingController();
    _tagsController = TextEditingController();
    _totalWeightFocus.addListener(() => _showIngredientTotal(_bloc.state));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final args = ModalRoute.of(context)?.settings.arguments
          as RecipeBuilderArguments?;
      final ingredients = args?.ingredients ?? const [];
      _bloc.add(
        ingredients.isNotEmpty
            ? InitializeBuilderEvent.withIngredients(ingredients)
            : InitializeBuilderEvent(existing: args?.existing),
      );
      if (args?.existing != null) {
        final r = args!.existing!;
        _nameController.text = r.name;
        _descriptionController.text = r.description ?? '';
        _servingsController.text = r.servingsCount?.toString() ?? '';
        _totalWeightController.text = _weightText(r.totalWeightG);
        _tagsController.text = r.tags.join(', ');
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _servingsController.dispose();
    _totalWeightController.dispose();
    _totalWeightFocus.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  /// A weight as its field shows it, with the two decimals the field takes.
  String _weightText(double grams) =>
      NumberFormat('0.##', S.of(context).localeName).format(grams);

  /// Writes the auto-computed total weight into its field, so the user sees the
  /// running sum until they manually override it. A field they just emptied
  /// stays empty until they leave it, so that another weight can be typed.
  void _showIngredientTotal(RecipeBuilderState state) {
    if (state.totalWeightOverridden) return;
    if (_totalWeightFocus.hasFocus && _totalWeightController.text.isEmpty) {
      return;
    }
    final newText = _weightText(state.totalWeightG);
    if (_totalWeightController.text != newText) {
      _totalWeightController.text = newText;
    }
  }

  InputBorder _fieldBorder(AppPalette palette) {
    return OutlineInputBorder(
      borderRadius: Dimens.borderRadiusS,
      borderSide: BorderSide(color: palette.border, width: Dimens.hairline),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final fieldBorder = _fieldBorder(palette);
    return BlocConsumer<RecipeBuilderBloc, RecipeBuilderState>(
      bloc: _bloc,
      listener: (context, state) {
        if (state.didSave) {
          // Back during the save has left this screen already, and it stays
          // mounted while it slides out: another pop would close the screen
          // below it. Not isCurrent: a sheet opened during the save is on
          // top then, and has to close along with this screen.
          final route = ModalRoute.of(context);
          if (route == null || !route.isActive) return;
          Navigator.of(context)
            ..popUntil((r) => r == route)
            ..pop();
          return;
        }
        _showIngredientTotal(state);
        if (state.saveError != null) {
          _showSaveError(context, state.saveError!);
        }
      },
      builder: (context, state) {
        return PopScope(
          canPop: !_hasUnsavedChanges(state),
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final shouldDiscard = await _confirmDiscard(context);
            if (shouldDiscard == true && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            appBar: AppBar(
            toolbarHeight: MediaQuery.textScalerOf(context).scale(kToolbarHeight),
            title: Text(
              state.isExistingRecipe
                  ? S.of(context).editRecipeTitle
                  : S.of(context).createRecipeTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (state.isSaving)
                const Padding(
                  padding: EdgeInsets.only(right: 16),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else
                Semantics(
                  identifier: 'recipe-builder-save',
                  child: TextButton.icon(
                    onPressed: () => _bloc.add(const SaveRecipeEvent()),
                    icon: const Icon(Icons.save_outlined),
                    label: Text(S.of(context).recipeSaveLabel),
                  ),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(Dimens.spacing16),
            children: [
              UserImagePickerTile(
                kind: UserImageKind.recipe,
                imagePath: state.imagePath,
                onPickFromGallery: () => _onPickImage(
                  context,
                  source: ImageSource.gallery,
                ),
                onTakePhoto: () => _onPickImage(
                  context,
                  source: ImageSource.camera,
                ),
                onRemove: () => _onRemoveImage(context),
              ),
              const SizedBox(height: Dimens.spacing16),
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: S.of(context).recipeNameLabel,
                  border: fieldBorder,
                  enabledBorder: fieldBorder,
                ),
                onChanged: (v) => _bloc.add(UpdateNameEvent(v)),
              ),
              const SizedBox(height: Dimens.spacing12),
              TextField(
                controller: _descriptionController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: S.of(context).recipeDescriptionLabel,
                  border: fieldBorder,
                  enabledBorder: fieldBorder,
                ),
                onChanged: (v) => _bloc.add(UpdateDescriptionEvent(v)),
              ),
              const SizedBox(height: Dimens.spacing12),
              TextField(
                controller: _servingsController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: InputDecoration(
                  labelText: S.of(context).recipeServingsCountLabel,
                  helperText: S.of(context).recipeServingsCountHelper,
                  helperMaxLines: 4,
                  border: fieldBorder,
                  enabledBorder: fieldBorder,
                ),
                onChanged: (v) {
                  final parsed = v.trim().isEmpty ? null : int.tryParse(v);
                  _bloc.add(UpdateServingsCountEvent(parsed));
                },
              ),
              const SizedBox(height: Dimens.spacing12),
              TextField(
                controller: _tagsController,
                decoration: InputDecoration(
                  labelText: S.of(context).recipeTagsLabel,
                  helperText: S.of(context).recipeTagsHelper,
                  helperMaxLines: 2,
                  border: fieldBorder,
                  enabledBorder: fieldBorder,
                ),
                onChanged: (v) {
                  final parsed = v
                      .split(',')
                      .map((t) => t.trim())
                      .where((t) => t.isNotEmpty)
                      .toList();
                  _bloc.add(UpdateTagsEvent(parsed));
                },
              ),
              const SizedBox(height: Dimens.spacing24),
              Text(
                S.of(context).recipeIngredientsLabel,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: Dimens.spacing8),
              if (state.ingredients.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Dimens.spacing16),
                  child: Center(
                    child: Text(
                      S.of(context).recipeNoIngredientsLabel,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: palette.textMuted),
                    ),
                  ),
                )
              else
                ...List.generate(
                  state.ingredients.length,
                  (i) => IngredientListItem(
                    ingredient: state.ingredients[i],
                    onEdit: () => _onEditIngredient(context, i),
                    onRemove: () => _bloc.add(RemoveIngredientEvent(i)),
                  ),
                ),
              const SizedBox(height: Dimens.spacing8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: Dimens.spacing16),
                  side: BorderSide(color: palette.border, width: Dimens.hairline),
                  shape: Dimens.shapeM,
                ),
                onPressed: () => _onAddIngredient(context),
                icon: const Icon(Icons.add_rounded),
                label: Text(S.of(context).recipeAddIngredientLabel),
              ),
              const SizedBox(height: Dimens.spacing24),
              TextField(
                controller: _totalWeightController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: CustomTextInputFormatter.doubleAsTyped(),
                decoration: InputDecoration(
                  labelText: S.of(context).recipeTotalWeightLabel,
                  // Says which of the two the number is, since nothing else
                  // on screen does unless the ingredients are added up.
                  helperText: state.totalWeightOverridden
                      ? S.of(context).recipeTotalWeightManualHelper
                      // Such a food adds a placeholder, not a weight (#1751).
                      : state.isWeightUnknown
                      ? S.of(context).recipeTotalWeightUnknownHelper
                      : S.of(context).recipeTotalWeightCalculatedHelper,
                  helperMaxLines: 3,
                  // What an emptied field counts as.
                  hintText: _weightText(state.totalWeightG),
                  border: fieldBorder,
                  enabledBorder: fieldBorder,
                ),
                focusNode: _totalWeightFocus,
                onChanged: (v) {
                  if (v.isEmpty) {
                    _bloc.add(const ResetTotalWeightEvent());
                    return;
                  }
                  // Save refuses a 0. Skipping it here would save the weight
                  // from before, which the field no longer shows.
                  final parsed = double.tryParse(v.replaceAll(',', '.'));
                  _bloc.add(UpdateTotalWeightEvent(parsed ?? 0));
                },
              ),
              // The way back from a typed weight. Without it the only route
              // was typing the exact ingredient sum and reopening the recipe.
              if (state.totalWeightOverridden)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Semantics(
                    identifier: 'recipe-builder-weight-reset',
                    child: TextButton.icon(
                      onPressed: () =>
                          _bloc.add(const ResetTotalWeightEvent()),
                      icon: const Icon(Icons.calculate_outlined),
                      label: Text(
                        S.of(context).recipeTotalWeightUseIngredientTotalButton,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: Dimens.spacing16),
              RecipeNutritionSummary(
                nutrimentsPer100: state.aggregatedNutrimentsPer100,
                totalWeightG: state.totalWeightG,
                weightUnknown: state.isWeightUnknown,
                missing: missingRecipeValues(state.ingredients),
              ),
              const SizedBox(height: Dimens.spacing32),
            ],
          ),
          ),
        );
      },
    );
  }

  bool _hasUnsavedChanges(RecipeBuilderState state) {
    if (state.didSave || state.isSaving) return false;
    // An opened recipe is never empty, so the checks below would always
    // ask. Compare what Save would write with what was loaded instead
    // (#1443). The same goes for a copy of a recipe and for one filled in
    // from a meal (#843).
    final loaded = _bloc.loadedState;
    if (loaded != null) {
      return !const DeepCollectionEquality()
          .equals(state.savedContent, loaded.savedContent);
    }
    return state.name.trim().isNotEmpty ||
        (state.description?.trim().isNotEmpty ?? false) ||
        state.ingredients.isNotEmpty ||
        state.servingsCount != null ||
        state.tags.isNotEmpty ||
        state.imagePath != null;
  }

  Future<bool?> _confirmDiscard(BuildContext context) {
    final s = S.of(context);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.discardChangesTitle),
        content: Text(s.discardChangesContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.discardChangesConfirmLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _onAddIngredient(BuildContext context) async {
    final selectedMeal = await Navigator.of(context).push<MealEntity>(
      MaterialPageRoute(
        builder: (searchContext) => Scaffold(
          appBar: AppBar(
            title: Text(S.of(context).recipeAddIngredientLabel),
          ),
          body: FoodSearchTabView(
            onMealSelected: (meal) => Navigator.of(searchContext).pop(meal),
            onBarcodePressed: () async {
              // Push the scanner in pick-mode — it pops a MealEntity back to
              // us instead of routing into the meal-detail logging flow. We
              // then thread the scanned meal through the same code path the
              // tap-to-pick handler uses, so the quantity dialog runs
              // identically whether the user typed or scanned.
              final scannedMeal = await Navigator.of(searchContext)
                  .pushNamed(
                    NavigationOptions.scannerRoute,
                    arguments: ScannerScreenArguments.pick(),
                  );
              if (scannedMeal is MealEntity && searchContext.mounted) {
                Navigator.of(searchContext).pop(scannedMeal);
              }
            },
          ),
        ),
      ),
    );
    if (selectedMeal == null || !context.mounted) return;
    final selection = await showIngredientQuantityDialog(
      context,
      meal: selectedMeal,
    );
    if (selection == null) return;
    _bloc.add(
      AddIngredientEvent(
        meal: selectedMeal,
        amount: selection.amount,
        unit: selection.unit,
      ),
    );
  }

  Future<void> _onEditIngredient(BuildContext context, int index) async {
    final ingredient = _bloc.state.ingredients[index];
    // Stored in servings that nothing gives a weight for: asked anew, like a
    // new ingredient. In servings, every amount of it would stay 0 g.
    final isWeightless = ingredient.unit == 'serving' &&
        ingredient.convertedAmountG <= 0 &&
        !ingredientOffersServing(ingredient.snapshotMeal);
    final selection = await showIngredientQuantityDialog(
      context,
      meal: ingredient.snapshotMeal,
      initialAmount: isWeightless ? null : ingredient.amount,
      initialUnit: isWeightless ? null : ingredient.unit,
    );
    if (selection == null) return;
    _bloc.add(
      UpdateIngredientEvent(
        index: index,
        amount: selection.amount,
        unit: selection.unit,
      ),
    );
  }

  Future<void> _onPickImage(
    BuildContext context, {
    required ImageSource source,
  }) async {
    final recipeId = _bloc.state.id;
    if (recipeId == null) return;
    try {
      final picker = ImagePicker();
      // Pick at full resolution — `UserImageStorage.importFrom` re-encodes
      // to WebP at quality 80, bounding the shortest edge at 1024px, so we
      // don't need image_picker's own JPEG compression on top. Doing it in one
      // place keeps the on-disk footprint consistent regardless of which
      // source (camera / gallery) the photo came from.
      final picked = await picker.pickImage(source: source);
      if (picked == null) return;
      final relative = await UserImageStorage.importFrom(
        kind: UserImageKind.recipe,
        ownerId: recipeId,
        sourcePath: picked.path,
      );
      await UserImage.photoChanged(relative);
      _bloc.add(UpdateImagePathEvent(relative));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).recipeSaveErrorLabel)),
      );
    }
  }

  Future<void> _onRemoveImage(BuildContext context) async {
    final current = _bloc.state.imagePath;
    if (current == null) return;
    await UserImageStorage.delete(current);
    await UserImage.photoChanged(current);
    _bloc.add(const UpdateImagePathEvent(null));
  }

  void _showSaveError(BuildContext context, SaveError error) {
    final s = S.of(context);
    final message = switch (error) {
      SaveError.nameRequired => s.recipeNameRequiredLabel,
      SaveError.needsIngredients => s.recipeNeedsIngredientsLabel,
      SaveError.invalidTotalWeight => s.recipeInvalidTotalWeightLabel,
      SaveError.unknown => s.recipeSaveErrorLabel,
    };
    // Replaces the last one: repeated taps on Save would line them up.
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

}
