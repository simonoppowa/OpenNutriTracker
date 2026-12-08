import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// iPhone Duo's fold with the device open like a book, as the Xcode 27.2
/// simulator reports it: 40 pt wide, including UIKit's touch margins.
const bookFold = Rect.fromLTWH(455.5, 0, 40, 669);

/// The inner display held like a book: the strip on the right, beside a
/// page 867 pt wide.
const bookPose = DeviceLayout(
  verticalBarSide: VerticalBarSide.right,
  folds: [DeviceFold(bounds: bookFold, active: false)],
  occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
);

/// Where the page ends and the strip begins in [bookPose].
const bookStripLeft = 867.0;

/// Pumps the app as main.dart builds it on iOS, in a book-pose window, and
/// returns the layout so a test can fold or turn the device. With [push],
/// [page] is pushed over a home route, so it has a Back button; otherwise it
/// is the body of the home route, as a tab is.
Future<ValueNotifier<DeviceLayout>> pumpInBookPose(
  WidgetTester tester,
  Widget page, {
  bool push = true,
}) async {
  tester.view.physicalSize = const Size(951, 669);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
  addTearDown(tester.view.reset);
  final layout = ValueNotifier(bookPose);
  addTearDown(layout.dispose);
  final observer = VerticalBarRoutes();
  addTearDown(observer.dispose);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      navigatorObservers: [observer],
      builder: (context, child) => DeviceLayoutScope(
        layout: layout,
        child: VerticalBarHost(routes: observer, child: child!),
      ),
      home: push
          ? Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => page)),
                  child: const Text('open'),
                ),
              ),
            )
          : Scaffold(body: page),
    ),
  );
  if (push) {
    await tester.tap(find.text('open'));
  }
  await tester.pumpAndSettle();
  return layout;
}

/// Whether [finder]'s widget sits in the strip of [bookPose].
bool inBookStrip(WidgetTester tester, Finder finder) =>
    tester.getRect(finder).left >= bookStripLeft;

/// Expects no text, tap target or text field under [scope] to reach into
/// the fold band. The app bar is left out: it spans the page by design, and
/// its title starts at the leading edge (`centerTitle: false`); the test
/// font's square glyphs would make a long one look wider than it is.
void expectClearOfFold(WidgetTester tester, Finder scope) {
  final checked = find.descendant(
    of: scope,
    matching: find.byWidgetPredicate(
      (w) => w is Text || w is InkWell || w is EditableText,
    ),
  );
  expect(checked, findsWidgets);
  for (final element in checked.evaluate()) {
    if (element.findAncestorWidgetOfExactType<AppBar>() != null) continue;
    final box = element.renderObject! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    expect(
      rect.right <= bookFold.left || rect.left >= bookFold.right,
      isTrue,
      reason: '${element.widget.runtimeType} at $rect reaches into the fold',
    );
  }
}
