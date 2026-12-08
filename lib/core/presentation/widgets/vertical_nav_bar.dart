import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';

/// One tab of the main screen's navigation.
class NavDestination {
  /// The `Semantics` identifier, e.g. `nav-home`.
  final String id;
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const NavDestination({
    required this.id,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}

/// The tab bar and Add button in iPhone Duo's vertical bar strip: Add at the
/// top of the free part of the strip, the destinations at its bottom, in the
/// order the HIG gives for vertical bars (toolbar above tab bar).
///
/// Items are symbols only, as the HIG asks of vertical bars; the label is
/// the tooltip and what VoiceOver reads.
class VerticalNavBar extends StatelessWidget {
  final VerticalBarGeometry geometry;
  final List<NavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final String addLabel;
  final VoidCallback onAdd;

  /// Comfortable and smallest button sizes. The closed device held in
  /// landscape leaves about 232 pt, which fits five 44 pt buttons only.
  static const _roomy = 48.0;
  static const _tight = 44.0;
  static const _gap = 8.0;

  const VerticalNavBar({
    super.key,
    required this.geometry,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.addLabel,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final free =
        MediaQuery.sizeOf(context).height -
        geometry.freeTop -
        geometry.freeBottom;
    final count = destinations.length + 1;
    final roomy = free >= count * _roomy + 3 * _gap;
    final extent = roomy ? _roomy : _tight;
    final gap = roomy ? _gap : 0.0;
    final style = ButtonStyle(
      fixedSize: WidgetStatePropertyAll(Size.square(extent)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return Padding(
      padding: EdgeInsets.only(
        top: geometry.freeTop + gap,
        bottom: geometry.freeBottom + gap,
      ),
      // Last resort for a strip shorter than any measured pose.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: (free - 2 * gap).clamp(count * extent, double.infinity),
          child: Column(
            children: [
              Semantics(
                identifier: 'fab-add-item',
                child: IconButton.filled(
                  onPressed: onAdd,
                  tooltip: addLabel,
                  iconSize: 28,
                  style: style,
                  icon: const Icon(Icons.add),
                ),
              ),
              const Spacer(),
              for (final (index, d) in destinations.indexed)
                Semantics(
                  identifier: d.id,
                  child: IconButton(
                    isSelected: index == selectedIndex,
                    onPressed: () => onSelect(index),
                    tooltip: d.label,
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    style: style.copyWith(
                      backgroundColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? colorScheme.primaryContainer
                            : null,
                      ),
                      foregroundColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
