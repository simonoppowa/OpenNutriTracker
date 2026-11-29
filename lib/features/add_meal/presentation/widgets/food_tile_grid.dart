import 'dart:io';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/off_const.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/favourite_toggle_button.dart';
import 'package:opennutritracker/features/add_meal/util/food_emoji_resolver.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The add-food screen's foods as a grid of tiles: Recent, Favourites and
/// search results all look the same, so there is one way to read them.
///
/// A sliver, so the search field, the "To log" list and the tabs scroll
/// with it: on a landscape phone with a large font there is no room to
/// keep them all fixed above the grid.
///
/// The tiles are sized from the text scale rather than a fixed aspect
/// ratio, so a large system font gets taller and wider tiles instead of
/// clipped names, and a phone, a landscape phone and a tablet need no case
/// of their own: the grid fits as many columns as the width allows.
class FoodTileGrid extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Locale-independent handle for the grid as a whole; the tiles are
  /// found by their food's name (AGENTS.md, "Dynamic lists").
  final String semanticsIdentifier;

  const FoodTileGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.semanticsIdentifier,
  });

  static const double _baseTileWidth = 124;
  static const double _spacing = Dimens.spacing8;

  @override
  Widget build(BuildContext context) {
    return SliverSemantics(
      identifier: semanticsIdentifier,
      container: true,
      sliver: SliverGrid.builder(
        gridDelegate: gridDelegate(context),
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      ),
    );
  }

  /// Columns of at most [_baseTileWidth] (wider with a larger font), each
  /// tile tall enough for its thumbnail, two lines of name and two lines
  /// of detail at the current text scale.
  static SliverGridDelegate gridDelegate(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final textScale = scaler.scale(14) / 14;
    final styles = FoodTileStyles.of(context);
    double lineHeight(TextStyle style) =>
        scaler.scale(style.fontSize ?? 14) * (style.height ?? 1.4);
    final extent =
        2 * FoodTile.padding +
        FoodTile.thumbSize +
        FoodTile.gap +
        2 * lineHeight(styles.name) +
        lineHeight(styles.detail) +
        lineHeight(styles.energy) +
        // Rounding headroom; the name absorbs any slack (see FoodTile).
        4;
    return SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: _baseTileWidth * textScale.clamp(1.0, 1.6),
      mainAxisExtent: extent,
      mainAxisSpacing: _spacing,
      crossAxisSpacing: _spacing,
    );
  }
}

/// The text styles a [FoodTile] uses, shared with the grid that sizes it.
class FoodTileStyles {
  final TextStyle name;
  final TextStyle detail;
  final TextStyle energy;

  const FoodTileStyles._(this.name, this.detail, this.energy);

