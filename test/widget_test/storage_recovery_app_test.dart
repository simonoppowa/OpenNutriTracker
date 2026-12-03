import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/storage_recovery_app.dart';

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

  const keepIntact = 'Keep everything except the last few changes';

  testWidgets('offers no repair for a possible wrong key', (tester) async {
    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_wrong_key_or_corrupted',
        onRetry: () async {},
      ),
    );

    expect(find.text(keepIntact), findsNothing);
  });

  testWidgets('a box damaged at its end can be repaired, then bootstrap '
      'retries', (tester) async {
    final calls = <String>[];

    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async => calls.add('retry'),
        onRecover: () async => calls.add('recover'),
      ),
    );

    expect(
      find.text('A copy of the damaged files is kept on this device.'),
      findsOneWidget,
    );
    await tester.tap(find.text(keepIntact));
    await tester.pumpAndSettle();

    expect(calls, ['recover', 'retry']);
  });

  testWidgets('a failed repair shows the error and does not retry', (
    tester,
  ) async {
    var retries = 0;

    await tester.pumpWidget(
      StorageRecoveryApp(
        errorCode: 'hive_box_damaged_at_end',
        onRetry: () async => retries++,
        onRecover: () async => throw StateError('disk full'),
      ),
    );

    await tester.tap(find.text(keepIntact));
    await tester.pumpAndSettle();

    expect(find.text('Repair failed: Bad state: disk full'), findsOneWidget);
    expect(retries, 0);
  });
}
