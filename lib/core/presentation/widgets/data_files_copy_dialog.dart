import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/data_files_copy.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Explains what a copy of the data files is good for, then runs [save] and
/// says how it went. Modal until then, so nothing can open or repair the
/// boxes while they are being read.
Future<void> showDataFilesCopyDialog(
  BuildContext context,
  Future<SavedDataFiles?> Function() save,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _DataFilesCopyDialog(save: save),
);

class _DataFilesCopyDialog extends StatefulWidget {
  const _DataFilesCopyDialog({required this.save});

  final Future<SavedDataFiles?> Function() save;

  @override
  State<_DataFilesCopyDialog> createState() => _DataFilesCopyDialogState();
}

class _DataFilesCopyDialogState extends State<_DataFilesCopyDialog> {
  static final _log = Logger('DataFilesCopyDialog');

  bool _saving = false;
  SavedDataFiles? _saved;
  Object? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    SavedDataFiles? saved;
    Object? failure;
    try {
      saved = await widget.save();
    } catch (error, stackTrace) {
      _log.warning('Could not save the data files.', error, stackTrace);
      failure = error;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = saved;
      _error = failure;
    });
  }

  String _errorText(S s, Object error) => switch (error) {
    DataFilesCopyException(failure: DataFilesCopyFailure.noFiles) =>
      s.dataFilesCopyNoFilesError,
    DataFilesCopyException(failure: DataFilesCopyFailure.unreadable) =>
      s.dataFilesCopyUnreadableError,
    DataFilesCopyException(
      failure: DataFilesCopyFailure.tooLarge,
      :final bytes,
    ) =>
      s.dataFilesCopyTooLargeError(_size(s, bytes)),
    _ => s.exportImportErrorWriteFailedLabel,
  };

  /// In the decimal units Android and iOS show for files.
  static String _size(S s, int bytes) => bytes < 1000 * 1000
      ? s.fileSizeKilobytes('${(bytes / 1000).ceil()}')
      : s.fileSizeMegabytes(
          NumberFormat('0.0', s.localeName).format(bytes / 1000000),
        );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final saved = _saved;
    final error = _error;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: Text(s.storageRecoverySaveFilesLabel),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (saved == null) ...[
              Text(s.dataFilesCopyDescription),
              Text(s.dataFilesCopyKeyWarning),
              Text(s.dataFilesCopyPrivacyNote),
            ] else ...[
              Text(s.dataFilesCopySavedLabel(_size(s, saved.bytes))),
              if (saved.missing.isNotEmpty)
                Text(s.dataFilesCopyMissingLabel(saved.missing.join(', '))),
              Text(s.dataFilesCopyKeyWarning),
            ],
            if (_saving) const Center(child: CircularProgressIndicator()),
            if (error != null)
              Text(
                _errorText(s, error),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Text(
              saved == null ? s.dialogCancelLabel : s.dialogCloseLabel,
            ),
          ),
          if (saved == null)
            Semantics(
              identifier: 'data-files-copy-save',
              child: TextButton(
                onPressed: _saving ? null : _save,
                child: Text(s.buttonSaveLabel),
              ),
            ),
        ],
      ),
    );
  }
}
