import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/safe_url_launcher.dart';

final _log = Logger('AppSettings');

const _deviceChannel = MethodChannel('com.opennutritracker/device');

/// Opens this app's page in the system settings, where a denied permission can
/// be allowed again, and reports whether that worked.
Future<bool> openAppSettings() async {
  try {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return await tryLaunchExternalUrl('app-settings:');
    }
    return await _deviceChannel.invokeMethod<bool>('openAppSettings') ?? false;
  } on PlatformException catch (e) {
    _log.warning('Could not open the settings: ${e.code} ${e.message}');
    return false;
  } on MissingPluginException catch (e) {
    _log.warning('Could not open the settings: $e');
    return false;
  }
}
