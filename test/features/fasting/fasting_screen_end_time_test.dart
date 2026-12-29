import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/fasting/data/repository/fasting_repository.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/test_l10n.dart';

class _FakeFastingRepository extends Fake implements FastingRepository {
  final List<FastingSessionEntity> added = [];

  @override
  Future<void> addSession(FastingSessionEntity session) async =>
      added.add(session);

  @override
  Future<void> updateSession(FastingSessionEntity session) async {}

  @override
  Future<FastingSessionEntity?> getActiveSession() async => null;
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  bool acknowledged = true;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    fastingWarningAcknowledged: acknowledged,
  );

  @override
  Future<void> setFastingWarningAcknowledged(bool value) async =>
      acknowledged = value;
}

class _FakeNotificationService extends Fake implements NotificationService {
  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<bool> areNotificationsBlocked() async => false;

  @override
  Future<void> cancelFastingComplete() async {}
}

Finder _byIdentifier(String id) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == id,
);

final _endTimeRow = _byIdentifier('fasting-end-time');
final _startButton = find.descendant(
  of: _byIdentifier('fasting-start'),
  matching: find.byType(FilledButton),
);

void main() {
  late _FakeFastingRepository repository;
  late _FakeConfigRepository config;
  // A Monday.
  late DateTime now;

  setUp(() {
    repository = _FakeFastingRepository();
    config = _FakeConfigRepository();
    now = DateTime(2026, 6, 15, 20, 30);
    locator.registerFactory<FastingBloc>(
      () => FastingBloc(
        GetConfigUsecase(config),
        GetActiveFastingSessionUseCase(repository),
        StartFastingUseCase(repository),
        CancelFastingUseCase(repository),
        CompleteFastingUseCase(repository),
        AcknowledgeFastingWarningUseCase(config),
      ),
    );
    locator.registerSingleton<NotificationService>(_FakeNotificationService());
  });

  tearDown(() async => locator.reset());

  Future<void> pumpScreen(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    double textScale = 1,
    bool settle = true,
  }) async {
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: FastingScreen(now: () => now),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> enterTime(WidgetTester tester, int hour, int minute) async {
    await tester.tap(_endTimeRow);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.first, '$hour');
    await tester.enterText(fields.last, '$minute');
  }

  Future<void> pickEndTime(WidgetTester tester, int hour, int minute) async {
    await enterTime(tester, hour, minute);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  ChoiceChip chip(WidgetTester tester, String label) =>
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));

  testWidgets('shows when the selected preset would end', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Tuesday, 12:30 · 16h'), findsOneWidget);

    await tester.tap(find.text('36h'));
    await tester.pumpAndSettle();
    expect(find.text('Wednesday, 08:30 · 36h'), findsOneWidget);
  });

  testWidgets('both cards keep the same width when the selection changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpScreen(tester);
    await pickEndTime(tester, 23, 0);

    final cards = find.byType(AppCard);
    expect(tester.getSize(cards.first).width, 320);
    expect(tester.getSize(cards.last).width, 320);
  });

  testWidgets('the end time row is one tappable node', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpScreen(tester);

    final node = tester.getSemantics(find.text(l10nEn.fastingEndTimeLabel));
    expect(node.identifier, 'fasting-end-time');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(node.rect.size, tester.getSize(find.byType(ListTile)));
    semantics.dispose();
  });

  testWidgets('an end later today shows its duration and starts on confirm', (
    tester,
  ) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 23, 0);

    expect(find.text('Monday, 23:00 · 2h 30m'), findsOneWidget);
    expect(chip(tester, '16h').selected, isFalse);
    expect(repository.added, isEmpty, reason: 'nothing starts unconfirmed');

    await tester.tap(_startButton);
    await tester.pump();
    expect(repository.added.single.targetDurationMinutes, 150);
  });

  testWidgets('an end after midnight is tomorrow', (tester) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 0, 15);

    expect(find.text('Tuesday, 00:15 · 3h 45m'), findsOneWidget);
    await tester.tap(_startButton);
    await tester.pump();
    expect(repository.added.single.targetDurationMinutes, 225);
  });

  testWidgets('an end equal to now is a day away', (tester) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 20, 30);

    expect(find.text('Tuesday, 20:30 · 24h'), findsOneWidget);
    await tester.tap(_startButton);
    await tester.pump();
    expect(repository.added.single.targetDurationMinutes, 24 * 60);
  });

  testWidgets('the duration shrinks while the screen waits', (tester) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 23, 0);

    now = DateTime(2026, 6, 15, 21);
    await tester.pump(const Duration(seconds: 15));

    expect(find.text('Monday, 23:00 · 2h'), findsOneWidget);
    await tester.tap(_startButton);
    await tester.pump();
    expect(repository.added.single.targetDurationMinutes, 120);
  });

  testWidgets('an end that passed while waiting cannot be started', (
    tester,
  ) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 21, 0);

    // The clock moved on, but the screen has not refreshed yet.
    now = DateTime(2026, 6, 15, 21);
    await tester.tap(_startButton);
    await tester.pump();

    expect(repository.added, isEmpty);
    expect(find.text(l10nEn.fastingEndTimePassed), findsOneWidget);
    expect(tester.widget<FilledButton>(_startButton).onPressed, isNull);

    await pickEndTime(tester, 22, 0);
    await tester.tap(_startButton);
    await tester.pump();
    expect(repository.added.single.targetDurationMinutes, 60);
  });

  // The picker returns a clock time only, so an end more than a day ahead
  // must not snap to the nearest day when it is confirmed as shown.
  testWidgets('confirming the shown end of a long fast keeps its day', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('36h'));
    await tester.pumpAndSettle();
    await tester.tap(_endTimeRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('Wednesday, 08:30 · 36h'), findsOneWidget);
    await tester.tap(_startButton);
    await tester.pump();
    expect(repository.added.single.targetDurationMinutes, 36 * 60);
  });

  testWidgets('confirming the shown end pins it to its minute', (tester) async {
    now = DateTime(2026, 6, 15, 20, 30, 40);
    await pumpScreen(tester);
    await tester.tap(_endTimeRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    now = DateTime(2026, 6, 15, 20, 40);
    await tester.pump(const Duration(seconds: 15));

    expect(find.text('Tuesday, 12:30 · 15h 50m'), findsOneWidget);
  });

  testWidgets('confirming an end that has passed means tomorrow', (
    tester,
  ) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 21, 0);
    now = DateTime(2026, 6, 15, 21, 5);
    await tester.pump(const Duration(seconds: 15));
    expect(find.text(l10nEn.fastingEndTimePassed), findsOneWidget);

    await tester.tap(_endTimeRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('Tuesday, 21:00 · 23h 55m'), findsOneWidget);
  });

  testWidgets('an end that passes while the picker is open has passed', (
    tester,
  ) async {
    await pumpScreen(tester);
    await enterTime(tester, 20, 31);
    now = DateTime(2026, 6, 15, 20, 31, 5);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.fastingEndTimePassed), findsOneWidget);
    expect(tester.widget<FilledButton>(_startButton).onPressed, isNull);
  });

  testWidgets('the duration is current as soon as the app is resumed', (
    tester,
  ) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 23, 0);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }

    now = DateTime(2026, 6, 15, 21);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();

    expect(find.text('Monday, 23:00 · 2h'), findsOneWidget);
  });

  testWidgets('cancelling the picker keeps the selection', (tester) async {
    await pumpScreen(tester);
    await enterTime(tester, 23, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(chip(tester, '16h').selected, isTrue);
    expect(find.text('Tuesday, 12:30 · 16h'), findsOneWidget);
  });

  testWidgets('an invalid time is refused by the picker', (tester) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 29, 0);

    expect(find.byType(TimePickerDialog), findsOneWidget);
    expect(repository.added, isEmpty);
  });

  testWidgets('a preset replaces a chosen end time', (tester) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 23, 0);
    await tester.tap(find.text('18h'));
    await tester.pumpAndSettle();

    expect(find.text('Tuesday, 14:30 · 18h'), findsOneWidget);
    await tester.tap(_startButton);
    await tester.pump();
    expect(repository.added.single.targetDurationMinutes, 18 * 60);
  });

  testWidgets('custom hours replace a chosen end time', (tester) async {
    await pumpScreen(tester);
    await pickEndTime(tester, 23, 0);
    await tester.tap(find.text(l10nEn.fastingPresetCustom));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '10');
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(find.text('Tuesday, 06:30 · 10h'), findsOneWidget);
    await tester.tap(_startButton);
    await tester.pump();
    expect(repository.added.single.targetDurationMinutes, 600);
  });

  group('content warning', () {
    setUp(() => config.acknowledged = false);

    testWidgets('comes before the end time can be set', (tester) async {
      // The spinner behind the dialog never settles.
      await pumpScreen(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text(l10nEn.fastingWarningTitle), findsOneWidget);
      expect(_endTimeRow, findsNothing);
      expect(_startButton, findsNothing);

      await tester.tap(find.text(l10nEn.fastingWarningAccept));
      await tester.pumpAndSettle();
      expect(config.acknowledged, isTrue);

      await pickEndTime(tester, 23, 0);
      await tester.tap(_startButton);
      await tester.pump();
      expect(repository.added.single.targetDurationMinutes, 150);
    });
  });

  testWidgets('declining the warning leaves without starting anything', (
    tester,
  ) async {
    config.acknowledged = false;
    await pumpScreen(tester, settle: false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text(l10nEn.fastingWarningDecline));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(_endTimeRow, findsNothing);
    expect(repository.added, isEmpty);
    expect(config.acknowledged, isFalse);
  });

  testWidgets('fits a small phone with large German text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpScreen(tester, locale: const Locale('de'), textScale: 2);

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      _startButton,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(_startButton.hitTestable(), findsOneWidget);
  });
}
