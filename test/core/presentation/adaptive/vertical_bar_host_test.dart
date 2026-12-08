import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_bar.dart';

// iPhone Duo closed, in portrait, as the Xcode 27.2 simulator reports it:
// strip on the right, status bar and camera at its top.
const _closed = DeviceLayout(
  verticalBarSide: VerticalBarSide.right,
  folds: [],
  occlusions: [Rect.fromLTWH(382, 0, 84, 174)],
);

void _closedWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(466, 678);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
  addTearDown(tester.view.reset);
}

/// The app as main.dart builds it on iOS.
Future<void> _pumpApp(
  WidgetTester tester, {
  required Widget home,
  ValueNotifier<DeviceLayout>? layout,
  Map<String, WidgetBuilder> routes = const {},
}) async {
  final notifier = layout ?? ValueNotifier(_closed);
  if (layout == null) addTearDown(notifier.dispose);
  final observer = VerticalBarRoutes();
  addTearDown(observer.dispose);
  await tester.pumpWidget(
    MaterialApp(
      navigatorObservers: [observer],
      builder: (context, child) => DeviceLayoutScope(
        layout: notifier,
        child: VerticalBarHost(routes: observer, child: child!),
      ),
      home: home,
      routes: routes,
    ),
  );
  await tester.pumpAndSettle();
}

final _log = <String>[];

/// A main screen: Add on top, one tab at the bottom of the strip.
class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) => VerticalToolbar(
    top: [
      IconButton(
        tooltip: 'Add',
        onPressed: () => _log.add('add'),
        icon: const Icon(Icons.add),
      ),
    ],
    bottom: [
      IconButton(
        tooltip: 'Home',
        onPressed: () => _log.add('home'),
        icon: const Icon(Icons.home),
      ),
    ],
    child: Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: Column(
        children: [
          const _Counter(),
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const AlertDialog(title: Text('Dialog')),
              ),
              child: const Text('open dialog'),
            ),
          ),
          Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).pushNamed('/detail'),
              child: const Text('open detail'),
            ),
          ),
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (sheet) => TextButton(
                  onPressed: () => Navigator.of(sheet).pushNamedAndRemoveUntil(
                    '/detail',
                    (route) => route.isFirst,
                  ),
                  child: const Text('detail from sheet'),
                ),
              ),
              child: const Text('open sheet'),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Detail extends StatelessWidget {
  const _Detail();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AdaptiveAppBar(
      title: const Text('Detail'),
      actions: [
        StripAction(
          child: IconButton(
            tooltip: 'Share',
            onPressed: () => _log.add('share'),
            icon: const Icon(Icons.share),
          ),
        ),
        StripAction(
          stripChild: IconButton(
            tooltip: 'Save',
            onPressed: () => _log.add('save'),
            icon: const Icon(Icons.check),
          ),
          child: TextButton(
            onPressed: () => _log.add('save'),
            child: const Text('Save'),
          ),
        ),
        const Text('stays'),
      ],
    ),
  );
}

final _detailRoutes = {'/detail': (BuildContext _) => const _Detail()};

bool _inStrip(WidgetTester tester, Finder finder) {
  final rect = tester.getRect(finder);
  return rect.left >= 382 && rect.top >= 174 && rect.bottom <= 678 - 34;
}

