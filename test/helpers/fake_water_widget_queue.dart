import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Android end of the water widget's queue (`WaterWidgetQueue.kt`).
class FakeWaterWidgetQueue {
  static const _channel = MethodChannel(
    'com.opennutritracker/water_widget_queue',
  );

  final values = <String, Object?>{};
  bool removeFails = false;

  /// Runs when the app has read the queue, before it gets the answer.
  void Function()? onRead;

  void install() => _handle((call) async {
    switch (call.method) {
      case 'read':
        final read = {...values};
        onRead?.call();
        return read;
      case 'remove':
        if (removeFails) throw PlatformException(code: 'write_failed');
        (call.arguments as List).forEach(values.remove);
    }
    return null;
  });

  void uninstall() => _handle(null);

  void tap(
    String id, {
    String profile = 'test-profile',
    int ml = 250,
    DateTime? at,
    int? offsetMinutes,
  }) {
    final moment = at ?? DateTime.now();
    values[id] = jsonEncode({
      'ml': ml,
      'at': moment.millisecondsSinceEpoch,
      'offsetMinutes': offsetMinutes ?? moment.timeZoneOffset.inMinutes,
      'profile': profile,
    });
  }

  static void _handle(Future<Object?>? Function(MethodCall call)? handler) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, handler);
}
