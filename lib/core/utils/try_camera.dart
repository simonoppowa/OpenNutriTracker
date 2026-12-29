import 'package:logging/logging.dart';

/// For camera calls that nobody awaits. The controller throws when it is
/// used while the camera is still starting, for example when the app comes
/// back during a restart. The camera carries on, so there is nothing to show.
Future<void> tryCamera(Future<void> Function() call, Logger log) async {
  try {
    await call();
  } on Exception catch (error, stackTrace) {
    log.warning('The camera call failed', error, stackTrace);
  }
}
