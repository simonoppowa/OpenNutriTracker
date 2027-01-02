import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:opennutritracker/core/l10n/app_locales.dart';
import 'package:opennutritracker/core/presentation/widgets/data_files_copy_dialog.dart';
import 'package:opennutritracker/core/utils/data_files_copy.dart';
import 'package:opennutritracker/core/utils/hive_box_recovery.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/startup_failure.dart';
import 'package:opennutritracker/generated/l10n.dart';

class StorageRecoveryApp extends StatelessWidget {
  const StorageRecoveryApp({
    required this.errorCode,
    required this.onRetry,
    this.onSaveFiles,
    this.backupFolders = const [],
    this.damagedBoxes = const [],
    this.onRecover,
    this.startupFailure,
    super.key,
  });

  /// Computed once: WidgetsApp compares the list by identity.
  static final _locales = appLocales(S.supportedLocales);

  final String errorCode;
  final Future<void> Function() onRetry;

  /// Saves a copy of the data files. Its result is null when the user closed
  /// the save dialog. Without it the screen has no button for a copy.
  final Future<SavedDataFiles?> Function()? onSaveFiles;

  /// Folders holding copies from repairs, including those before a restart:
  /// with any, the data files may have been changed. Null when unknown.
  final List<String>? backupFolders;

  /// The boxes [onRecover] would repair, shown before the user confirms.
  final List<DamagedHiveBox> damagedBoxes;

  /// Repairs [damagedBoxes]. Only given for `hive_box_damaged_at_end` and
  /// `hive_box_damaged`; never for a possible wrong key.
  final Future<HiveRecoveryResult> Function()? onRecover;

  /// Set when the app could not start for a reason that says nothing about
  /// the data: the screen then does not mention damage or data files.
  final StartupFailure? startupFailure;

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
        backupFolders: backupFolders,
        damagedBoxes: damagedBoxes,
        onRecover: onRecover,
        startupFailure: startupFailure,
      ),
    );
  }
}

class _StorageRecoveryScreen extends StatefulWidget {
  const _StorageRecoveryScreen({
    required this.errorCode,
    required this.onRetry,
    required this.onSaveFiles,
    required this.backupFolders,
    required this.damagedBoxes,
    required this.onRecover,
    required this.startupFailure,
  });

  final String errorCode;
  final Future<void> Function() onRetry;
  final Future<SavedDataFiles?> Function()? onSaveFiles;
  final List<String>? backupFolders;
  final List<DamagedHiveBox> damagedBoxes;
  final Future<HiveRecoveryResult> Function()? onRecover;
  final StartupFailure? startupFailure;

  @override
  State<_StorageRecoveryScreen> createState() => _StorageRecoveryScreenState();
}

class _StorageRecoveryScreenState extends State<_StorageRecoveryScreen> {
  bool _retrying = false;
  bool _recovering = false;
  String? _recoverError;

