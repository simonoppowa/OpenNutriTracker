import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart'
    show healthPlatformName;
import 'package:opennutritracker/features/settings/presentation/widgets/health_weight_export_tile.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

class _FakeExport extends Fake implements ExportWeightsToHealthUsecase {
  bool available = true;
  bool enabled = false;
  bool permitted = true;
  int pending = 0;

  bool allows = true;
  Object? enableError;

  /// Whether a run gets the waiting changes out.
  bool sends = false;

  int enableCalls = 0;
  int disableCalls = 0;

  @override
  Future<HealthWeightExportStatus> getStatus() async => (
    isAvailable: available,
    isEnabled: enabled,
    isPermitted: permitted,
    pendingCount: pending,
  );

  @override
  Future<bool> enable() async {
    enableCalls++;
    final error = enableError;
    if (error != null) throw error;
    return enabled = allows;
  }

  @override
  Future<void> disable() async {
    disableCalls++;
    enabled = false;
  }

  @override
  Future<void> writePending() async {
    if (sends) pending = 0;
  }
}

void main() {
  late _FakeExport export;

  setUp(() {
    export = _FakeExport();
    locator.registerSingleton<ExportWeightsToHealthUsecase>(export);
  });
  tearDown(locator.reset);

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: [S.delegate],
        home: Scaffold(body: HealthWeightExportTile()),
      ),
    );
    await tester.pumpAndSettle();
  }

  SwitchListTile tile(WidgetTester tester) =>
      tester.widget(find.byType(SwitchListTile));

  Future<void> tapSwitch(WidgetTester tester) async {
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
  }

  Future<void> answer(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('is off, and tells what is written before anything is asked', (
    tester,
  ) async {
    await pump(tester);
    expect(tile(tester).value, isFalse);

    await tapSwitch(tester);

    expect(
      find.text(l10nEn.healthWeightExportDisclosureBody(healthPlatformName)),
      findsOneWidget,
    );
    expect(export.enableCalls, 0);

    await answer(tester, l10nEn.dialogCancelLabel);

    expect(export.enableCalls, 0);
    expect(tile(tester).value, isFalse);
  });

  testWidgets('goes on once agreed, and off without a question', (
    tester,
  ) async {
    await pump(tester);
    await tapSwitch(tester);
    await answer(tester, l10nEn.healthSyncDisclosureContinueAction);
    expect(tile(tester).value, isTrue);

    await tapSwitch(tester);

    expect(export.disableCalls, 1);
    expect(tile(tester).value, isFalse);
  });

  for (final (name, setUpRefusal) in [
    ('a refused permission', (_FakeExport e) => e.allows = false),
    ('an error', (_FakeExport e) => e.enableError = StateError('gone')),
  ]) {
    testWidgets('$name leaves it off and says so', (tester) async {
      setUpRefusal(export);
      await pump(tester);
      await tapSwitch(tester);
      await answer(tester, l10nEn.healthSyncDisclosureContinueAction);

      expect(tile(tester).value, isFalse);
      expect(tile(tester).onChanged, isNotNull);
      expect(
        find.text(l10nEn.healthWeightExportNotAllowedLabel(healthPlatformName)),
        findsOneWidget,
      );
    });
  }

  testWidgets('says when access was withdrawn, until it is back', (
    tester,
  ) async {
    export
      ..enabled = true
      ..permitted = false
      ..pending = 2;
    final lost = find.text(
      l10nEn.healthWeightExportAccessLostLabel(healthPlatformName),
    );
    await pump(tester);
    expect(lost, findsOneWidget);
    expect(tile(tester).value, isTrue);

    export
      ..permitted = true
      ..sends = true;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(lost, findsNothing);
    expect(find.text(l10nEn.healthWeightExportSubtitle), findsOneWidget);
  });

  testWidgets('says how many changes are waiting', (tester) async {
    export
      ..enabled = true
      ..pending = 3;
    await pump(tester);

    expect(find.text(l10nEn.healthWeightExportPendingLabel(3)), findsOneWidget);
  });

  testWidgets('without a health store it can go off but not on', (
    tester,
  ) async {
    export.available = false;
    await pump(tester);
    expect(tile(tester).onChanged, isNull);

    export.enabled = true;
    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    await tapSwitch(tester);

    expect(export.enabled, isFalse);
  });
}
