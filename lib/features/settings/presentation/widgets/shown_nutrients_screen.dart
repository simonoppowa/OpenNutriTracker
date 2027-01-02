import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show toBeginningOfSentenceCase;
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/highlighted_nutrients.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/settings_rows.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/nutrient_trend_card.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// Settings → Shown nutrients (#1312): which of calories, carbs, fat and
/// protein are shown, and which other nutrients are put at a glance as well.
/// What each choice does is decided in `energy_macros_visibility.dart`.
class ShownNutrientsScreen extends StatefulWidget {
  const ShownNutrientsScreen({super.key});

  /// The names of what is shown, for the row that opens this screen.
  static String summary(BuildContext context) {
    final s = S.of(context);
    final shown = shownNutrients(context);
    final names = [
      for (final (key, name) in _mainNames(s))
        if (shown.shows(key)) name,
      for (final nutrient in highlightedNutrients(context))
        NutrientTrendCard.labelOf(s, nutrient),
    ];
    if (names.isEmpty) return s.settingsShownNutrientsNone;
    return _sentenceCase(s, names.join(', '));
  }

  static List<(String, String)> _mainNames(S s) => [
    (ShownNutrients.energyKey, s.trendsCaloriesLabel),
    (ShownNutrients.carbsKey, s.carbsLabel),
    (ShownNutrients.fatKey, s.fatLabel),
    (ShownNutrients.proteinKey, s.proteinLabel),
  ];

  static String _sentenceCase(S s, String text) =>
      toBeginningOfSentenceCase(text, s.localeName) ?? text;

  @override
  State<ShownNutrientsScreen> createState() => _ShownNutrientsScreenState();
}

class _ShownNutrientsScreenState extends State<ShownNutrientsScreen> {
  static final _log = Logger('ShownNutrientsScreen');

  /// One change after the other: each starts from the choice the one before
  /// it stored, so two quick taps do not undo each other.
  Future<void> _saving = Future.value();

  void _toggle(String key, bool shown) {
    final visibility = context.read<EnergyMacrosVisibilityProvider>();
    _saving = _saving.then((_) => _save(visibility, key, shown));
  }

  /// Stored first: Home reads the choice back for the home-screen widgets,
  /// and a value is not hidden on screen that a restart would show again.
  Future<void> _save(
    EnergyMacrosVisibilityProvider visibility,
    String key,
    bool shown,
  ) async {
    final nutrients = visibility.nutrients.withKey(key, shown: shown);
    try {
      await locator<AddConfigUsecase>().setConfigShownNutrients(nutrients);
    } catch (error, stackTrace) {
      _log.severe('Could not store the shown nutrients', error, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).preparedFoodSaveErrorLabel)),
      );
      return;
    }
    visibility.update(nutrients);
    locator<HomeBloc>().add(const LoadItemsEvent());
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    return Scaffold(
      appBar: AppBar(title: Text(s.settingsShownNutrientsLabel)),
      body: ListView(
        padding: const EdgeInsets.all(Dimens.spacing16),
        children: [
          _help(s.shownNutrientsHelp),
          SettingsGroup(
            palette: palette,
            tiles: [
              for (final (key, name) in ShownNutrientsScreen._mainNames(s))
                _switch(key, name),
            ],
          ),
          const SizedBox(height: Dimens.spacing20),
          SettingsCategoryHeader(
            palette: palette,
            label: s.shownNutrientsGlanceLabel,
          ),
          _help(s.shownNutrientsGlanceHelp),
          SettingsGroup(
            palette: palette,
            tiles: [
              for (final nutrient in highlightableNutrients)
                _switch(nutrient.key!, NutrientTrendCard.labelOf(s, nutrient)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _help(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Dimens.spacing12,
      0,
      Dimens.spacing12,
      Dimens.spacing12,
    ),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );

  Widget _switch(String key, String name) => Semantics(
    identifier: 'shown-nutrients-$key',
    child: SwitchListTile(
      title: Text(ShownNutrientsScreen._sentenceCase(S.of(context), name)),
      value: shownNutrients(context).shows(key),
      onChanged: (shown) => _toggle(key, shown),
    ),
  );
}