  /// Folders holding the files as they were before a repair started from
  /// this screen changed them, on top of the ones it was opened with.
  final _backupFolders = <String>{};

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() {
      _retrying = true;
      _recoverError = null;
    });
    try {
      await widget.onRetry();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _confirmAndRecover() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Repair the damaged data?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final repair in HiveBoxRepair.values)
                ..._describeRepair(S.of(context), repair),
              const Text('The damaged files are copied on this device first.'),
            ],
          ),
        ),
        actions: [
          Semantics(
            identifier: 'storage-recovery-cancel',
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
          ),
          Semantics(
            identifier: 'storage-recovery-confirm',
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Copy and repair'),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _recover();
  }

  Future<void> _recover() async {
    if (_recovering || _retrying) return;
    setState(() {
      _recovering = true;
      _recoverError = null;
    });
    try {
      final result = await widget.onRecover!();
      _backupFolders.add(_folderName(result.backupDirectory));
    } catch (error) {
      // Any other error came before the first box was changed.
      if (error is HiveRecoveryInterruptedException) {
        _backupFolders.add(_folderName(error.backupDirectory));
      }
      if (mounted) {
        setState(() {
          _recovering = false;
          _recoverError = _isDiskFull(error)
              ? 'Repair failed: there is not enough free space to copy the '
                    'damaged files. Free up some space on this device and try '
                    'again.'
              : 'Repair failed: $error';
        });
      }
      return;
    }
    if (mounted) setState(() => _recovering = false);
    await _retry();
  }

  /// The boxes that get [repair], each with what it keeps, and what is lost.
  List<Widget> _describeRepair(S s, HiveBoxRepair repair) {
    final boxes = widget.damagedBoxes.where((box) => box.repair == repair);
    if (boxes.isEmpty) return const [];
    return [
      for (final box in boxes)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            repair == HiveBoxRepair.reset ? _label(box) : _describe(box),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(switch (repair) {
          HiveBoxRepair.cutEnd =>
            'Everything saved after the damage is lost. Entries you '
                'changed or deleted since then may return as they were.',
          HiveBoxRepair.dropDamaged => s.storageRecoveryDamagedEntriesLost,
          HiveBoxRepair.reset => s.storageRecoverySearchResultsLost,
        }),
      ),
      // Without its date a saved result counts as old, and without the
      // language kept among the dates all of them are dropped.
      if (repair != HiveBoxRepair.reset &&
          boxes.any((box) => box.name == _searchDatesBox))
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(s.storageRecoverySearchResultsMayClear),
        ),
      if (boxes.any((box) => box.name == _profileBox))
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(s.storageRecoveryProfileMayBeMissing),
        ),
    ];
  }

  static final _profileBox = HiveDBProvider.profileBoxName.toLowerCase();
  static final _searchDatesBox = HiveDBProvider.cachedOffMealTimestampsBoxName
      .toLowerCase();

  /// What happened to the files so far, ending in a space unless empty.
  String get _fileState {
    final folders = {...?widget.backupFolders, ..._backupFolders};
    if (folders.isNotEmpty) {
      return 'A repair of your data files was started. A backup copy of the '
          'damaged files was kept in ${folders.join(', ')}. ';
    }
    return widget.backupFolders == null
        ? ''
        : 'Your data files have not been changed. ';
  }

  String get _title => widget.startupFailure == null
      ? 'Your local data could not be opened safely'
      : S.of(context).startupFailedTitle;

  String get _message {
    final s = S.of(context);
    return switch (widget.startupFailure) {
      null =>
        '${_fileState}Try again. If the problem persists, '
            'contact support before clearing the app data or reinstalling.',
      StartupFailure.diskFull =>
        '${s.startupFailedDiskFull} ${s.startupFailedMessage}',
      StartupFailure.unknownRecordType =>
        '${s.startupFailedUnknownData} ${s.startupFailedMessage}',
      _ => s.startupFailedMessage,
    };
  }

  /// ENOSPC, which has the same number on Android and iOS.
  static bool _isDiskFull(Object error) =>
      error is FileSystemException && error.osError?.errorCode == 28;

  static String _folderName(String path) => path.split('/').last;

  static String _label(DamagedHiveBox box) {
    // Boxes of any profile but the first are named `<base>_<suffix>`.
    final parts = box.name.split('_');
    final label = _boxLabels[parts.first] ?? parts.first;
    return parts.length > 1 ? '$label (additional profile)' : label;
  }

  static String _describe(DamagedHiveBox box) {
    final entries = box.keptEntries == 1
        ? '1 entry'
        : '${box.keptEntries} entries';
    final percent = box.keptBytes * 100 ~/ box.totalBytes;
    final share = percent == 0 ? 'less than 1%' : 'about $percent%';
    return '${_label(box)}: keeps $entries, $share of the file';
  }

  /// What each box holds, by its name on disk (lower case).
  static final _boxLabels = {
    HiveDBProvider.configBoxName: 'Nutrition goals',
    HiveDBProvider.intakeBoxName: 'Food diary',
    HiveDBProvider.userActivityBoxName: 'Activities',
    HiveDBProvider.userBoxName: 'Body data',
    HiveDBProvider.trackedDayBoxName: 'Daily totals',
    HiveDBProvider.customMealBoxName: 'Custom meals',
    HiveDBProvider.recipeBoxName: 'Recipes',
    HiveDBProvider.cachedOffMealBoxName: 'Saved search results',
    HiveDBProvider.cachedOffMealTimestampsBoxName: 'Search result dates',
    HiveDBProvider.customActivityTemplateBoxName: 'Activity templates',
    HiveDBProvider.weightLogBoxName: 'Weight history',
    HiveDBProvider.waistLogBoxName: 'Waist history',
    HiveDBProvider.hipLogBoxName: 'Hip history',
    HiveDBProvider.bodyFatLogBoxName: 'Body fat history',
    HiveDBProvider.waterIntakeBoxName: 'Water log',
    HiveDBProvider.fastingBoxName: 'Fasting sessions',
    HiveDBProvider.favouriteMealBoxName: 'Favourites',
    HiveDBProvider.preparedFoodBoxName: 'Prepared food',
    HiveDBProvider.hiddenRecentBoxName: 'Foods removed from Recently',
    HiveDBProvider.keptBarcodeBoxName: 'Barcodes to look up later',
    HiveDBProvider.customTrackerBoxName: 'Custom trackers',
    HiveDBProvider.customTrackerEventBoxName: 'Custom tracker entries',
    HiveDBProvider.profileBoxName: 'Profiles',
    HiveDBProvider.appConfigBoxName: 'App settings',
  }.map((name, label) => MapEntry(name.toLowerCase(), label));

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
                    widget.startupFailure == null
                        ? Icons.storage_rounded
                        : Icons.error_outline_rounded,
                    size: 64,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _title,
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(_message, textAlign: TextAlign.center),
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
                      onPressed: _retrying || _recovering ? null : _retry,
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
                        onPressed: _retrying || _recovering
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
                  if (widget.onRecover != null) ...[
                    const SizedBox(height: 24),
                    Semantics(
                      identifier: 'storage-recovery-keep-intact',
                      child: OutlinedButton.icon(
                        onPressed: _retrying || _recovering
                            ? null
                            : _confirmAndRecover,
                        icon: _recovering
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.healing_rounded),
                        label: Text(
                          widget.damagedBoxes.isNotEmpty &&
                                  widget.damagedBoxes.every(
                                    (box) => box.repair == HiveBoxRepair.reset,
                                  )
                              ? S.of(context).storageRecoveryClearSearchResults
                              : 'Repair and keep the readable data',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'A copy of the damaged files is kept on this device.',
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    if (_recoverError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _recoverError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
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
