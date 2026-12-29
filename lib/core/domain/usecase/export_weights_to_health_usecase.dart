import 'dart:async';

import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/health/health_weight_store.dart';
import 'package:opennutritracker/core/data/repository/health_weight_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/health_weight_record.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// What the settings screen shows about the export.
typedef HealthWeightExportStatus = ({
  bool isAvailable,
  bool isEnabled,

  /// False only when the health store said so.
  bool isPermitted,
  int pendingCount,
});

/// Writes the weights the user logs to Health Connect / Apple Health (#1639).
///
/// Opt-in per profile. Only what the user logs, changes or deletes while it
/// is on is passed on: [weightSaved] and [weightDeleted] are called by the
/// use cases behind those actions. A restored backup and a weight imported
/// from the health store go to the repository directly, so neither is
/// written.
///
/// Each change is stored first, as a [HealthWeightRecord] of its day, and
/// then sent. A change that could not be sent stays stored, and is sent with
/// the next one or when the app is next opened.
class ExportWeightsToHealthUsecase {
  final _log = Logger('ExportWeightsToHealthUsecase');
  final HealthWeightStore _store;
  final HealthWeightRepository _repository;
  final WeightLogRepository _weightLog;
  final DateTime Function() _clock;

  /// The run under way. Two at once could each remove what is at a record's
  /// time and then each write it.
  Future<void>? _running;
  bool _runAgain = false;

  ExportWeightsToHealthUsecase(
    this._store,
    this._repository,
    this._weightLog, {
    DateTime Function() clock = DateTime.now,
  }) : _clock = clock;

  Future<HealthWeightExportStatus> getStatus() async {
    final startedOn = ProfileStamp.now();
    var isAvailable = false;
    var isPermitted = true;
    try {
      isAvailable = await _store.isAvailable();
      if (isAvailable && startedOn.isCurrent && _repository.isExportEnabled) {
        isPermitted = await _store.hasPermission();
      }
    } catch (error, stackTrace) {
      _log.warning('Could not ask the health store', error, stackTrace);
    }
    final canRead = startedOn.isCurrent;
    return (
      isAvailable: isAvailable,
      isEnabled: canRead && _repository.isExportEnabled,
      isPermitted: isPermitted,
      pendingCount: canRead
          ? _repository.records.values.where((r) => r.isPending).length
          : 0,
    );
  }

  /// Asks for write access and switches the export on for the active profile
  /// if it was given. Returns whether it is on.
  ///
  /// Weights already in the log are not written.
  Future<bool> enable() async {
    final startedOn = ProfileStamp.now();
    if (!await _store.isAvailable()) return false;
    if (!await _store.requestPermission()) return false;
    if (!startedOn.isCurrent) return false;
    await _repository.setExportEnabled(true);
    // What an earlier period left unsent.
    unawaited(writePending());
    return true;
  }

  /// Stops writing. Records already written stay where they are.
  Future<void> disable() => _repository.setExportEnabled(false);

  /// Notes that [entry] was saved to the weight log of the profile that was
  /// active at [startedOn], and sends it in the background.
  Future<void> weightSaved(
    WeightLogEntity entry, {
    required ProfileStamp startedOn,
  }) => _note(startedOn, entry.date, (current) {
    return HealthWeightRecord.write(
      current?.time ?? _recordTime(entry.date),
      entry.weightKg,
    );
  });

  /// Notes that [entry] was deleted. A weight that was never written, such as
  /// one from before the export was switched on, has nothing to remove.
  Future<void> weightDeleted(
    WeightLogEntity entry, {
    required ProfileStamp startedOn,
  }) => _note(startedOn, entry.filedDay ?? entry.date, (current) {
    return current == null ? null : HealthWeightRecord.delete(current.time);
  });

  /// Never throws: the weight is in the log by now, and the health store must
  /// not make that look like a failure.
  Future<void> _note(
    ProfileStamp startedOn,
    DateTime date,
    HealthWeightRecord? Function(HealthWeightRecord? current) change,
  ) async {
    try {
      if (!startedOn.isCurrent) return;
      final day = date.toParsedDay();
      final current = _repository.records[day];
      // While the export is off nothing new is taken on, but a change still
      // waiting from before must not later be sent with an outdated weight.
      if (!_repository.isExportEnabled && !(current?.isPending ?? false)) {
        return;
      }
      final record = change(current);
      if (record == null) return;
      await _repository.setRecord(day, record);
    } catch (error, stackTrace) {
      _log.severe(
        'Could not note a weight for the health store',
        error,
        stackTrace,
      );
      return;
    }
    unawaited(writePending());
  }

  /// Now for a weight of today, noon for one entered for another day: the log
  /// keeps the day only, and noon stays on it in most time zones. The seconds
  /// keep two profiles' records apart. Never in the future, which Health
  /// Connect does not take.
  DateTime _recordTime(DateTime date) {
    final now = _clock();
    if (date.toParsedDay() == now.toParsedDay()) return now;
    final noon = DateTime(
      date.year,
      date.month,
      date.day,
      12,
      0,
      now.second,
      now.millisecond,
    );
    return noon.isAfter(now) ? now : noon;
  }

  /// Sends every stored change of the active profile. Failures are logged and
  /// leave the change stored. Called on app start and resume, and after every
  /// change.
  Future<void> writePending() {
    final running = _running;
    if (running != null) {
      // It may be past the change this call is for.
      _runAgain = true;
      return running;
    }
    return _running = _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    do {
      _runAgain = false;
      try {
        await _writePendingOnce();
      } catch (error, stackTrace) {
        _log.warning('Could not reach the health store', error, stackTrace);
      }
    } while (_runAgain);
  }

  Future<void> _writePendingOnce() async {
    final startedOn = ProfileStamp.now();
    if (!startedOn.isCurrent || !_repository.isExportEnabled) return;
    final days = [
      for (final MapEntry(key: day, value: record)
          in _repository.records.entries)
        if (record.isPending) day,
    ];
    if (days.isEmpty) return;
    if (!await _store.isAvailable()) return;
    if (!await _store.hasPermission()) {
      _log.info('Weights are waiting for write access to the health store');
      return;
    }
    for (final day in days) {
      // Everything is read again after each wait: the user can switch
      // profiles, turn the export off or change this very weight meanwhile.
      if (!startedOn.isCurrent || !_repository.isExportEnabled) return;
      // A change that waited can be older than the log: a restored backup
      // replaces weights without telling this class.
      final logged = await _weightLog.getEntry(DateTime.parse(day));
      if (!startedOn.isCurrent || !_repository.isExportEnabled) return;
      final record = _repository.records[day];
      if (record == null || !record.isPending) continue;
      final weightKg = record.toDelete ? null : logged?.weightKg;
      try {
        if (weightKg != null) {
          await _store.put(record.time, weightKg);
        } else {
          await _store.remove(record.time);
        }
      } catch (error, stackTrace) {
        // One refused record must not hold up the others.
        _log.warning('A weight stays unsent for now', error, stackTrace);
        continue;
      }
      if (!startedOn.isCurrent) return;
      // Changed while it was being sent: the newer change is still to do.
      if (_repository.records[day] != record) continue;
      await _repository.setRecord(
        day,
        weightKg == null ? null : HealthWeightRecord.settled(record.time),
      );
    }
  }
}
