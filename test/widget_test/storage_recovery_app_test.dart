import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/storage_recovery_app.dart';
import 'package:opennutritracker/core/utils/hive_box_recovery.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/generated/l10n.dart';

void main() {
  testWidgets('preserves the error code and retries bootstrap safely', (
    tester,
  ) async {
    final retryCompleter = Completer<void>();
    var retryCount = 0;

    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_wrong_key_or_corrupted',
        onRetry: () {
          retryCount++;
          return retryCompleter.future;
        },
      ),
    );

    expect(
      find.text('Your local data could not be opened safely'),
      findsOneWidget,
    );
    expect(
      find.text('Error code: hive_wrong_key_or_corrupted'),
      findsOneWidget,
    );

    await tester.tap(find.text('Retry'));
    await tester.pump();

    expect(retryCount, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );

    retryCompleter.complete();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  const repair = 'Repair and keep the readable data';
  const unchanged = 'Your data files have not been changed.';
  const DamagedHiveBox diary = (
    name: 'intakebox',
    keptBytes: 985,
    totalBytes: 1000,
    keptEntries: 612,
    repair: HiveBoxRepair.cutEnd,
  );

  Future<void> confirmRepair(WidgetTester tester) async {
    await tester.tap(find.text(repair));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy and repair'));
    await tester.pumpAndSettle();
  }

  testWidgets('names a damaged waist log in plain words (#1629)', (
    tester,
  ) async {
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async {},
        damagedBoxes: const [
          (
            name: 'waistlogbox',
            keptBytes: 985,
            totalBytes: 1000,
            keptEntries: 12,
            repair: HiveBoxRepair.cutEnd,
          ),
        ],
        onRecover: () async => throw UnimplementedError(),
      ),
    );

    await tester.tap(find.text(repair));
    await tester.pumpAndSettle();

    expect(find.textContaining('Waist history'), findsWidgets);
    expect(find.textContaining('waistlogbox'), findsNothing);
  });

  testWidgets('names a damaged hip log in plain words (#1629)', (tester) async {
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async {},
        damagedBoxes: const [
          (
            name: 'hiplogbox',
            keptBytes: 985,
            totalBytes: 1000,
            keptEntries: 12,
            repair: HiveBoxRepair.cutEnd,
          ),
        ],
        onRecover: () async => throw UnimplementedError(),
      ),
    );

    await tester.tap(find.text(repair));
    await tester.pumpAndSettle();

    expect(find.textContaining('Hip history'), findsWidgets);
    expect(find.textContaining('hiplogbox'), findsNothing);
  });

  testWidgets('offers no repair for a possible wrong key', (tester) async {
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_wrong_key_or_corrupted',
        onRetry: () async {},
      ),
    );

    expect(find.text(repair), findsNothing);
    expect(find.textContaining(unchanged), findsOneWidget);
  });

  testWidgets('every kind of stored data has a name', (tester) async {
    const names = [
      ...HiveDBProvider.perProfileBoxNames,
      ...HiveDBProvider.downloadedBoxNames,
      HiveDBProvider.customMealBoxName,
      HiveDBProvider.recipeBoxName,
      HiveDBProvider.customActivityTemplateBoxName,
      HiveDBProvider.profileBoxName,
      HiveDBProvider.appConfigBoxName,
    ];
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async {},
        damagedBoxes: [
          for (final name in names)
            (
              name: name.toLowerCase(),
              keptBytes: 985,
              totalBytes: 1000,
              keptEntries: 2,
              repair: HiveBoxRepair.cutEnd,
            ),
        ],
        onRecover: () async => (backupDirectory: '', boxNames: <String>[]),
      ),
    );
    await tester.tap(find.text(repair));
    await tester.pumpAndSettle();

    for (final name in names) {
      expect(find.textContaining(name.toLowerCase()), findsNothing);
    }
  });

  testWidgets('names the affected data and how much is kept, and repairs '
      'nothing when cancelled', (tester) async {
    final calls = <String>[];

    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async => calls.add('retry'),
        damagedBoxes: const [
          diary,
          (
            name: 'waterintakebox_abc123',
            keptBytes: 5,
            totalBytes: 1000,
            keptEntries: 1,
            repair: HiveBoxRepair.cutEnd,
          ),
        ],
        onRecover: () async {
          calls.add('recover');
          return (backupDirectory: '', boxNames: <String>[]);
        },
      ),
    );
    await tester.tap(find.text(repair));
    await tester.pumpAndSettle();

    expect(
      find.text('Food diary: keeps 612 entries, about 98% of the file'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Water log (additional profile): keeps 1 entry, less than 1% of the '
        'file',
      ),
      findsOneWidget,
    );
    expect(calls, isEmpty);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(find.textContaining(unchanged), findsOneWidget);
  });

  testWidgets('says for each kind of repair what is lost', (tester) async {
    final s = await S.delegate.load(const Locale('en'));
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged',
        onRetry: () async {},
        damagedBoxes: const [
          (
            name: 'cachedoffmealbox',
            keptBytes: 0,
            totalBytes: 1000,
            keptEntries: 0,
            repair: HiveBoxRepair.reset,
          ),
          diary,
          (
            name: 'profilebox',
            keptBytes: 500,
            totalBytes: 1000,
            keptEntries: 1,
            repair: HiveBoxRepair.dropDamaged,
          ),
        ],
        onRecover: () async => (backupDirectory: '', boxNames: <String>[]),
      ),
    );
    await tester.tap(find.text(repair));
    await tester.pumpAndSettle();

    final texts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(SingleChildScrollView).last,
            matching: find.byType(Text),
          ),
        )
        .map((text) => text.data);
    expect(texts, [
      'Food diary: keeps 612 entries, about 98% of the file',
      'Everything saved after the damage is lost. Entries you changed or '
          'deleted since then may return as they were.',
      'Profiles: keeps 1 entry, about 50% of the file',
      s.storageRecoveryDamagedEntriesLost,
      s.storageRecoveryProfileMayBeMissing,
      'Saved search results',
      s.storageRecoverySearchResultsLost,
      'The damaged files are copied on this device first.',
    ]);
  });

  testWidgets('says that repairing the search result dates can clear the '
      'results too, in the device language', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('de')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final s = await S.delegate.load(const Locale('de'));
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged',
        onRetry: () async {},
        damagedBoxes: const [
          (
            name: 'cachedoffmealtimestampsbox',
            keptBytes: 900,
            totalBytes: 1000,
            keptEntries: 50,
            repair: HiveBoxRepair.dropDamaged,
          ),
        ],
        onRecover: () async => (backupDirectory: '', boxNames: <String>[]),
      ),
    );
    await tester.tap(find.text(repair));
    await tester.pumpAndSettle();

    final dialog = tester.element(find.byType(AlertDialog));
    expect(Localizations.localeOf(dialog), const Locale('de'));
    expect(find.text(s.storageRecoverySearchResultsMayClear), findsOneWidget);
  });

  testWidgets('when only downloaded data is damaged, the button says that it '
      'is cleared', (tester) async {
    final s = await S.delegate.load(const Locale('en'));
    var repairs = 0;
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged',
        onRetry: () async {},
        damagedBoxes: const [
          (
            name: 'cachedoffmealbox',
            keptBytes: 0,
            totalBytes: 1000,
            keptEntries: 0,
            repair: HiveBoxRepair.reset,
          ),
        ],
        onRecover: () async {
          repairs++;
          return (backupDirectory: '/a/damaged-1', boxNames: <String>[]);
        },
      ),
    );

    expect(find.text(repair), findsNothing);
    await tester.tap(find.text(s.storageRecoveryClearSearchResults));
    await tester.pumpAndSettle();
    expect(find.text(s.storageRecoverySearchResultsLost), findsOneWidget);
    expect(repairs, 0);
    await tester.tap(find.text('Copy and repair'));
    await tester.pumpAndSettle();
    expect(repairs, 1);
  });

  testWidgets('a confirmed repair retries, and a screen that comes back for '
      'another box names the backup', (tester) async {
    final calls = <String>[];

    // runApp, as bootstrap does: the screen must remember the repair when
    // bootstrap shows it again.
    runApp(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        damagedBoxes: const [diary],
        onRecover: () async {
          calls.add('recover');
          return (
            backupDirectory: '/data/app/damaged-1',
            boxNames: ['intakebox'],
          );
        },
        // What bootstrap does when another box cannot be opened.
        onRetry: () async {
          calls.add('retry');
          // Opening the boxes takes time; without it runApp's test version
          // would draw a frame inside the one that closes the dialog.
          await Future<void>.delayed(const Duration(milliseconds: 1));
          runApp(
            StorageRecoveryApp(
              errorCode: 'hive_wrong_key_or_corrupted',
              onRetry: () async {},
            ),
          );
        },
      ),
    );
    await tester.pump();

    expect(
      find.text('A copy of the damaged files is kept on this device.'),
      findsOneWidget,
    );
    await confirmRepair(tester);

    expect(calls, ['recover', 'retry']);
    expect(
      find.text('Error code: hive_wrong_key_or_corrupted'),
      findsOneWidget,
    );
    expect(find.textContaining(unchanged), findsNothing);
    expect(find.textContaining('was kept in damaged-1.'), findsOneWidget);
  });

  testWidgets('a repair that failed before any cut shows the error, does not '
      'retry and still says nothing changed', (tester) async {
    var retries = 0;

    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async => retries++,
        damagedBoxes: const [diary],
        onRecover: () async => throw StateError('disk full'),
      ),
    );
    await confirmRepair(tester);

    expect(find.text('Repair failed: Bad state: disk full'), findsOneWidget);
    expect(find.textContaining(unchanged), findsOneWidget);
    expect(retries, 0);
  });

  testWidgets('a repair interrupted while cutting no longer claims the files '
      'are unchanged', (tester) async {
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async {},
        damagedBoxes: const [diary],
        onRecover: () async => throw HiveRecoveryInterruptedException(
          '/data/app/damaged-1',
          StateError('no space'),
        ),
      ),
    );
    await confirmRepair(tester);

    expect(find.text('Repair failed: Bad state: no space'), findsOneWidget);
    expect(find.textContaining(unchanged), findsNothing);
    expect(find.textContaining('was kept in damaged-1.'), findsOneWidget);
  });

  testWidgets('Retry clears the error of an earlier repair', (tester) async {
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async {},
        damagedBoxes: const [diary],
        onRecover: () async => throw StateError('broken'),
      ),
    );
    await confirmRepair(tester);
    expect(find.textContaining('Repair failed'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Repair failed'), findsNothing);
  });

  testWidgets('a repair that ran out of space says so', (tester) async {
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async {},
        damagedBoxes: const [diary],
        onRecover: () async => throw const FileSystemException(
          'Cannot copy file',
          '/data/app/intakebox.hive',
          OSError('No space left on device', 28),
        ),
      ),
    );
    await confirmRepair(tester);

    expect(
      find.text(
        'Repair failed: there is not enough free space to copy the damaged '
        'files. Free up some space on this device and try again.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining(unchanged), findsOneWidget);
  });
}
