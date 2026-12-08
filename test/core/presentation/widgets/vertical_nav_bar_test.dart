import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/core/presentation/widgets/vertical_nav_bar.dart';

const _destinations = [
  NavDestination(
    id: 'nav-home',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
    label: 'Home',
  ),
  NavDestination(
    id: 'nav-diary',
    icon: Icons.book_outlined,
    selectedIcon: Icons.book_rounded,
    label: 'Diary',
  ),
  NavDestination(
    id: 'nav-trends',
    icon: Icons.insights_outlined,
    selectedIcon: Icons.insights_rounded,
    label: 'Trends',
  ),
  NavDestination(
    id: 'nav-you',
    icon: Icons.account_circle_outlined,
    selectedIcon: Icons.account_circle_rounded,
    label: 'You',
  ),
];

void main() {
  Future<List<String>> pump(
    WidgetTester tester, {
    required Size window,
    required VerticalBarGeometry geometry,
    void Function(int)? onSelect,
  }) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final added = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: geometry.width,
              child: VerticalNavBar(
                geometry: geometry,
                destinations: _destinations,
                selectedIndex: 1,
                onSelect: onSelect ?? (_) {},
                addLabel: 'Add',
                onAdd: () => added.add('add'),
              ),
            ),
          ),
        ),
      ),
    );
    return added;
  }

  testWidgets('closed portrait: Add under the status bar, tabs above the '
      'home indicator', (tester) async {
    int? selected;
    final added = await pump(
      tester,
      window: const Size(466, 678),
      geometry: const VerticalBarGeometry(
        side: VerticalBarSide.right,
        width: 84,
        freeTop: 174,
        freeBottom: 34,
      ),
      onSelect: (index) => selected = index,
    );

    final add = tester.getRect(find.byTooltip('Add'));
    final you = tester.getRect(find.byTooltip('You'));
    expect(add.top, greaterThanOrEqualTo(174));
    expect(you.bottom, lessThanOrEqualTo(678 - 34));
    expect(add.height, 48);

    await tester.tap(find.byTooltip('Add'));
    await tester.tap(find.byTooltip('Trends'));
    expect(added, ['add']);
    expect(selected, 2);
  });

  testWidgets('closed landscape: five 44 pt buttons fit in 232 pt', (
    tester,
  ) async {
    await pump(
      tester,
      window: const Size(678, 466),
      geometry: const VerticalBarGeometry(
        side: VerticalBarSide.left,
        width: 84,
        freeTop: 200,
        freeBottom: 34,
      ),
    );

    for (final label in ['Add', 'Home', 'Diary', 'Trends', 'You']) {
      final rect = tester.getRect(find.byTooltip(label));
      expect(rect.height, 44, reason: label);
      expect(rect.top, greaterThanOrEqualTo(200), reason: label);
      expect(rect.bottom, lessThanOrEqualTo(466 - 34), reason: label);
    }
  });

  testWidgets('keeps the identifiers the phone tab bar uses', (tester) async {
    await pump(
      tester,
      window: const Size(466, 678),
      geometry: const VerticalBarGeometry(
        side: VerticalBarSide.right,
        width: 84,
        freeTop: 174,
        freeBottom: 34,
      ),
    );

    for (final id in [
      'fab-add-item',
      'nav-home',
      'nav-diary',
      'nav-trends',
      'nav-you',
    ]) {
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.identifier == id,
        ),
        findsOneWidget,
        reason: id,
      );
    }
  });
}
