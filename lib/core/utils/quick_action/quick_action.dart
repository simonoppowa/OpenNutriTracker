import 'package:flutter/services.dart';

/// What a button on an Android home-screen widget opens (#832). The names are
/// the ids in `QuickAction.kt`.
enum QuickAction {
  scan,
  food,
  water,
  weight,
  activity;

  /// Hands over the button that was tapped since the last call, or null.
  ///
  /// `QuickActionActivity` records the tap and this reads the record, the
  /// same way as `HealthRationaleService`. Reading clears it, so one tap
  /// opens one screen. Null on every other platform, and for an id this
  /// version does not know.
  static Future<QuickAction?> consumePendingRequest() async {
    try {
      final id = await _channel.invokeMethod<Object>('consumePendingRequest');
      return values.where((action) => action.name == id).firstOrNull;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static const _channel = MethodChannel('com.opennutritracker/quick_action');
}
