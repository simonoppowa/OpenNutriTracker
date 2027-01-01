import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/shown_nutrients_screen.dart';

import '../../helpers/shown_text.dart';
import '../../helpers/test_l10n.dart';

class _AddConfig extends Fake implements AddConfigUsecase {
  final stored = <ShownNutrients>[];
  Completer<void>? gate;
  bool fails = false;

  @override
  Future<void> setConfigShownNutrients(ShownNutrients shown) async {
    await gate?.future;
    if (fails) throw StateError('disk full');
    stored.add(shown);
  }
}

class _HomeBloc extends Fake implements HomeBloc {
  final added = <HomeEvent>[];
  @override
  void add(HomeEvent event) => added.add(event);
}

/// Settings → Shown nutrients (#1312).
void main() {
  late _AddConfig config;
  late _HomeBloc home;
  late EnergyMacrosVisibilityProvider visibility;

  setUp(() {
    config = _AddConfig();
    home = _HomeBloc();
    locator
      ..registerSingleton<AddConfigUsecase>(config)
      ..registerSingleton<HomeBloc>(home);
  });
  tearDown(locator.reset);

  Future<void> pump(
    WidgetTester tester, {
    ShownNutrients nutrients = const ShownNutrients(),
    Size size = const Size(400, 2400),
    TextScaler? textScaler,
  }) async {
    visibility = EnergyMacrosVisibilityProvider.of(nutrients);
    addTearDown(visibility.dispose);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appShowingEnergyAndMacros(
        const ShownNutrientsScreen(),
        visibility: visibility,
        textScaler: textScaler,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tile(String key) => find.descendant(
    of: find.byWidgetPredicate(
      (w) =>
          w is Semantics && w.properties.identifier == 'shown-nutrients-$key',
    ),
    matching: find.byType(SwitchListTile),
  );

  bool isOn(WidgetTester tester, String key) =>
      tester.widget<SwitchListTile>(tile(key)).value;

  testWidgets('starts with what is shown today and lists every nutrient', (
    tester,
  ) async {
    await pump(tester);

    for (final key in ShownNutrients.macroKeys) {
      expect(isOn(tester, key), isTrue, reason: key);
    }
    for (final key in NutrientPanelKeys.all) {
      expect(isOn(tester, key), isFalse, reason: key);
    }
    expect(
      find.byType(SwitchListTile),
      findsNWidgets(4 + NutrientPanelKeys.all.length),
    );
  });

  testWidgets('hides a value once that is stored, then reloads Home, which '
      'writes the widgets', (tester) async {
    await pump(tester);
    config.gate = Completer<void>();

    await tester.tap(tile('carbs'));
    await tester.pumpAndSettle();
    expect(visibility.nutrients.carbs, isTrue);
    expect(home.added, isEmpty);

    config.gate!.complete();
    await tester.pumpAndSettle();
    expect(config.stored, [const ShownNutrients(carbs: false)]);
    expect(visibility.nutrients, const ShownNutrients(carbs: false));
    expect(isOn(tester, 'carbs'), isFalse);
    expect(home.added.single, isA<LoadItemsEvent>());
  });

  testWidgets('two quick taps keep both changes', (tester) async {
    await pump(tester);
    config.gate = Completer<void>();

    await tester.tap(tile('energy'));
    await tester.tap(tile('fiber'));
    config.gate!.complete();
    await tester.pumpAndSettle();

    const expected = ShownNutrients(energy: false, highlights: {'fiber'});
    expect(config.stored.last, expected);
    expect(visibility.nutrients, expected);
  });

  testWidgets('a change that cannot be stored is not made, says so, and can '
      'be tried again', (tester) async {
    await pump(tester);
    config.fails = true;

    await tester.tap(tile('fat'));
    await tester.pumpAndSettle();
    expect(isOn(tester, 'fat'), isTrue);
    expect(visibility.nutrients, const ShownNutrients());
    expect(home.added, isEmpty);
    expect(find.text(l10nEn.preparedFoodSaveErrorLabel), findsOneWidget);

    config.fails = false;
    await tester.tap(tile('fat'));
    await tester.pumpAndSettle();
    expect(visibility.nutrients.fat, isFalse);
  });

  testWidgets('everything can be turned off and on again', (tester) async {
    await pump(tester);
    for (final key in ShownNutrients.macroKeys) {
      await tester.tap(tile(key));
      await tester.pumpAndSettle();
    }
    expect(config.stored.last.toKeys(), isEmpty);

    for (final key in [...ShownNutrients.macroKeys, ...NutrientPanelKeys.all]) {
      await tester.tap(tile(key));
      await tester.pumpAndSettle();
    }
    expect(
      visibility.nutrients,
      ShownNutrients(highlights: NutrientPanelKeys.all.toSet()),
    );
  });

  testWidgets('fits a small phone at a large font and says name and state to '
      'a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      size: const Size(320, 9000),
      textScaler: const TextScaler.linear(3),
    );

    expect(tester.takeException(), isNull);
    expect(
      tester.getSemantics(tile('energy')),
      isSemantics(
        label: 'Calories',
        identifier: 'shown-nutrients-energy',
        isToggled: true,
        hasToggledState: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });
}
