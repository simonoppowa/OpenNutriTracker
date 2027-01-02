import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/dri_reference.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/core/utils/safe_url_launcher.dart';

/// Daily micronutrient summary that aggregates the nutrients reporters keep
/// asking for — fibre, sodium, saturated fat, sugar, calcium, iron, potassium,
/// vitamin D, vitamin B12, and magnesium — across the day's intake list and
/// renders each as a "value / reference" row with a small progress bar.
///
/// The references are sensible DRIs for an average adult (FDA Daily Values
/// where applicable). Iron and magnesium are gender-aware because the gap
/// between female and male DRIs is large enough that a single number would
/// mislead one group or the other.
///
/// As a follow-up to #160 the panel now supports two extra dimensions:
///   * a Day / Week SegmentedButton toggle. "Week" computes a 7-day rolling
///     average (today + the previous 6 days) so the user can see whether a
///     single low-iron day was actually an outlier; references stay the
///     same. The previous days' intakes are fetched via [GetIntakeUsecase]
///     in [didChangeDependencies] and again whenever [selectedDay] changes.
///   * a per-nutrient show/hide map persisted on [ConfigEntity]. Defaults to
///     "everything visible"; the user can hide individual nutrients from
///     Settings → Nutrients (see [NutrientPanelKeys]).
///
/// Computation is on the fly from [intakes] (plus the fetched week window
/// when Week is selected). PR #314 added the per-meal micronutrient fields
/// on [MealNutrimentsDBO]; this widget simply sums them.
class DailyNutrientPanel extends StatefulWidget {
  final List<IntakeEntity> intakes;

  /// The day the panel is summarising. Used as the anchor for the weekly
  /// rolling average (today + the previous 6 days). Defaults to the day the
  /// configured day start makes "today".
  final DateTime? selectedDay;

  /// Forwarded from the diary day view so the panel can prefer the user's
  /// per-nutrient goals (set in Settings → Nutrient goals, #173) over
  /// the published daily references. Null on days the user hasn't tracked
  /// yet — in which case the panel falls back to the default DRIs.
  final TrackedDayEntity? trackedDay;

  const DailyNutrientPanel({
    super.key,
    required this.intakes,
    this.selectedDay,
    this.trackedDay,
  });

  // ---- Default daily references (#173) ----------------------------------
  // Published DRIs / FDA Daily Values used when the user hasn't set their
  // own target in Settings → Nutrient goals. Iron and magnesium default
  // to a gender-aware value; the rest are gender-neutral.
  static const double defaultFibreRefG = 30.0;
  static const double defaultSaturatedFatRefG = 20.0;
  static const double defaultSugarRefG = 50.0;
  static const double defaultSodiumRefMg = 2300.0;
  static const double defaultCalciumRefMg = 1000.0;
  static const double defaultIronRefMg = 14.0; // no profile
  static const double defaultPotassiumRefMg = 3500.0;
  static const double defaultVitaminDRefUg = 15.0;
  static const double defaultVitaminB12RefUg = 2.4;
  static const double defaultMagnesiumRefMg = 355.0; // non-binary midpoint
  // #1624: used only without a profile; with one, the IOM row applies.
  // Where the female and male RDAs differ these are the adult midpoints.
  // At most one decimal: the home screen widget rounds its goals to that.
  static const double defaultZincRefMg = 9.5;
  static const double defaultPhosphorusRefMg = 700.0;
  static const double defaultVitaminARefUg = 800.0;
  static const double defaultVitaminCRefMg = 82.5;
  static const double defaultVitaminB6RefMg = 1.3;
  static const double defaultNiacinRefMg = 15.0;
  static const double defaultThiaminRefMg = 1.2;
  static const double defaultRiboflavinRefMg = 1.2;
  static const double defaultPantothenicAcidRefMg = 5.0;
  static const double defaultVitaminERefMg = 15.0;
  static const double defaultCopperRefMg = 0.9;
  static const double defaultManganeseRefMg = 2.1;
  static const double defaultSeleniumRefUg = 55.0;

  /// Pure helpers that prefer the user's [TrackedDayEntity] per-nutrient
  /// goal when set, falling back to the published default otherwise.
  /// Public because the unit test suite asserts each one in isolation.
  static double resolveFibreReference(TrackedDayEntity? trackedDay) =>
      trackedDay?.fibreGoal ?? defaultFibreRefG;

  /// The reference used when the user has set no goal of their own: the
  /// IOM row for [user]'s age and gender (#245) when the table has one,
  /// else [fallback]. The panel and Settings -> Nutrient goals both read
  /// their defaults through here, so the two cannot disagree (#1365).
  static double defaultReferenceFor(
    String nutrientKey,
    UserEntity? user,
    double fallback,
  ) {
    if (user != null) {
      final dri = getReferenceFor(nutrient: nutrientKey, user: user);
      if (dri != null) return dri.amount;
    }
    return fallback;
  }

  static double resolveSatFatReference(TrackedDayEntity? trackedDay) =>
      trackedDay?.satFatGoal ?? defaultSaturatedFatRefG;

