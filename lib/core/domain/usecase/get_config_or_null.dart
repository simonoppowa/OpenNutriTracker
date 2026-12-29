import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

extension GetConfigOrNull on GetConfigUsecase {
  /// The settings, or null when they cannot be read, which is reported here.
  ///
  /// For a tap that logs something and needs the settings only for a detail
  /// with a safe default: a failed read must not swallow the tap.
  Future<ConfigEntity?> getConfigOrNull() async {
    try {
      return await getConfig();
    } catch (error, stackTrace) {
      Logger(
        'GetConfigUsecase',
      ).severe('Reading the settings failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      return null;
    }
  }
}
