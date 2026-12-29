import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Holds one state, so that no ticker runs, and records what the screen asks.
class _FixedFastingBloc extends Fake implements FastingBloc {
  _FixedFastingBloc(this.state);

  @override
  FastingState state;

  final events = <FastingEvent>[];
  final _states = StreamController<FastingState>.broadcast();

  @override
  Stream<FastingState> get stream => _states.stream;

  void show(FastingState next) => _states.add(state = next);

  @override
  void add(FastingEvent event) => events.add(event);

  @override
  Future<void> close() async {}
}

class _FakeNotificationService extends Fake implements NotificationService {
  @override
  Future<bool> areNotificationsBlocked() async => false;

  @override
  Future<bool> requestPermission() async => false;
}

final _fast = FastingSessionEntity(
  id: 'fast',
  startedAt: DateTime(2026, 1, 1),
  targetDurationMinutes: 36 * 60,
);
final _running = FastingActive(
  session: _fast,
  now: DateTime(2026, 1, 1, 12, 34, 56),
);

const _statusBar = 24.0;

/// Android's three-button bar, which the app draws behind.
const _navigationBar = 48.0;

void main() {
  late _FixedFastingBloc bloc;

  setUpAll(() async {
    // The test font draws every glyph as a square, far wider than the app's
    // own letters.
    await (FontLoader(
      'Nunito',
    )..addFont(rootBundle.load('fonts/Nunito.ttf'))).load();
  });

  setUp(() {
    locator.registerSingleton<NotificationService>(_FakeNotificationService());
  });

  tearDown(() => locator.reset());

  Future<void> pump(
    WidgetTester tester,
    FastingState state, {
    required String language,
    required double scale,
    double height = 568,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(320, height);
    tester.view.padding = const FakeViewPadding(
      top: _statusBar,
      bottom: _navigationBar,
    );
    addTearDown(tester.view.reset);
    bloc = _FixedFastingBloc(state);
    locator.registerFactory<FastingBloc>(() => bloc);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppPalette.light),
        locale: Locale(language),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const FastingScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Every one of [texts] can be brought between the app bar and the
  /// navigation bar, whole.
  Future<void> expectReadable(WidgetTester tester, List<String> texts) async {
    final top = tester.getRect(find.byType(AppBar)).bottom;
    final bottom = tester.view.physicalSize.height - tester.view.padding.bottom;
    for (final text in texts) {
      final finder = find.text(text);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: finder, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: '"$text" is cut');
      final box = MatrixUtils.transformRect(
        paragraph.getTransformTo(null),
        Offset.zero & paragraph.size,
      );
      expect(box.top, greaterThanOrEqualTo(top), reason: '"$text"');
      expect(box.bottom, lessThanOrEqualTo(bottom), reason: '"$text"');
      expect(box.left, greaterThanOrEqualTo(0), reason: '"$text"');
      expect(box.right, lessThanOrEqualTo(320), reason: '"$text"');
    }
  }

  // Spanish has the longest idle texts of the shipped languages, Hungarian
  // the longest closing ones.
  for (final language in ['en', 'de', 'es', 'hu']) {
    for (final scale in [1.0, 1.3, 2.0]) {
      final s = lookupS(Locale(language));

      testWidgets('idle: $language, ${scale}x', (tester) async {
        await pump(
          tester,
          const FastingIdle(),
          language: language,
          scale: scale,
        );

        expect(tester.takeException(), isNull);
        await expectReadable(tester, [
          s.fastingSubtitle,
          for (final hours in [13, 16, 18, 20, 36]) '${hours}h',
          s.fastingPresetCustom,
          s.fastingStart,
        ]);
        await tester.tap(find.text(s.fastingStart));
        expect(bloc.events.last, const FastingStartRequested(16 * 60));
      });

      testWidgets('running: $language, ${scale}x', (tester) async {
        await pump(tester, _running, language: language, scale: scale);

        expect(tester.takeException(), isNull);
        await expectReadable(tester, [
          '12:34:56',
          s.fastingElapsedLabel,
          s.fastingRemainingValue('23:25:04'),
          s.fastingTargetValue('36:00:00'),
          s.fastingCancel,
        ]);
        await tester.tap(find.text(s.fastingCancel));
        await tester.pumpAndSettle();
        expect(find.text(s.fastingCancelConfirmTitle), findsOneWidget);
      });

      testWidgets('completed: $language, ${scale}x', (tester) async {
        await pump(
          tester,
          FastingCompleted(_fast),
          language: language,
          scale: scale,
          height: 480,
        );

        expect(tester.takeException(), isNull);
        await expectReadable(tester, [s.fastingComplete, s.dialogCloseLabel]);
      });
    }
  }

  testWidgets('a fast started from the end of the page opens at the top', (
    tester,
  ) async {
    await pump(tester, const FastingIdle(), language: 'de', scale: 2);
    await tester.ensureVisible(find.text('Timer starten'));
    await tester.pumpAndSettle();

    bloc.show(_running);
    await tester.pumpAndSettle();

    final ring = tester.getRect(find.byType(CircularProgressIndicator));
    final appBar = tester.getRect(find.byType(AppBar));
    expect(ring.top, greaterThanOrEqualTo(appBar.bottom));
  });

  // Measured before the screen could scroll.
  group('at normal text size nothing moved', () {
    void expectAt(WidgetTester tester, String text, Rect rect) {
      final actual = tester.getRect(find.text(text));
      expect(
        (actual.topLeft - rect.topLeft).distance +
            (actual.bottomRight - rect.bottomRight).distance,
        lessThan(0.2),
        reason: '"$text" is at $actual, was at $rect',
      );
    }

    testWidgets('idle', (tester) async {
      await pump(
        tester,
        const FastingIdle(),
        language: 'de',
        scale: 1,
        height: 640,
      );
      expectAt(tester, '13h', const Rect.fromLTRB(56.7, 218.5, 83.5, 239.5));
      expectAt(
        tester,
        'Timer starten',
        const Rect.fromLTRB(125.4, 520, 220.6, 540),
      );
    });

    testWidgets('running', (tester) async {
      await pump(tester, _running, language: 'de', scale: 1, height: 640);
      expectAt(
        tester,
        '12:34:56',
        const Rect.fromLTRB(102.3, 209.5, 217.7, 245.5),
      );
      expectAt(
        tester,
        'Fasten beenden',
        const Rect.fromLTRB(117.9, 510, 228.1, 531),
      );
    });

    testWidgets('completed', (tester) async {
      await pump(
        tester,
        FastingCompleted(_fast),
        language: 'de',
        scale: 1,
        height: 640,
      );
      expectAt(
        tester,
        'Sitzung abgeschlossen',
        const Rect.fromLTRB(35.6, 370.5, 284.4, 401.5),
      );
      expectAt(
        tester,
        'Schließen',
        const Rect.fromLTRB(125.6, 449.5, 194.4, 469.5),
      );
    });
  });
}
