import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/opened_file_service.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/opened_import_file.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/export_import_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/export_import_error_text.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/import_custom_food_data_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Shows the import dialog for files other apps open with this one (#621).
///
/// Owned by the main screen, which exists only once the storage is open and
/// onboarding is done; until then the file waits on the platform side. The
/// dialog goes on top of whatever is open, so a form below keeps its text.
/// Nothing is imported before the user says so in the dialog.
class OpenedFileImports {
  final State _owner;

  OpenedFile? _shown;
  OpenedFile? _next;

  OpenedFileImports(this._owner);

  void start() {
    OpenedFileService.listen(_check);
    _check();
  }

  void stop() {
    OpenedFileService.stopListening(_check);
    _next?.delete();
    _next = null;
  }

  Future<void> _check() async {
    final file = await OpenedFileService.take();
    if (file == null) return;
    if (!_owner.mounted) {
      file.delete();
      return;
    }
    final shown = _shown;
    if (shown == null) return _show(file);
    if (shown.source == file.source) {
      // The same file delivered twice: its dialog is already open.
      file.delete();
      return;
    }
    _next?.delete();
    _next = file;
  }

  Future<void> _show(OpenedFile opened) async {
    _shown = opened;
    try {
      final (:file, :problem) = OpenedImportInspector.inspect(opened);
      await showDialog<void>(
        context: _owner.context,
        builder: (context) {
          if (file == null) return _problemDialog(context, problem);
          return switch (file.kind) {
            OpenedImportKind.appDataJson ||
            OpenedImportKind.appDataCsv => ExportImportDialog(openedFile: file),
            OpenedImportKind.foodDataJson => ImportCustomFoodDataDialog(
              openedFile: file,
            ),
          };
        },
      );
    } finally {
      opened.delete();
      _shown = null;
    }
    final next = _next;
    _next = null;
    if (next == null) return;
    if (!_owner.mounted) return next.delete();
    await _show(next);
  }

  Widget _problemDialog(BuildContext context, OpenedFileProblem? problem) {
    return AlertDialog(
      title: Text(
        S.of(context).exportImportAppDataLabel,
        overflow: TextOverflow.ellipsis,
        maxLines: 2,
      ),
      content: Text(
        problem == OpenedFileProblem.tooLarge
            ? S.of(context).openedFileTooLargeLabel
            : exportImportErrorText(
                S.of(context),
                ExportImportFailureReason.unreadableOrWrongFormat,
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.of(context).dialogOKLabel),
        ),
      ],
    );
  }
}
