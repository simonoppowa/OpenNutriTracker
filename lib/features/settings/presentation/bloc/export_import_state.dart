part of 'export_import_bloc.dart';

abstract class ExportImportState extends Equatable {
  const ExportImportState();
}

class ExportImportInitial extends ExportImportState {
  @override
  List<Object?> get props => [];
}

class ExportImportLoadingState extends ExportImportState {
  @override
  List<Object?> get props => [];
}

class ExportImportSuccess extends ExportImportState {
  /// The name an export was saved under, when the platform reported one.
  /// It can differ from the name offered in the save dialog, because
  /// Android renames a file that would replace an existing one (#763).
  /// Null for imports and sample downloads.
  final String? savedFileName;

  const ExportImportSuccess({this.savedFileName});

  @override
  List<Object?> get props => [savedFileName];
}

/// An export, import or sample download failed, for [reason].
///
/// Never carries [ExportImportFailureReason.cancelled]: a dismissed picker
/// is not a failure, and the bloc returns to [ExportImportInitial] for it
/// instead (#1103).
class ExportImportError extends ExportImportState {
  final ExportImportFailureReason reason;

  const ExportImportError(this.reason)
    : assert(
        reason != ExportImportFailureReason.cancelled,
        'A cancelled picker is not an error; emit ExportImportInitial',
      );

  @override
  List<Object?> get props => [reason];
}

/// CSV import finished with at least one meal saved. [imported] is the
/// number of meals saved; [skipped] is the number of rows that failed
/// validation, and [errorMessages] says why for each of them;
/// [anyHadBarcode] is true when at least one imported meal had a barcode
/// (used to nudge the user to contribute back to Open Food Facts).
class CsvImportResultState extends ExportImportState {
  final int imported;
  final int skipped;
  final List<String> errorMessages;
  final bool anyHadBarcode;

  const CsvImportResultState({
    required this.imported,
    required this.skipped,
    required this.errorMessages,
    required this.anyHadBarcode,
  });

  @override
  List<Object?> get props => [imported, skipped, errorMessages, anyHadBarcode];
}

/// A meal or recipe CSV import saved nothing. [errorMessages] says why, and
/// is empty when the file could not be read or has no rows under its header.
class CsvImportErrorState extends ExportImportState {
  final List<String> errorMessages;

  const CsvImportErrorState(this.errorMessages);

  @override
  List<Object?> get props => [errorMessages];
}

/// Result of a recipe CSV import that saved at least one recipe. [imported]
/// is the number of recipes saved; [skipped] is the number of rows that
/// failed validation, and [errorMessages] says why for each of them.
class RecipeCsvImportResultState extends ExportImportState {
  final int imported;
  final int skipped;
  final List<String> errorMessages;

  const RecipeCsvImportResultState({
    required this.imported,
    required this.skipped,
    required this.errorMessages,
  });

  @override
  List<Object?> get props => [imported, skipped, errorMessages];
}

/// JSON meals import finished with at least one entry written (#181).
/// Symmetric with [CsvImportResultState]. [imported] is the number of
/// intakes saved; [savedAsCustomMeals] is how many of those entries also
/// landed in the saved-meals box (an import of an already-saved meal
/// name is deduped, so this count is <= imported); [errorMessages] is
/// the per-entry parse problems the user should see (may be empty).
class JsonImportResultState extends ExportImportState {
  final int imported;
  final int savedAsCustomMeals;
  final List<String> errorMessages;

  const JsonImportResultState({
    required this.imported,
    required this.savedAsCustomMeals,
    required this.errorMessages,
  });

  @override
  List<Object?> get props => [imported, savedAsCustomMeals, errorMessages];
}

/// JSON meals import produced no successful entries — every entry failed
/// validation or the JSON itself was malformed.
class JsonImportErrorState extends ExportImportState {
  final List<String> errorMessages;

  const JsonImportErrorState(this.errorMessages);

  @override
  List<Object?> get props => [errorMessages];
}

/// Result of a recipe JSON import. Mirrors [RecipeCsvImportResultState].
class RecipeJsonImportResultState extends ExportImportState {
  final int imported;
  final int skipped;
  final List<String> errorMessages;

  /// Recipes that were imported without the photo they link to (#1140).
  final List<MissingRecipePhoto> missingPhotos;

  const RecipeJsonImportResultState({
    required this.imported,
    required this.skipped,
    required this.errorMessages,
    this.missingPhotos = const [],
  });

  @override
  List<Object?> get props => [imported, skipped, errorMessages, missingPhotos];
}

/// Recipe JSON import produced no successful recipes.
class RecipeJsonImportErrorState extends ExportImportState {
  final List<String> errorMessages;

  const RecipeJsonImportErrorState(this.errorMessages);

  @override
  List<Object?> get props => [errorMessages];
}

/// The picked file holds recipes from another app. None is saved; the user
/// opens them to match their ingredients (#503).
class RecipeFileReviewState extends ExportImportState {
  final RecipeFileContent content;

  const RecipeFileReviewState(this.content);

  @override
  List<Object?> get props => [content];
}
