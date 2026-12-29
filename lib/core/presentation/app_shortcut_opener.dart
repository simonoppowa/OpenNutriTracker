import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/app_shortcut/app_shortcut_channel.dart';
import 'package:opennutritracker/core/utils/app_shortcut/app_shortcut_request.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Opens the form an Apple Shortcuts or Siri action asks for, filled in
/// (#1414). The user checks it and logs it, or closes it.
///
/// It opens on top of what the app shows, and both forms close only
/// themselves, so nothing typed below is lost.
class AppShortcutOpener {
  const AppShortcutOpener._();

  static Future<void> openPending(BuildContext context) async {
    // The navigator outlives the screen that asked, which may be replaced
    // during the awaits below, after the requests are already taken.
    final navigator = Navigator.of(context);
    final ConfigEntity config;
    try {
      config = await locator<GetConfigUsecase>().getConfig();
    } on StateError {
      // The profile is being switched and the boxes are closed. Nothing is
      // taken yet, so the main screen that follows opens the requests.
      return;
    }
    // The boxes are open again before that screen is there, and it would
    // take a form opened now with it.
    if (ProfileSwitchCoordinator.isSwitching) return;
    final requests = await AppShortcutChannel.takePendingRequests();
    if (requests.isEmpty || !navigator.mounted) return;

    if (!_leaveScanner(navigator)) {
      ScaffoldMessenger.of(navigator.context).showSnackBar(
        SnackBar(
          content: Text(S.of(navigator.context).shortcutCameraOpenSnack),
        ),
      );
      return;
    }

    final now = DateTime.now();
    for (final request in requests) {
      final meal =
          request.meal ??
          MealTypeSuggester.suggestFromTime(
            now,
            mealSharesPct: config.mealKcalSharesPct,
          );
      switch (request) {
        case QuickAddShortcutRequest():
          showQuickAddBottomSheet(
            navigator.context,
            intakeType: meal,
            day: now,
            prefill: request,
            returnsToCaller: true,
          );
        case DescribeMealShortcutRequest():
          navigator.pushNamed(
            NavigationOptions.bulkAddRoute,
            arguments: BulkAddScreenArguments(
              meal,
              now,
              config.usesImperialFoodUnits,
              initialText: request.text,
              // The text came from outside and may go to an AI provider, so
              // sending it is the user's tap.
              searchInitialText: false,
            ),
          );
          if (request.hasUnusedValues) {
            ScaffoldMessenger.of(navigator.context).showSnackBar(
              SnackBar(
                content: Text(
                  S.of(navigator.context).shortcutValuesUnusedNotice,
                ),
              ),
            );
          }
      }
    }
  }

  /// Closes the barcode scanner if it is on top, or returns false when the
  /// camera is open elsewhere.
  ///
  /// A covered camera keeps scanning, and once it finds something it
  /// replaces or closes whatever is on top, which would be the form opened
  /// here. The scanner holds one barcode at most. A dialog over it may hold
  /// more, the QR import screens may be in the middle of an import, and the
  /// food editor's camera belongs to a food being edited.
  static bool _leaveScanner(NavigatorState navigator) {
    late Route<dynamic> top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    if (top.settings.name == NavigationOptions.scannerRoute) {
      navigator.removeRoute(top);
      return true;
    }

    var cameraOpen = false;
    void visit(Element element) {
      if (cameraOpen) return;
      cameraOpen =
          element.widget is MobileScanner || element.widget is ScannerScreen;
      element.visitChildren(visit);
    }

    navigator.context.visitChildElements(visit);
    return !cameraOpen;
  }
}
