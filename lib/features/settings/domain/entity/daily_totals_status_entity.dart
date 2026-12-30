import 'package:equatable/equatable.dart';

/// Why the last attempt to send daily totals failed.
enum DailyTotalsError {
  /// Nothing answered, or the name does not resolve.
  unreachable('unreachable'),

  /// The server took too long to answer.
  timeout('timeout'),

  /// No trusted `https` connection, such as a self-signed certificate.
  certificate('certificate'),

  /// `http` to an address that is not private. Nothing was sent.
  insecureDestination('insecure_destination'),

  /// The server pointed to another address. The app does not follow.
  redirected('redirected'),

  /// The server refused the secret, or wants one (401, 403).
  unauthorized('unauthorized'),

  /// The server answered with any other error of the 4xx range.
  rejected('rejected'),

  /// The server failed or is overloaded (5xx, 408, 429).
  serverError('server_error'),

  /// Switched on, but the keystore no longer has the address.
  targetMissing('target_missing'),

  /// The totals could not be read, or the outcome could not be stored.
  failed('failed');

  /// What the config stores.
  final String code;

  const DailyTotalsError(this.code);

  /// Whether trying again soon can help without anyone changing anything.
  bool get isTemporary => switch (this) {
    unreachable || timeout || serverError => true,
    _ => false,
  };

  /// An unknown code still is a failure, so it reads as [failed].
  static DailyTotalsError fromCode(String code) =>
      values.firstWhere((error) => error.code == code, orElse: () => failed);
}

/// Whether one profile sends its daily totals, and how that is going (#1674).
class DailyTotalsStatusEntity extends Equatable {
  final bool enabled;
  final DateTime? lastSuccess;
  final DailyTotalsError? lastError;

  /// The days (`yyyy-MM-dd`) whose totals the server does not have yet.
  /// Stored, so a change survives the app being closed before it was sent.
  final Set<String> pending;

  const DailyTotalsStatusEntity({
    this.enabled = false,
    this.lastSuccess,
    this.lastError,
    this.pending = const {},
  });

  static final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Tolerates anything a stored map may hold: a value that does not parse
  /// reads as absent.
  factory DailyTotalsStatusEntity.fromStored(
    bool? enabled,
    Map<String, String>? state,
  ) {
    if (enabled != true) return const DailyTotalsStatusEntity();
    final error = state?['error'];
    return DailyTotalsStatusEntity(
      enabled: true,
      lastSuccess: DateTime.tryParse(state?['lastSuccess'] ?? ''),
      lastError: error == null ? null : DailyTotalsError.fromCode(error),
      pending: {
        for (final day in (state?['pending'] ?? '').split(','))
          if (_day.hasMatch(day)) day,
      },
    );
  }

  /// Null when there is nothing to store.
  Map<String, String>? toStored() {
    final state = {
      'lastSuccess': ?lastSuccess?.toIso8601String(),
      'error': ?lastError?.code,
      if (pending.isNotEmpty) 'pending': (pending.toList()..sort()).join(','),
    };
    return state.isEmpty ? null : state;
  }

  DailyTotalsStatusEntity withPending(Set<String> pending) =>
      DailyTotalsStatusEntity(
        enabled: enabled,
        lastSuccess: lastSuccess,
        lastError: lastError,
        pending: pending,
      );

  DailyTotalsStatusEntity failed(DailyTotalsError error) =>
      DailyTotalsStatusEntity(
        enabled: enabled,
        lastSuccess: lastSuccess,
        lastError: error,
        pending: pending,
      );

  DailyTotalsStatusEntity sent({
    required DateTime at,
    required Set<String> pending,
  }) => DailyTotalsStatusEntity(
    enabled: enabled,
    lastSuccess: at,
    pending: pending,
  );

  @override
  List<Object?> get props => [enabled, lastSuccess, lastError, pending];
}
