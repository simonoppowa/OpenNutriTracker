import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The tile of [metric] on the Trends overview: calories, macros, nutrients,
/// water, weight or body-fat.
Finder trendsTile(String metric) => find.byKey(ValueKey('trends-tile-$metric'));

/// Opens the page of [metric], scrolling down to its tile first if needed.
Future<void> openTrendsTile(WidgetTester tester, String metric) async {
  final tile = trendsTile(metric);
  // The list's scrollable, not the range pills' sideways one.
  await tester.scrollUntilVisible(
    tile,
    100,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(tile);
  await tester.pump();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

/// Leaves an open metric page for the overview.
Future<void> closeTrendsPage(WidgetTester tester) async {
  // Not tester.pageBack(), which looks for an English tooltip.
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}
