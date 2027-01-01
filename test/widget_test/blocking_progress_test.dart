import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/widgets/blocking_progress.dart';

void main() {
  testWidgets('a failure is passed on and leaves nothing on screen', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, home: const Text('home')),
    );
    final gate = Completer<bool>();
    final failure = expectLater(
      runBehindProgress(navigatorKey.currentState!, () => gate.future),
      throwsStateError,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    gate.completeError(StateError('gone wrong'));
    await tester.pumpAndSettle();
    await failure;
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });
}