void main() {
  setUp(_log.clear);

  testWidgets('lays pages out beside the strip', (tester) async {
    _closedWindow(tester);
    await _pumpApp(tester, home: const _Home());

    expect(tester.getSize(find.byType(Scaffold)), const Size(382, 678));
    expect(_inStrip(tester, find.byTooltip('Add')), isTrue);
    expect(_inStrip(tester, find.byTooltip('Home')), isTrue);
    expect(
      tester.getRect(find.byTooltip('Add')).top,
      lessThan(tester.getRect(find.byTooltip('Home')).top),
    );
    await tester.tap(find.byTooltip('Add'));
    expect(_log, ['add']);
  });

  testWidgets('shows the toolbar of the page on top', (tester) async {
    _closedWindow(tester);
    await _pumpApp(tester, home: const _Home(), routes: _detailRoutes);

    await tester.tap(find.text('open detail'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add'), findsNothing);
    expect(_inStrip(tester, find.byType(BackButton)), isTrue);
    expect(_inStrip(tester, find.byTooltip('Share')), isTrue);
    // Text actions stay in the horizontal bar unless they have a symbol.
    expect(_inStrip(tester, find.byTooltip('Save')), isTrue);
    expect(find.text('Save'), findsNothing);
    expect(tester.getRect(find.text('stays')).right, lessThanOrEqualTo(382));
    // Back first, then the actions, top down.
    expect(
      tester.getRect(find.byType(BackButton)).top,
      lessThan(tester.getRect(find.byTooltip('Share')).top),
    );

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Detail'), findsNothing);
    expect(_inStrip(tester, find.byTooltip('Add')), isTrue);
  });

  testWidgets('a long press presses a strip button; its tooltip labels it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    _closedWindow(tester);
    await _pumpApp(tester, home: const _Home());

    await tester.longPress(find.byTooltip('Add'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_log, ['add']);
    expect(find.text('Add'), findsNothing);
    expect(
      find.semantics.byPredicate((node) => node.tooltip == 'Add'),
      findsOne,
    );
    semantics.dispose();
  });

  testWidgets('a touch across the strip beside a button presses it', (
    tester,
  ) async {
    _closedWindow(tester);
    await _pumpApp(tester, home: const _Home());

    final add = tester.getRect(find.byTooltip('Add'));
    expect(add.width, lessThan(84));
    await tester.tapAt(Offset(383, add.center.dy));
    await tester.tapAt(Offset(465, add.top + 1));
    expect(_log, ['add', 'add']);
    final home = tester.getRect(find.byTooltip('Home'));
    await tester.tapAt(Offset(465, home.center.dy));
    expect(_log, ['add', 'add', 'home']);
    // Between the buttons, nothing.
    await tester.tapAt(Offset(424, (add.bottom + home.top) / 2));
    expect(_log, ['add', 'add', 'home']);
  });

  testWidgets('the strip is inert under a dialog until it has gone', (
    tester,
  ) async {
    _closedWindow(tester);
    final semantics = tester.ensureSemantics();
    await _pumpApp(tester, home: const _Home());

    final addNode = find.semantics.byPredicate((node) => node.tooltip == 'Add');
    expect(addNode, findsOne);
    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    expect(addNode, findsNothing);
    await tester.tap(find.byTooltip('Add'), warnIfMissed: false);
    expect(_log, isEmpty);

    // A tap on the strip dismisses the dialog, as its barrier would.
    await tester.tapAt(const Offset(424, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byTooltip('Add'), warnIfMissed: false);
    expect(_log, isEmpty, reason: 'still closing');

    await tester.pumpAndSettle();
    expect(find.text('Dialog'), findsNothing);
    await tester.tap(find.byTooltip('Add'));
    expect(_log, ['add']);
    semantics.dispose();
  });

  testWidgets('a dialog over a page without a toolbar dims the strip too', (
    tester,
  ) async {
    _closedWindow(tester);
    await _pumpApp(
      tester,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(title: Text('Dialog')),
            ),
            child: const Text('open dialog'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(424, 400));
    await tester.pumpAndSettle();
    expect(find.text('Dialog'), findsNothing);
  });

  testWidgets('follows a page pushed from a sheet', (tester) async {
    _closedWindow(tester);
    await _pumpApp(tester, home: const _Home(), routes: _detailRoutes);

    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('detail from sheet'));
    await tester.pumpAndSettle();

    expect(_inStrip(tester, find.byTooltip('Share')), isTrue);
    await tester.tap(find.byTooltip('Share'));
    expect(_log, ['share'], reason: 'no barrier left from the sheet');
  });

  testWidgets('pages keep their state when the strip comes and goes', (
    tester,
  ) async {
    _closedWindow(tester);
    final layout = ValueNotifier(_closed);
    addTearDown(layout.dispose);
    await _pumpApp(tester, home: const _Home(), layout: layout);
    await tester.tap(find.byType(_Counter));
    await tester.pump();
    expect(find.text('taps 1'), findsOneWidget);

    // Opened in portrait: no strip.
    tester.view.physicalSize = const Size(669, 951);
    tester.view.padding = const FakeViewPadding(top: 82, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 82, bottom: 34);
    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add'), findsNothing);
    expect(tester.getSize(find.byType(Scaffold)), const Size(669, 951));
    expect(find.text('taps 1'), findsOneWidget);

    // Turned to the book pose: strip on the right again.
    tester.view.physicalSize = const Size(951, 669);
    tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
    layout.value = const DeviceLayout(
      verticalBarSide: VerticalBarSide.right,
      folds: [],
      occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Scaffold)), const Size(867, 669));
    expect(find.text('taps 1'), findsOneWidget);
  });

  testWidgets('without the host, the app bar is a plain AppBar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: const _Home(), routes: _detailRoutes),
    );
    await tester.tap(find.text('open detail'));
    await tester.pumpAndSettle();

    expect(find.text('Save'), findsOneWidget);
    expect(find.byTooltip('Share'), findsOneWidget);
    final appBar = tester.getRect(find.byType(AppBar));
    expect(appBar.contains(tester.getCenter(find.byType(BackButton))), isTrue);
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