  factory FoodTileStyles.of(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FoodTileStyles._(
      (text.titleSmall ?? const TextStyle(fontSize: 14)).copyWith(
        fontWeight: FontWeight.w700,
      ),
      text.bodySmall ?? const TextStyle(fontSize: 12),
      (text.labelMedium ?? const TextStyle(fontSize: 12)).copyWith(
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

/// One food on the add-food screen. A tap puts it on the "To log" list at
/// its default amount; a long press opens it, to pick another amount.
class FoodTile extends StatelessWidget {
  static const double padding = Dimens.spacing8;
  static const double thumbSize = 44;
  static const double gap = Dimens.spacing8;

  final MealEntity meal;

  /// Energy of the default amount, e.g. "135 kcal". Null when the food
  /// lacks the values an amount needs (a thin search hit), and then the
  /// tap opens the food instead.
  final String? energyLabel;

  /// The default amount the tap adds, e.g. "100 g" or "1 serving".
  final String? amountLabel;

  /// How many entries of this food are on the list already.
  final int countOnList;

  /// The tap is still fetching the full record.
  final bool busy;

  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const FoodTile({
    super.key,
    required this.meal,
    required this.onTap,
    required this.onLongPress,
    this.energyLabel,
    this.amountLabel,
    this.countOnList = 0,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final styles = FoodTileStyles.of(context);
    final onList = countOnList > 0;
    final detail = _detailLabel(context);
    return Semantics(
      selected: onList,
      onLongPressHint: S.of(context).addMealTileDetailsHint,
      child: Material(
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: Dimens.borderRadiusM,
          side: BorderSide(
            color: onList ? accent : palette.border,
            width: onList ? 2 : Dimens.hairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(padding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: thumbSize,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FoodThumbnail(
                        meal: meal,
                        busy: busy,
                        countOnList: countOnList,
                      ),
                      const Spacer(),
                      FavouriteToggleButton(meal: meal, compact: true),
                    ],
                  ),
                ),
                const SizedBox(height: gap),
                // Expanded: the name takes whatever the grid's row height
                // leaves, so rounding there ellipsizes instead of
                // overflowing.
                Expanded(
                  child: AutoSizeText(
                    meal.name ?? '?',
                    maxLines: 2,
                    minFontSize: 11,
                    overflow: TextOverflow.ellipsis,
                    style: styles.name.copyWith(color: palette.textStrong),
                  ),
                ),
                if (detail != null)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: styles.detail.copyWith(color: palette.textMuted),
                  ),
                if (energyLabel != null)
                  Text.rich(
                    TextSpan(
                      text: energyLabel,
                      children: [
                        if (amountLabel != null)
                          TextSpan(
                            text: ' · $amountLabel',
                            style: TextStyle(
                              color: palette.textMuted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: styles.energy.copyWith(color: accent),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The brand for a product, otherwise where the food comes from (BLS,
  /// Open Food Facts, a recipe of the user's).
  String? _detailLabel(BuildContext context) {
    final brands = meal.brands?.trim();
    if (brands != null && brands.isNotEmpty) return brands;
    if (meal.source == MealSourceEntity.recipe) {
      return S.of(context).additionalInfoLabelRecipe;
    }
    final backend = SPConst.foodSourceShortNames[meal.backendSource];
    if (backend != null) return backend;
    if (meal.source == MealSourceEntity.off) return OFFConst.offSourceName;
    return null;
  }
}

class _FoodThumbnail extends StatelessWidget {
  final MealEntity meal;
  final bool busy;
  final int countOnList;

  const _FoodThumbnail({
    required this.meal,
    required this.busy,
    required this.countOnList,
  });

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final scheme = Theme.of(context).colorScheme;
    final isRecipe = meal.source == MealSourceEntity.recipe;
    final fallback = _fallback(
      palette,
      scheme.primary,
      isRecipe,
      Localizations.localeOf(context).languageCode,
    );
    Widget content;
    if (busy) {
      content = Container(
        color: palette.surfaceMuted,
        alignment: Alignment.center,
        child: const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    } else if (meal.localImagePath != null) {
      content = _LocalImage(
        relativePath: meal.localImagePath!,
        fallback: fallback,
      );
    } else if (meal.thumbnailImageUrl != null) {
      content = CachedNetworkImage(
        cacheManager: locator<CacheManager>(),
        imageUrl: meal.thumbnailImageUrl!,
        fit: BoxFit.cover,
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, _) => fallback,
      );
    } else {
      content = fallback;
    }
    return SizedBox(
      width: FoodTile.thumbSize,
      height: FoodTile.thumbSize,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: Dimens.borderRadiusS,
              child: content,
            ),
          ),
          if (countOnList > 0)
            Positioned(
              right: -6,
              top: -6,
              child: ExcludeSemantics(
                child: Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  height: 20,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$countOnList',
                    // The badge has no room to grow with the system font.
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: scheme.onPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// An emoji for a reference food, whose head noun names the food; an
  /// icon for products (a brand name would often mislead the emoji) and
  /// recipes.
  Widget _fallback(
    AppPalette palette,
    Color accent,
    bool isRecipe,
    String languageCode,
  ) {
    final emoji = meal.source == MealSourceEntity.fdc
        ? resolveFoodEmoji(meal.name, languageCode: languageCode)
        : null;
    return Container(
      alignment: Alignment.center,
      color: isRecipe ? accent.withValues(alpha: 0.16) : palette.surfaceMuted,
      child: emoji != null
          ? ExcludeSemantics(
              child: Text(
                emoji,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(fontSize: 24),
              ),
            )
          : Icon(
              isRecipe ? Icons.menu_book_rounded : Icons.restaurant_rounded,
              size: 22,
              color: isRecipe ? accent : palette.textMuted,
            ),
    );
  }
}

/// A user-attached photo, resolved once rather than on every rebuild.
class _LocalImage extends StatefulWidget {
  final String relativePath;
  final Widget fallback;

  const _LocalImage({required this.relativePath, required this.fallback});

  @override
  State<_LocalImage> createState() => _LocalImageState();
}

class _LocalImageState extends State<_LocalImage> {
  late Future<String> _path;

  @override
  void initState() {
    super.initState();
    _path = UserImageStorage.absolutePath(widget.relativePath);
  }

  @override
  void didUpdateWidget(_LocalImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.relativePath != widget.relativePath) {
      _path = UserImageStorage.absolutePath(widget.relativePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _path,
      builder: (context, snapshot) {
        final path = snapshot.data;
        if (path == null) return widget.fallback;
        final file = File(path);
        if (!file.existsSync()) return widget.fallback;
        return Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => widget.fallback,
        );
      },
    );
  }
}
