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
}