  static double resolveSugarsReference(TrackedDayEntity? trackedDay) =>
      trackedDay?.sugarsGoal ?? defaultSugarRefG;

  static double resolveSodiumReference(TrackedDayEntity? trackedDay) =>
      trackedDay?.sodiumGoal ?? defaultSodiumRefMg;

  static double resolveCalciumReference(TrackedDayEntity? trackedDay) =>
      trackedDay?.calciumGoal ?? defaultCalciumRefMg;

  /// Iron uses a gender-aware default that the caller supplies, since the
  /// female / male DRIs (18 vs 8 mg) are far enough apart that an averaged
  /// number would mislead one group.
  static double resolveIronReference(
    TrackedDayEntity? trackedDay,
    double genderDefault,
  ) =>
      trackedDay?.ironGoal ?? genderDefault;

  static double resolvePotassiumReference(TrackedDayEntity? trackedDay) =>
      trackedDay?.potassiumGoal ?? defaultPotassiumRefMg;

  static double resolveVitaminDReference(TrackedDayEntity? trackedDay) =>
      trackedDay?.vitaminDGoal ?? defaultVitaminDRefUg;

  static double resolveVitaminB12Reference(TrackedDayEntity? trackedDay) =>
      trackedDay?.vitaminB12Goal ?? defaultVitaminB12RefUg;

  static double resolveMagnesiumReference(TrackedDayEntity? trackedDay) =>
      trackedDay?.magnesiumGoal ?? defaultMagnesiumRefMg;

  /// The reference the panel shows for [nutrientKey]: the day's own goal,
  /// else the IOM row for [user], else the published default. Null for a
  /// key that is not one of [NutrientPanelKeys.all]. The home screen
  /// widget reads its goals here, so it cannot disagree with the panel.
  static double? referenceFor(
    String nutrientKey,
    UserEntity? user,
    TrackedDayEntity? trackedDay,
  ) {
    double pick(double? own, double fallback) =>
        own ?? defaultReferenceFor(nutrientKey, user, fallback);
    final td = trackedDay;
    switch (nutrientKey) {
      case NutrientPanelKeys.fiber:
        return pick(td?.fibreGoal, defaultFibreRefG);
      case NutrientPanelKeys.sodium:
        return pick(td?.sodiumGoal, defaultSodiumRefMg);
      case NutrientPanelKeys.saturatedFat:
        return resolveSatFatReference(td);
      case NutrientPanelKeys.sugar:
        return resolveSugarsReference(td);
      case NutrientPanelKeys.calcium:
        return pick(td?.calciumGoal, defaultCalciumRefMg);
      case NutrientPanelKeys.iron:
        return pick(
          td?.ironGoal,
          _DailyNutrientPanelState._ironRefForUser(user),
        );
      case NutrientPanelKeys.potassium:
        return pick(td?.potassiumGoal, defaultPotassiumRefMg);
      case NutrientPanelKeys.vitaminD:
        return pick(td?.vitaminDGoal, defaultVitaminDRefUg);
      case NutrientPanelKeys.vitaminB12:
        return pick(td?.vitaminB12Goal, defaultVitaminB12RefUg);
      case NutrientPanelKeys.magnesium:
        return pick(
          td?.magnesiumGoal,
          _DailyNutrientPanelState._magnesiumRefForUser(user),
        );
      // #1624: no per-day goal fields yet, as in the panel below.
      case NutrientPanelKeys.zinc:
        return pick(null, defaultZincRefMg);
      case NutrientPanelKeys.phosphorus:
        return pick(null, defaultPhosphorusRefMg);
      case NutrientPanelKeys.vitaminA:
        return pick(null, defaultVitaminARefUg);
      case NutrientPanelKeys.vitaminC:
        return pick(null, defaultVitaminCRefMg);
      case NutrientPanelKeys.vitaminB6:
        return pick(null, defaultVitaminB6RefMg);
      case NutrientPanelKeys.niacin:
        return pick(null, defaultNiacinRefMg);
      case NutrientPanelKeys.thiamin:
        return pick(null, defaultThiaminRefMg);
      case NutrientPanelKeys.riboflavin:
        return pick(null, defaultRiboflavinRefMg);
      case NutrientPanelKeys.pantothenicAcid:
        return pick(null, defaultPantothenicAcidRefMg);
      case NutrientPanelKeys.vitaminE:
        return pick(null, defaultVitaminERefMg);
      case NutrientPanelKeys.copper:
        return pick(null, defaultCopperRefMg);
      case NutrientPanelKeys.manganese:
        return pick(null, defaultManganeseRefMg);
      case NutrientPanelKeys.selenium:
        return pick(null, defaultSeleniumRefUg);
    }
    return null;
  }

  @override
  State<DailyNutrientPanel> createState() => _DailyNutrientPanelState();
}

class _DailyNutrientPanelState extends State<DailyNutrientPanel> {
  _NutrientView _view = _NutrientView.day;
  // Collapsed by default — see the build method's note on visual weight.
  // Persists for the lifetime of the screen; revisiting the day view
  // resets it, which feels right given how secondary the detail is.
  bool _expanded = false;

