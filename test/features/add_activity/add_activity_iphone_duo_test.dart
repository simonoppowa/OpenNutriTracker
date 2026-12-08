import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/recent_activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/activity_item_card.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';

// iPhone Duo held like a book, as the Xcode 27.2 simulator reports it: the
// strip on the right of a 951 pt window, the fold 40 pt wide including
// UIKit's touch margins, so the page is 867 pt with columns 455.5 | 371.5.
const _fold = Rect.fromLTWH(455.5, 0, 40, 669);
const _book = DeviceLayout(
  verticalBarSide: VerticalBarSide.right,
  folds: [DeviceFold(bounds: _fold, active: false)],
  occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
);
const _stripLeft = 867.0;

void _bookWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(951, 669);
  tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
}

/// Open in portrait: the phone layout, no strip and no split.
void _portraitWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(669, 951);
  tester.view.padding = const FakeViewPadding(top: 82, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 82, bottom: 34);
}

Finder _byIdentifier(String id) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == id,
);

void main() {
  setUp(() {
    GetIt.instance
      ..registerLazySingleton<ActivitiesBloc>(
        () => ActivitiesBloc(_FakeGetPhysicalActivityUsecase()),
      )
      ..registerLazySingleton<RecentActivitiesBloc>(
        () => RecentActivitiesBloc(_FakeGetUserActivityUsecase()),
      );
  });

  tearDown(() => GetIt.instance.reset());

  Future<ValueNotifier<DeviceLayout>> pumpScreen(
    WidgetTester tester, {
    required DeviceLayout layout,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = ValueNotifier(layout);
    addTearDown(notifier.dispose);
    final observer = VerticalBarRoutes();
    addTearDown(observer.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          navigatorObservers: [observer],
          builder: (context, child) => DeviceLayoutScope(
            layout: notifier,
            child: VerticalBarHost(routes: observer, child: child!),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: RouteSettings(
                      arguments: AddActivityScreenArguments(
                        day: DateTime(2026, 12, 8),
                      ),
                    ),
                    builder: (_) => const AddActivityScreen(),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return notifier;
  }

  testWidgets('held like a book, the toolbar moves to the strip', (
    tester,
  ) async {
    _bookWindow(tester);
    await pumpScreen(tester, layout: _book);

    final back = find.byType(BackButton);
    final quickAdd = find.byTooltip(l10nEn.quickAddCardLabel);
    final custom = find.byTooltip(l10nEn.customActivityName);
    for (final finder in [back, quickAdd, custom]) {
      expect(tester.getRect(finder).left, greaterThanOrEqualTo(_stripLeft));
    }
    expect(tester.getCenter(back).dy, lessThan(tester.getCenter(quickAdd).dy));
    expect(
      tester.getCenter(quickAdd).dy,
      lessThan(tester.getCenter(custom).dy),
    );
    expect(find.text(l10nEn.quickAddCardLabel), findsNothing);
    expect(_byIdentifier('add-activity-quick-add'), findsOneWidget);
    expect(_byIdentifier('add-activity-custom'), findsOneWidget);
  });

  testWidgets('held like a book, the two tabs sit either side of the fold', (
    tester,
  ) async {
    _bookWindow(tester);
    await pumpScreen(tester, layout: _book);

    expect(find.byType(TabBar), findsNothing);
    expect(
      tester.getRect(find.byType(TextField)).right,
      lessThanOrEqualTo(_fold.left),
    );
    expect(
      tester.getRect(find.byType(ActivityItemCard).first).right,
      lessThanOrEqualTo(_fold.left),
    );
    expect(
      tester.getRect(find.text(l10nEn.recentlyAddedLabel)).left,
      greaterThanOrEqualTo(_fold.right),
    );

    final checked = find.descendant(
      of: find.byType(AddActivityScreen),
      matching: find.byWidgetPredicate(
        (w) => w is RichText || w is InkWell || w is EditableText,
      ),
    );
    expect(checked, findsWidgets);
    for (final element in checked.evaluate()) {
      final box = element.renderObject! as RenderBox;
      // Through the full transform: a floating label is scaled down.
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      expect(
        rect.right <= _fold.left || rect.left >= _fold.right,
        isTrue,
        reason: '${element.widget.runtimeType} at $rect reaches into the fold',
      );
    }
  });

  testWidgets('the search survives opening and turning the device', (
    tester,
  ) async {
    _portraitWindow(tester);
    final layout = await pumpScreen(tester, layout: DeviceLayout.compact);
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.text(l10nEn.quickAddCardLabel), findsOneWidget);

    expect(find.byType(ActivityItemCard), findsNWidgets(3));
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.byType(ActivityItemCard), findsNothing);
    bool focused() => tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode
        .hasFocus;
    expect(focused(), isTrue);

    _bookWindow(tester);
    layout.value = _book;
    await tester.pumpAndSettle();
    // Still being typed into: the field kept its focus.
    expect(focused(), isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'zzz',
    );
    // Still filtered, and the field still says by what.
    expect(find.byType(ActivityItemCard), findsNothing);

    _portraitWindow(tester);
    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'zzz',
    );
    expect(find.byType(TabBar), findsOneWidget);
  });
}

/// Throws on any call the test doesn't expect.
mixin _Unexpected {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetPhysicalActivityUsecase
    with _Unexpected
    implements GetPhysicalActivityUsecase {
  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async => [
    PhysicalActivityFixtures.moderateBicycling,
    PhysicalActivityFixtures.lightDancing,
    PhysicalActivityFixtures.vigorousRunning,
  ];
}

class _FakeGetUserActivityUsecase
    with _Unexpected
    implements GetUserActivityUsecase {
  @override
  Future<List<UserActivityEntity>> getRecentUserActivity() async => [];
}
