import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';

// Window sizes, safe areas and occlusions as the Xcode 27.2 iPhone Duo
// simulator reports them.
MediaQueryData _window(Size size, EdgeInsets viewPadding) =>
    MediaQueryData(size: size, viewPadding: viewPadding, padding: viewPadding);

DeviceLayout _bar(VerticalBarSide side, List<Rect> occlusions) => DeviceLayout(
  verticalBarSide: side,
  folds: const [],
  occlusions: occlusions,
);

void main() {
  group('VerticalBarGeometry.resolve', () {
    test('closed portrait: strip on the right, status bar on top', () {
      final bar = VerticalBarGeometry.resolve(
        _bar(VerticalBarSide.right, const [
          Rect.fromLTWH(399.7, 29.3, 37, 37),
          Rect.fromLTWH(382, 0, 84, 174),
        ]),
        _window(
          const Size(466, 678),
          const EdgeInsets.only(right: 84, bottom: 34),
        ),
      );

      expect(
        bar,
        const VerticalBarGeometry(
          side: VerticalBarSide.right,
          width: 84,
          freeTop: 174,
          freeBottom: 34,
        ),
      );
    });

    test('closed landscape, camera at the bottom of the strip', () {
      final bar = VerticalBarGeometry.resolve(
        _bar(VerticalBarSide.right, const [Rect.fromLTWH(594, 384, 84, 82)]),
        _window(
          const Size(678, 466),
          const EdgeInsets.only(right: 84, bottom: 34),
        ),
      );

      expect(bar?.freeTop, 0);
      expect(bar?.freeBottom, 82);
    });

    test('closed landscape, strip on the left, leaves room for the bar', () {
      final bar = VerticalBarGeometry.resolve(
        _bar(VerticalBarSide.left, const [Rect.fromLTWH(0, 0, 82, 200)]),
        _window(
          const Size(678, 466),
          const EdgeInsets.only(left: 84, bottom: 34),
        ),
      )!;

      expect(bar.side, VerticalBarSide.left);
      expect(bar.contentOrigin, const Offset(84, 0));
      // The tightest pose: VerticalNavBar fits Add and four tabs into it
      // with 44 pt buttons (see vertical_nav_bar_test.dart).
      expect(466 - bar.freeTop - bar.freeBottom, 232);
    });

    test('ignores a bar side the window has no safe area for', () {
      // The layout message can lag a rotation by a frame.
      final bar = VerticalBarGeometry.resolve(
        _bar(VerticalBarSide.right, const []),
        _window(const Size(669, 951), const EdgeInsets.only(top: 82)),
      );

      expect(bar, isNull);
    });

    test('ignores an iPhone without a vertical bar', () {
      final bar = VerticalBarGeometry.resolve(
        DeviceLayout.compact,
        _window(
          const Size(393, 852),
          const EdgeInsets.only(top: 59, bottom: 34),
        ),
      );

      expect(bar, isNull);
    });
  });

  test('contentMediaQuery takes the strip off the window', () {
    const bar = VerticalBarGeometry(
      side: VerticalBarSide.left,
      width: 84,
      freeTop: 200,
      freeBottom: 34,
    );
    final content = bar.contentMediaQuery(
      _window(
        const Size(678, 466),
        const EdgeInsets.only(left: 84, bottom: 34),
      ),
    );

    expect(content.size, const Size(594, 466));
    expect(content.padding, const EdgeInsets.only(bottom: 34));
    expect(content.viewPadding, const EdgeInsets.only(bottom: 34));
  });

  group('VerticalBarSafeArea', () {
    Future<Size> pageSize(WidgetTester tester, DeviceLayout layout) async {
      tester.view.physicalSize = const Size(466, 678);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: DeviceLayoutData(
            layout: layout,
            child: const VerticalBarSafeArea(child: SizedBox.expand()),
          ),
        ),
      );
      return tester.getSize(find.byType(SizedBox).last);
    }

    testWidgets('keeps a page clear of the strip', (tester) async {
      final size = await pageSize(
        tester,
        _bar(VerticalBarSide.right, const [Rect.fromLTWH(382, 0, 84, 174)]),
      );
      expect(size, const Size(382, 678));
    });

    testWidgets('changes nothing without a vertical bar', (tester) async {
      final size = await pageSize(tester, DeviceLayout.compact);
      expect(size, const Size(466, 678));
    });
  });

  group('VerticalBarShell', () {
    testWidgets('keeps the page state when the strip comes and goes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(951, 669);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
      addTearDown(tester.view.reset);
      final layout = ValueNotifier(DeviceLayout.compact);
      addTearDown(layout.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: DeviceLayoutScope(
            layout: layout,
            child: VerticalBarShell(
              stripColor: Colors.white,
              stripBuilder: (_, _) => const Text('strip'),
              child: const _Counter(),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(_Counter));
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('strip'), findsNothing);

      layout.value = _bar(VerticalBarSide.right, const []);
      await tester.pump();
      expect(find.text('strip'), findsOneWidget);
      expect(tester.getSize(find.byType(_Counter)).width, 951 - 84);
      expect(find.text('1'), findsOneWidget, reason: 'state survived');

      // The device turned over: the strip and its padding move left.
      tester.view.padding = const FakeViewPadding(left: 84, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(left: 84, bottom: 34);
      layout.value = _bar(VerticalBarSide.left, const []);
      await tester.pump();
      expect(tester.getTopLeft(find.byType(_Counter)).dx, 84);
      expect(find.text('1'), findsOneWidget, reason: 'state survived');
    });
  });

  test('the page transitions builder skips the routes that own the bar', () {
    const builder = VerticalBarPageTransitionsBuilder(
      inner: _PassThroughTransitionsBuilder(),
      ownsBar: {'main'},
    );
    Widget build(String name) => builder.buildTransitions(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: name.isEmpty ? null : name),
        builder: (_) => const SizedBox(),
      ),
      _FakeContext(),
      kAlwaysCompleteAnimation,
      kAlwaysDismissedAnimation,
      const SizedBox(),
    );

    expect(build('main'), isA<SizedBox>());
    expect(build('settings'), isA<VerticalBarSafeArea>());
    // Most pages are pushed as an unnamed MaterialPageRoute.
    expect(build(''), isA<VerticalBarSafeArea>());
  });
}

class _PassThroughTransitionsBuilder extends PageTransitionsBuilder {
  const _PassThroughTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class _FakeContext extends Fake implements BuildContext {}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(() => _taps++),
    child: SizedBox.expand(child: Text('$_taps')),
  );
}
