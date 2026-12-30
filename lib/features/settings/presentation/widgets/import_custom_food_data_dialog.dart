import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_file_import_screen.dart';
import 'package:opennutritracker/features/settings/domain/opened_import_file.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/export_import_error_text.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/opened_file_import_actions.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/recipe_photos_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/core/utils/safe_url_launcher.dart';

/// Import flow for user-supplied food data. A SegmentedButton at the top
/// lets the user pick whether they're working with CSV files (meals or
/// recipes, with sample downloads) or pasting a JSON blob (with its own
/// sample). Keeping both formats under one Settings entry — rather than
/// surfacing CSV and JSON as separate top-level rows — keeps the data
/// section of Settings short and gives the two paths room to share the
/// same explanatory copy.
enum _ImportFormat { csv, json }

class ImportCustomFoodDataDialog extends StatefulWidget {
  /// Set when another app opened a JSON file with this one (#621). The
  /// dialog then offers to import that file and nothing else.
  final OpenedImportFile? openedFile;

  const ImportCustomFoodDataDialog({super.key, this.openedFile});

  @override
  State<ImportCustomFoodDataDialog> createState() =>
      _ImportCustomFoodDataDialogState();
}

class _ImportCustomFoodDataDialogState
    extends State<ImportCustomFoodDataDialog> {
  static const _offAndroidUrl =
      'https://play.google.com/store/apps/details?id=org.openfoodfacts.scanner';
  static const _offIosUrl =
      'https://apps.apple.com/us/app/open-food-facts-product-scan/id588797948';

  final _exportImportBloc = locator<ExportImportBloc>();

  _ImportFormat _selectedFormat = _ImportFormat.csv;

  /// From the user's yes to the photos until the import has finished. It can
  /// take two minutes, and this dialog is the only place that says which
  /// recipes got no photo, so until then it cannot be closed and nothing else
  /// in it can be started.
  bool _downloadingPhotos = false;

  @override
  Widget build(BuildContext context) {
    return BlocListener<ExportImportBloc, ExportImportState>(
      bloc: _exportImportBloc,
      listenWhen: (_, state) => state is! ExportImportLoadingState,
      listener: (_, _) {
        if (_downloadingPhotos) setState(() => _downloadingPhotos = false);
      },
      child: PopScope(
        canPop: !_downloadingPhotos,
        child: _buildDialog(context),
      ),
    );
  }

  Widget _buildDialog(BuildContext context) {
    final openedFile = widget.openedFile;
    return AlertDialog(
      // A damaged file can list more problems than fit.
      scrollable: true,
      title: Text(
        S.of(context).importCustomFoodDataLabel,
        overflow: TextOverflow.ellipsis,
        maxLines: 2,
      ),
      // Not in a Wrap: it asks the format toggle for its size before layout,
      // which that widget cannot answer, and the dialog then stays blank.
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (openedFile == null)
            Semantics(
              identifier: 'import-format-toggle',
              child: SegmentedButton<_ImportFormat>(
                segments: const [
                  ButtonSegment(
                    value: _ImportFormat.csv,
                    label: Text('CSV'),
                  ),
                  ButtonSegment(
                    value: _ImportFormat.json,
                    label: Text('JSON'),
                  ),
                ],
                selected: {_selectedFormat},
                onSelectionChanged: _downloadingPhotos ? null : (next) {
                  setState(() {
                    _selectedFormat = next.first;
                  });
                  // Reset bloc chrome so a CSV success message doesn't
                  // linger when the user flips to JSON, and vice versa.
                  _exportImportBloc.add(ResetExportImportStateEvent());
                },
              ),
            ),
          const SizedBox(height: 16),
          BlocBuilder<ExportImportBloc, ExportImportState>(
            bloc: _exportImportBloc,
            builder: (context, state) {
              if (state is ExportImportInitial) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      openedFile == null
                          ? S.of(context).importCustomFoodDataDescription
                          : S
                              .of(context)
                              .openedFileImportDescription(
                                openedFile.displayName,
                              ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 15,
                    ),
                    if (openedFile == null &&
                        _selectedFormat == _ImportFormat.json) ...[
                      const SizedBox(height: 8),
                      Text(
                        S
                            .of(context)
                            .recipeFileImportHint(
                              S.of(context).importRecipesJsonAction,
                            ),
                      ),
                    ],
                  ],
                );
              } else if (state is ExportImportLoadingState) {
                return const LinearProgressIndicator();
              } else if (state is ExportImportSuccess) {
                return Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(S.of(context).exportImportSuccessLabel),
                    ),
                  ],
                );
              } else if (state is ExportImportError) {
                return Row(
                  children: [
                    Icon(
                      Icons.error,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        exportImportErrorText(
                          S.of(context),
                          state.reason,
                        ),
                      ),
                    ),
                  ],
                );
              } else if (state is CsvImportResultState) {
                return _buildCsvResult(context, state);
              } else if (state is RecipeCsvImportResultState) {
                final summary = state.skipped == 0
                    ? S
                        .of(context)
                        .csvImportSuccessLabel(state.imported)
                    : S
                        .of(context)
                        .csvImportPartialLabel(
                          state.imported,
                          state.skipped,
                        );
                return _successColumnWithErrors(
                  context,
                  summary,
                  state.errorMessages,
                );
              } else if (state is CsvImportErrorState) {
                return _errorColumnWithMessages(
                  context,
                  state.errorMessages,
                );
              } else if (state is JsonImportResultState) {
                final summary = state.errorMessages.isEmpty
                    ? S.of(context).csvImportSuccessLabel(state.imported)
                    : S.of(context).csvImportPartialLabel(
                          state.imported,
                          state.errorMessages.length,
                        );
                return _successColumnWithErrors(
                  context,
                  summary,
                  state.errorMessages,
                );
              } else if (state is JsonImportErrorState) {
                return _errorColumnWithMessages(
                  context,
                  state.errorMessages,
                );
              } else if (state is RecipeJsonImportResultState) {
                final summary = state.skipped == 0
                    ? S.of(context).csvImportSuccessLabel(state.imported)
                    : S.of(context).csvImportPartialLabel(
                          state.imported,
                          state.skipped,
                        );
                return _successColumnWithErrors(
                  context,
                  summary,
                  state.errorMessages,
                  missingPhotos: state.missingPhotos,
                );
              } else if (state is RecipeFileReviewState) {
                return _buildRecipeFileReview(context, state.content);
              } else if (state is RecipeJsonImportErrorState) {
                return _errorColumnWithMessages(
                  context,
                  state.errorMessages,
                );
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      ),
      actions: openedFile != null
          ? [_buildOpenedFileActions(context, openedFile)]
          : _selectedFormat == _ImportFormat.csv
          ? _buildCsvActions(context)
          : _buildJsonActions(context),
    );
  }

  Widget _buildOpenedFileActions(BuildContext context, OpenedImportFile file) {
    return OpenedFileImportActions(
      bloc: _exportImportBloc,
      imports: [
        (
          identifier: 'opened-file-import-meals',
          label: S.of(context).importMealsJsonAction,
          event: ImportMealsJsonEvent(filePath: file.path),
        ),
        (
          identifier: 'opened-file-import-recipes',
          label: S.of(context).importRecipesJsonAction,
          event: ImportRecipesJsonEvent(
            filePath: file.path,
            askAboutPhotos: _askAboutPhotos,
          ),
        ),
      ],
    );
  }

  List<Widget> _buildCsvActions(BuildContext context) {
    return _scrollableActions(context, <Widget>[
      TextButton(
        onPressed: () => _exportImportBloc.add(DownloadSampleCsvEvent()),
        child: Text(S.of(context).downloadSampleCsvAction),
      ),
      TextButton(
        onPressed: () => _exportImportBloc.add(ImportMealsCsvEvent()),
        child: Text(S.of(context).importMealsCsvAction),
      ),
      TextButton(
        onPressed: () =>
            _exportImportBloc.add(DownloadSampleRecipesCsvEvent()),
        child: Text(S.of(context).downloadSampleRecipesCsvAction),
      ),
      TextButton(
        onPressed: () => _exportImportBloc.add(ImportRecipesCsvEvent()),
        child: Text(S.of(context).importRecipesCsvAction),
      ),
    ]);
  }

  List<Widget> _buildJsonActions(BuildContext context) {
    return _scrollableActions(context, <Widget>[
      TextButton(
        onPressed: _downloadingPhotos
            ? null
            : () => _exportImportBloc.add(DownloadSampleJsonEvent()),
        child: Text(S.of(context).downloadSampleJsonAction),
      ),
      TextButton(
        onPressed: _downloadingPhotos
            ? null
            : () => _exportImportBloc.add(ImportMealsJsonEvent()),
        child: Text(S.of(context).importMealsJsonAction),
      ),
      TextButton(
        onPressed: _downloadingPhotos
            ? null
            : () => _exportImportBloc.add(DownloadSampleRecipesJsonEvent()),
        child: Text(S.of(context).downloadSampleRecipesJsonAction),
      ),
      TextButton(
        onPressed: _downloadingPhotos
            ? null
            : () => _exportImportBloc.add(
                ImportRecipesJsonEvent(askAboutPhotos: _askAboutPhotos),
              ),
        child: Text(S.of(context).importRecipesJsonAction),
      ),
    ]);
  }

  /// Lays [buttons] out as [AlertDialog.actions] does, but lets them scroll
  /// once they take too much of the screen. With large text on a small one
  /// they would otherwise leave no room for the result of the import.
  List<Widget> _scrollableActions(BuildContext context, List<Widget> buttons) {
    return [
      ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.4,
        ),
        child: SingleChildScrollView(
          child: OverflowBar(
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 8,
            children: buttons,
          ),
        ),
      ),
    ];
  }

  Widget _buildCsvResult(BuildContext context, CsvImportResultState state) {
    final summary = state.skipped == 0
        ? S.of(context).csvImportSuccessLabel(state.imported)
        : S
            .of(context)
            .csvImportPartialLabel(state.imported, state.skipped);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _successColumnWithErrors(context, summary, state.errorMessages),
        if (state.anyHadBarcode) ...[
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: S.of(context).csvImportContributeOffPrefix,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const TextSpan(text: ' '),
                TextSpan(
                  text: S.of(context).csvImportContributeOffAndroidLink,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        decoration: TextDecoration.underline,
                      ),
                  recognizer: TapGestureRecognizer()
                    ..onTap = () => tryLaunchExternalUrl(_offAndroidUrl),
                ),
                const TextSpan(text: ' / '),
                TextSpan(
                  text: S.of(context).csvImportContributeOffIosLink,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        decoration: TextDecoration.underline,
                      ),
                  recognizer: TapGestureRecognizer()
                    ..onTap = () => tryLaunchExternalUrl(_offIosUrl),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRecipeFileReview(
    BuildContext context,
    RecipeFileContent content,
  ) {
    final s = S.of(context);
    final problems = [
      for (final problem in content.problems) _recipeFileProblem(s, problem),
    ];
    if (content.recipes.isEmpty) {
      return _errorColumnWithMessages(context, problems);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.recipeFileImportFound(content.recipes.length)),
        const SizedBox(height: 8),
        Text(
          s.recipeFileImportSearchNote,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Semantics(
          identifier: 'import-recipe-file-check',
          child: FilledButton(
            onPressed: () => Navigator.of(context).pushNamed(
              NavigationOptions.recipeFileImportRoute,
              arguments: RecipeFileImportArguments(content.recipes),
            ),
            child: Text(s.recipeFileImportCheckAction),
          ),
        ),
        if (problems.isNotEmpty) ...[
          const SizedBox(height: 12),
          _errorColumnWithMessages(context, problems),
        ],
      ],
    );
  }

  String _recipeFileProblem(S s, RecipeFileProblem problem) {
    final name = problem.name ?? '';
    return switch (problem.kind) {
      RecipeFileProblemKind.fileTooLarge => s.recipeFileImportTooLarge(
        SchemaOrgRecipeParser.maxFileBytes ~/ (1024 * 1024),
      ),
      RecipeFileProblemKind.tooManyRecipes => s.recipeFileImportTooManyRecipes(
        SchemaOrgRecipeParser.maxRecipes,
      ),
      RecipeFileProblemKind.notARecipe => s.recipeFileImportNotARecipe(
        problem.entry,
      ),
      RecipeFileProblemKind.missingName => s.recipeFileImportMissingName(
        problem.entry,
      ),
      RecipeFileProblemKind.noIngredients => s.recipeFileImportNoIngredients(
        name,
      ),
      RecipeFileProblemKind.tooManyIngredients =>
        s.recipeFileImportTooManyIngredients(
          name,
          SchemaOrgRecipeParser.maxIngredients,
        ),
    };
  }

  Widget _errorRow(BuildContext context, String message) {
    return Row(
      children: [
        Icon(Icons.error, color: Theme.of(context).colorScheme.error),
        const SizedBox(width: 8),
        Expanded(child: Text(message)),
      ],
    );
  }

  /// Result-with-errors layout used by CSV and JSON imports. The top row is
  /// the success summary (X imported), and beneath it any per-entry parse
  /// errors are listed so the user can see exactly which inputs were
  /// rejected. [errors] may be empty, in which case only the summary
  /// row renders.
  Widget _successColumnWithErrors(
    BuildContext context,
    String summary,
    List<String> errors, {
    List<MissingRecipePhoto> missingPhotos = const [],
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.check_circle,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(summary)),
          ],
        ),
        if (errors.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final err in errors)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                err,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
            ),
        ],
        if (missingPhotos.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(S.of(context).importRecipePhotosMissingLabel),
          const SizedBox(height: 4),
          for (final missing in missingPhotos)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${missing.recipeName}: '
                '${recipePhotoProblemText(S.of(context), missing.problem)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ],
    );
  }

  /// All entries failed — show the parse errors as a list rather than a
  /// single message, so the user can fix each one without guessing which
  /// row of the file tripped the importer.
  Widget _errorColumnWithMessages(
    BuildContext context,
    List<String> errors,
  ) {
    if (errors.isEmpty) {
      return _errorRow(context, S.of(context).csvImportErrorLabel);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final err in errors)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 18,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    err,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<bool?> _askAboutPhotos(List<String> hosts) async {
    // Closing this dialog while the file was being read cancels the import.
    if (!mounted) return null;
    final answer = await showDialog<bool>(
      context: context,
      builder: (_) => RecipePhotosDialog(hosts: hosts),
    );
    if (answer == true && mounted) setState(() => _downloadingPhotos = true);
    return answer;
  }
}
