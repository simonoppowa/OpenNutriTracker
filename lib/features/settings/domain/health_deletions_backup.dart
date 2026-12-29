import 'dart:convert';

import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/utils/strict_import_values.dart';

/// The health records the user deleted, as they travel in a JSON backup, as
/// `health_deletions.json` (#1422). Without them, the health import on a
/// restored device files the workouts deleted in the last month again.
///
/// Maps the key of a deletion to the instant it is pruned by, exactly as
/// `ConfigDBO.healthDeletedWorkouts` holds them. For a workout those are the
/// platform's record id and the workout's start. The key is opaque here: it
/// is never parsed or checked for a shape, so another import that keeps its
/// deletions in the same map travels in the same format.
class HealthDeletionsBackup {
  static const jsonFileName = 'health_deletions.json';

  /// Bumped only for a change an older reader would misread. A reader
  /// that meets a newer version skips the file rather than guess.
  static const formatVersion = 1;

  /// Far above what one import window can hold. The map is part of the
  /// config, which is rewritten on every settings change, so a damaged file
  /// must not be able to fill it.
  static const maxDeletions = 10000;
  static const maxKeyLength = 512;

  /// Leaves room for a record dated at the end of the current day.
  static const _maxAhead = Duration(days: 2);

  /// The deletions in [stored] that belong in a backup written at [now], or
  /// null when there are none. Leaves out whatever [fromJson] would refuse,
  /// which would make the whole backup unrestorable.
  static String? toJson(
    Map<String, DateTime> stored, {
    required DateTime now,
    required DateTime? lastImportAt,
  }) {
    final useful =
        forImportWindow(
            stored,
            now: now,
            lastImportAt: lastImportAt,
          ).entries.where((e) => _isKey(e.key)).toList()
          // Newest first, so the cap drops the ones closest to being pruned.
          ..sort((a, b) => b.value.compareTo(a.value));
    if (useful.isEmpty) return null;
    return jsonEncode({
      'version': formatVersion,
      'deletions': {
        for (final e in useful.take(maxDeletions))
          // UTC, so the instant survives a restore in another time zone.
          e.key: e.value.toUtc().toIso8601String(),
      },
    });
  }

  /// The deletions in [source], or null for a newer version. Throws a
  /// [FormatException] for anything else that is not a deletions file.
  /// Unknown keys next to `deletions` are ignored.
  static Map<String, DateTime>? fromJson(String source) {
    final json = jsonDecode(source);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Not an object');
    }
    final version = json['version'];
    if (version is! int || version < 1) {
      throw FormatException('Unsupported health deletions version', '$version');
    }
    if (version > formatVersion) return null;

    final deletions = json['deletions'];
    if (deletions is! Map<String, dynamic>) {
      throw const FormatException('No deletions');
    }
    if (deletions.length > maxDeletions) {
      throw FormatException('Too many deletions', '${deletions.length}');
    }
    return deletions.map((key, value) {
      if (!_isKey(key)) throw const FormatException('Not a deletion key');
      final at = value is String
          ? StrictImportValues.tryParseDate(value)
          : null;
      if (at == null) throw FormatException('Not a date', '$value');
      return MapEntry(key, at.toLocal());
    });
  }

  /// [deletions] without those no future import can ask about, by the rule
  /// the workout import prunes with ([ConfigEntity.oldestUsefulTombstone]).
  ///
  /// A date further ahead than [_maxAhead], from a damaged file or a wrong
  /// clock, is capped there: it would win every merge and never be pruned.
  static Map<String, DateTime> forImportWindow(
    Map<String, DateTime> deletions, {
    required DateTime now,
    required DateTime? lastImportAt,
  }) {
    final cutoff = ConfigEntity.oldestUsefulTombstone(
      now: now,
      lastImportAt: lastImportAt,
      overlapTolerance: ImportWorkoutsUsecase.overlapTolerance,
    );
    final latest = now.add(_maxAhead);
    return {
      for (final e in deletions.entries)
        if (!e.value.isBefore(cutoff))
          e.key: e.value.isAfter(latest) ? latest : e.value,
    };
  }

  static bool _isKey(String key) =>
      key.trim().isNotEmpty && key.length <= maxKeyLength;
}
