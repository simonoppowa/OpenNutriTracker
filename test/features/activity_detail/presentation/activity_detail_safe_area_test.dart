import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/activity_detail/activity_detail_screen.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_info_button.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_title_expanded.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../fixture/user_entity_fixtures.dart';

/// The activity detail screen paints its canvas colour behind the status bar
/// and the home indicator.
///
/// A `SafeArea` around the whole `Scaffold` shrank the page to the safe
/// rectangle, so nothing painted the insets and they showed as black bars on
/// iPhones. The page now fills the screen; the pinned app bar keeps its
/// content below the status bar and the bottom sheet keeps Add above the
/// home indicator.
void main() {
  final getIt = GetIt.instance;

  // A large iPhone with a Dynamic Island: 430 x 932 points, 59 pt status
  // bar, 34 pt home indicator.
  const screen = Size(430, 932);
  const topInset = 59.0;
  const bottomInset = 34.0;
  const keyboardHeight = 300.0;
  const devicePixelRatio = 3.0;

  // The real font, so that text takes the height it does on a phone.
  setUpAll(() async {
    final font = File('fonts/Nunito.ttf').readAsBytes();
    await (FontLoader(
      'Nunito',
    )..addFont(font.then(ByteData.sublistView))).load();
  });

  setUp(() {
    getIt.registerFactory<ActivityDetailBloc>(
      () => ActivityDetailBloc(
        _FakeGetUserUsecase(),
        _FakeAddUserActivityUsecase(),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeAddCustomActivityTemplateUsecase(),
        _FakeGetCustomActivityTemplatesUsecase(),
      ),
    );
  });

  tearDown(() async {
    await getIt.reset();
  });

  Future<void> pumpActivityDetail(
    WidgetTester tester,
    Brightness brightness, {
    Size size = screen,
    double top = topInset,
    double bottom = bottomInset,
    double textScale = 1,
    PhysicalActivityEntity activity =
        PhysicalActivityFixtures.moderateBicycling,
  }) async {
    tester.view.physicalSize = size * devicePixelRatio;
    tester.view.devicePixelRatio = devicePixelRatio;
    final padding = FakeViewPadding(
      top: top * devicePixelRatio,
      bottom: bottom * devicePixelRatio,
    );
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          theme: buildAppTheme(
            brightness == Brightness.dark ? AppPalette.dark : AppPalette.light,
          ),
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              settings: RouteSettings(
                arguments: ActivityDetailScreenArguments(
                  activity,
                  DateTime(2026, 10, 25),
                ),
              ),
              builder: (_) => const ActivityDetailScreen(),
            ),
          ],
          // Without a route factory MaterialApp builds no Navigator at all.
          onGenerateRoute: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a moving keyboard does not rebuild the page or the sheet', (
    tester,
  ) async {
    await pumpActivityDetail(tester, Brightness.light);
    final field = find.descendant(
      of: find.byType(ActivityDetailBottomSheet),
      matching: find.byType(TextFormField),
    );
    expect(find.byType(CustomScrollView), findsOneWidget);
    expect(field, findsWidgets);

    var pageRebuilds = 0;
    var sheetRebuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is CustomScrollView) pageRebuilds++;
      if (element.widget is ActivityDetailBottomSheet) sheetRebuilds++;
    };
    try {
      // The keyboard slides up over ten frames and covers the home indicator
      // on the way, so both insets change.
      for (var frame = 1; frame <= 10; frame++) {
        tester.view.viewInsets = FakeViewPadding(
          bottom: keyboardHeight * devicePixelRatio * frame / 10,
        );
        tester.view.padding = FakeViewPadding(
          top: topInset * devicePixelRatio,
          bottom: math.max(
            0,
            (bottomInset - keyboardHeight * frame / 10) * devicePixelRatio,
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }

    expect(
      tester.getRect(find.byType(ActivityDetailBottomSheet)).bottom,
      screen.height - keyboardHeight,
      reason: 'the sheet must still follow the keyboard',
    );
    expect(pageRebuilds, 0);
    expect(sheetRebuilds, 0);
  });

  testWidgets('rotating with the keyboard up keeps the typed amount and '
      'focus', (tester) async {
    await pumpActivityDetail(tester, Brightness.light);
    final amount = find
        .descendant(
          of: find.byType(ActivityDetailBottomSheet),
          matching: find.byType(EditableText),
        )
        .first;
    await tester.tap(amount);
    await tester.enterText(amount, '7');
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(1180, 820) * devicePixelRatio;
    tester.view.viewInsets = const FakeViewPadding(
      bottom: keyboardHeight * devicePixelRatio,
    );
    await tester.pumpAndSettle();

    final editable = tester.widget<EditableText>(amount);
    expect(editable.controller.text, '7');
    expect(editable.focusNode.hasFocus, isTrue);
    expect(
      tester.getRect(find.byType(ActivityDetailBottomSheet)).bottom,
      820 - keyboardHeight,
    );
  });

  for (final (brightness, palette) in [
    (Brightness.light, AppPalette.light),
    (Brightness.dark, AppPalette.dark),
  ]) {
    group('in ${brightness.name} theme', () {
      final activityDetailScaffold = find.descendant(
        of: find.byType(ActivityDetailScreen),
        matching: find.byType(Scaffold),
      );
      final bottomSheet = find.descendant(
        of: find.byType(ActivityDetailBottomSheet),
        matching: find.byType(BottomSheet),
      );
      final add = find.descendant(
        of: bottomSheet,
        matching: find.byIcon(Icons.add_rounded),
      );

      testWidgets('the page fills the status bar and home indicator areas', (
        tester,
      ) async {
        await pumpActivityDetail(tester, brightness);

        expect(
          tester.getRect(activityDetailScaffold.first),
          Offset.zero & screen,
          reason: 'the page must cover the insets, or they show black',
        );
        expect(
          tester.widget<Scaffold>(activityDetailScaffold.first).backgroundColor,
          palette.canvas,
        );
        final appBar = find.descendant(
          of: find.byType(ActivityDetailScreen),
          matching: find.byType(AppBar),
        );
        expect(tester.getRect(appBar).top, 0);
        expect(tester.widget<AppBar>(appBar).backgroundColor, palette.canvas);
        expect(
          tester.getRect(bottomSheet).bottom,
          screen.height,
          reason: 'the sheet surface paints behind the home indicator',
        );
      });

      testWidgets('the header and Add stay inside the safe area', (
        tester,
      ) async {
        await pumpActivityDetail(tester, brightness);

        final title = find.descendant(
          of: find.byType(ActivityTitleExpanded),
          matching: find.byType(RichText),
        );
        expect(tester.getRect(title.first).top, greaterThanOrEqualTo(topInset));
        expect(
          tester.getRect(add).bottom,
          lessThanOrEqualTo(screen.height - bottomInset),
        );
      });

      testWidgets('with the keyboard up, the sheet drops the home indicator '
          'gap', (tester) async {
        await pumpActivityDetail(tester, brightness);
        final gapWithoutKeyboard =
            tester.getRect(bottomSheet).bottom - tester.getRect(add).bottom;

        // As on a device: the keyboard covers the home indicator, so the
        // engine reports no bottom padding while it is up.
        tester.view.viewInsets = const FakeViewPadding(
          bottom: keyboardHeight * devicePixelRatio,
        );
        tester.view.padding = const FakeViewPadding(
          top: topInset * devicePixelRatio,
        );
        await tester.pumpAndSettle();

        expect(
          tester.getRect(bottomSheet).bottom,
          screen.height - keyboardHeight,
        );
        expect(
          tester.getRect(bottomSheet).bottom - tester.getRect(add).bottom,
          gapWithoutKeyboard - bottomInset,
        );
      });
    });
  }

  group('spacing', () {
    final sheet = find.descendant(
      of: find.byType(ActivityDetailBottomSheet),
      matching: find.byType(BottomSheet),
    );
    final credit = find.byType(ActivityInfoButton);

    testWidgets('Add stands clear of the fields', (tester) async {
      await pumpActivityDetail(tester, Brightness.light);

      final add = tester.getRect(
        find.descendant(of: sheet, matching: find.bySubtype<ElevatedButton>()),
      );
      final quantityField = tester.getRect(
        find.descendant(of: sheet, matching: find.byType(TextFormField)),
      );
      expect(add.top - quantityField.bottom, 16);
    });

    testWidgets('the source credit shows above the sheet at 402x874', (
      tester,
    ) async {
      await pumpActivityDetail(
        tester,
        Brightness.light,
        size: const Size(402, 874),
        top: 62,
      );

      expect(
        tester.getRect(credit).bottom,
        lessThanOrEqualTo(tester.getRect(sheet).top),
      );
    });

    testWidgets('at 375x667 and 200% text the credit scrolls clear of the '
        'sheet', (tester) async {
      await pumpActivityDetail(
        tester,
        Brightness.light,
        size: const Size(375, 667),
        top: 20,
        bottom: 0,
        textScale: 2,
      );
      final page = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      page.jumpTo(page.position.maxScrollExtent);
      await tester.pumpAndSettle();

      expect(
        tester.getRect(credit).bottom,
        lessThanOrEqualTo(tester.getRect(sheet).top),
      );
      // The collapsed app bar, as painted.
      expect(
        tester.getRect(credit).top,
        greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
      );
    });

    for (final size in const [Size(360, 640), Size(390, 844)]) {
      testWidgets('at ${size.width.toInt()}x${size.height.toInt()} and 200% '
          'text the energy of a Custom activity scrolls clear of the sheet', (
        tester,
      ) async {
        _ignoreListTileInkAssertion();
        await pumpActivityDetail(
          tester,
          Brightness.light,
          size: size,
          top: 24,
          textScale: 2,
          activity: PhysicalActivityEntity.custom,
        );
        final page = tester
            .widget<CustomScrollView>(find.byType(CustomScrollView))
            .controller!;
        page.jumpTo(page.position.maxScrollExtent);
        await tester.pumpAndSettle();

        final energy = find.text('0 kcal');
        final gap = tester.getRect(sheet).top - tester.getRect(energy).bottom;
        expect(gap, greaterThanOrEqualTo(0));

        // Resting on the sheet, all of it shows below the collapsed app bar.
        page.jumpTo(page.offset - gap);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(energy).top,
          greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
        );
      });
    }
  });

  group('in landscape', () {
    const cutout = 48.0;

    Future<(Rect, Rect)> pumpLandscape(
      WidgetTester tester, {
      required Size size,
      FakeViewPadding padding = const FakeViewPadding(
        left: cutout * devicePixelRatio,
        top: 24 * devicePixelRatio,
        bottom: 24 * devicePixelRatio,
      ),
    }) async {
      await pumpActivityDetail(tester, Brightness.light);
      tester.view.physicalSize = size * devicePixelRatio;
      tester.view.padding = padding;
      tester.view.viewPadding = padding;
      await tester.pumpAndSettle();
      final sheet = find.descendant(
        of: find.byType(ActivityDetailBottomSheet),
        matching: find.byType(BottomSheet),
      );
      return (
        tester.getRect(
          find.descendant(of: sheet, matching: find.byType(Material)).first,
        ),
        tester.getRect(
          find.descendant(
            of: sheet,
            matching: find.bySubtype<ElevatedButton>(),
          ),
        ),
      );
    }

    testWidgets('a centred sheet clear of the cutout has even margins', (
      tester,
    ) async {
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(914, 411),
      );

      expect(sheet.left, greaterThan(cutout));
      expect(add.left - sheet.left, moreOrLessEquals(sheet.right - add.right));
    });

    testWidgets('a centred sheet clear of a cutout on the right has even '
        'margins', (tester) async {
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(914, 411),
        padding: const FakeViewPadding(right: cutout * devicePixelRatio),
      );

      expect(sheet.right, lessThan(914 - cutout));
      expect(add.left - sheet.left, moreOrLessEquals(sheet.right - add.right));
    });

    testWidgets('a sheet that reaches the cutout keeps Add clear of it', (
      tester,
    ) async {
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(600, 400),
      );

      expect(sheet.left, 0);
      expect(add.left, greaterThanOrEqualTo(cutout));
      // The sheet's own border is a pixel wide.
      expect(
        add.left - cutout,
        moreOrLessEquals(sheet.right - add.right, epsilon: 1),
      );
    });

    testWidgets('a sheet partly under the cutout moves only as far as it '
        'must', (tester) async {
      // 20 of the 48 points are beside the sheet already.
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(680, 400),
      );

      expect(sheet.left, 20);
      expect(
        (add.left - sheet.left) - (sheet.right - add.right),
        moreOrLessEquals(cutout - 20, epsilon: 2),
      );
    });

    testWidgets('a cutout on the right is handled the same', (tester) async {
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(600, 400),
        padding: const FakeViewPadding(right: cutout * devicePixelRatio),
      );

      expect(add.right, lessThanOrEqualTo(sheet.right - cutout));
    });
  });
}

class _FakeGetUserUsecase implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeAddUserActivityUsecase implements AddUserActivityUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeAddTrackedDayUsecase implements AddTrackedDayUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetKcalGoalUsecase implements GetKcalGoalUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetMacroGoalUsecase implements GetMacroGoalUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeAddCustomActivityTemplateUsecase
    implements AddCustomActivityTemplateUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetCustomActivityTemplatesUsecase
    implements GetCustomActivityTemplatesUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

/// The sheet's "Save as template" row trips a debug-only ink assertion that
/// has nothing to do with the layout.
void _ignoreListTileInkAssertion() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains(
      'ListTile background color or ink splashes may be invisible',
    )) {
      return;
    }
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}
