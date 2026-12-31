import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';

final _log = Logger('BoxPutBack');

extension BoxPutBack<E> on Box<E> {
  /// Runs [change] and, when it fails, stores the values picked by [where]
  /// again as they were before it, under the same keys. Then rethrows.
  ///
  /// [remember] is called with each value before the change and returns what
  /// resets its fields. An edit in place needs that even if its own write is
  /// what failed: Hive then still hands out the edited object.
  ///
  /// Putting back can fail too, on a full disk for example. That is logged,
  /// and the caller gets the first error, which explains this one.
  Future<T> putBackOnFailure<T>(
    Future<T> Function() change, {
    required bool Function(E value) where,
    void Function() Function(E value)? remember,
  }) async {
    final before = {
      for (final MapEntry(:key, :value) in toMap().entries)
        if (where(value)) key: value,
    };
    final resets = [for (final value in before.values) ?remember?.call(value)];
    try {
      return await change();
    } catch (_) {
      for (final reset in resets) {
        reset();
      }
      try {
        if (before.isNotEmpty) await putAll(before);
      } catch (e, stackTrace) {
        _log.severe('Putting back after a failed change failed', e, stackTrace);
      }
      rethrow;
    }
  }
}