  Future<_PanelData>? _panelDataFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _panelDataFuture ??= _loadPanelData();
  }

  @override
  void didUpdateWidget(covariant DailyNutrientPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The parent passes a fresh intake list whenever the day changes or an
    // intake is added/removed. Refetch so the weekly average stays accurate
    // and the visibility map picks up any Settings edits.
    if (oldWidget.intakes != widget.intakes ||
        oldWidget.selectedDay != widget.selectedDay) {
      _panelDataFuture = _loadPanelData();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_PanelData>(
      future: _panelDataFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        // Render the daily view (no weekly history yet) while the future
        // resolves — keeps the panel from blank-flashing on every rebuild.
        return _buildPanel(context, data);
      },
    );
  }

  Future<_PanelData> _loadPanelData() async {
    UserEntity? user;
    try {
      user = await locator<GetUserUsecase>().getUserData();
    } catch (_) {
      // Pre-onboarding / tests: fall back to gender-neutral defaults.
      user = null;
    }

    Map<String, bool> visibility = const <String, bool>{};
    var dayStartHours = 0;
    var dayStartMinutes = 0;
    try {
      final config = await locator<GetConfigUsecase>().getConfig();
      visibility = config.nutrientPanelVisibility;
      dayStartHours = config.dayStartOffsetHours;
      dayStartMinutes = config.dayStartOffsetMinutes;
    } catch (_) {
      // Tests without the locator wired up — default to "all visible" and a
      // day that starts at midnight.
    }

    List<IntakeEntity> weekIntakes = widget.intakes;
    try {
      final anchor =
          widget.selectedDay ??
          DayBoundaryCalc.currentLogicalDayLabel(
            dayStartHours,
            dayStartMinutes,
          );
      weekIntakes = await _fetchLastSevenDaysIntakes(
        anchor,
        dayStartHours,
        dayStartMinutes,
      );
    } catch (_) {
      // If the intake use case isn't registered (tests), the daily view
      // still works fine — fall back to whatever the parent gave us.
      weekIntakes = widget.intakes;
    }

    return _PanelData(
      user: user,
      visibility: visibility,
      weekIntakes: weekIntakes,
    );
  }

  /// The entries the Diary lists on [anchor] and the six days before it. The
  /// day start decides which day an entry belongs to there, so it has to be
  /// passed on here as well (#139).
  Future<List<IntakeEntity>> _fetchLastSevenDaysIntakes(
    DateTime anchor,
    int dayStartHours,
    int dayStartMinutes,
  ) async {
    final getIntakeUsecase = locator<GetIntakeUsecase>();
    final all = <IntakeEntity>[];
    for (final day in CalendarDayCalc.daysEnding(anchor, 7)) {
      for (final getIntakeByDay in [
        getIntakeUsecase.getBreakfastIntakeByDay,
        getIntakeUsecase.getLunchIntakeByDay,
        getIntakeUsecase.getDinnerIntakeByDay,
        getIntakeUsecase.getSnackIntakeByDay,
        getIntakeUsecase.getExtraMealIntakesByDay,
      ]) {
        all.addAll(
          await getIntakeByDay(
            day,
            dayStartOffsetHours: dayStartHours,
            dayStartOffsetMinutes: dayStartMinutes,
          ),
        );
      }
    }
    return all;
  }

  Widget _buildPanel(BuildContext context, _PanelData? data) {
    final user = data?.user;
    final visibility = data?.visibility ?? const <String, bool>{};
    // Pick the right source for totals. Daily view sums today's intakes;
    // weekly view sums the seven-day window and then divides each total by
    // seven to get an average daily intake.
    final isWeekly = _view == _NutrientView.week;
    final source = isWeekly ? (data?.weekIntakes ?? widget.intakes) : widget.intakes;
    final totals = NutrientPanelTotals.fromIntakes(source, weekly: isWeekly);
    final fiberG = totals.fiberG;
    final sodiumMg = totals.sodiumMg;
    final saturatedFatG = totals.saturatedFatG;
    final sugarG = totals.sugarG;
    final calciumMg = totals.calciumMg;
    final ironMg = totals.ironMg;
    final potassiumMg = totals.potassiumMg;
    final vitaminDMcg = totals.vitaminDMcg;
    final vitaminB12Mcg = totals.vitaminB12Mcg;
    final magnesiumMg = totals.magnesiumMg;
    final zincMg = totals.zincMg;
    final phosphorusMg = totals.phosphorusMg;
    final vitaminAMcg = totals.vitaminAMcg;
    final vitaminCMg = totals.vitaminCMg;
    final vitaminB6Mg = totals.vitaminB6Mg;
    final niacinMg = totals.niacinMg;

    // Reference values are sensible adult DRIs / FDA Daily Values. Iron's
    // reference uses UserEntity.gender so women see 18mg and men see 8mg;
    // magnesium follows the same gender-aware pattern (400/310). Non-binary
    // users get a midpoint, in line with the app's existing averaged-
    // reference convention for non-binary calculations.
    // Per-nutrient targets — route through the public resolver helpers so
    // the unit tests and the build method share a single source of truth.
    final td = widget.trackedDay;
    // Helper: prefer the per-day tracked override, then the IOM age-banded
    // DRI when a user record is available, then the gender-agnostic default
    // the panel has always used as a last resort. This keeps the existing
    // resolver helpers as the single source of truth for tests, but layers
    // the age-aware IOM lookup (#245) on top for users we know enough about.
    double resolveWithDri(
      double? Function() trackedOverride,
      String nutrientKey,
      double fallback,
    ) {
      return trackedOverride() ??
          DailyNutrientPanel.defaultReferenceFor(nutrientKey, user, fallback);
    }

    final fiberRefG = resolveWithDri(
      () => td?.fibreGoal,
      NutrientPanelKeys.fiber,
      DailyNutrientPanel.defaultFibreRefG,
    );
    final sodiumRefMg = resolveWithDri(
      () => td?.sodiumGoal,
      NutrientPanelKeys.sodium,
      DailyNutrientPanel.defaultSodiumRefMg,
    );
    // Saturated fat and sugars have no IOM RDA — the resolver helper still
    // returns the published FDA Daily Value as the fallback for both.
    final saturatedFatRefG = DailyNutrientPanel.resolveSatFatReference(td);
    final sugarRefG = DailyNutrientPanel.resolveSugarsReference(td);
    final calciumRefMg = resolveWithDri(
      () => td?.calciumGoal,
      NutrientPanelKeys.calcium,
      DailyNutrientPanel.defaultCalciumRefMg,
    );
    final ironRefMg = resolveWithDri(
      () => td?.ironGoal,
      NutrientPanelKeys.iron,
      _ironRefForUser(user),
    );
    final potassiumRefMg = resolveWithDri(
      () => td?.potassiumGoal,
      NutrientPanelKeys.potassium,
      DailyNutrientPanel.defaultPotassiumRefMg,
    );
    final vitaminDRefMcg = resolveWithDri(
      () => td?.vitaminDGoal,
      NutrientPanelKeys.vitaminD,
      DailyNutrientPanel.defaultVitaminDRefUg,
    );
    final vitaminB12RefMcg = resolveWithDri(
      () => td?.vitaminB12Goal,
      NutrientPanelKeys.vitaminB12,
      DailyNutrientPanel.defaultVitaminB12RefUg,
    );
    final magnesiumRefMg = resolveWithDri(
      () => td?.magnesiumGoal,
      NutrientPanelKeys.magnesium,
      _magnesiumRefForUser(user),
    );
    // #1624: no per-day goal fields yet, so the IOM row (or the default
    // when there is no profile) is the reference.
    double dri(String key, double fallback) =>
        DailyNutrientPanel.defaultReferenceFor(key, user, fallback);
    final zincRefMg = dri(
      NutrientPanelKeys.zinc,
      DailyNutrientPanel.defaultZincRefMg,
    );
    final phosphorusRefMg = dri(
      NutrientPanelKeys.phosphorus,
      DailyNutrientPanel.defaultPhosphorusRefMg,
    );
    final vitaminARefMcg = dri(
      NutrientPanelKeys.vitaminA,
      DailyNutrientPanel.defaultVitaminARefUg,
    );
    final vitaminCRefMg = dri(
      NutrientPanelKeys.vitaminC,
      DailyNutrientPanel.defaultVitaminCRefMg,
    );
    final vitaminB6RefMg = dri(
      NutrientPanelKeys.vitaminB6,
      DailyNutrientPanel.defaultVitaminB6RefMg,
    );
    final niacinRefMg = dri(
      NutrientPanelKeys.niacin,
      DailyNutrientPanel.defaultNiacinRefMg,
    );

    final s = S.of(context);
    final allRows = <_PanelRow>[
      _PanelRow(
        key: NutrientPanelKeys.fiber,
        label: s.fiberLabel,
        value: fiberG,
        reference: fiberRefG,
        unit: 'g',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.sodium,
        label: s.sodiumLabel,
        value: sodiumMg,
        reference: sodiumRefMg,
        unit: 'mg',
        excessMatters: true,
      ),
      _PanelRow(
        key: NutrientPanelKeys.saturatedFat,
        label: s.saturatedFatLabel,
        value: saturatedFatG,
        reference: saturatedFatRefG,
        unit: 'g',
        excessMatters: true,
      ),
      _PanelRow(
        key: NutrientPanelKeys.sugar,
        label: s.sugarLabel,
        value: sugarG,
        reference: sugarRefG,
        unit: 'g',
        excessMatters: true,
      ),
      _PanelRow(
        key: NutrientPanelKeys.calcium,
        label: s.calciumLabel,
        value: calciumMg,
        reference: calciumRefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.iron,
        label: s.ironLabel,
        value: ironMg,
        reference: ironRefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.potassium,
        label: s.potassiumLabel,
        value: potassiumMg,
        reference: potassiumRefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.vitaminD,
        label: s.vitaminDLabel,
        value: vitaminDMcg,
        reference: vitaminDRefMcg,
        unit: 'µg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.vitaminB12,
        label: s.vitaminB12Label,
        value: vitaminB12Mcg,
        reference: vitaminB12RefMcg,
        unit: 'µg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.magnesium,
        label: s.magnesiumLabel,
        value: magnesiumMg,
        reference: magnesiumRefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.zinc,
        label: s.zincLabel,
        value: zincMg,
        reference: zincRefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.phosphorus,
        label: s.phosphorusLabel,
        value: phosphorusMg,
        reference: phosphorusRefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.vitaminA,
        label: s.vitaminALabel,
        value: vitaminAMcg,
        reference: vitaminARefMcg,
        unit: 'µg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.vitaminC,
        label: s.vitaminCLabel,
        value: vitaminCMg,
        reference: vitaminCRefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.vitaminB6,
        label: s.vitaminB6Label,
        value: vitaminB6Mg,
        reference: vitaminB6RefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.niacin,
        label: s.niacinLabel,
        value: niacinMg,
        reference: niacinRefMg,
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.thiamin,
        label: s.thiaminLabel,
        value: totals.thiaminMg,
        reference: dri(
          NutrientPanelKeys.thiamin,
          DailyNutrientPanel.defaultThiaminRefMg,
        ),
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.riboflavin,
        label: s.riboflavinLabel,
        value: totals.riboflavinMg,
        reference: dri(
          NutrientPanelKeys.riboflavin,
          DailyNutrientPanel.defaultRiboflavinRefMg,
        ),
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.pantothenicAcid,
        label: s.pantothenicAcidLabel,
        value: totals.pantothenicAcidMg,
        reference: dri(
          NutrientPanelKeys.pantothenicAcid,
          DailyNutrientPanel.defaultPantothenicAcidRefMg,
        ),
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.vitaminE,
        label: s.vitaminELabel,
        value: totals.vitaminEMg,
        reference: dri(
          NutrientPanelKeys.vitaminE,
          DailyNutrientPanel.defaultVitaminERefMg,
        ),
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.copper,
        label: s.copperLabel,
        value: totals.copperMg,
        reference: dri(
          NutrientPanelKeys.copper,
          DailyNutrientPanel.defaultCopperRefMg,
        ),
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.manganese,
        label: s.manganeseLabel,
        value: totals.manganeseMg,
        reference: dri(
          NutrientPanelKeys.manganese,
          DailyNutrientPanel.defaultManganeseRefMg,
        ),
        unit: 'mg',
        excessMatters: false,
      ),
      _PanelRow(
        key: NutrientPanelKeys.selenium,
        label: s.seleniumLabel,
        value: totals.seleniumMcg,
        reference: dri(
          NutrientPanelKeys.selenium,
          DailyNutrientPanel.defaultSeleniumRefUg,
        ),
        unit: 'µg',
        excessMatters: false,
      ),
    ];

    // Filter by the user's per-nutrient visibility setting. Anything not
    // mentioned in the map defaults to visible.
    final shownRows = allRows
        .where((row) => visibility[row.key] ?? true)
        .toList();
    final anyIncomplete = shownRows.any(
      (row) => totals.incomplete.contains(row.key),
    );
    final visibleRows = shownRows
        .map(
          (row) => _NutrientRow(
            label: row.label,
            value: totals.unknown.contains(row.key) ? null : row.value,
            incomplete: totals.incomplete.contains(row.key),
            reference: row.reference,
            unit: row.unit,
            excessMatters: row.excessMatters,
          ),
        )
        .toList();

    // Collapsed by default: the diary day view already carries a lot of
    // visual weight (kcal summary, macro circles, sortable meal sections),
    // so the nutrient detail sits inside an ExpansionTile and only reveals
    // itself when the user explicitly opens it. The header still shows
    // "Today's nutrients" so the affordance is discoverable.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing8,
        Dimens.spacing16,
        Dimens.spacing4,
      ),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing8),
        child: Theme(
          // Strips the dividers ExpansionTile would otherwise draw above and
          // below itself — they fight with the calm card surface the panel
          // now sits inside.
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            shape: const RoundedRectangleBorder(borderRadius: Dimens.borderRadiusL),
            collapsedShape: const RoundedRectangleBorder(borderRadius: Dimens.borderRadiusL),
            tilePadding: const EdgeInsets.symmetric(horizontal: Dimens.spacing12),
            childrenPadding: const EdgeInsets.fromLTRB(
              Dimens.spacing12,
              0.0,
              Dimens.spacing12,
              Dimens.spacing16,
            ),
            title: Row(
              children: [
                Expanded(
                  child: AutoSizeText(
                    s.diaryNutrientPanelTitle,
                    maxLines: 1,
                    minFontSize: 12,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                // Inline info icon. Tapping it pops the data-disclaimer
                // dialog without expanding the panel — IconButton's own
                // InkResponse consumes the pointer event, so the
                // surrounding ExpansionTile doesn't toggle.
                Semantics(
                  identifier: 'dri-panel-info',
                  child: IconButton(
                    tooltip: s.driPanelInfoTitle,
                    icon: Icon(
                      Icons.info_outline_rounded,
                      size: 22,
                      color: palette.textMuted,
                    ),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing8),
                    onPressed: () => _showDataDisclaimer(context, s),
                  ),
                ),
              ],
            ),
            initiallyExpanded: _expanded,
            onExpansionChanged: (open) => setState(() => _expanded = open),
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: SegmentedButton<_NutrientView>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  showSelectedIcon: false,
                  segments: <ButtonSegment<_NutrientView>>[
                    ButtonSegment(
                      value: _NutrientView.day,
                      label: Text(s.nutrientPanelDayLabel),
                    ),
                    ButtonSegment(
                      value: _NutrientView.week,
                      label: Text(s.nutrientPanelWeekLabel),
                    ),
                  ],
                  selected: <_NutrientView>{_view},
                  onSelectionChanged: (selection) {
                    setState(() => _view = selection.first);
                  },
                ),
              ),
              const SizedBox(height: Dimens.spacing8),
              if (visibleRows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Dimens.spacing4),
                  child: Text(
                    s.nutrientPanelAllHiddenLabel,
                    style: textTheme.bodySmall?.copyWith(color: palette.textMuted),
                  ),
                )
              else ...[
                ...visibleRows,
                if (anyIncomplete)
                  Padding(
                    padding: const EdgeInsets.only(top: Dimens.spacing4),
                    child: Text(
                      s.nutrientPanelIncompleteNote,
                      style: textTheme.bodySmall?.copyWith(
                        color: palette.textMuted,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showDataDisclaimer(BuildContext context, S s) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(Icons.info_outline),
          title: Text(s.driPanelInfoTitle),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.driPanelInfoBody),
                const SizedBox(height: 12.0),
                Text(s.diaryNutrientPanelDataDisclaimer),
                const SizedBox(height: 16.0),
                Semantics(
                  identifier: 'dri-panel-info-link',
                  child: InkWell(
                    // Best-effort link launch: silently no-ops if the platform
                    // cannot open the URL, which is friendlier than throwing
                    // in front of the user.
                    onTap: () => tryLaunchExternalUrl(driSourceUrl),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4.0),
                      child: Text(
                        s.driPanelInfoLinkLabel,
                        style:
                            Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                                  color: Theme.of(dialogContext)
                                      .colorScheme
                                      .primary,
                                  decoration: TextDecoration.underline,
                                ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(s.dialogOKLabel),
            ),
          ],
        );
      },
    );
  }

  // Gender-aware defaults for the two nutrients where female / male DRIs
  // disagree substantively. Non-binary users route through their chosen
  // [CaloriesProfileEntity] just like the calorie calculation does
  // (see [TDEECalc.getTDEEKcalIOM2005]): Estrogen-typical → female value,
  // Testosterone-typical → male value, Averaged (default) → midpoint.
  // This keeps a single source of truth for what "non-binary → which
  // reference" means across the app, rather than the nutrient panel
  // silently disagreeing with the calorie panel a few sections above.
  static double _ironRefForUser(UserEntity? user) {
    const female = 18.0;
    const male = 8.0;
    const averaged = DailyNutrientPanel.defaultIronRefMg;
    return _dispatchGenderReference(
      user,
      female: female,
      male: male,
      averaged: averaged,
    );
  }

  static double _magnesiumRefForUser(UserEntity? user) {
    const female = 310.0;
    const male = 400.0;
    const averaged = 355.0;
    return _dispatchGenderReference(
      user,
      female: female,
      male: male,
      averaged: averaged,
    );
  }

  static double _dispatchGenderReference(
    UserEntity? user, {
    required double female,
    required double male,
    required double averaged,
  }) {
    if (user == null) return averaged;
    switch (user.gender) {
      case UserGenderEntity.female:
        return female;
      case UserGenderEntity.male:
        return male;
      case UserGenderEntity.nonBinary:
        switch (user.caloriesProfile ?? CaloriesProfileEntity.averaged) {
          case CaloriesProfileEntity.averaged:
            return averaged;
          case CaloriesProfileEntity.estrogenTypical:
            return female;
          case CaloriesProfileEntity.testosteroneTypical:
            return male;
        }
    }
  }
}

