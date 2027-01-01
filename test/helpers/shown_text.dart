import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// An app around [home] with the "Show calories and macros" setting at
/// [shown] (#1312). A null [shown] leaves the provider out, which is how the
/// widgets behaved before the setting existed. [nutrients] is a choice for
/// each of them instead.
Widget appShowingEnergyAndMacros(
  Widget home, {
  bool? shown,
  bool usesKilojoules = false,
  EnergyUnit? energyUnit,
  EnergyMacrosVisibilityProvider? visibility,
  ShownNutrients? nutrients,
  TextScaler? textScaler,
}) => MultiProvider(
  providers: [
    ChangeNotifierProvider(
      create: (_) => energyUnit != null
          ? EnergyUnitProvider(energyUnit: energyUnit)
          : EnergyUnitProvider(usesKilojoules: usesKilojoules),
    ),
    if (visibility != null)
      ChangeNotifierProvider.value(value: visibility)
    else if (nutrients != null)
      ChangeNotifierProvider(
        create: (_) => EnergyMacrosVisibilityProvider.of(nutrients),
      )
    else if (shown != null)
      ChangeNotifierProvider(
        create: (_) => EnergyMacrosVisibilityProvider(shown: shown),
      ),
  ],
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    builder: textScaler == null
        ? null
        : (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: textScaler),
            child: child!,
          ),
    home: home,
  ),
);

/// Everything the current screen says: painted text, typed text, tooltips
/// and what a screen reader gets.
List<String> shownStrings(WidgetTester tester) {
  final strings = <String>[
    for (final text in tester.widgetList<RichText>(find.byType(RichText)))
      text.text.toPlainText(),
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    ))
      field.controller.text,
    for (final tip in tester.widgetList<Tooltip>(find.byType(Tooltip)))
      tip.message ?? '',
  ];
  for (final node in find.semantics.byPredicate((_) => true).evaluate()) {
    final data = node.getSemanticsData();
    strings.addAll([data.label, data.value, data.hint, data.tooltip]);
  }
  return strings.where((s) => s.trim().isNotEmpty).toList();
}

/// Figures the fixtures give energy, carbs and fat. None is used for
/// anything else, so one on screen has slipped through.
final _hiddenFigure = RegExp(
  // food, day totals, goals, meal targets, burned, floor
  r'(?<![\d.,])(777|88|44|1554|176|1111|1,111|333|66|555|321|1200|1,200|'
  // kJ: 777, 1111, 555 and 321 kcal
  r'3251|3,251|4648|4,648|2322|2,322|1343|1,343)(?![\d])',
);
final _hiddenWord = RegExp(
  r'\b(kcal|kj|calories?|carbs?|carbohydrates?)\b|(?<!saturated )\bfat\b',
  caseSensitive: false,
);

Iterable<String> _slipped(WidgetTester tester, List<String> allowed) =>
    shownStrings(tester)
        .map((s) => allowed.fold(s, (rest, a) => rest.replaceAll(a, '')))
        .where((s) => _hiddenFigure.hasMatch(s) || _hiddenWord.hasMatch(s));

/// Fails when a fixture's energy, carb or fat figure, or a unit or label for
/// one, is in the text or the semantics. [allowed] names whole texts that
/// may mention them.
void expectNoEnergyOrMacros(
  WidgetTester tester, {
  List<String> allowed = const [],
}) => expect(_slipped(tester, allowed), isEmpty);

/// The other half: with the setting on the same screen does show them, so
/// the check above is not passing on an empty page.
void expectEnergyOrMacros(WidgetTester tester) =>
    expect(_slipped(tester, const []), isNotEmpty);
