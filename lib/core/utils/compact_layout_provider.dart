import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

/// Whether Home and the Diary use the compact layout (#1758). Seeded from the
/// saved config at app start and updated from Settings, like
/// [EnergyUnitProvider], so both screens follow the switch while they are open.
class CompactLayoutProvider extends ChangeNotifier {
  bool isCompact;

  CompactLayoutProvider({this.isCompact = false});

  void updateIsCompact(bool isCompact) {
    if (this.isCompact == isCompact) return;
    this.isCompact = isCompact;
    notifyListeners();
  }
}

/// Watches the setting, so call it in build only. Off where no provider is
/// above [context].
bool isCompactLayout(BuildContext context) =>
    context.watch<CompactLayoutProvider?>()?.isCompact ?? false;