enum _NutrientView { day, week }

/// Pure-function helper that aggregates a list of intakes into per-nutrient
/// totals. Pulled out of the widget so unit tests can exercise it directly
/// without spinning up a Flutter binding. `weekly: true` divides every total
/// by 7 to convert a seven-day window into an average daily intake.
class NutrientPanelTotals {
  final double fiberG;
  final double sodiumMg;
  final double saturatedFatG;
  final double sugarG;
  final double calciumMg;
  final double ironMg;
  final double potassiumMg;
  final double vitaminDMcg;
  final double vitaminB12Mcg;
  final double magnesiumMg;
  final double zincMg;
  final double phosphorusMg;
  final double vitaminAMcg;
  final double vitaminCMg;
  final double vitaminB6Mg;
  final double niacinMg;
  final double thiaminMg;
  final double riboflavinMg;
  final double pantothenicAcidMg;
  final double vitaminEMg;
  final double copperMg;
  final double manganeseMg;
  final double seleniumMcg;

  /// The [NutrientPanelKeys] at least one of the entries has no value for, so
  /// that the total can be too low, as `NutrientDayEntity.isIncomplete` says
  /// for Trends.
  final Set<String> incomplete;

  /// Those of [incomplete] that no entry has a value for: the total is not 0
  /// but unknown.
  final Set<String> unknown;

