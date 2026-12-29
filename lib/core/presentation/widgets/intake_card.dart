import 'package:auto_size_text/auto_size_text.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/logged_food_nutrients_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/food_emoji_resolver.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// A logged intake, rendered as a full-width row: a rounded thumbnail, the meal
/// name and amount, and the energy on the trailing edge. Replaces the old
/// 120x120 tile so a day's meals read as a clean scannable list.
class IntakeCard extends StatelessWidget {
  static const double thumbSize = 52;

  /// What a 12-hour time needs at the normal text size.
  static const double _minTimeWidth = 56;

  /// About the width of a short energy such as "90 kcal" at the normal text
  /// size.
  static const double _shortEnergyWidth = 43;

  final IntakeEntity intake;
  final Function(BuildContext, IntakeEntity)? onItemLongPressed;
  final Function(BuildContext, IntakeEntity, bool)? onItemTapped;
  final VoidCallback? onShare;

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
    this.onShare,
    this.onSplitRecipe,
    required this.firstListElement,
    required this.usesImperialUnits,
    this.sortType,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(Dimens.radiusM);
    final s = S.of(context);
    final macro = switch (sortType) {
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
      padding: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: Dimens.spacing4,
      ),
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
            padding: const EdgeInsets.all(Dimens.spacing12),
            child: Row(
              children: [
                _Thumbnail(intake: intake, palette: palette),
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
                      Text(
                        EnergyDisplay.formatWithUnit(context, intake.totalKcal),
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
                if (onShare != null)
                  Semantics(
                    identifier: 'intake-item-menu',
                    container: true,
                    child: PopupMenuButton<void>(
                      icon: Icon(
                        Icons.more_vert_rounded,
                        color: palette.textMuted,
                      ),
                      shape: Dimens.shapeM,
                      itemBuilder: (_) {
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
class _Thumbnail extends StatelessWidget {
  final IntakeEntity intake;
  final AppPalette palette;

  const _Thumbnail({required this.intake, required this.palette});

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (intake.meal.localImagePath != null) {
      // A deleted photo shows the same placeholder as no photo, rather
      // than an empty square (#675).
      content = UserImage(
        storedPath: intake.meal.localImagePath!,
        thumbnail: true,
        fallback: _fallback(),
      );
    } else if (intake.meal.mainImageUrl != null) {
      content = CachedNetworkImage(
        cacheManager: locator<CacheManager>(),
        imageUrl: intake.meal.mainImageUrl ?? "",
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
        width: IntakeCard.thumbSize,
        height: IntakeCard.thumbSize,
        child: content,
      ),
    );
  }

  Widget _fallback() {
    // Same rule as MealItemCard: only FDC base foods, whose head noun names
    // the food, get an emoji; branded OFF products keep the icon.
    final emoji = intake.meal.source == MealSourceEntity.fdc
        ? resolveFoodEmoji(intake.meal.name)
        : null;
    return Container(
      color: palette.surfaceMuted,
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
          : Icon(Icons.restaurant_rounded, color: palette.textMuted, size: 24),
    );
  }
}
