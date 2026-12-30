import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_or_null.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

const _settings = ConfigEntity(true, true, false, AppThemeEntity.system);

class _Config extends Fake implements GetConfigUsecase {
  _Config([this.error]);
  final Object? error;

  @override
  Future<ConfigEntity> getConfig() async {
    if (error case final error?) throw error;
    return _settings;
  }
}

void main() {
  test('hands back the settings', () async {
    expect(await _Config().getConfigOrNull(), same(_settings));
  });

  test('a failed read is null and still reaches crash reports', () async {
    final reported = <Object?>[];
    await Sentry.init((options) {
      options
        ..dsn = 'https://key@example.invalid/1'
        // Null drops the event: nothing leaves the test.
        ..beforeSend = (event, hint) {
          reported.add(event.throwable);
          return null;
        };
    });
    addTearDown(Sentry.close);
    final error = StateError('box closed');

    expect(await _Config(error).getConfigOrNull(), isNull);
    // The report is not waited for.
    for (var i = 0; i < 100 && reported.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(reported, [error]);
  });
}
