import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Stays on a completed fast.
class _CompletedFastingBloc extends Fake implements FastingBloc {
  @override
  final FastingState state = FastingCompleted(
    FastingSessionEntity(
      id: 'fast',
      startedAt: DateTime(2026, 1, 1),
      targetDurationMinutes: 16 * 60,
    ),
  );

  @override
  Stream<FastingState> get stream => const Stream.empty();

  @override
  void add(FastingEvent event) {}

  @override
  Future<void> close() async {}
}

void main() {
  setUpAll(() async {
    // The test font draws every glyph as a square, so a title would fill a
    // narrow screen and hide that the view is only as wide as its text.
    await (FontLoader(
      'Nunito',
    )..addFont(rootBundle.load('fonts/Nunito.ttf'))).load();
  });

  setUp(() => locator.registerFactory<FastingBloc>(_CompletedFastingBloc.new));

  tearDown(() => locator.reset());

  // Arabic is here for its direction; its texts may still be English.
  for (final (language, direction) in [
    ('en', TextDirection.ltr),
    ('de', TextDirection.ltr),
    ('ar', TextDirection.rtl),
  ]) {
    for (final width in [320.0, 360.0, 412.0, 800.0]) {
      testWidgets('a completed fast is centred: $language, $width wide', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 640);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(AppPalette.light),
            locale: Locale(language),
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: const FastingScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = S.of(tester.element(find.byType(Scaffold)));
        final title = find.text(l10n.fastingComplete);
        final close = find.widgetWithText(FilledButton, l10n.dialogCloseLabel);
        expect(Directionality.of(tester.element(title)), direction);
        // The title leaves room beside it, so its place shows the centring.
        expect(tester.getSize(title).width, lessThan(width - 48));

        for (final (name, finder) in [
          ('check mark', find.byIcon(Icons.check_rounded)),
          ('title', title),
          ('close button', close),
        ]) {
          expect(
            tester.getCenter(finder).dx,
            moreOrLessEquals(width / 2, epsilon: 0.5),
            reason: 'centre of the $name',
          );
        }
        // Centred, not stretched.
        expect(tester.getSize(close).width, lessThan(width / 2));
      });
    }
  }
}
