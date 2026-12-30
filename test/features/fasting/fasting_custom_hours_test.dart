import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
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

/// Typing the hours of a fast under Fasting > Custom.
void main() {
  final error = l10nEn.fastingCustomHoursInvalid(1, 96);

  // The app's own font: the test font is wider and would wrap sooner.
  setUpAll(() async {
    final nunito = File('fonts/Nunito.ttf').readAsBytesSync();
    await (FontLoader(
      'Nunito',
    )..addFont(Future.value(ByteData.sublistView(nunito)))).load();
  });

  setUp(() {
    final repository = _NoSessions();
    final config = _Config();
    locator
      ..registerFactory<FastingBloc>(
        () => FastingBloc(
          GetConfigUsecase(config),
          GetActiveFastingSessionUseCase(repository),
          StartFastingUseCase(repository),
          CancelFastingUseCase(repository),
          CompleteFastingUseCase(repository),
          AcknowledgeFastingWarningUseCase(config),
        ),
      )
      ..registerSingleton<NotificationService>(_NoNotifications());
  });

  tearDown(() => locator.reset());

  Finder custom() => find.bySemanticsIdentifier('fasting-preset-custom');

  Future<void> openDialog(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppPalette.light),
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const FastingScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(custom());
    await tester.tap(custom());
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester, String hours) async {
    await tester.enterText(find.byType(TextField), hours);
    await tester.tap(find.bySemanticsIdentifier('fasting-custom-confirm'));
    await tester.pumpAndSettle();
  }

  Finder chip(String label) => find.widgetWithText(ChoiceChip, label);

  test('the message names the range', () {
    expect(error, 'Enter whole hours from 1 to 96.');
  });

  for (final hours in ['', ' ', '0', '-5', '16.5', '16,5', '97', 'abc']) {
    testWidgets('"$hours" is refused with a message', (tester) async {
      await openDialog(tester);
      expect(find.text(error), findsNothing);

      await confirm(tester, hours);

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text(error), findsOneWidget);
    });
  }

  for (final hours in ['1', '16', ' 17 ', '96']) {
    testWidgets('"$hours" is taken', (tester) async {
      await openDialog(tester);

      await confirm(tester, hours);

      expect(find.byType(AlertDialog), findsNothing);
      // The presets have a "16h" of their own.
      expect(
        find.descendant(of: custom(), matching: chip('${hours.trim()}h')),
        findsOneWidget,
      );
    });
  }

  testWidgets('the message goes once typing continues, comes back for another '
      'wrong entry, and a corrected one is taken', (tester) async {
    await openDialog(tester);
    await confirm(tester, '16.5');
    expect(find.text(error), findsOneWidget);

    await tester.enterText(find.byType(TextField), '16.');
    await tester.pumpAndSettle();
    expect(find.text(error), findsNothing);

    await confirm(tester, '160');
    expect(find.text(error), findsOneWidget);

    await confirm(tester, '17');
    expect(find.byType(AlertDialog), findsNothing);
    expect(chip('17h'), findsOneWidget);
  });

  testWidgets('cancelling after the message keeps the hours, and the dialog '
      'opens without it', (tester) async {
    await openDialog(tester);
    await confirm(tester, '97');

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(chip(l10nEn.fastingPresetCustom), findsOneWidget);

    await tester.tap(custom());
    await tester.pumpAndSettle();
    expect(find.text(error), findsNothing);
    expect(find.widgetWithText(TextField, '16'), findsOneWidget);
  });

  // German has no text of its own yet; the English one is as long.
  for (final locale in const [Locale('en'), Locale('de')]) {
    testWidgets('large text on a small phone, keyboard open ($locale)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 216);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await openDialog(tester, locale: locale);

      await confirm(tester, '16,5');

      expect(tester.takeException(), isNull);
      final message = find.text(
        lookupS(locale).fastingCustomHoursInvalid(1, 96),
      );
      expect(
        tester.renderObject<RenderParagraph>(message).didExceedMaxLines,
        isFalse,
      );
      final visible = tester.getRect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      final shown = tester.getRect(message);
      expect(shown.top, greaterThanOrEqualTo(visible.top));
      expect(shown.bottom, lessThanOrEqualTo(visible.bottom));

      await confirm(tester, '17');
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
}

class _NoSessions extends Fake implements FastingRepository {
  @override
  Future<FastingSessionEntity?> getActiveSession() async => null;
}

class _Config extends Fake implements ConfigRepository {
  @override
  Future<ConfigEntity> getConfig() async => const ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    fastingWarningAcknowledged: true,
  );
}

class _NoNotifications extends Fake implements NotificationService {
  @override
  Future<void> cancelFastingComplete() async {}
}
