import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_import_review_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/food_search_tab_view.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/recipe_import_row_card.dart';
import 'package:opennutritracker/generated/l10n.dart';

class RecipeImportReviewArguments {
  final SchemaOrgRecipe recipe;
  const RecipeImportReviewArguments(this.recipe);
}

/// One recipe from another app's file: every ingredient with the food and
/// amount it was matched to, for the user to check before it is saved.
class RecipeImportReviewScreen extends StatefulWidget {
  const RecipeImportReviewScreen({super.key});

  @override
  State<RecipeImportReviewScreen> createState() =>
      _RecipeImportReviewScreenState();
}

class _RecipeImportReviewScreenState extends State<RecipeImportReviewScreen> {
  RecipeImportReviewBloc? _created;
  final _servingsController = TextEditingController();
  final _weightController = TextEditingController();

  RecipeImportReviewBloc get _bloc => _created!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_created != null) return;
    final args =
        ModalRoute.of(context)!.settings.arguments
            as RecipeImportReviewArguments;
    final bloc = _created = locator<RecipeImportReviewBloc>(
      param1: args.recipe,
    );
    _servingsController.text = bloc.state.servings?.toString() ?? '';
    _weightController.text =
        bloc.state.servingWeight?.toString().replaceFirst(
          RegExp(r'\.0$'),
          '',
        ) ??
        '';
    bloc.add(const SearchImportIngredientsEvent());
  }

  @override
  void dispose() {
    _created?.close();
    _servingsController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return BlocConsumer<RecipeImportReviewBloc, RecipeImportReviewState>(
      bloc: _bloc,
      listenWhen: (before, after) => before.saveStatus != after.saveStatus,
      listener: _onSaveStatus,
      builder: (context, state) => PopScope(
        canPop:
            !state.edited || state.saveStatus == RecipeImportSaveStatus.saved,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (await _confirmDiscard() == true && context.mounted) {
            Navigator.of(context).pop();
          }
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              s.recipeFileImportReviewTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: _buildBody(context, state),
          bottomNavigationBar: _buildSaveBar(context, state),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, RecipeImportReviewState state) {
    final s = S.of(context);
    final textTheme = Theme.of(context).textTheme;
    final recipe = state.recipe;
    final header = <Widget>[
      Text(
        recipe.name,
        style: textTheme.titleLarge,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      const SizedBox(height: Dimens.spacing16),
      _numberField(
        identifier: 'recipe-import-servings',
        controller: _servingsController,
        label: state.useFileNutrition
            ? s.recipeFileImportFileServings
            : s.recipeServingsCountLabel,
        helper: recipe.yieldText != null
            ? s.recipeFileImportYield(recipe.yieldText!)
            : recipe.servings == null
            ? s.recipeFileImportNoServings
            : null,
        formatters: [FilteringTextInputFormatter.digitsOnly],
        error: state.servingsAreValid
            ? null
            : s.recipeFileImportServingsInvalid(
                RecipeImportReviewState.maxServings,
              ),
        // Digits too many for an int are not an empty field.
        onChanged: (text) => _bloc.add(
          SetImportServingsEvent(text.isEmpty ? null : int.tryParse(text) ?? 0),
        ),
      ),
      if (recipe.nutrition case final nutrition?) ...[
        const SizedBox(height: Dimens.spacing16),
        Semantics(
          identifier: 'recipe-import-nutrition-source',
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                label: Text(s.recipeFileImportUseFoods),
              ),
              ButtonSegment(
                value: true,
                label: Text(s.recipeFileImportUseFile),
              ),
            ],
            selected: {state.useFileNutrition},
            onSelectionChanged: (selection) =>
                _bloc.add(SetImportNutritionSourceEvent(selection.first)),
          ),
        ),
        if (showsEnergyAndMacros(context)) ...[
          const SizedBox(height: Dimens.spacing8),
          Text(
            s.recipeFileImportFileFigures(
              EnergyDisplay.formatWithUnit(context, nutrition.kcal),
            ),
            style: textTheme.bodySmall,
          ),
        ],
      ],
      const SizedBox(height: Dimens.spacing16),
      if (state.useFileNutrition)
        _numberField(
          identifier: 'recipe-import-serving-weight',
          controller: _weightController,
          label: s.recipeFileImportServingWeightLabel,
          helper: s.recipeFileImportServingWeightHelper,
          formatters: CustomTextInputFormatter.doubleOnly(),
          onChanged: (text) => _bloc.add(
            SetImportServingWeightEvent(
              double.tryParse(text.replaceAll(',', '.')),
            ),
          ),
        )
      else
        Text(s.recipeFileImportSearchNote, style: textTheme.bodySmall),
      const SizedBox(height: Dimens.spacing8),
    ];

    return Semantics(
      identifier: 'recipe-import-ingredients',
      child: ListView.builder(
        padding: const EdgeInsets.all(Dimens.spacing16),
        itemCount: 1 + state.rows.length,
        itemBuilder: (context, position) {
          if (position == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: header,
            );
          }
          final index = position - 1;
          final row = state.rows[index];
          if (state.useFileNutrition) {
            return Padding(
              padding: const EdgeInsets.only(bottom: Dimens.spacing8),
              child: Text(
                row.line.text.isEmpty
                    ? s.recipeFileImportUnreadable
                    : row.line.text,
              ),
            );
          }
          return RecipeImportRowCard(
            row: row,
            onChooseFood: () => _chooseFood(index),
            onSetAmount: () => _setAmount(index),
            onConfirm: () => _bloc.add(ConfirmImportRowEvent(index)),
            onToggleLeftOut: () =>
                _bloc.add(ToggleImportRowLeftOutEvent(index)),
          );
        },
      ),
    );
  }

  Widget _numberField({
    required String identifier,
    required TextEditingController controller,
    required String label,
    required String? helper,
    String? error,
    required List<TextInputFormatter> formatters,
    required ValueChanged<String> onChanged,
  }) => Semantics(
    identifier: identifier,
    child: TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: formatters,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 4,
        errorText: error,
        errorMaxLines: 4,
        border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusS),
      ),
      onChanged: onChanged,
    ),
  );

  Widget _buildSaveBar(BuildContext context, RecipeImportReviewState state) {
    final s = S.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Dimens.spacing16,
          Dimens.spacing8,
          Dimens.spacing16,
          Dimens.spacing8 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!state.useFileNutrition && state.openRows > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: Dimens.spacing8),
                child: Text(
                  s.recipeFileImportOpenRows(state.openRows),
                  textAlign: TextAlign.center,
                ),
              ),
            Semantics(
              identifier: 'recipe-import-save',
              container: true,
              child: FilledButton(
                onPressed: state.canSave ? () => _save() : null,
                child: Text(s.recipeSaveLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _save({bool asCopy = false}) {
    final s = S.of(context);
    _bloc.add(
      SaveImportedRecipeEvent(
        RecipeImportLabels(
          notCounted: s.recipeFileImportNotCounted,
          ingredientsInFile: s.recipeFileImportIngredientsInFile,
          fileNutritionFood: s.recipeFileImportFileFood(
            _bloc.state.recipe.name,
          ),
          unreadable: s.recipeFileImportUnreadable,
        ),
        asCopy: asCopy,
      ),
    );
  }

  Future<void> _onSaveStatus(
    BuildContext context,
    RecipeImportReviewState state,
  ) async {
    final s = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    switch (state.saveStatus) {
      case RecipeImportSaveStatus.idle || RecipeImportSaveStatus.saving:
        return;
      case RecipeImportSaveStatus.failed:
        messenger.showSnackBar(SnackBar(content: Text(s.recipeSaveErrorLabel)));
      case RecipeImportSaveStatus.saved:
        locator<RecipesBloc>().add(const LoadRecipesEvent());
        messenger.showSnackBar(
          SnackBar(content: Text(s.importRecipeSuccessLabel)),
        );
        Navigator.of(context).pop();
      case RecipeImportSaveStatus.askDuplicate:
        final asCopy = await _ask(
          title: s.recipeFileImportDuplicateTitle,
          content: s.recipeFileImportDuplicateContent(state.recipe.name),
          action: s.recipeFileImportDuplicateAction,
        );
        if (asCopy == true && mounted) _save(asCopy: true);
    }
  }

  Future<bool?> _confirmDiscard() {
    final s = S.of(context);
    return _ask(
      title: s.discardChangesTitle,
      content: s.discardChangesContent,
      action: s.discardChangesConfirmLabel,
    );
  }

  Future<bool?> _ask({
    required String title,
    required String content,
    required String action,
  }) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(S.of(dialogContext).dialogCancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );

  Future<void> _setAmount(int index) async {
    final row = _bloc.state.rows[index];
    final meal = row.meal;
    if (meal == null) return;
    final selection = await showIngredientQuantityDialog(
      context,
      meal: meal,
      initialAmount: row.amount,
      initialUnit: row.unit,
    );
    if (selection == null || !mounted) return;
    _bloc.add(SetImportAmountEvent(index, selection.amount, selection.unit));
  }

  /// The other foods the search found, or a search of the user's own.
  Future<void> _chooseFood(int index) async {
    final candidates = _bloc.state.rows[index].candidates;
    var wantsSearch = candidates.isEmpty;
    MealEntity? meal;
    if (candidates.isNotEmpty) {
      meal = await showModalBottomSheet<MealEntity>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) => Semantics(
          identifier: 'recipe-import-candidates',
          child: ListView(
            shrinkWrap: true,
            children: [
              Semantics(
                identifier: 'recipe-import-search-food',
                child: ListTile(
                  leading: const Icon(Icons.search),
                  title: Text(S.of(sheetContext).recipeFileImportSearchAction),
                  onTap: () {
                    wantsSearch = true;
                    Navigator.of(sheetContext).pop();
                  },
                ),
              ),
              for (final candidate in candidates.take(20))
                ListTile(
                  title: Text(candidate.name ?? '?'),
                  subtitle: foodOrigin(candidate) == null
                      ? null
                      : Text(foodOrigin(candidate)!),
                  onTap: () => Navigator.of(sheetContext).pop(candidate),
                ),
            ],
          ),
        ),
      );
    }
    if (wantsSearch && mounted) {
      meal = await Navigator.of(context).push<MealEntity>(
        MaterialPageRoute(
          builder: (searchContext) => Scaffold(
            appBar: AppBar(
              title: Text(S.of(searchContext).recipeFileImportSearchAction),
            ),
            body: FoodSearchTabView(
              onMealSelected: (found) => Navigator.of(searchContext).pop(found),
            ),
          ),
        ),
      );
    }
    if (meal == null || !mounted) return;
    _bloc.add(ChooseImportFoodEvent(index, meal));
  }
}