  const NutrientPanelTotals({
    required this.fiberG,
    required this.sodiumMg,
    required this.saturatedFatG,
    required this.sugarG,
    required this.calciumMg,
    required this.ironMg,
    required this.potassiumMg,
    required this.vitaminDMcg,
    required this.vitaminB12Mcg,
    required this.magnesiumMg,
    required this.zincMg,
    required this.phosphorusMg,
    required this.vitaminAMcg,
    required this.vitaminCMg,
    required this.vitaminB6Mg,
    required this.niacinMg,
    required this.thiaminMg,
    required this.riboflavinMg,
    required this.pantothenicAcidMg,
    required this.vitaminEMg,
    required this.copperMg,
    required this.manganeseMg,
    required this.seleniumMcg,
    required this.incomplete,
    required this.unknown,
  });

  factory NutrientPanelTotals.fromIntakes(
    List<IntakeEntity> intakes, {
    bool weekly = false,
  }) {
    final divisor = weekly ? 7.0 : 1.0;
    final incomplete = <String>{};
    final unknown = <String>{};
    double sum(String key, double? Function(MealNutrimentsEntity n) pick) {
      var total = 0.0;
      var withValue = 0;
      for (final intake in intakes) {
        final per100 = pick(intake.meal.nutriments);
        if (per100 == null) continue;
        withValue++;
        total += intake.amount * per100 / 100.0;
      }
      if (withValue < intakes.length) {
        incomplete.add(key);
        if (withValue == 0) unknown.add(key);
      }
      return total / divisor;
    }

    return NutrientPanelTotals(
      fiberG: sum(NutrientPanelKeys.fiber, (n) => n.fiber100),
      sodiumMg: sum(NutrientPanelKeys.sodium, (n) => n.sodium100),
      saturatedFatG: sum(
        NutrientPanelKeys.saturatedFat,
        (n) => n.saturatedFat100,
      ),
      sugarG: sum(NutrientPanelKeys.sugar, (n) => n.sugars100),
      calciumMg: sum(NutrientPanelKeys.calcium, (n) => n.calcium100),
      ironMg: sum(NutrientPanelKeys.iron, (n) => n.iron100),
      potassiumMg: sum(NutrientPanelKeys.potassium, (n) => n.potassium100),
      vitaminDMcg: sum(NutrientPanelKeys.vitaminD, (n) => n.vitaminD100),
      vitaminB12Mcg: sum(NutrientPanelKeys.vitaminB12, (n) => n.vitaminB12100),
      magnesiumMg: sum(NutrientPanelKeys.magnesium, (n) => n.magnesium100),
      zincMg: sum(NutrientPanelKeys.zinc, (n) => n.zinc100),
      phosphorusMg: sum(NutrientPanelKeys.phosphorus, (n) => n.phosphorus100),
      vitaminAMcg: sum(NutrientPanelKeys.vitaminA, (n) => n.vitaminA100),
      vitaminCMg: sum(NutrientPanelKeys.vitaminC, (n) => n.vitaminC100),
      vitaminB6Mg: sum(NutrientPanelKeys.vitaminB6, (n) => n.vitaminB6100),
      niacinMg: sum(NutrientPanelKeys.niacin, (n) => n.niacin100),
      thiaminMg: sum(NutrientPanelKeys.thiamin, (n) => n.thiamin100),
      riboflavinMg: sum(NutrientPanelKeys.riboflavin, (n) => n.riboflavin100),
      pantothenicAcidMg: sum(
        NutrientPanelKeys.pantothenicAcid,
        (n) => n.pantothenicAcid100,
      ),
      vitaminEMg: sum(NutrientPanelKeys.vitaminE, (n) => n.vitaminE100),
      copperMg: sum(NutrientPanelKeys.copper, (n) => n.copper100),
      manganeseMg: sum(NutrientPanelKeys.manganese, (n) => n.manganese100),
      seleniumMcg: sum(NutrientPanelKeys.selenium, (n) => n.selenium100),
      incomplete: incomplete,
      unknown: unknown,
    );
  }
}

