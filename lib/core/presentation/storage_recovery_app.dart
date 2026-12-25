import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:opennutritracker/core/l10n/app_locales.dart';
import 'package:opennutritracker/core/presentation/widgets/data_files_copy_dialog.dart';
import 'package:opennutritracker/core/utils/data_files_copy.dart';
import 'package:opennutritracker/generated/l10n.dart';

class StorageRecoveryApp extends StatelessWidget {
  const StorageRecoveryApp({
    required this.errorCode,
    required this.onRetry,
    this.onSaveFiles,
    super.key,
  });

  /// Computed once: WidgetsApp compares the list by identity.
  static final _locales = appLocales(S.supportedLocales);

  final String errorCode;
  final Future<void> Function() onRetry;

  /// Saves a copy of the data files. Its result is null when the user closed
  /// the save dialog. Without it the screen has no button for a copy.
  final Future<SavedDataFiles?> Function()? onSaveFiles;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      // Follows the device: the language picked in the app is in a box.
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: _locales,
      home: _StorageRecoveryScreen(
        errorCode: errorCode,
        onRetry: onRetry,
        onSaveFiles: onSaveFiles,
      ),
    );
  }
}

class _StorageRecoveryScreen extends StatefulWidget {
  const _StorageRecoveryScreen({
    required this.errorCode,
    required this.onRetry,
    required this.onSaveFiles,
  });

  final String errorCode;
  final Future<void> Function() onRetry;
  final Future<SavedDataFiles?> Function()? onSaveFiles;

  @override
  State<_StorageRecoveryScreen> createState() => _StorageRecoveryScreenState();
}

class _StorageRecoveryScreenState extends State<_StorageRecoveryScreen> {
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await widget.onRetry();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onSaveFiles = widget.onSaveFiles;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.storage_rounded,
                    size: 64,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Your local data could not be opened safely',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Your data files have not been changed. Try again. If the problem persists, '
                    'contact support before clearing the app data or reinstalling.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Error code: ${widget.errorCode}',
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  Semantics(
                    identifier: 'storage-recovery-retry',
                    child: FilledButton.icon(
                      onPressed: _retrying ? null : _retry,
                      icon: _retrying
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                    ),
                  ),
                  if (onSaveFiles != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      identifier: 'storage-recovery-save-files',
                      child: TextButton.icon(
                        onPressed: _retrying
                            ? null
                            : () =>
                                  showDataFilesCopyDialog(context, onSaveFiles),
                        icon: const Icon(Icons.save_alt_rounded),
                        label: Text(
                          S.of(context).storageRecoverySaveFilesLabel,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
