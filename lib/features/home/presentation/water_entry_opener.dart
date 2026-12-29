import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/water_entry_request_service.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';

/// Opens the water entry when the Android water widget was tapped (#532),
/// over whatever screen of the app is showing, so nothing half-entered
/// there is lost.
class WaterEntryOpener {
  bool _open = false;

  /// [onOpen] runs just before the dialog appears.
  Future<void> openIfRequested(
    BuildContext context, {
    VoidCallback? onOpen,
  }) async {
    // Read even while the dialog is open: a tap then asks for what is
    // already there, and must not reopen it later.
    final requested = await WaterEntryRequestService.consumePendingRequest();
    if (!requested || _open || LogWaterDialog.isOpen) return;
    _open = true;
    try {
      final config = await locator<GetConfigUsecase>().getConfig();
      if (!context.mounted) return;
      onOpen?.call();
      await showDialog<void>(
        context: context,
        builder: (_) =>
            LogWaterDialog(usesImperialUnits: config.usesImperialFoodUnits),
      );
    } finally {
      _open = false;
    }
  }
}
