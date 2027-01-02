import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action_base_route.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';

/// Opens what a button on an Android home-screen widget asks for (#832).
///
/// On top of the screen the app shows, so nothing typed there is lost. Only
/// the bare barcode scanner gives way. What the app already shows for the same
/// day and meal is not opened a second time.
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
        case QuickAction.activity:
          await _openActivity(context);
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _openFood(BuildContext context, {required bool scan}) async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!context.mounted) return;
    final navigator = Navigator.of(context);
    // The meal the + button suggests at this time.
    final now = DateTime.now();
    final meal = MealTypeSuggester.suggestFromTime(
      now,
      mealSharesPct: config.mealKcalSharesPct,
    );

    // A screen left open for yesterday or another meal would log there.
    bool isForNow(Route<dynamic> route) => switch (route.settings.arguments) {
      AddMealScreenArguments(:final mealType, :final logTime) =>
        !scan &&
            mealType.getIntakeType() == meal &&
            DateUtils.isSameDay(logTime.value, now),
      ScannerScreenArguments(
        pickMode: false,
        :final intakeTypeEntity,
        :final day,
        :final logTime,
      ) =>
        scan &&
            intakeTypeEntity == meal &&
            DateUtils.isSameDay(logTime?.value ?? day, now) &&
            _isShown<MobileScanner>(navigator),
      _ => false,
    };

    _pushUnlessShown(
      navigator,
      scan ? NavigationOptions.scannerRoute : NavigationOptions.addMealRoute,
      scan
          ? ScannerScreenArguments(now, meal)
          : AddMealScreenArguments(
              AddMealExtension.fromIntakeTypeEntity(meal),
              now,
            ),
      isShown: isForNow,
    );
  }

  Future<void> _openActivity(BuildContext context) async {
    final config = await locator<GetConfigUsecase>().getConfig();
    // Switched off in Settings since the widget was drawn: what is logged
    // now would show up nowhere.
    if (!context.mounted || !config.showActivityTracking) return;
    final now = DateTime.now();
    _pushUnlessShown(
      Navigator.of(context),
      NavigationOptions.addActivityRoute,
      AddActivityScreenArguments(day: now),
      isShown: (route) => switch (route.settings.arguments) {
        AddActivityScreenArguments(:final day) => DateUtils.isSameDay(day, now),
        _ => false,
      },
    );
  }

  /// Opens [routeName] on top, unless the uppermost screen [isShown] already
  /// or a scanner there has to stay.
  static void _pushUnlessShown(
    NavigatorState navigator,
    String routeName,
    Object arguments, {
    required RoutePredicate isShown,
  }) {
    if (isShown(_topRoute(navigator)) || !_leaveScanner(navigator)) return;
    final top = _topRoute(navigator);
    if (isShown(top)) return;

    if (!top.isFirst) navigator.push(QuickActionBaseRoute());
    navigator.pushNamed(routeName, arguments: arguments);
  }

  Future<void> _openWater(BuildContext context) async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!context.mounted) return;
    final navigator = Navigator.of(context);
    if (!_leaveScanner(navigator) ||
        _isShown<LogWaterDialog>(navigator, onTop: true)) {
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
    if (!context.mounted) return;
    final navigator = Navigator.of(context);
    if (!_leaveScanner(navigator) ||
        _isShown<SetWeightDialog>(navigator, onTop: true)) {
      return;
    }
    QuickWeightWidget.logWeight(
      context,
      weightKg: user.weightKG,
      bodyWeightUnit: config.bodyWeightUnit,
    );
  }

  /// Closes the barcode scanner if it is on top, or says no when nothing may
  /// be opened over the screens as they are.
  ///
  /// A scanner goes on under a covering screen: once it has a product, it
  /// replaces or closes whatever is on top. So it is never covered. Nothing
  /// is typed on the bare scanner, but a dialog over it may hold a code, and
  /// another camera screen may be in the middle of an import; both stay.
  static bool _leaveScanner(NavigatorState navigator) {
    final top = _topRoute(navigator);
    if (top.settings.name != NavigationOptions.scannerRoute) {
      return !_isShown<MobileScanner>(navigator) &&
          !_isShown<ScannerScreen>(navigator);
    }
    navigator.removeRoute(top);
    // Its floor only removes itself when the screen above is popped.
    final below = _topRoute(navigator);
    if (below is QuickActionBaseRoute) navigator.removeRoute(below);
    return true;
  }

  static Route<dynamic> _topRoute(NavigatorState navigator) {
    late Route<dynamic> top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  /// Whether a [T] is on any screen of [navigator], covered ones included,
  /// or with [onTop] only on the uppermost one.
  static bool _isShown<T extends Widget>(
    NavigatorState navigator, {
    bool onTop = false,
  }) {
    var found = false;
    void visit(Element element) {
      if (found) return;
      found =
          element.widget is T &&
          (!onTop || (ModalRoute.of(element)?.isCurrent ?? false));
      element.visitChildren(visit);
    }

    navigator.context.visitChildElements(visit);
    return found;
  }
}
