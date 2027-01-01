import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

/// The active profile's entries of a log that holds at most one a day, keyed
/// by that day (`yyyy-MM-dd`), like the weight log.
abstract class DayLogDataSource<T> {
  /// Read on every call: a profile switch replaces it.
  Box<T> get box;

  /// The key of [entry].
  String dayOf(T entry);

  Future<void> addAllEntries(List<T> entries) =>
      box.putAll({for (final entry in entries) dayOf(entry): entry});

  Future<List<T>> allEntries() async => box.values.toList();

  Future<void> deleteEntry(DateTime day) => box.delete(day.toParsedDay());
}
