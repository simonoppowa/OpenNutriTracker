import 'package:flutter/widgets.dart';

/// One tab of the main screen's navigation.
class MainDestination {
  /// The `Semantics` identifier, e.g. `nav-home`.
  final String id;
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const MainDestination({
    required this.id,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}
