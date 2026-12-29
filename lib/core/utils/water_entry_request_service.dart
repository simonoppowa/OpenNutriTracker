import 'package:flutter/services.dart';

/// Whether the Android water widget was tapped to open the water entry
/// (#532). `MainActivity` records the tap and this reads the record, the
/// same way as `HealthRationaleService`. Every other platform answers no.
class WaterEntryRequestService {
  static const _channel = MethodChannel('com.opennutritracker/water_entry');

  /// Reading clears the request on the platform side, so one tap opens the
  /// entry once.
  static Future<bool> consumePendingRequest() async {
    try {
      return await _channel.invokeMethod<bool>('consumePendingRequest') ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
