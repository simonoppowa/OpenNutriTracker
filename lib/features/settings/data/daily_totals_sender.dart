import 'dart:async';
import 'dart:convert';
import 'dart:io' show TlsException;

import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/domain/entity/daily_totals_status_entity.dart';

/// Carries only the reason. The error behind it can name the address, so it
/// is never kept.
class DailyTotalsException implements Exception {
  final DailyTotalsError error;

  const DailyTotalsException(this.error);

  @override
  String toString() => 'DailyTotalsException(${error.code})';
}

/// Sends one day's totals to the user's server (#1674). The format is
/// documented in `docs/daily-totals-format.md`.
///
/// Every request goes through [GuardedPlaintextClient]: `http` only to
/// private addresses, checked per request, and no redirect is followed, so
/// neither the totals nor the secret reach a second host.
class DailyTotalsSender {
  final http.Client Function() _newClient;
  final PlaintextDestinationGuard _guard;
  final Duration timeout;

  http.Client? _current;

  DailyTotalsSender({
    http.Client Function()? newClient,
    PlaintextDestinationGuard? guard,
    this.timeout = const Duration(seconds: 15),
  }) : _newClient = newClient ?? http.Client.new,
       _guard = guard ?? PlaintextDestinationGuard();

  /// Whether the app would send to [url] at all. A name that does not
  /// resolve counts as allowed: the server may be off, or only known in the
  /// home network, and every request is checked again.
  Future<bool> isAllowed(Uri url) async {
    try {
      await _guard.approve(url);
      return true;
    } on InsecureDestinationException {
      return false;
    } on Exception {
      return true;
    }
  }

  /// Throws a [DailyTotalsException] unless the server answered with 2xx.
  Future<void> send(DailyTotalsTarget target, String body) async {
    // One client per request, so that closing it also drops a connection
    // that hangs. The totals go out a few times a day.
    final client = GuardedPlaintextClient(_newClient(), guard: _guard);
    _current = client;
    try {
      final request = http.Request('POST', target.url)
        ..headers['content-type'] = 'application/json; charset=utf-8'
        ..bodyBytes = utf8.encode(body);
      if (target.secret case final secret?) {
        request.headers['authorization'] = 'Bearer $secret';
      }
      final response = await client.send(request).timeout(timeout);
      // The answer's body is not read: the app does nothing with it.
      final error = _errorFor(response.statusCode);
      if (error != null) throw DailyTotalsException(error);
    } on DailyTotalsException {
      rethrow;
    } on InsecureDestinationException {
      throw const DailyTotalsException(DailyTotalsError.insecureDestination);
    } on TimeoutException {
      throw const DailyTotalsException(DailyTotalsError.timeout);
    } on TlsException {
      throw const DailyTotalsException(DailyTotalsError.certificate);
    } on Exception {
      throw const DailyTotalsException(DailyTotalsError.unreachable);
    } finally {
      client.close();
      if (identical(_current, client)) _current = null;
    }
  }

  /// Drops the request that is under way, if any. It then fails.
  void cancel() => _current?.close();

  static DailyTotalsError? _errorFor(int status) => switch (status) {
    >= 200 && < 300 => null,
    >= 300 && < 400 => DailyTotalsError.redirected,
    401 || 403 => DailyTotalsError.unauthorized,
    408 || 429 || >= 500 => DailyTotalsError.serverError,
    _ => DailyTotalsError.rejected,
  };
}
