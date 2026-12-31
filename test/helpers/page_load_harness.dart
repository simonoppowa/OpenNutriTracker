import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// Something a page reads once per load, which can be held up or made to fail.
mixin LoadGate {
  /// What each load waits for, in order; a load past the end starts at once.
  final gates = <Completer<void>>[];
  bool fails = false;
  int loads = 0;

  Future<void> pass() async {
    final gate = loads < gates.length ? gates[loads] : null;
    loads++;
    await gate?.future;
    if (fails) throw StateError('box closed');
  }
}

class GatedConfig extends Fake with LoadGate implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async {
    await pass();
    return const ConfigEntity(true, true, false, AppThemeEntity.system);
  }
}

/// The errors logged from here to the end of the test.
List<LogRecord> recordErrors() {
  final errors = <LogRecord>[];
  final subscription = Logger.root.onRecord
      .where((record) => record.error != null)
      .listen(errors.add);
  addTearDown(subscription.cancel);
  return errors;
}

// Not pumpAndSettle: it never returns while a progress circle turns.
Future<void> settleLoad(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Shows [page] as the main screen does: over the bottom bar, whose + button
/// covers the middle of the page's last 28 dp.
Future<void> pumpLoadingPage(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(400, 4000),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: false),
      child: MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: page,
          floatingActionButton: FloatingActionButton(
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerDocked,
          bottomNavigationBar: const BottomAppBar(height: 78),
        ),
      ),
    ),
  );
  await settleLoad(tester);
}

final loadSpinner = find.byType(CircularProgressIndicator);

Finder retryButton(String identifier) => find.bySemanticsIdentifier(identifier);

/// One error with its Retry, no progress circle, nothing of the exception.
void expectLoadError(String retryIdentifier) {
  expect(find.byType(ErrorDialog), findsOneWidget);
  expect(find.text('Error while loading data'), findsOneWidget);
  expect(find.textContaining('box closed'), findsNothing);
  expect(retryButton(retryIdentifier), findsOneWidget);
  expect(loadSpinner, findsNothing);
}

/// At 320 px and the largest text the error fits the width, and Retry can be
/// scrolled clear of the + button and still works.
Future<void> expectRetryReachable(
  WidgetTester tester,
  String retryIdentifier,
) async {
  expect(tester.takeException(), isNull);
  final button = find.descendant(
    of: retryButton(retryIdentifier),
    matching: find.bySubtype<FilledButton>(),
  );
  final position = tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position;
  // Twice: a list only knows its end once what is there has been built.
  for (var i = 0; i < 2; i++) {
    position.jumpTo(position.maxScrollExtent);
    await settleLoad(tester);
  }
  final rect = tester.getRect(button);
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(320));
  expect(
    rect.overlaps(tester.getRect(find.byType(FloatingActionButton))),
    isFalse,
  );
  await tester.tap(button);
}
