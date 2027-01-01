import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';

/// One tap on the add button of the water widget (#532).
class QueuedWater extends Equatable {
  /// Becomes the key of the water entry, so a tap booked twice is still one
  /// entry.
  final String id;
  final int amountMl;
  final DateTime tappedAt;

  /// The zone the tap was made in, which decides its day (#1309).
  final int utcOffsetMinutes;

  /// The profile the widget showed when it was tapped.
  final String profileId;

  const QueuedWater({
    required this.id,
    required this.amountMl,
    required this.tappedAt,
    required this.utcOffsetMinutes,
    required this.profileId,
  });

  /// Null for a value `WaterWidgetQueue.kt` did not write.
  static QueuedWater? parse(String id, Object? value) {
    if (value is! String) return null;
    final Object? json;
    try {
      json = jsonDecode(value);
    } on FormatException {
      return null;
    }
    if (json case {
      'ml': final int ml,
      'at': final int at,
      'offsetMinutes': final int offsetMinutes,
      'profile': final String profile,
    } when ml > 0) {
      return QueuedWater(
        id: id,
        amountMl: ml,
        tappedAt: DateTime.fromMillisecondsSinceEpoch(at),
        utcOffsetMinutes: offsetMinutes,
        profileId: profile,
      );
    }
    return null;
  }

  @override
  List<Object?> get props => [
    id,
    amountMl,
    tappedAt,
    utcOffsetMinutes,
    profileId,
  ];
}

/// The water logged on the widget that is not in the diary yet.
///
/// The widget cannot write the diary: its boxes are encrypted, and a second
/// writer beside the running app would lose entries. So a tap only adds a
/// value here, and `BookQueuedWaterUsecase` moves it into the diary.
///
/// Every tap is a value of its own in the platform's storage, and the
/// platform side adds and removes single values. A tap that lands while the
/// app reads or removes others is therefore never lost.
///
/// Only Android has the other end of the channel. Everywhere else nothing is
/// ever queued.
class WaterWidgetQueue {
  static const _channel = MethodChannel(
    'com.opennutritracker/water_widget_queue',
  );

  /// Oldest first.
  Future<List<QueuedWater>> read() async {
    final Map<String, Object?>? raw;
    try {
      raw = await _channel.invokeMapMethod<String, Object?>('read');
    } on MissingPluginException {
      return const [];
    }
    return [
      for (final MapEntry(:key, :value) in (raw ?? const {}).entries)
        ?QueuedWater.parse(key, value),
    ]..sort((a, b) => a.tappedAt.compareTo(b.tappedAt));
  }

  Future<void> remove(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('remove', ids);
    } on MissingPluginException {
      // Nothing is queued there.
    }
  }

  /// Drops what was tapped for a profile whose data is being deleted.
  Future<void> removeProfile(String profileId) async => remove([
    for (final water in await read())
      if (water.profileId == profileId) water.id,
  ]);
}
