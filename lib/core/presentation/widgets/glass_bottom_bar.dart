import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:opennutritracker/core/presentation/widgets/main_destination.dart';
import 'package:opennutritracker/features/quick_snack/presentation/widgets/quick_snack_long_press.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The main screen's tabs and Add button as floating Liquid Glass, for iOS 26
/// and later (#1675). See `LiquidGlassSupport` for where it is used.
///
/// Goes into `Scaffold.bottomNavigationBar` with `extendBody`, so the pages
/// scroll behind it and learn its height from `MediaQuery.padding`.
class GlassBottomBar extends StatelessWidget {
  final List<MainDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onAddPressed;

  /// See [QuickSnackLongPress.pickedDay].
  final DateTime? Function()? pickedDay;

  const GlassBottomBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onAddPressed,
    this.pickedDay,
  });

  // The metrics of the iOS 26 tab bar.
  static const double _height = 62;
  static const double _sideMargin = 21;
  static const double _verticalMargin = 20;
  static const double _gap = 8;

  /// On an iPad or in landscape the bar stays this narrow and centred, as
  /// tabs a hand's width apart are hard to read as one control.
  static const double _maxWidth = 480;

  /// iOS does not scale tab labels with the text size. These grow a little,
  /// up to the largest size that still sits well under the icon.
  static const double _maxLabelSize = 14;
  static const double _tabPadding = 4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassTheme(
      // The app's own theme setting, which can differ from the system's.
      data: GlassThemeData(brightness: theme.brightness),
      child: SafeArea(
        top: false,
        bottom: false,
        minimum: const EdgeInsets.symmetric(horizontal: _sideMargin),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: _verticalMargin),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWidth),
              // One capture of the page behind serves both pieces of glass.
              child: GlassBackdropGroup(
                child: Row(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) =>
                            _buildTabs(context, constraints.maxWidth),
                      ),
                    ),
                    const SizedBox(width: _gap),
                    _buildAddButton(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabs(BuildContext context, double width) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelSmall!;
    final tabWidth = (width - 2 * _tabPadding) / destinations.length;
    return MediaQuery.withNoTextScaling(
      child: GlassTabBar.bottom(
        horizontalPadding: 0,
        verticalPadding: 0,
        barHeight: _height,
        tabPadding: const EdgeInsets.symmetric(horizontal: _tabPadding),
        selectedIndex: selectedIndex,
        onTabSelected: onDestinationSelected,
        // The package's grey pill leaves the accent label at 3.9:1 in the
        // light theme. On white the accent reads as it does on a card.
        indicatorColor: theme.brightness == Brightness.light
            ? Colors.white.withValues(alpha: 0.7)
            : null,
        selectedIconColor: colorScheme.primary,
        selectedLabelColor: colorScheme.primary,
        unselectedIconColor: colorScheme.onSurface,
        unselectedLabelColor: colorScheme.onSurface,
        textStyle: labelStyle.copyWith(
          fontSize: _labelSize(context, labelStyle, tabWidth),
        ),
        tabs: [
          for (final destination in destinations)
            GlassTab(
              semanticsIdentifier: destination.id,
              icon: Icon(destination.icon),
              activeIcon: Icon(destination.selectedIcon),
              label: destination.label,
            ),
        ],
      ),
    );
  }

  /// One size for all labels, at which the longest fits its tab.
  ///
  /// The package shrinks a tab whose label is too wide, icon included, which
  /// leaves "Startseite" with a smaller icon than its neighbours.
  double _labelSize(BuildContext context, TextStyle style, double tabWidth) {
    final size = math.min(
      MediaQuery.textScalerOf(context).scale(style.fontSize!),
      _maxLabelSize,
    );
    var widest = 0.0;
    for (final destination in destinations) {
      final painter = TextPainter(
        text: TextSpan(
          text: destination.label,
          style: style.copyWith(fontSize: size),
        ),
        textDirection: Directionality.of(context),
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest <= tabWidth ? size : size * tabWidth / widest;
  }

  Widget _buildAddButton(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Merged, as GlassButton keeps its label and tap action on a node of its
    // own, where a UI driver looking for the identifier would miss them.
    return QuickSnackLongPress(
      pickedDay: pickedDay,
      child: MergeSemantics(
        child: Semantics(
          identifier: 'fab-add-item',
          child: GlassButton(
            onTap: onAddPressed,
            label: S.of(context).addLabel,
            icon: const Icon(Icons.add),
            width: _height,
            height: _height,
            iconSize: 30,
            style: GlassButtonStyle.prominent,
            tintColor: colorScheme.primary,
            iconColor: colorScheme.onPrimary,
            quality: GlassQuality.premium,
          ),
        ),
      ),
    );
  }
}
