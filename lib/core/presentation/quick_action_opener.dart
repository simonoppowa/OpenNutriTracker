import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action_base_route.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';

/// Opens what a button on an Android home-screen widget asks for (#832).
///
/// Always on top of the screen the app shows, never instead of it, so
/// nothing typed there is lost. What is already open is not opened twice.
class QuickActionOpener {
  bool _opening = false;

  Future<void> openIfRequested(BuildContext context) async {
    // Read even while a tap is being handled: the same tap delivered twice
    // must not open a second screen later.
    final action = await QuickAction.consumePendingRequest();
    if (action == null || _opening || !context.mounted) return;
    _opening = true;
    try {
      switch (action) {
        case QuickAction.scan || QuickAction.food:
          await _openFood(context, scan: action == QuickAction.scan);
        case QuickAction.water:
          await _openWater(context);
        case QuickAction.weight:
          await _openWeight(context);
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _openFood(BuildContext context, {required bool scan}) async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!context.mounted) return;
    final navigator = Navigator.of(context);

    // Two camera previews cannot run at once.
    if (_isShown<MobileScanner>(navigator)) {
      final top = _topRoute(navigator);
      // For a scan the camera is already there. For food, only the bare
      // barcode scanner is closed, since nothing is typed on it; a dialog
      // over it or another camera screen stays as the user left it.
      if (scan || top.settings.name != NavigationOptions.scannerRoute) return;
      navigator.removeRoute(top);
    }
    final top = _topRoute(navigator);
    if (!scan && top.settings.name == NavigationOptions.addMealRoute) return;

    // The meal the + button suggests at this time.
    final now = DateTime.now();
    final meal = MealTypeSuggester.suggestFromTime(
      now,
      mealSharesPct: config.mealKcalSharesPct,
    );
    if (!top.isFirst && top is! QuickActionBaseRoute) {
      navigator.push(QuickActionBaseRoute());
    }
    if (scan) {
      navigator.pushNamed(
        NavigationOptions.scannerRoute,
        arguments: ScannerScreenArguments(now, meal),
      );
    } else {
      navigator.pushNamed(
        NavigationOptions.addMealRoute,
        arguments: AddMealScreenArguments(
          AddMealExtension.fromIntakeTypeEntity(meal),
          now,
        ),
      );
    }
  }

  Future<void> _openWater(BuildContext context) async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!context.mounted || _isShown<LogWaterDialog>(Navigator.of(context))) {
      return;
    }
    showDialog<void>(
      context: context,
      builder: (_) =>
          LogWaterDialog(usesImperialUnits: config.usesImperialFoodUnits),
    );
  }

  Future<void> _openWeight(BuildContext context) async {
    final config = await locator<GetConfigUsecase>().getConfig();
    final user = await locator<GetUserUsecase>().getUserData();
    if (!context.mounted || _isShown<SetWeightDialog>(Navigator.of(context))) {
      return;
    }
    QuickWeightWidget.logWeight(
      context,
      weightKg: user.weightKG,
      bodyWeightUnit: config.bodyWeightUnit,
    );
  }

  static Route<dynamic> _topRoute(NavigatorState navigator) {
    late Route<dynamic> top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  /// Whether a [T] is on any screen of [navigator], covered ones included.
  static bool _isShown<T extends Widget>(NavigatorState navigator) {
    var found = false;
    void visit(Element element) {
      if (found) return;
      found = element.widget is T;
      element.visitChildren(visit);
    }

    navigator.context.visitChildElements(visit);
    return found;
  }
}
