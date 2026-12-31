part of 'export_import_bloc.dart';

abstract class ExportImportEvent extends Equatable {
  const ExportImportEvent();
}

class ExportDataEvent extends ExportImportEvent {
  /// Which format the user picked from the export dialog's segmented
  /// control. Defaults to JSON because that's the canonical backup-and-
  /// restore format the app re-imports from.
  final ExportFormat format;

  /// The diary days to export, or null for all the app data.
  final DayRange? range;

  const ExportDataEvent({this.format = ExportFormat.json, this.range});

  @override
  List<Object?> get props => [format, range];
}

class ImportDataEvent extends ExportImportEvent {
  /// Which format the user picked from the export/import dialog's
  /// segmented control. Determines whether the import reads a JSON zip
  /// (canonical round-trip) or a CSV zip (one-way restore that does not
  /// include recipes — see [ExportDataUsecase] for the asymmetry).
  final ExportFormat format;

  /// A file another app opened with this one (#621), or null to let the
  /// user pick one.
  final String? filePath;

  const ImportDataEvent({this.format = ExportFormat.json, this.filePath});

  @override
  List<Object?> get props => [format, filePath];
}

/// User picked a CSV file to import as custom meals.
class ImportMealsCsvEvent extends ExportImportEvent {
  @override
  List<Object?> get props => [];
}

/// User picked a CSV file to import as recipes.
class ImportRecipesCsvEvent extends ExportImportEvent {
  @override
  List<Object?> get props => [];
}

/// User asked for a custom-meal CSV template to fill in.
class DownloadSampleCsvEvent extends ExportImportEvent {
  @override
  List<Object?> get props => [];
}

/// User asked for a recipe CSV template to fill in.
class DownloadSampleRecipesCsvEvent extends ExportImportEvent {
  @override
  List<Object?> get props => [];
}

/// User asked for a custom-meals JSON template to fill in.
class DownloadSampleJsonEvent extends ExportImportEvent {
  @override
  List<Object?> get props => [];
}

/// User asked for a recipe JSON template to fill in.
class DownloadSampleRecipesJsonEvent extends ExportImportEvent {
  @override
  List<Object?> get props => [];
}

/// User chose to import a JSON file as custom meals (#181).
class ImportMealsJsonEvent extends ExportImportEvent {
  /// A file another app opened with this one (#621), or null to let the
  /// user pick one.
  final String? filePath;

  const ImportMealsJsonEvent({this.filePath});

  @override
  List<Object?> get props => [filePath];
}

/// User chose to import a JSON file as recipes.
class ImportRecipesJsonEvent extends ExportImportEvent {
  /// A file another app opened with this one (#621), or null to let the
  /// user pick one.
  final String? filePath;

  /// Called when the file links to photos, before any is downloaded (#1140).
  final AskAboutRecipePhotos? askAboutPhotos;

  const ImportRecipesJsonEvent({this.filePath, this.askAboutPhotos});

  @override
  List<Object?> get props => [filePath];
}

/// Reset the bloc state — used when the Import dialog flips between CSV
/// and JSON segments so stale success/error chrome doesn't bleed across.
class ResetExportImportStateEvent extends ExportImportEvent {
  @override
  List<Object?> get props => [];
}
