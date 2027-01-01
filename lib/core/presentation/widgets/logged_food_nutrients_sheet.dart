import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_info_button.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/off_disclaimer.dart';

/// Opens the nutrients of the logged [intake], for the amount that was
/// logged (#811).
///
/// A sheet of its own rather than the food's page: that page is for adding
/// the food, and its button would log it a second time.
Future<void> showLoggedFoodNutrients(
  BuildContext context,
  IntakeEntity intake, {
  required bool usesImperialUnits,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => LoggedFoodNutrientsSheet(
    intake: intake,
    usesImperialUnits: usesImperialUnits,
  ),
);

class LoggedFoodNutrientsSheet extends StatefulWidget {
  final IntakeEntity intake;
  final bool usesImperialUnits;

  const LoggedFoodNutrientsSheet({
    super.key,
    required this.intake,
    required this.usesImperialUnits,
  });

  @override
  State<LoggedFoodNutrientsSheet> createState() =>
      _LoggedFoodNutrientsSheetState();
}

class _LoggedFoodNutrientsSheetState extends State<LoggedFoodNutrientsSheet> {
  // Off until the setting is read, as on the food's page.
  bool _showMicronutrients = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    setState(() => _showMicronutrients = config.showMicronutrients);
  }

  @override
  Widget build(BuildContext context) {
    final intake = widget.intake;
    final meal = intake.meal;
    final theme = Theme.of(context);
    final palette = theme.brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: palette.textMuted,
    );
    final brands = meal.brands?.trim() ?? '';
    final showEnergy = shownNutrients(context).energy;
    return Semantics(
      identifier: 'logged-food-nutrients',
      container: true,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 1,
        builder: (context, scrollController) => ListView(
          controller: scrollController,
          padding: EdgeInsets.fromLTRB(
            Dimens.spacing24,
            0,
            Dimens.spacing24,
            Dimens.spacing24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Text(
              meal.name ?? '?',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            if (brands.isNotEmpty) ...[
              const SizedBox(height: Dimens.spacing4),
              Text(
                brands,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ],
            const SizedBox(height: Dimens.spacing12),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                if (showEnergy)
                  Text(
                    // A value the food lacks shows as missing, not as 0
                    // (#1474).
                    meal.nutriments.energyKcal100 == null
                        ? missingNutrientPlaceholder
                        : EnergyDisplay.formatWithUnit(
                            context,
                            intake.totalKcal,
                          ),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                MealValueUnitText(
                  value: intake.amount,
                  meal: meal,
                  usesImperialUnits: widget.usesImperialUnits,
                  textStyle: muted,
                  prefix: showEnergy ? ' / ' : '',
                ),
              ],
            ),
            const SizedBox(height: Dimens.spacing24),
            MealDetailNutrimentsTable(
              product: meal,
              usesImperialUnits: widget.usesImperialUnits,
              showMicronutrients: _showMicronutrients,
              totalForAmount: intake.amount,
            ),
            const SizedBox(height: Dimens.spacing16),
            MealInfoButton(
              url: meal.url,
              source: meal.creditedSource,
              backendSource: meal.backendSource,
            ),
            if (meal.creditedSource == MealSourceEntity.off) ...[
              const SizedBox(height: Dimens.spacing16),
              const OffDisclaimer(),
            ],
          ],
        ),
      ),
    );
  }
}
