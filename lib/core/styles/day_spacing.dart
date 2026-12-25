import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/compact_layout_provider.dart';

/// The heights and vertical gaps of the cards and rows that show a day on
/// Home and in the Diary, for the normal and the compact layout (#1758).
///
/// Side margins, text sizes and icon buttons are the same in both layouts, so
/// numbers keep their right edge. Everything that takes a tap must stay at
/// least 48 dp high.
class DaySpacing {
  /// Above and below every row.
  final double rowGap;

  /// Inside a food or activity row, above and below its content.
  final double rowPadding;

  /// The width and height of the picture or icon that starts a row.
  final double thumb;

  /// Inside the "+" row at the end of a section. It is 26 plus twice this
  /// high, which must not go below 48.
  final double addRowPadding;

  /// The gap a food row leaves while it is dragged.
  final double draggedRow;

  /// Above the header of a meal and of the activities, and below both.
  final double mealHeaderTop;
  final double activityHeaderTop;
  final double headerBottom;

  /// Home's calorie card: above it, and inside it at the top and the bottom.
  final double overviewTop;
  final double cardTop;
  final double cardBottom;

  /// Inside the Diary's day card, at the top and the bottom.
  final double dayCardPadding;

  /// Between the two parts of Home's calorie card and of the Diary's day card.
  final double cardGap;

  /// Home's three macro tiles: above them, inside them at the top and the
  /// bottom, and above and below their bar.
  final double tilesTop;
  final double tilePadding;
  final double tileGap;

  const DaySpacing._({
    required this.rowGap,
    required this.rowPadding,
    required this.thumb,
    required this.addRowPadding,
    required this.draggedRow,
    required this.mealHeaderTop,
    required this.activityHeaderTop,
    required this.headerBottom,
    required this.overviewTop,
    required this.cardTop,
    required this.cardBottom,
    required this.dayCardPadding,
    required this.cardGap,
    required this.tilesTop,
    required this.tilePadding,
    required this.tileGap,
  });

  static const normal = DaySpacing._(
    rowGap: 4,
    rowPadding: 12,
    thumb: 52,
    addRowPadding: 12,
    draggedRow: 76,
    mealHeaderTop: 20,
    activityHeaderTop: 16,
    headerBottom: 8,
    overviewTop: 8,
    cardTop: 20,
    cardBottom: 24,
    dayCardPadding: 20,
    cardGap: 16,
    tilesTop: 12,
    tilePadding: 16,
    tileGap: 12,
  );

  static const compact = DaySpacing._(
    rowGap: 2,
    rowPadding: 4,
    thumb: 40,
    addRowPadding: 11,
    draggedRow: 58,
    mealHeaderTop: 8,
    activityHeaderTop: 8,
    headerBottom: 4,
    overviewTop: 4,
    cardTop: 12,
    cardBottom: 12,
    dayCardPadding: 12,
    cardGap: 8,
    tilesTop: 8,
    tilePadding: 10,
    tileGap: 6,
  );

  /// Around every row.
  EdgeInsets get rowMargin =>
      EdgeInsets.symmetric(horizontal: Dimens.spacing16, vertical: rowGap);

  /// The values for the layout the user chose. Watches the setting, so call
  /// it in build only.
  static DaySpacing of(BuildContext context) =>
      isCompactLayout(context) ? compact : normal;
}
