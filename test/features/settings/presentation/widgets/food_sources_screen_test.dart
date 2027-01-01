import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/off_const.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/food_sources_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

const _urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');

const _bls = 'Bundeslebensmittelschlüssel (BLS)';

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(false, false, false, AppThemeEntity.system);
}

class _FakeAddConfigUsecase extends Fake implements AddConfigUsecase {
  Map<String, bool>? saved;

  @override
  Future<void> setConfigFoodSourceToggles(Map<String, bool> toggles) async =>
      saved = Map<String, bool>.from(toggles);
}

void main() {
  setUpAll(() async {
    // The app's own font: the test font is wider and would wrap sooner.
    final nunito = File('fonts/Nunito.ttf').readAsBytesSync();
    await (FontLoader(
      'Nunito',
    )..addFont(Future.value(ByteData.sublistView(nunito)))).load();
  });

  late _FakeAddConfigUsecase addConfig;
  late List<String> opened;
  late bool browserAvailable;

  setUp(() {
    opened = [];
    browserAvailable = true;
    addConfig = _FakeAddConfigUsecase();
    locator.registerSingleton<GetConfigUsecase>(_FakeGetConfigUsecase());
    locator.registerSingleton<AddConfigUsecase>(addConfig);
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(_urlLauncherChannel, (call) async {
          if (call.method != 'launch') return browserAvailable;
          opened.add(
            (call.arguments as Map<Object?, Object?>)['url']! as String,
          );
          if (!browserAvailable) {
            throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
          }
          return true;
        });
  });

  tearDown(() async {
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(_urlLauncherChannel, null);
    await locator.reset();
  });

  Future<void> pumpScreen(WidgetTester tester, {String locale = 'en'}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(AppPalette.light),
        locale: Locale(locale),
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: const FoodSourcesScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder rowOf(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(SwitchListTile));

  Finder infoButton(String tooltip) => find.ancestor(
    of: find.byTooltip(tooltip),
    matching: find.byType(IconButton),
  );

  String infoLabel(String name) => 'More Information at $name';

  final names = [
    OFFConst.offSourceName,
    for (final code in SPConst.settingsSelectableFoodSources)
      SPConst.foodSourceDisplayNames[code]!,
  ];

  testWidgets('every database is a named switch and a named info button', (
    tester,
  ) async {
    await pumpScreen(tester);

    for (final name in names) {
      final isOff = name == OFFConst.offSourceName;
      expect(
        tester.getSemantics(rowOf(name)),
        isSemantics(
          label: isOff
              ? '$name\n${l10nEn.foodSourcesOffSubtitle}'
              : name,
          hasToggledState: true,
          isToggled: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
        reason: 'switch of $name',
      );
      expect(
        tester.getSemantics(find.byTooltip(infoLabel(name))),
        isSemantics(
          tooltip: infoLabel(name),
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          hasToggledState: false,
        ),
        reason: 'info button of $name',
      );
    }
  });

  testWidgets('a screen reader reaches the info button, then its switch', (
    tester,
  ) async {
    await pumpScreen(tester);

    final order = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (node.label.isNotEmpty) node.label else node.tooltip,
    ];

    final blsSwitch = order.indexOf(_bls);
    expect(blsSwitch, isPositive);
    expect(order[blsSwitch - 1], infoLabel(_bls));
  });

  testWidgets('semantics actions switch the database and open its website', (
    tester,
  ) async {
    await pumpScreen(tester);

    tester.semantics.tap(find.semantics.byLabel(_bls));
    await tester.pumpAndSettle();
    expect(addConfig.saved, {'bls': false});
    expect(opened, isEmpty);

    addConfig.saved = null;
    tester.semantics.tap(
      find.semantics.byPredicate((node) => node.tooltip == infoLabel(_bls)),
    );
    await tester.pumpAndSettle();
    expect(opened, [SPConst.foodSourceWebsites['bls']]);
    expect(addConfig.saved, isNull);
  });

  testWidgets('touch: the info button opens the website, the rest switches', (
    tester,
  ) async {
    await pumpScreen(tester);
    final row = tester.getRect(rowOf(_bls));
    final button = tester.getRect(infoButton(infoLabel(_bls)));

    // As before the button and the switch became separate elements: 48 x 48,
    // 16 from the edge of the row and in its middle.
    expect(button.size, const Size(48, 48));
    expect(button.left, row.left + 16);
    expect(button.center.dy, row.center.dy);

    await tester.tapAt(button.center);
    await tester.tapAt(button.topLeft + const Offset(1, 1));
    await tester.tapAt(button.bottomRight - const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(opened, List.filled(3, SPConst.foodSourceWebsites['bls']));
    expect(addConfig.saved, isNull);

    await tester.tap(find.text(_bls));
    await tester.pumpAndSettle();
    expect(addConfig.saved, {'bls': false});
    await tester.tap(
      find.descendant(of: rowOf(_bls), matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
    expect(addConfig.saved, {'bls': true});
    // The strip between the edge of the screen and the button.
    await tester.tapAt(Offset(row.left + 8, row.center.dy));
    await tester.pumpAndSettle();
    expect(addConfig.saved, {'bls': false});
    expect(opened, hasLength(3));
  });

  testWidgets('the Open Food Facts row switches and opens its website', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.byTooltip(infoLabel(OFFConst.offSourceName)));
    await tester.pumpAndSettle();
    expect(opened, [OFFConst.offWebsiteUrl]);
    expect(addConfig.saved, isNull);

    await tester.tap(find.text(OFFConst.offSourceName));
    await tester.pumpAndSettle();
    expect(addConfig.saved, {OFFConst.offSourceCode: false});
    expect(opened, hasLength(1));
  });

  testWidgets('no translation still says that Open Food Facts is always on', (
    tester,
  ) async {
    await pumpScreen(tester, locale: 'de');

    expect(find.textContaining('immer aktiviert'), findsNothing);
    expect(find.textContaining('only finds your own foods'), findsOneWidget);
  });

  testWidgets('says so when no app can open the website', (tester) async {
    browserAvailable = false;
    await pumpScreen(tester);

    tester.semantics.tap(
      find.semantics.byPredicate((node) => node.tooltip == infoLabel(_bls)),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.errorOpeningBrowser), findsOneWidget);
    expect(addConfig.saved, isNull);
  });

  testWidgets('fits a 320 px screen with large German text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpScreen(tester, locale: 'de');

    final info = infoButton('Weitere Informationen unter $_bls');
    await tester.scrollUntilVisible(info, 200);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final row = tester.getRect(rowOf(_bls));
    final button = tester.getRect(info);
    expect(row.width, 320);
    expect(row.expandToInclude(button), row);
    expect(button.overlaps(tester.getRect(find.text(_bls))), isFalse);

    await tester.tap(info);
    await tester.tap(find.text(_bls));
    await tester.pumpAndSettle();
    expect(opened, [SPConst.foodSourceWebsites['bls']]);
    expect(addConfig.saved, {'bls': false});
  });
}