/// Stable identifiers for the panel's nutrient rows. These are the keys the
/// per-nutrient visibility map uses on [ConfigEntity], so renaming any of
/// them is a backward-incompatible change: existing visibility overrides
/// would silently lose their associations.
class NutrientPanelKeys {
  NutrientPanelKeys._();

  static const String fiber = 'fiber';
  static const String sodium = 'sodium';
  static const String saturatedFat = 'saturated_fat';
  static const String sugar = 'sugar';
  static const String calcium = 'calcium';
  static const String iron = 'iron';
  static const String potassium = 'potassium';
  static const String vitaminD = 'vitamin_d';
  static const String vitaminB12 = 'vitamin_b12';
  static const String magnesium = 'magnesium';
  // #1624: stored per food already; totalled on the panel from here on.
  static const String zinc = 'zinc';
  static const String phosphorus = 'phosphorus';
  static const String vitaminA = 'vitamin_a';
  static const String vitaminC = 'vitamin_c';
  static const String vitaminB6 = 'vitamin_b6';
  static const String niacin = 'niacin';
  static const String thiamin = 'thiamin';
  static const String riboflavin = 'riboflavin';
  static const String pantothenicAcid = 'pantothenic_acid';
  static const String vitaminE = 'vitamin_e';
  static const String copper = 'copper';
  static const String manganese = 'manganese';
  static const String selenium = 'selenium';

