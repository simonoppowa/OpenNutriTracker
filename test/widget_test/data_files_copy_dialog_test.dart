import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/storage_recovery_app.dart';
import 'package:opennutritracker/core/utils/data_files_copy.dart';
import 'package:opennutritracker/core/utils/hive_box_recovery.dart';
import 'package:opennutritracker/generated/l10n.dart';

void main() {
  late S s;

  setUpAll(() async => s = await S.delegate.load(const Locale('en')));

  Future<void> openDialog(
    WidgetTester tester,
    Future<SavedDataFiles?> Function() onSaveFiles,
  ) async {
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_wrong_key_or_corrupted',
        onRetry: () async {},
        onSaveFiles: onSaveFiles,
      ),
    );
    await tester.tap(find.text(s.storageRecoverySaveFilesLabel));
    await tester.pumpAndSettle();
  }

  testWidgets('says what the copy does not hold before anything is '
      'saved', (tester) async {
    var saves = 0;
    await openDialog(tester, () async {
      saves++;
      return null;
    });

    expect(find.text(s.dataFilesCopyDescription), findsOneWidget);
    expect(find.text(s.dataFilesCopyKeyWarning), findsOneWidget);
    expect(find.text(s.dataFilesCopyPrivacyNote), findsOneWidget);
    expect(saves, 0);

    await tester.tap(find.text(s.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(saves, 0);
  });

  testWidgets('cannot be left or started twice while it saves, then says '
      'how large the copy is and what is not in it', (tester) async {
    final completer = Completer<SavedDataFiles?>();
    var saves = 0;
    await openDialog(tester, () {
      saves++;
      return completer.future;
    });

    await tester.tap(find.text(s.buttonSaveLabel));
    await tester.pump();
    await tester.tap(find.text(s.buttonSaveLabel));
    await tester.tap(find.text(s.dialogCancelLabel));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(saves, 1);

    completer.complete((bytes: 4249000, missing: ['userbox.hive']));
    await tester.pumpAndSettle();

    expect(find.text(s.dataFilesCopySavedLabel('4.2 MB')), findsOneWidget);
    expect(
      find.text(s.dataFilesCopyMissingLabel('userbox.hive')),
      findsOneWidget,
    );
    expect(find.text(s.buttonSaveLabel), findsNothing);
    await tester.tap(find.text(s.dialogCloseLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a cancelled save does not say that a copy was '
      'saved', (tester) async {
    await openDialog(tester, () async => null);

    await tester.tap(find.text(s.buttonSaveLabel));
    await tester.pumpAndSettle();

    expect(find.text(s.dataFilesCopyDescription), findsOneWidget);
    expect(find.text(s.buttonSaveLabel), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('each failure has its own text and can be tried '
      'again', (tester) async {
    final failures = <Object, String>{
      PlatformException(code: 'Error while saving file'):
          s.exportImportErrorWriteFailedLabel,
      StateError('0 bytes'): s.exportImportErrorWriteFailedLabel,
      const DataFilesCopyException(DataFilesCopyFailure.noFiles):
          s.dataFilesCopyNoFilesError,
      const DataFilesCopyException(DataFilesCopyFailure.unreadable):
          s.dataFilesCopyUnreadableError,
      const DataFilesCopyException(
        DataFilesCopyFailure.tooLarge,
        bytes: 212000000,
      ): s.dataFilesCopyTooLargeError(
        '212.0 MB',
      ),
    };
    final remaining = failures.keys.toList();
    await openDialog(tester, () async => throw remaining.removeAt(0));

    for (final text in failures.values) {
      await tester.tap(find.text(s.buttonSaveLabel));
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('is offered next to a repair, but not while it runs', (
    tester,
  ) async {
    final repair = Completer<HiveRecoveryResult>();
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged',
        onRetry: () async {},
        onSaveFiles: () async => null,
        damagedBoxes: const [
          (
            name: 'intakebox',
            keptBytes: 985,
            totalBytes: 1000,
            keptEntries: 612,
            repair: HiveBoxRepair.dropDamaged,
          ),
        ],
        onRecover: () => repair.future,
      ),
    );
    VoidCallback? onSave() => tester
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(s.storageRecoverySaveFilesLabel),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        )
        .onPressed;
    expect(onSave(), isNotNull);

    await tester.tap(find.text('Repair and keep the readable data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy and repair'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(onSave(), isNull);

    repair.completeError(StateError('broken'));
    await tester.pumpAndSettle();
    expect(onSave(), isNotNull);
  });

  testWidgets('fits a small screen with a large font', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_wrong_key_or_corrupted',
        onRetry: () async {},
        onSaveFiles: () async => (bytes: 900, missing: const <String>[]),
      ),
    );
    await tester.ensureVisible(find.text(s.storageRecoverySaveFilesLabel));
    await tester.tap(find.text(s.storageRecoverySaveFilesLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.buttonSaveLabel));
    await tester.pumpAndSettle();

    expect(find.text(s.dataFilesCopySavedLabel('1 kB')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
