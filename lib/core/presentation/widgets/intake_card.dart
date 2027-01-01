import 'package:auto_size_text/auto_size_text.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/ai_estimate_label.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/logged_food_nutrients_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/day_spacing.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/serving_step_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/food_emoji_resolver.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// A logged intake, rendered as a full-width row: a rounded thumbnail, the meal
/// name and amount, and the energy on the trailing edge. Replaces the old
/// 120x120 tile so a day's meals read as a clean scannable list.
class IntakeCard extends StatelessWidget {
  /// What a 12-hour time needs at the normal text size.
  static const double _minTimeWidth = 56;

  /// About the width of a short energy such as "90 kcal" at the normal text
  /// size.
  static const double _shortEnergyWidth = 43;

  /// What the − / + line adds to the height of a card that has one. The
  /// buttons are taller: they reach into the padding and the margin below.
  static const double servingStepperExtent =
      _ServingStepper.height - Dimens.spacing12 - Dimens.spacing4;

  final IntakeEntity intake;
  final Function(BuildContext, IntakeEntity)? onItemLongPressed;
  final Function(BuildContext, IntakeEntity, bool)? onItemTapped;
  final VoidCallback? onDelete;
  final VoidCallback? onShare;

  /// Adds one serving, or takes one off. The buttons show only when this is
  /// set and the food has a serving size, see [showsServingStepper].
  final void Function(IntakeEntity intake, {required bool add})? onServingStep;

  /// Replaces a logged recipe by its ingredients (#1264). Null where that is
  /// not possible, which leaves the action out of the menu.
  final VoidCallback? onSplitRecipe;
  final bool firstListElement;
  final bool usesImperialUnits;
  final DiarySortType? sortType;

  const IntakeCard({
    required super.key,
    required this.intake,
    this.onItemLongPressed,
    this.onItemTapped,
    this.onDelete,
    this.onShare,
    this.onServingStep,
    this.onSplitRecipe,
    required this.firstListElement,
    required this.usesImperialUnits,
    this.sortType,
  });

  /// Whether [intake]'s food has a serving to step by.
  static bool showsServingStepper(IntakeEntity intake) =>
      ServingStepCalc.stepOf(intake) != null;

  @override
  Widget build(BuildContext context) {
    final step = onServingStep;
    final hasStepper = step != null && showsServingStepper(intake);
    final card = _buildCard(context, hasStepper: hasStepper);
    if (!hasStepper) return card;
    // On top of the card rather than inside its InkWell: a tap on − at the
    // last serving must not open the edit dialog, and a screen reader finds
    // the buttons beside the entry, not within its label.
    return Stack(
      children: [
        card,
        PositionedDirectional(
          start: Dimens.spacing16 + Dimens.spacing12,
          end: Dimens.spacing16 + Dimens.spacing12,
          bottom: 0,
          child: _ServingStepper(intake: intake, onStep: step),
        ),
      ],
    );
  }

