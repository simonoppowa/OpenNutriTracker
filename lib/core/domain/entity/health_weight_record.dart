import 'package:equatable/equatable.dart';

/// What this app knows about the one record it keeps in the platform health
/// store for a day of the weight log, and what is still to be done to it.
///
/// [time] is the record's timestamp and, at the same time, its identity:
/// HealthKit offers the plugin no id of our choosing, so a record is found
/// again by when it was taken. It is picked once per record and never moves.
class HealthWeightRecord extends Equatable {
  final DateTime time;

  /// The weight still to be written, or null when none is.
  final double? weightToWrite;

  /// Whether the record is still to be removed.
  final bool toDelete;

  /// Nothing left to do. The store holds the record, or held it until the
  /// user removed it there.
  const HealthWeightRecord.settled(this.time)
    : weightToWrite = null,
      toDelete = false;

  const HealthWeightRecord.write(this.time, double weightKg)
    : weightToWrite = weightKg,
      toDelete = false;

  const HealthWeightRecord.delete(this.time)
    : weightToWrite = null,
      toDelete = true;

  bool get isPending => toDelete || weightToWrite != null;

  static const _write = 'write';
  static const _delete = 'delete';

  /// `<epoch ms>`, `<epoch ms> write <kg>` or `<epoch ms> delete`. Text, so
  /// it needs no Hive type of its own.
  String encode() => [
    time.millisecondsSinceEpoch,
    if (weightToWrite != null) ...[_write, weightToWrite],
    if (toDelete) _delete,
  ].join(' ');

  /// Null for text [encode] did not write.
  static HealthWeightRecord? decode(String text) {
    final parts = text.split(' ');
    final millis = int.tryParse(parts.first);
    if (millis == null) return null;
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    switch (parts) {
      case [_]:
        return HealthWeightRecord.settled(time);
      case [_, _delete]:
        return HealthWeightRecord.delete(time);
      case [_, _write, final kg]:
        final weightKg = double.tryParse(kg);
        return weightKg == null
            ? null
            : HealthWeightRecord.write(time, weightKg);
      default:
        return null;
    }
  }

  @override
  List<Object?> get props => [time, weightToWrite, toDelete];
}
