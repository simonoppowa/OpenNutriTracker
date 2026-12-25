import 'dart:convert';

import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';

/// The health records the user deleted, as they travel in a JSON backup, as
/// `health_deletions.json` (#1422). Without them, the health import on a
/// restored device files every deleted workout again.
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

  /// The deletions in [stored] that belong in a backup written at [now], or
  /// null when there are none. Leaves out whatever [fromJson] would refuse,
  /// which would make the whole backup unrestorable.
  static String? toJson(
    Map<String, DateTime> stored, {
    required DateTime now,
    required DateTime? lastImportAt,
  }) {
    final useful =
        stillUseful(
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
      final at = value is String ? DateTime.tryParse(value) : null;
      if (at == null) throw FormatException('Not a date', '$value');
      return MapEntry(key, at.toLocal());
    });
  }

  /// [deletions] without those no future import can ask about, by the rule
  /// the workout import prunes with ([ConfigEntity.oldestUsefulTombstone]).
  static Map<String, DateTime> stillUseful(
    Map<String, DateTime> deletions, {
    required DateTime now,
    required DateTime? lastImportAt,
  }) {
    final cutoff = ConfigEntity.oldestUsefulTombstone(
      now: now,
      lastImportAt: lastImportAt,
      overlapTolerance: ImportWorkoutsUsecase.overlapTolerance,
    );
    return {
      for (final e in deletions.entries)
        if (!e.value.isBefore(cutoff)) e.key: e.value,
    };
  }

  static bool _isKey(String key) =>
      key.trim().isNotEmpty && key.length <= maxKeyLength;
}
