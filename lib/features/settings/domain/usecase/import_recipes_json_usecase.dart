import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/json_recipe_importer.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart'
    show PickImportFile;

class ImportRecipesJsonResult {
  final int imported;
  final int skippedRecipes;
  final List<String> errorMessages;

  /// Set when the file came from another app. Nothing of it is saved: its
  /// ingredients are text, and the user matches them to foods first (#503).
  final RecipeFileContent? toReview;

  const ImportRecipesJsonResult({
    required this.imported,
    required this.skippedRecipes,
    required this.errorMessages,
    this.toReview,
  });

  const ImportRecipesJsonResult.toReview(RecipeFileContent this.toReview)
    : imported = 0,
      skippedRecipes = 0,
      errorMessages = const [];
}

Future<PlatformFile?> _pickJsonFile() => FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );

/// Picks a `.json` file from disk, validates the content via
/// [JsonRecipeImporter.parse], and persists each successfully-parsed
/// recipe via [SaveRecipeUseCase] — symmetric with
/// [ImportRecipesCsvUsecase] so the UI can treat both import paths
/// identically.
///
/// A file another recipe manager wrote is only read
/// ([SchemaOrgRecipeParser]) and handed back in
/// [ImportRecipesJsonResult.toReview].
class ImportRecipesJsonUsecase {
  final SaveRecipeUseCase _saveRecipeUseCase;

  /// Seam for tests: `FilePicker.pickFile` is static and needs a platform
  /// channel, so the picker outcomes plus the save-side wiring (#1139:
  /// `totalWeightOverridden` threading) can only be driven from here.
  final PickImportFile _pickFile;

  ImportRecipesJsonUsecase(
    this._saveRecipeUseCase, {
    PickImportFile pickFile = _pickJsonFile,
  }) : _pickFile = pickFile;

  /// Returns null when the user cancelled the file picker.
  Future<ImportRecipesJsonResult?> importFromPickedFile() async {
    final picked = await _pickFile();
    if (picked == null || picked.path == null) {
      return null;
    }

    return importFromFile(picked.path!);
  }

  /// [importFromPickedFile] for a file that is already chosen (#621).
  Future<ImportRecipesJsonResult> importFromFile(String path) async {
    final file = File(path);
    if (await file.length() > SchemaOrgRecipeParser.maxFileBytes) {
      return const ImportRecipesJsonResult.toReview(
        RecipeFileContent(
          recipes: [],
          problems: [RecipeFileProblem(RecipeFileProblemKind.fileTooLarge)],
        ),
      );
    }
    final content = await file.readAsString(encoding: utf8);

    final fromOtherApp = SchemaOrgRecipeParser.parse(content);
    if (fromOtherApp != null) {
      return ImportRecipesJsonResult.toReview(fromOtherApp);
    }

    final parseResult = JsonRecipeImporter.parse(content);

    for (final imported in parseResult.recipes) {
      // SaveRecipeUseCase recomputes nutrition on save, matching the CSV
      // and recipe-builder paths so values land identical regardless of
      // entry point. `totalWeightOverridden` is threaded through so an
      // explicit `totalWeight` in the JSON survives the recompute instead
      // of collapsing back to the ingredient sum (#1139).
      await ExportImportFailure.guard(
        ExportImportFailureReason.importIncomplete,
        'Could not save an imported recipe',
        () => _saveRecipeUseCase.save(
          imported.recipe,
          totalWeightOverridden: imported.totalWeightOverridden,
        ),
      );
    }

    return ImportRecipesJsonResult(
      imported: parseResult.recipes.length,
      skippedRecipes: parseResult.errors.length,
      errorMessages: parseResult.errors,
    );
  }
}
