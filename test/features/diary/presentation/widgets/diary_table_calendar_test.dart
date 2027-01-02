import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

Widget _app({
  double textScale = 1.0,
  Locale locale = const Locale('en'),
  Map<String, TrackedDayEntity> trackedDaysMap = const {},
  Set<String> daysWithEntries = const {},
  Set<String> daysWithTrackerEntries = const {},
}) =>
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: DiaryTableCalendar(
            onDateSelected: (_, _) {},
            calendarDurationDays: const Duration(days: 365),
            focusedDate: DateTime(2026, 8, 24),
            currentDate: DateTime(2026, 8, 24),
            selectedDate: DateTime(2026, 8, 24),
            trackedDaysMap: trackedDaysMap,
            daysWithEntries: daysWithEntries,
            daysWithTrackerEntries: daysWithTrackerEntries,
          ),
        ),
      ),
    );

void main() {
  testWidgets('the weekday headings are not clipped at large font sizes',
      (tester) async {
    // #766. `TableCalendar`'s `daysOfWeekHeight` defaults to a flat 16.0,
    // and the headings are `labelSmall` — 11sp on a 1.45 line height, which
    // is exactly 16 logical pixels. The row therefore has *no* slack at the
    // default text size, and every step above it is clipped. Nothing throws
    // and no overflow stripes appear, because a fixed-height box clipping
    // its child is not a RenderFlex overflowing.
    for (final scale in const [1.0, 1.3, 1.5, 2.0]) {
      await tester.pumpWidget(_app(textScale: scale));
      await tester.pumpAndSettle();

      // The painted size cannot show this. Each heading sits in a
      // `SizedBox(height: daysOfWeekHeight)`, which is a *tight* constraint,
      // so the paragraph is squeezed to whatever the box allows and reports
      // that as its size however much it actually needs. Ask what it wants.
      final heading = tester.renderObject<RenderParagraph>(
        find.text('Mon').first,
      );
      final wanted = heading.getMaxIntrinsicHeight(heading.size.width);
      final given = tester
          .getSize(
            find
                .ancestor(of: find.text('Mon'), matching: find.byType(SizedBox))
                .first,
          )
          .height;

      expect(
        given,
        greaterThanOrEqualTo(wanted),
        reason: 'at ${scale}x a heading needs ${wanted}px and its row gives '
            '${given}px, so the top and bottom of the label are cut off',
      );
    }
  });

  // #1442. `table_calendar` with no `locale:` falls back to `en_US`, so the
  // month header and the day-of-week headings stayed English even when the
  // rest of the Diary followed the app locale. The header and the headings
  // both come from the same formatter, so the header is the one we check.
  testWidgets(
    'the month header follows the app locale (German August → "August")',
    (tester) async {
      await tester.pumpWidget(_app(locale: const Locale('de')));
      await tester.pumpAndSettle();

      expect(find.text('August 2026'), findsOneWidget);
    },
  );

  testWidgets(
    'the month header follows the app locale (Spanish August → "agosto")',
    (tester) async {
      await tester.pumpWidget(_app(locale: const Locale('es')));
      await tester.pumpAndSettle();

      expect(find.text('agosto de 2026'), findsOneWidget);
    },
  );

  testWidgets('the month header stays English when the app is English',
      (tester) async {
    await tester.pumpWidget(_app(locale: const Locale('en')));
    await tester.pumpAndSettle();

    expect(find.text('August 2026'), findsOneWidget);
  });

  // A day-boundary move keeps the row of a day it left with no entries,
  // for its goals (#1440). The marker follows what is logged on a day, not
  // the row's totals, which say neither thing reliably.
  TrackedDayEntity row(int date, double tracked) => TrackedDayEntity(
        day: DateTime(2026, 8, date),
        calorieGoal: 2000,
        caloriesTracked: tracked,
        carbsTracked: tracked / 10,
        fatTracked: 0,
        proteinTracked: 0,
      );
  final markers = find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.constraints == const BoxConstraints.tightFor(width: 5, height: 5),
  );

  testWidgets('a row kept with no entries gets no marker (#1440)',
      (tester) async {
    await tester.pumpWidget(_app(
      trackedDaysMap: {'2026-08-20': row(20, 1800), '2026-08-21': row(21, 0)},
      daysWithEntries: {'2026-08-20'},
    ));
    await tester.pumpAndSettle();

    expect(markers, findsOneWidget);
  });

  testWidgets('a day of only zero-calorie entries is still marked',
      (tester) async {
    // Black coffee, water, a food with no nutrients filled in: nothing
    // counted, but something was logged.
    await tester.pumpWidget(_app(
      trackedDaysMap: {'2026-08-20': row(20, 0)},
      daysWithEntries: {'2026-08-20'},
    ));
    await tester.pumpAndSettle();

    expect(markers, findsOneWidget);
  });

  testWidgets('custom tracker entries have a mark of their own (#1304)',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(
      trackedDaysMap: {'2026-08-20': row(20, 1800), '2026-08-21': row(21, 900)},
      daysWithEntries: {'2026-08-20', '2026-08-21'},
      // The 5th has nothing else logged on it.
      daysWithTrackerEntries: {'2026-08-05', '2026-08-20'},
    ));
    await tester.pumpAndSettle();

    Finder mark(int day) => find.byKey(
      DiaryTableCalendar.trackerMarkerKey(
        '2026-08-${'$day'.padLeft(2, '0')}',
      ),
    );
    expect(markers, findsNWidgets(2));
    expect(mark(5), findsOneWidget);
    expect(mark(20), findsOneWidget);
    expect(mark(21), findsNothing);

    // Beside the rating, not over it.
    final rating = tester.getRect(
      find.descendant(
        of: find.ancestor(of: mark(20), matching: find.byType(Row)).first,
        matching: markers,
      ),
    );
    expect(rating.overlaps(tester.getRect(mark(20))), isFalse);

    // Read out with the day it is on.
    String label(int day) =>
        tester.getSemantics(find.text('$day').first).label;
    expect(label(5), contains('Custom trackers'));
    expect(label(21), isNot(contains('Custom trackers')));
    semantics.dispose();
  });

  testWidgets('beside a tracker mark too, hidden calories give no rating '
      'colour (#1312)', (tester) async {
    Future<Color?> colour({required bool shown}) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          key: ValueKey(shown),
          create: (_) => EnergyMacrosVisibilityProvider(shown: shown),
          child: _app(
            trackedDaysMap: {'2026-08-20': row(20, 9000)},
            daysWithEntries: {'2026-08-20'},
            daysWithTrackerEntries: {'2026-08-20'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dot = tester.widget<Container>(markers).decoration;
      return (dot! as BoxDecoration).color;
    }

    expect(await colour(shown: false), AppPalette.light.textMuted);
    expect(await colour(shown: true), isNot(AppPalette.light.textMuted));
  });

  testWidgets('a rounding residue on an emptied day leaves no marker',
      (tester) async {
    // Deleting an entry subtracts it from the row's running totals, which
    // can stop just short of zero.
    final residue = row(20, 0.1 + 0.2 - 0.3);
    expect(residue.hasConsumed, isTrue);

    await tester.pumpWidget(_app(trackedDaysMap: {'2026-08-20': residue}));
    await tester.pumpAndSettle();

    expect(markers, findsNothing);
  });
}
