import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locale_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_other_options_page_body.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/accent_colour_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/main.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';

const _light = Color(0xFF006E2B);
const _dark = Color(0xFF33E36A);
const _label = 'Original green';

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  int? savedAccent;
  bool? savedMaterialYou;

  @override
  SettingsState get state => SettingsLoadedState(
    '1.0.0',
    false,
    AppThemeEntity.system,
    false,
    useMaterialYou: savedMaterialYou ?? true,
    accentColor: savedAccent,
  );

  @override
  Stream<SettingsState> get stream => const Stream<SettingsState>.empty();

  @override
  void add(SettingsEvent event) {}

  @override
  Future<void> setAccentColor(int? value) async => savedAccent = value;

  @override
  Future<void> setUseMaterialYou(bool value) async => savedMaterialYou = value;
}

Color _swatchColor(WidgetTester tester) {
  final container = tester.widget<Container>(
    find
        .descendant(
          of: find.byTooltip(_label),
          matching: find.byType(Container),
        )
        .first,
  );
  return (container.decoration! as BoxDecoration).color!;
}

Widget _app(ThemeModeProvider theme, AppPalette palette, Widget home) =>
    ChangeNotifierProvider<ThemeModeProvider>.value(
      value: theme,
      child: MaterialApp(
        theme: buildAppTheme(palette),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        locale: const Locale('en'),
        home: home,
      ),
    );

