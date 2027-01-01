import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/json_recipe_importer.dart';
import 'package:opennutritracker/core/utils/recipe_photo_downloader.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart'
    show PickImportFile;

/// A recipe that was imported without the photo its file links to.
typedef MissingRecipePhoto = ({String recipeName, RecipePhotoProblem problem});

/// Asks whether to download the photos a file links to from [hosts]: true to
/// download them, false to import the recipes without, null to cancel.
typedef AskAboutRecipePhotos = Future<bool?> Function(List<String> hosts);

class ImportRecipesJsonResult {
  final int imported;
  final int skippedRecipes;
  final List<String> errorMessages;
  final List<MissingRecipePhoto> missingPhotos;

  /// Set when the file came from another app. Nothing of it is saved: its
  /// ingredients are text, and the user matches them to foods first (#503).
  final RecipeFileContent? toReview;

  const ImportRecipesJsonResult({
    required this.imported,
    required this.skippedRecipes,
    required this.errorMessages,
    this.missingPhotos = const [],
    this.toReview,
  });

  const ImportRecipesJsonResult.toReview(RecipeFileContent this.toReview)
    : imported = 0,
      skippedRecipes = 0,
      errorMessages = const [],
      missingPhotos = const [];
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
  static final _log = Logger('ImportRecipesJsonUsecase');

  final SaveRecipeUseCase _saveRecipeUseCase;

  /// Seam for tests: `FilePicker.pickFile` is static and needs a platform
  /// channel, so the picker outcomes plus the save-side wiring (#1139:
  /// `totalWeightOverridden` threading) can only be driven from here.
  final PickImportFile _pickFile;

  final RecipePhotoDownloader _photoDownloader;

  /// How long all photos of one file may take together. The limit per photo
  /// alone would let a long list of slow links hold the import up for hours.
  final Duration _photoBudget;

  ImportRecipesJsonUsecase(
    this._saveRecipeUseCase, {
    PickImportFile pickFile = _pickJsonFile,
    RecipePhotoDownloader? photoDownloader,
    Duration photoBudget = const Duration(minutes: 2),
  }) : _pickFile = pickFile,
       _photoDownloader = photoDownloader ?? RecipePhotoDownloader(),
       _photoBudget = photoBudget;

  /// Returns null when the user cancelled the file picker or the question
  /// about photos; nothing is saved then.
  ///
  /// No photo is downloaded unless [askAboutPhotos] answers true (#1140).
  Future<ImportRecipesJsonResult?> importFromPickedFile({
    AskAboutRecipePhotos? askAboutPhotos,
  }) async {
    final picked = await _pickFile();
    if (picked == null || picked.path == null) {
      return null;
    }

    return importFromFile(picked.path!, askAboutPhotos: askAboutPhotos);
  }

  /// [importFromPickedFile] for a file that is already chosen (#621).
  Future<ImportRecipesJsonResult?> importFromFile(
    String path, {
    AskAboutRecipePhotos? askAboutPhotos,
  }) async {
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

    final hosts = {
      for (final imported in parseResult.recipes) ?imported.photoUrl?.host,
    };
    var downloadPhotos = false;
    if (hosts.isNotEmpty && askAboutPhotos != null) {
      final answer = await askAboutPhotos(hosts.toList());
      if (answer == null) return null;
      downloadPhotos = answer;
    }

    final missingPhotos = <MissingRecipePhoto>[];
    final photoTime = Stopwatch();
    for (final imported in parseResult.recipes) {
      var recipe = imported.recipe;
      String? imagePath;

      final photoUrl = imported.photoUrl;
      if (imported.photoUrlInvalid) {
        missingPhotos.add((
          recipeName: recipe.name,
          problem: RecipePhotoProblem.invalidUrl,
        ));
      } else if (downloadPhotos && photoUrl != null) {
        photoTime.start();
        try {
          imagePath = await _fetchPhoto(
            recipe.id,
            photoUrl,
            _photoBudget - photoTime.elapsed,
          );
          recipe = recipe.copyWith(imagePath: imagePath);
        } on RecipePhotoException catch (error) {
          missingPhotos.add((recipeName: recipe.name, problem: error.problem));
        }
        photoTime.stop();
      }

      // SaveRecipeUseCase recomputes nutrition on save, matching the CSV
      // and recipe-builder paths so values land identical regardless of
      // entry point. `totalWeightOverridden` is threaded through so an
      // explicit `totalWeight` in the JSON survives the recompute instead
      // of collapsing back to the ingredient sum (#1139).
      try {
        await ExportImportFailure.guard(
          ExportImportFailureReason.importIncomplete,
          'Could not save an imported recipe',
          () => _saveRecipeUseCase.save(
            recipe,
            totalWeightOverridden: imported.totalWeightOverridden,
          ),
        );
      } catch (_) {
        // No recipe, so nothing would ever show or remove its photo.
        if (imagePath != null) await _discard(imagePath);
        rethrow;
      }
    }

    return ImportRecipesJsonResult(
      imported: parseResult.recipes.length,
      skippedRecipes: parseResult.errors.length,
      errorMessages: parseResult.errors,
      missingPhotos: missingPhotos,
    );
  }

  /// Downloads the photo at [url] and stores it as [recipeId]'s, the way a
  /// photo picked in the recipe editor is. Returns its relative path. Throws
  /// only [RecipePhotoException], and leaves no file behind when it does.
  Future<String> _fetchPhoto(String recipeId, Uri url, Duration within) async {
    if (within <= Duration.zero) {
      throw const RecipePhotoException(RecipePhotoProblem.timedOut);
    }
    final bytes = await _photoDownloader.download(url, within: within);

    Directory? tempDir;
    try {
      tempDir = await Directory.systemTemp.createTemp('recipe_photo_');
      final source = File('${tempDir.path}/download');
      await source.writeAsBytes(bytes, flush: true);
      return await UserImageStorage.importFrom(
        kind: UserImageKind.recipe,
        ownerId: recipeId,
        sourcePath: source.path,
      );
    } catch (error, stackTrace) {
      _log.warning('Could not store a recipe photo', error, stackTrace);
      // A full disk can leave half a file at the destination.
      await _discard(
        UserImageStorage.relativePathFor(UserImageKind.recipe, recipeId),
      );
      throw const RecipePhotoException(RecipePhotoProblem.failed);
    } finally {
      try {
        await tempDir?.delete(recursive: true);
      } catch (_) {
        // The system clears its temporary directory itself.
      }
    }
  }

  static Future<void> _discard(String imagePath) async {
    try {
      await UserImageStorage.delete(imagePath);
    } catch (error, stackTrace) {
      _log.warning('Could not remove a recipe photo', error, stackTrace);
    }
  }
}