  Widget _buildCard(BuildContext context, {required bool hasStepper}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(Dimens.radiusM);
    final spacing = DaySpacing.of(context);
    final s = S.of(context);
    final showEnergyAndMacros = showsEnergyAndMacros(context);
    final macro = switch (sortType) {
      final sort? when sort.ranksEnergyOrMacros && !showEnergyAndMacros => null,
      DiarySortType.protein => (intake.totalProteinsGram, s.proteinLabel),
      DiarySortType.carbs => (intake.totalCarbsGram, s.carbsLabel),
      DiarySortType.fat => (intake.totalFatsGram, s.fatLabel),
      _ => null,
    };
    final macroValue = macro == null
        ? null
        : NumberFormat.decimalPatternDigits(
            locale: Localizations.localeOf(context).toString(),
            decimalDigits: 1,
          ).format(macro.$1);
    final time = _timeLabel(context);
    return Padding(
      padding: spacing.rowMargin,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onItemTapped != null
              ? () => onTappedItem(context, usesImperialUnits)
              : null,
          onLongPress: onItemLongPressed != null
              ? () => onLongPressedItem(context)
              : null,
          child: AppCard(
            borderRadius: Dimens.radiusM,
            padding: EdgeInsets.fromLTRB(
              Dimens.spacing12,
              spacing.rowPadding,
              Dimens.spacing12,
              spacing.rowPadding + (hasStepper ? servingStepperExtent : 0),
            ),
            child: Row(
              children: [
                _Thumbnail(
                  intake: intake,
                  palette: palette,
                  size: spacing.thumb,
                ),
                const SizedBox(width: Dimens.spacing12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AutoSizeText(
                        intake.meal.name ?? "?",
                        style: textTheme.titleSmall?.copyWith(color: palette.textStrong),
                        // A long name wraps once at a large font before
                        // it is cut.
                        maxLines: 2,
                        minFontSize: 11,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      // A Quick Add without a weight has no amount to show,
                      // only the made-up 100 g/ml it is stored at (#705), and
                      // no amount to change, so no pencil either.
                      if (intake.hasFixedTotals)
                        Text(
                          s.quickAddCardLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: palette.textMuted,
                          ),
                        )
                      else
                        _Amount(
                          intake: intake,
                          usesImperialUnits: usesImperialUnits,
                          editable: onItemTapped != null,
                        ),
                      if (intake.meal.isAiEstimate)
                        const AiEstimateLabel(),
                    ],
                  ),
                ),
                const SizedBox(width: Dimens.spacing8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (macro != null)
                        Text(
                          '$macroValue ${s.gramUnit} ${macro.$2}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelMedium?.copyWith(
                            color: palette.textStrong,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (showEnergyAndMacros)
                        Text(
                          EnergyDisplay.formatWithUnit(
                            context,
                            intake.totalKcal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: macro == null
                              ? textTheme.labelMedium?.copyWith(
                                  color: palette.textStrong,
                                  fontWeight: FontWeight.w700,
                                )
                              : textTheme.bodySmall?.copyWith(
                                  color: palette.textMuted,
                                ),
                        ),
                      if (time != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: _timeMaxWidth(context),
                          ),
                          // Shrinks to fit: cut off, a time would read as a
                          // different one.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              time,
                              maxLines: 1,
                              style: textTheme.bodySmall?.copyWith(
                                color: palette.textMuted,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (onDelete != null || onShare != null)
                  Semantics(
                    identifier: 'intake-item-menu',
                    container: true,
                    child: PopupMenuButton<void>(
                      icon: Icon(
                        Icons.more_vert_rounded,
                        color: palette.textMuted,
                      ),
                      shape: Dimens.shapeM,
                      itemBuilder: (menuContext) {
                        // The row goes away if the list reloads while the
                        // menu is open. The navigator stays.
                        final navigator = Navigator.of(context);
                        return [
                          PopupMenuItem<void>(
                            onTap: () => showLoggedFoodNutrients(
                              navigator.context,
                              intake,
                              usesImperialUnits: usesImperialUnits,
                            ),
                            child: Semantics(
                              identifier: 'intake-show-nutrients',
                              child: Text(s.nutritionInfoLabel),
                            ),
                          ),
                          if (onShare != null)
                            PopupMenuItem<void>(
                              onTap: onShare,
                              child: Semantics(
                                identifier: 'intake-share-food',
                                child: Text(s.shareFoodLabel),
                              ),
                            ),
                          if (onSplitRecipe != null)
                            PopupMenuItem<void>(
                              onTap: onSplitRecipe,
                              child: Semantics(
                                identifier: 'intake-split-recipe',
                                child: Text(s.splitRecipeLabel),
                              ),
                            ),
                          if (onDelete != null)
                            PopupMenuItem<void>(
                              onTap: onDelete,
                              child: Semantics(
                                identifier: 'intake-delete-food',
                                child: Text(
                                  MaterialLocalizations.of(
                                    menuContext,
                                  ).deleteButtonTooltip,
                                ),
                              ),
                            ),
                        ];
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The time the entry was logged at (#1218), on the device's 12- or
  /// 24-hour clock. Null for one that only names a day, such as a food added
  /// from the Diary or imported without a time: its midnight is not a time.
  String? _timeLabel(BuildContext context) {
    final moment = intake.dateTime;
    if (DayBoundaryCalc.isDayLabel(moment)) return null;
    // Only an import that names a zone is stored as UTC with a time.
    return TimeOfDay.fromDateTime(moment.toLocal()).format(context);
  }

  /// Follows a short energy as the text grows, so that at a large size the
  /// time takes no room from the name and amount, which have little left on a
  /// small phone.
  double _timeMaxWidth(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(10) / 10;
    return (_shortEnergyWidth * textScale).clamp(
      _minTimeWidth,
      double.infinity,
    );
  }

  void onLongPressedItem(BuildContext context) {
    onItemLongPressed?.call(context, intake);
  }

  void onTappedItem(BuildContext context, bool usesImperialUnits) {
    // Its totals were typed for no particular weight, so there is no
    // amount to change them by (#705). Say so rather than ignore the tap.
    if (intake.hasFixedTotals) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).quickAddFixedTotalsSnack)),
      );
      return;
    }
    onItemTapped?.call(context, intake, usesImperialUnits);
  }
}

/// − and + around the number of servings logged.
class _ServingStepper extends StatelessWidget {
  static const double height = 48;

  final IntakeEntity intake;
  final void Function(IntakeEntity intake, {required bool add}) onStep;

  const _ServingStepper({required this.intake, required this.onStep});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final s = S.of(context);
    final food = intake.meal.name ?? '?';
    final canRemove = ServingStepCalc.amountAfter(intake, add: false) != null;
    return SizedBox(
      height: height,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _button(
            identifier: 'intake-serving-remove',
            icon: Icons.remove_circle_outline_rounded,
            label: s.intakeRemoveServingLabel(food),
            color: theme.colorScheme.primary,
            onPressed: canRemove ? () => onStep(intake, add: false) : null,
          ),
          Flexible(
            // A tap between the buttons is a tap on the entry.
            child: IgnorePointer(
              // Its own node: a screen reader would else read it as part of
              // the meal's header.
              child: Semantics(
                container: true,
                child: Text(
                  _servings(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.textMuted,
                  ),
                ),
              ),
            ),
          ),
          _button(
            identifier: 'intake-serving-add',
            icon: Icons.add_circle_outline_rounded,
            label: s.intakeAddServingLabel(food),
            color: theme.colorScheme.primary,
            onPressed: () => onStep(intake, add: true),
          ),
        ],
      ),
    );
  }

  Widget _button({
    required String identifier,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onPressed,
  }) => Semantics(
    identifier: identifier,
    container: true,
    child: IconButton(
      constraints: const BoxConstraints.tightFor(width: height, height: height),
      color: color,
      icon: Icon(icon, semanticLabel: label),
      onPressed: onPressed,
    ),
  );

  /// "2 servings". Empty for a sliver that would round to none, and for a food
  /// counted in servings, whose amount already says it.
  String _servings(BuildContext context) {
    if (intake.meal.isCountedInServings) return '';
    final count = intake.amount / ServingStepCalc.stepOf(intake)!;
    if (count < 0.005) return '';
    final number = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    )..maximumFractionDigits = 2;
    // The plural goes by the number shown, not by 1.0000001.
    final shown = (count * 100).round() / 100;
    return '${number.format(shown)} ${S.of(context).measureUnitServing(shown)}';
  }
}

/// How much was logged. On a row that can be tapped it is drawn as something
/// to change, in the accent color with a pencil: nothing else on the row
/// said that a tap edits the amount (#1637).
class _Amount extends StatelessWidget {
  final IntakeEntity intake;
  final bool usesImperialUnits;
  final bool editable;

  const _Amount({
    required this.intake,
    required this.usesImperialUnits,
    required this.editable,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final accent = theme.colorScheme.primary;
    final style = theme.textTheme.bodySmall;
    final amount = MealValueUnitText(
      value: intake.amount,
      meal: intake.meal,
      usesImperialUnits: usesImperialUnits,
      textStyle: editable
          ? style?.copyWith(color: accent, fontWeight: FontWeight.w700)
          : style?.copyWith(color: palette.textMuted),
    );
    if (!editable) return amount;
    // Wraps rather than overflows: at a large font on a small screen the
    // energy leaves the amount little more than the pencil's width.
    return Wrap(
      spacing: Dimens.spacing4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        amount,
        Icon(
          Icons.edit_rounded,
          size: 14,
          color: accent,
          // Part of the row's own label, so a screen reader says what the
          // tap does.
          semanticLabel: S.of(context).logTrayEditAmountLabel,
        ),
      ],
    );
  }
}

/// The leading thumbnail: a user photo, the remote OFF/FDC image, or a soft
/// fallback chip — the food's emoji for an FDC base food, as in search
/// (#1288), else a food icon — clipped to a rounded square.
///
/// The photo is the one the custom meal or recipe has now, also when it was
/// added, replaced or removed after logging. The portion and the nutrition
/// stay as logged.
class _Thumbnail extends StatefulWidget {
  final IntakeEntity intake;
  final AppPalette palette;
  final double size;

  const _Thumbnail({
    required this.intake,
    required this.palette,
    required this.size,
  });

  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  late Stream<void> _libraryChanges;

  MealEntity get _meal => widget.intake.meal;

  // The card is also shown where no library is set up, such as in tests.
  CustomMealDataSource? get _customMeals =>
      locator.isRegistered<CustomMealDataSource>()
      ? locator<CustomMealDataSource>()
      : null;

  RecipeDataSource? get _recipes => locator.isRegistered<RecipeDataSource>()
      ? locator<RecipeDataSource>()
      : null;

  @override
  void initState() {
    super.initState();
    _watchLibrary();
  }

  @override
  void didUpdateWidget(_Thumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.intake.meal.source != _meal.source) _watchLibrary();
  }

  void _watchLibrary() => _libraryChanges =
      switch (_meal.source) {
        MealSourceEntity.recipe => _recipes?.watch(),
        MealSourceEntity.custom => _customMeals?.watch(),
        _ => null,
      } ??
      const Stream.empty();

  /// The photo in the library, or the logged one once the meal is deleted.
  ({String? local, String? remote}) _photo() {
    final logged = (local: _meal.localImagePath, remote: _meal.mainImageUrl);
    switch (_meal.source) {
      case MealSourceEntity.recipe:
        final recipe = _meal.code == null
            ? null
            : _recipes?.getRecipeById(_meal.code!);
        return recipe == null
            ? logged
            : (local: recipe.imagePath, remote: null);
      case MealSourceEntity.custom:
        final key = _meal.code ?? _meal.name;
        if (key == null) return logged;
        for (final saved in _customMeals?.getAllCustomMeals() ?? const []) {
          if ((saved.code ?? saved.name) == key) {
            return (local: saved.localImagePath, remote: saved.mainImageUrl);
          }
        }
        return logged;
      default:
        return logged;
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: _libraryChanges,
    builder: (_, _) => _buildPhoto(),
  );

  Widget _buildPhoto() {
    final photo = _photo();
    Widget content;
    if (photo.local != null) {
      // A deleted photo shows the same placeholder as no photo, rather
      // than an empty square (#675).
      content = UserImage(
        storedPath: photo.local!,
        thumbnail: true,
        fallback: _fallback(),
      );
    } else if (photo.remote != null) {
      content = CachedNetworkImage(
        cacheManager: locator<CacheManager>(),
        imageUrl: photo.remote!,
        fit: BoxFit.cover,
        errorWidget: (context, url, error) => _fallback(),
        placeholder: (context, url) => _fallback(),
      );
    } else {
      content = _fallback();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(Dimens.radiusS),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: content,
      ),
    );
  }

  Widget _fallback() {
    // Same rule as MealItemCard: only FDC base foods, whose head noun names
    // the food, get an emoji; branded OFF products keep the icon.
    final emoji = _meal.source == MealSourceEntity.fdc
        ? resolveFoodEmoji(_meal.name)
        : null;
    return Container(
      color: widget.palette.surfaceMuted,
      alignment: Alignment.center,
      child: emoji != null
          ? ExcludeSemantics(
              // A picture, not text: at a large system font it would outgrow
              // the fixed thumbnail and be cut off.
              child: Text(
                emoji,
                style: const TextStyle(fontSize: 26),
                textScaler: TextScaler.noScaling,
              ),
            )
          : Icon(
              Icons.restaurant_rounded,
              color: widget.palette.textMuted,
              size: 24,
            ),
    );
  }
}
