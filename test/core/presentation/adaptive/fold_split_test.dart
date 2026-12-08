import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/fold_split.dart';

// The iPhone Duo's fold as the Xcode 27.2 simulator reports it: 40 pt wide
// including UIKit's 20 pt touch margins either side of the crease.
const _bookFold = DeviceFold(
  bounds: Rect.fromLTWH(455.5, 0, 40, 669),
  active: false,
);
const _laptopFold = DeviceFold(
  bounds: Rect.fromLTWH(0, 455.5, 669, 40),
  active: true,
);

DeviceLayout _withFold(DeviceFold fold) =>
    DeviceLayout(verticalBarSide: VerticalBarSide.right, folds: [fold]);

void main() {
  group('FoldColumns.resolve', () {
    test('book pose: columns meet the fold, beside the 84 pt bar strip', () {
      // The tab body is the window minus the strip: 951 - 84.
      expect(
        FoldColumns.resolve(_bookFold, 867),
        const FoldColumns(455.5, 40, 371.5),
      );
    });

    test('no split across a fold that runs side to side', () {
      expect(FoldColumns.resolve(_laptopFold, 669), isNull);
    });

    test('no split when a column would be too narrow', () {
      expect(FoldColumns.resolve(_bookFold, 700), isNull);
    });
  });

  group('FoldSplit', () {
    Future<void> pump(
      WidgetTester tester,
      DeviceLayout layout, {
      TextDirection direction = TextDirection.ltr,
      List<Widget> trailing = const [Text('meals')],
    }) async {
      tester.view.physicalSize = const Size(867, 669);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: direction,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(867, 669)),
            child: DeviceLayoutData(
              layout: layout,
              child: FoldSplit(
                leading: const [Text('dashboard')],
                trailing: trailing,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('puts the two lists either side of the fold', (tester) async {
      await pump(tester, _withFold(_bookFold));

      expect(find.byType(ListView), findsNWidgets(2));
      expect(tester.getTopLeft(find.text('dashboard')).dx, lessThan(455.5));
      expect(
        tester.getTopLeft(find.text('meals')).dx,
        greaterThanOrEqualTo(495.5),
      );
    });

    testWidgets('mirrors the columns for right-to-left text', (tester) async {
      await pump(tester, _withFold(_bookFold), direction: TextDirection.rtl);

      expect(tester.getTopRight(find.text('dashboard')).dx, greaterThan(495.5));
      expect(
        tester.getTopRight(find.text('meals')).dx,
        lessThanOrEqualTo(455.5),
      );
    });

    testWidgets('is one list on a phone', (tester) async {
      await pump(tester, DeviceLayout.compact);

      expect(find.byType(ListView), findsOneWidget);
      expect(find.text('dashboard'), findsOneWidget);
      expect(find.text('meals'), findsOneWidget);
    });

    testWidgets('children keep their state when the split comes and goes', (
      tester,
    ) async {
      const trailing = [_Counter()];
      await pump(tester, DeviceLayout.compact, trailing: trailing);
      await tester.tap(find.byType(_Counter));
      await tester.pump();
      expect(find.text('taps 1'), findsOneWidget);

      await pump(tester, _withFold(_bookFold), trailing: trailing);
      expect(find.byType(ListView), findsNWidgets(2));
      expect(find.text('taps 1'), findsOneWidget);

      await pump(tester, DeviceLayout.compact, trailing: trailing);
      expect(find.text('taps 1'), findsOneWidget);
    });
  });
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => _taps++),
    child: Text('taps $_taps'),
  );
}