  static const List<String> all = <String>[
    fiber,
    sodium,
    saturatedFat,
    sugar,
    calcium,
    iron,
    potassium,
    vitaminD,
    vitaminB12,
    magnesium,
    zinc,
    phosphorus,
    vitaminA,
    vitaminC,
    vitaminB6,
    niacin,
    thiamin,
    riboflavin,
    pantothenicAcid,
    vitaminE,
    copper,
    manganese,
    selenium,
  ];
}

class _PanelData {
  final UserEntity? user;
  final Map<String, bool> visibility;
  final List<IntakeEntity> weekIntakes;

  _PanelData({
    required this.user,
    required this.visibility,
    required this.weekIntakes,
  });
}

class _PanelRow {
  final String key;
  final String label;
  final double value;
  final double reference;
  final String unit;
  final bool excessMatters;

  _PanelRow({
    required this.key,
    required this.label,
    required this.value,
    required this.reference,
    required this.unit,
    required this.excessMatters,
  });
}

class _NutrientRow extends StatelessWidget {
  final String label;

  /// Null when no food says how much it has.
  final double? value;

  /// Whether some food does not say, which makes [value] a lower bound.
  final bool incomplete;
  final double reference;
  final String unit;

  /// Whether going over the reference is a problem (sodium, saturated fat,
  /// sugar) versus simply not meeting a target (fibre, calcium, iron,
  /// potassium, vitamin D, vitamin B12, magnesium). Affects the colour the
  /// bar turns when the user goes over.
  final bool excessMatters;

