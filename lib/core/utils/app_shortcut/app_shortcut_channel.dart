import 'dart:async';

import 'package:flutter/services.dart';
import 'package:opennutritracker/core/utils/app_shortcut/app_shortcut_request.dart';

/// Hands over what Apple Shortcuts and Siri actions asked for (#1414).
///
/// `AppShortcuts.swift` keeps each request in memory until it is taken here.
/// At a cold start it can be there before Dart is; with the app already open,
/// iOS may bring the app forward before the action has run, so a resume says
/// nothing and [arrivals] does.
///
/// Only iOS has the other end of the channel. Everywhere else, tests
/// included, nothing is ever pending.
class AppShortcutChannel {
  static const _channel = MethodChannel('com.opennutritracker/app_shortcuts');

  static final StreamController<void> _arrivals = StreamController.broadcast(
    onListen: () => _channel.setMethodCallHandler((call) async {
      if (call.method == 'requestArrived') _arrivals.add(null);
    }),
  );

  /// Fires when a request came in while the app runs.
  static Stream<void> get arrivals => _arrivals.stream;

  /// The waiting requests, oldest first. Taking them clears them, so one run
  /// of a shortcut opens one form.
  static Future<List<AppShortcutRequest>> takePendingRequests() async {
    try {
      final raw = await _channel.invokeListMethod<Object?>(
        'takePendingRequests',
      );
      return [
        for (final value in raw ?? const <Object?>[])
          ?AppShortcutRequest.parse(value),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
}