void main() {
  tearDown(() async => locator.reset());

  test('is one of the presets, once, and changes no other accent', () {
    expect(accentPresetColors.where((c) => c == _light), hasLength(1));
    expect(accentPresetColors.toSet(), hasLength(accentPresetColors.length));
    for (final c in accentPresetColors) {
      expect(resolveAccentColor(c.toARGB32(), Brightness.light), c);
      expect(
        resolveAccentColor(c.toARGB32(), Brightness.dark),
        c == _light ? _dark : c,
      );
    }
  });

  test('the default accent stays unchanged', () {
    expect(AppPalette.light.accent, const Color(0xFF0E7A4D));
    expect(AppPalette.dark.accent, const Color(0xFF34D08A));
    final config = ConfigEntity.fromConfigDBO(ConfigDBO.empty());
    expect(config.accentColor, isNull);
    expect(config.useMaterialYou, isTrue);
  });

  test('survives storing, a restart and reading back', () async {
    registerHiveAdaptersOnce();
    final dir = await Directory.systemTemp.createTemp('original_green_');
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);

    Future<ConfigEntity> read(Box<ConfigDBO> box) async =>
        ConfigEntity.fromConfigDBO(
          await ConfigDataSource(
            FakeHiveDBProvider(configBox: box),
          ).getConfig(),
        );

    var box = await Hive.openBox<ConfigDBO>('config');
    await box.put('ConfigKey', ConfigDBO.empty());
    await ConfigDataSource(
      FakeHiveDBProvider(configBox: box),
    ).setConfigAccentColor(_light.toARGB32());
    await box.close();

    box = await Hive.openBox<ConfigDBO>('config');
    expect((await read(box)).accentColor, 0xFF006E2B);

    await ConfigDataSource(
      FakeHiveDBProvider(configBox: box),
    ).setConfigAccentColor(null);
    expect((await read(box)).accentColor, isNull);
  });

  for (final (palette, shown) in [
    (AppPalette.light, _light),
    (AppPalette.dark, _dark),
  ]) {
    final mode = palette.brightness.name;

    testWidgets('Settings offers and saves it ($mode)', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final bloc = _FakeSettingsBloc();
      locator.registerSingleton<SettingsBloc>(bloc);
      final theme = ThemeModeProvider(appTheme: AppThemeEntity.system);
      await tester.pumpWidget(_app(theme, palette, const AccentColourScreen()));
      await tester.pumpAndSettle();

      expect(_swatchColor(tester), shown);
      await tester.tap(find.byTooltip(_label));

      // Both modes store the same value, so switching mode keeps the choice.
      expect(bloc.savedAccent, _light.toARGB32());
      expect(bloc.savedMaterialYou, isFalse);
      expect(theme.accentColor, _light.toARGB32());

      // Reopened, it is the ticked one.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(theme, palette, const AccentColourScreen()));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byTooltip(_label),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the custom dialog previews what the app shows ($mode)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final bloc = _FakeSettingsBloc()..savedAccent = _light.toARGB32();
      locator.registerSingleton<SettingsBloc>(bloc);
      final theme = ThemeModeProvider(appTheme: AppThemeEntity.system);
      await tester.pumpWidget(_app(theme, palette, const AccentColourScreen()));
      await tester.pumpAndSettle();
      final l10n = S.of(tester.element(find.byType(AccentColourScreen)));
      await tester.tap(find.text(l10n.settingsAccentCustomColour));
      await tester.pumpAndSettle();

      Color preview() => tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Container),
            ),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .singleWhere((d) => d.shape == BoxShape.circle)
          .color!;

      expect(preview(), shown);
      // Any other colour is shown as typed.
      await tester.enterText(find.byType(TextField), 'FF5733');
      await tester.pump();
      expect(preview(), const Color(0xFFFF5733));

      // The stored value is the typed one, never the dark shade.
      await tester.enterText(find.byType(TextField), '006E2B');
      await tester.pump();
      expect(preview(), shown);
      await tester.tap(find.text(l10n.dialogOKLabel));
      await tester.pumpAndSettle();
      expect(bloc.savedAccent, _light.toARGB32());
    });

    testWidgets('onboarding offers and reports it ($mode)', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      int? reported;
      bool? materialYou;
      final theme = ThemeModeProvider(appTheme: AppThemeEntity.system);
      await tester.pumpWidget(
        _app(
          theme,
          palette,
          Scaffold(
            body: OnboardingOtherOptionsPageBody(
              setPageContent: (_, _, _, useMaterialYou, accent) {
                materialYou = useMaterialYou;
                reported = accent;
              },
              initialTheme: AppThemeEntity.system,
              initialFoodSourceToggles: const {},
              initialDailyReminderEnabled: false,
              initialUseMaterialYou: true,
              initialAccentColor: null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsIdentifier('onboarding-accent-list'), findsOne);
      expect(_swatchColor(tester), shown);
      await tester.tap(find.byTooltip(_label));
      await tester.pumpAndSettle();

      expect(reported, _light.toARGB32());
      expect(materialYou, isFalse);
      expect(theme.accentColor, _light.toARGB32());
      expect(
        find.descendant(
          of: find.byTooltip(_label),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('the app theme uses the old light and dark pair', (tester) async {
    Future<MaterialApp> pumpApp(int? accent) async {
      await tester.pumpWidget(
        MultiProvider(
          key: UniqueKey(),
          providers: [
            ChangeNotifierProvider(
              create: (_) => ThemeModeProvider(
                appTheme: AppThemeEntity.system,
                useMaterialYou: false,
                accentColor: accent,
              ),
            ),
            ChangeNotifierProvider(create: (_) => LocaleProvider()),
            ChangeNotifierProvider(create: (_) => EnergyUnitProvider()),
          ],
          child: const OpenNutriTrackerApp(userInitialized: false),
        ),
      );
      return tester.widget<MaterialApp>(find.byType(MaterialApp));
    }

    final original = await pumpApp(_light.toARGB32());
    expect(original.theme!.colorScheme.primary, _light);
    expect(original.darkTheme!.colorScheme.primary, _dark);

    final byDefault = await pumpApp(null);
    expect(byDefault.theme!.colorScheme.primary, AppPalette.light.accent);
    expect(byDefault.darkTheme!.colorScheme.primary, AppPalette.dark.accent);
    await tester.pumpWidget(const SizedBox());
  });
}
