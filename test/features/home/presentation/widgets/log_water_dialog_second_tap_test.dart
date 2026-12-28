import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

/// Every save waits until the test ends it.
class _SlowHomeBloc extends Fake implements HomeBloc {
  final List<int> addedMl = [];
  final List<Completer<void>> _saves = [];

  @override
  Future<void> addWaterIntake(int amountMl) {
    addedMl.add(amountMl);
    // Made here, not in a field: one made in setUp would belong to the zone
    // outside the test's fake clock and never complete inside it.
    final save = Completer<void>();
    _saves.add(save);
    return save.future;
  }

  void finishSave() {
    for (final save in _saves) {
      save.complete();
    }
    _saves.clear();
  }

  void failSave() {
    _saves.single.completeError(StateError('box is closed'));
    _saves.clear();
  }
}

class _PopCounter extends NavigatorObserver {
  int pops = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => pops++;
}

void main() {
  late _SlowHomeBloc homeBloc;
  late _PopCounter observer;

  setUp(() {
    homeBloc = _SlowHomeBloc();
    observer = _PopCounter();
    locator.registerSingleton<HomeBloc>(homeBloc);
  });

  tearDown(() async => locator.reset());

  final ok = find.text(l10nEn.dialogOKLabel);

  /// Opens the dialog straight over the first route, as the water chip does
  /// over the main screen: one pop too many leaves an empty navigator.
  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        navigatorObservers: [observer],
        home: Scaffold(
          appBar: AppBar(title: const Text('Main screen')),
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const LogWaterDialog(),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  void expectOnlyTheDialogClosed() {
    expect(homeBloc.addedMl, [250]);
    expect(observer.pops, 1);
    expect(find.text('Main screen'), findsOneWidget);
    expect(find.byType(LogWaterDialog), findsNothing);
  }

  testWidgets('a second tap on OK during the save does nothing', (
    tester,
  ) async {
    await openDialog(tester);

    await tester.tap(ok);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(ok);
    homeBloc.finishSave();
    await tester.pumpAndSettle();

    expectOnlyTheDialogClosed();
  });

  testWidgets('nor does one before the next frame', (tester) async {
    await openDialog(tester);

    await tester.tap(ok);
    await tester.tap(ok);
    homeBloc.finishSave();
    await tester.pumpAndSettle();

    expectOnlyTheDialogClosed();
  });

  final leaving = <String, Future<void> Function(WidgetTester)>{
    'Back': (tester) => tester.binding.handlePopRoute(),
    'a tap outside': (tester) => tester.tapAt(const Offset(5, 5)),
    'Cancel': (tester) => tester.tap(find.text(l10nEn.dialogCancelLabel)),
  };
  for (final MapEntry(key: name, value: leave) in leaving.entries) {
    testWidgets('$name during the save closes only the dialog', (tester) async {
      await openDialog(tester);

      await tester.tap(ok);
      await tester.pump();
      await leave(tester);
      // The save ends while the dialog is still fading out.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byType(LogWaterDialog), findsOneWidget);
      homeBloc.finishSave();
      await tester.pumpAndSettle();

      expectOnlyTheDialogClosed();
    });
  }

  testWidgets('a failed save keeps the dialog open and OK works again', (
    tester,
  ) async {
    await openDialog(tester);

    // The handler does not catch the failure; it goes to the zone the tap
    // ran in, which in the app is the crash reporter's.
    final errors = <Object>[];
    await runZonedGuarded(() => tester.tap(ok), (e, _) => errors.add(e));
    homeBloc.failSave();
    await tester.pumpAndSettle();

    expect(errors, [isA<StateError>()]);
    expect(find.byType(LogWaterDialog), findsOneWidget);
    expect(observer.pops, 0);

    homeBloc.addedMl.clear();
    await tester.tap(ok);
    homeBloc.finishSave();
    await tester.pumpAndSettle();

    expectOnlyTheDialogClosed();
  });
}
