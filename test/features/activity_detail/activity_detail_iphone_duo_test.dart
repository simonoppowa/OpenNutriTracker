import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/activity_detail/activity_detail_screen.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_title_expanded.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';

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

void main() {
  setUp(() {
    GetIt.instance.registerFactory<ActivityDetailBloc>(
      () => ActivityDetailBloc(
        _FakeGetUserUsecase(),
        _UnusedAddUserActivityUsecase(),
        _UnusedAddTrackedDayUsecase(),
        _UnusedGetKcalGoalUsecase(),
        _UnusedGetMacroGoalUsecase(),
        _UnusedAddCustomActivityTemplateUsecase(),
        _UnusedGetCustomActivityTemplatesUsecase(),
      ),
    );
  });

  tearDown(() => GetIt.instance.reset());

  /// Pumps the app as main.dart builds it on iOS and opens the custom
  /// activity over a home route, so it has a Back button.
  Future<ValueNotifier<DeviceLayout>> pumpDetail(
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
                      arguments: ActivityDetailScreenArguments(
                        PhysicalActivityEntity.custom,
                        DateTime(2026, 12, 8),
                      ),
                    ),
                    builder: (_) => const ActivityDetailScreen(),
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

  testWidgets('held like a book, Back is in the strip and the page splits', (
    tester,
  ) async {
    _bookWindow(tester);
    await pumpDetail(tester, layout: _book);

    expect(
      tester.getRect(find.byType(BackButton)).left,
      greaterThanOrEqualTo(_stripLeft),
    );
    // Leading: the activity, and the sheet that sets the amount.
    for (final finder in [
      find.byType(ActivityTitleExpanded),
      find.byIcon(PhysicalActivityEntity.custom.displayIcon).first,
      find.byType(ActivityDetailBottomSheet),
    ]) {
      expect(tester.getRect(finder).right, lessThanOrEqualTo(_fold.left));
    }
    // Trailing: what it burns.
    final card = tester.getRect(find.byType(AppCard));
    expect(card.left, greaterThanOrEqualTo(_fold.right));
    expect(card.right, lessThanOrEqualTo(_stripLeft));

    final checked = find.descendant(
      of: find.byType(ActivityDetailScreen),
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

  testWidgets('the sheet keeps what was typed when the device turns', (
    tester,
  ) async {
    _portraitWindow(tester);
    final layout = await pumpDetail(tester, layout: DeviceLayout.compact);
    Finder field(String id) => find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.identifier == id,
      ),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field('activity-detail-template-name-input'), 'Gym');
    await tester.enterText(field('activity-detail-quantity-input'), '300');
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();

    _bookWindow(tester);
    layout.value = _book;
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(ActivityDetailBottomSheet)).right,
      lessThanOrEqualTo(_fold.left),
    );
    String text(String id) =>
        tester.widget<EditableText>(field(id)).controller.text;
    expect(text('activity-detail-template-name-input'), 'Gym');
    expect(text('activity-detail-quantity-input'), '300');
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);

    _portraitWindow(tester);
    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    expect(text('activity-detail-template-name-input'), 'Gym');
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    expect(find.byType(ActivityDetailBottomSheet), findsOneWidget);
  });
}

/// Throws on any call the test doesn't expect.
mixin _Unexpected {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetUserUsecase with _Unexpected implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _UnusedAddUserActivityUsecase
    with _Unexpected
    implements AddUserActivityUsecase {}

class _UnusedAddTrackedDayUsecase
    with _Unexpected
    implements AddTrackedDayUsecase {}

class _UnusedGetKcalGoalUsecase
    with _Unexpected
    implements GetKcalGoalUsecase {}

class _UnusedGetMacroGoalUsecase
    with _Unexpected
    implements GetMacroGoalUsecase {}

class _UnusedAddCustomActivityTemplateUsecase
    with _Unexpected
    implements AddCustomActivityTemplateUsecase {}

class _UnusedGetCustomActivityTemplatesUsecase
    with _Unexpected
    implements GetCustomActivityTemplatesUsecase {}