  const _NutrientRow({
    required this.label,
    required this.value,
    required this.incomplete,
    required this.reference,
    required this.unit,
    required this.excessMatters,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;
    final value = this.value;
    final ratio = value != null && reference > 0 ? value / reference : 0.0;
    final clamped = ratio.clamp(0.0, 1.0).toDouble();
    final color = _colorForRatio(context, ratio);
    final amount = value == null
        ? missingNutrientPlaceholder
        : '${incomplete ? '≥ ' : ''}'
              '${value.toStringAsFixed(value >= 10 ? 0 : 1)}';
    final valueLabel = '$amount'
        ' / ${reference.toStringAsFixed(reference >= 10 ? 0 : 1)}$unit';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Dimens.spacing8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A value too wide for the rest of the line, as "≥ 1234 / 2300mg" is
          // with large text, goes below the label.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Dimens.spacing4,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: palette.textStrong,
                  ),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Dimens.spacing4,
                  children: [
                    // For ceiling nutrients (sodium, saturated fat, sugar) the
                    // reference is a limit to stay under, not a target to
                    // reach. A small qualifier says so, since the bare "x / y"
                    // reads as a goal otherwise.
                    if (excessMatters)
                      Text(
                        s.nutrientPanelLimitLabel,
                        style: textTheme.labelSmall?.copyWith(
                          color: palette.textMuted,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    Text(
                      valueLabel,
                      style: textTheme.bodySmall?.copyWith(
                        color: palette.textStrong,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Dimens.spacing8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8.0),
            child: LinearProgressIndicator(
              value: clamped,
              minHeight: 8.0,
              backgroundColor: palette.surfaceMuted,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  Color _colorForRatio(BuildContext context, double ratio) {
    final scheme = Theme.of(context).colorScheme;
    if (excessMatters) {
      // Sodium / saturated fat / sugar: amber as you approach the reference,
      // red once you cross it, green while comfortably below.
      if (ratio >= 1.0) return scheme.error;
      if (ratio >= 0.8) return Colors.amber.shade700;
      return scheme.primary;
    } else {
      // Fibre / calcium / iron / potassium / vitamin D / B12 / magnesium:
      // amber while still well short of the reference, primary green once
      // you reach it. Going over isn't a concern at these values from food
      // alone.
      if (ratio >= 1.0) return scheme.primary;
      if (ratio >= 0.5) return Colors.amber.shade700;
      return scheme.primary.withValues(alpha: 0.6);
    }
  }
}
