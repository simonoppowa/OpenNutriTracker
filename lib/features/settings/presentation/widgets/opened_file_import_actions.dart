import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// One way to import the opened file.
typedef OpenedFileImportAction = ({
  String identifier,
  String label,
  ExportImportEvent event,
});

/// The buttons of an import dialog that was opened for one file (#621).
///
/// The file is already chosen, so nothing asks again before a second import,
/// and importing a meals file twice logs every meal twice. The import
/// buttons are therefore off while an import runs and gone once one
/// succeeded; after a failed one they are back. While it runs the dialog also
/// stays open: closing would not stop the import, and the screens reload only
/// from the dialog.
class OpenedFileImportActions extends StatefulWidget {
  final ExportImportBloc bloc;
  final List<OpenedFileImportAction> imports;

  const OpenedFileImportActions({
    super.key,
    required this.bloc,
    required this.imports,
  });

  @override
  State<OpenedFileImportActions> createState() =>
      _OpenedFileImportActionsState();
}

class _OpenedFileImportActionsState extends State<OpenedFileImportActions> {
  /// Set with the tap: the loading state only follows a moment later. Stays
  /// set after a success, for a tap that lands before the buttons are gone.
  bool _blocked = false;

  static bool _isImported(ExportImportState state) =>
      state is ExportImportSuccess ||
      state is JsonImportResultState ||
      state is RecipeJsonImportResultState;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ExportImportBloc, ExportImportState>(
      bloc: widget.bloc,
      listener: (context, state) => setState(
        () =>
            _blocked = state is ExportImportLoadingState || _isImported(state),
      ),
      builder: (context, state) {
        final imported = _isImported(state);
        final running = _blocked && !imported;
        return PopScope(
          canPop: !running,
          child: OverflowBar(
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: running ? null : () => Navigator.of(context).pop(),
                child: Text(
                  imported
                      ? S.of(context).dialogCloseLabel
                      : S.of(context).dialogCancelLabel,
                ),
              ),
              if (!imported)
                for (final import in widget.imports)
                  Semantics(
                    identifier: import.identifier,
                    child: TextButton(
                      onPressed: _blocked ? null : () => _start(import.event),
                      child: Text(import.label),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }

  void _start(ExportImportEvent event) {
    if (_blocked) return;
    setState(() => _blocked = true);
    widget.bloc.add(event);
  }
}
