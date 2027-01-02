import 'dart:async';
import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/health_export_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/answer_within.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';

/// Mirrors the diary's meals and water, and the weight log, into Health Connect
/// / Apple Health.
///
/// Each run fingerprints what every diary day would tell the store and
/// rewrites only the days whose fingerprint differs from the one saved after
/// their last write. Adds, edits, deletions and imports all reach the store
/// through this one path, and a run with nothing changed writes nothing.
///
/// Of the weight log, only what is saved while the export is on goes along
/// (#1639): [weightSaved] marks it. A restored backup and a weight imported
/// from the health store go to the repository directly, so neither is marked.
class ExportDiaryToHealthUsecase {
  /// Where a date-only entry — one added from the diary calendar — is placed
  /// within its day. By stored type: an extra meal the user named (#1562) is
  /// a snack to the health store, which has no such meal.
  static const _slotTime = {
    IntakeTypeDBO.breakfast: Duration(hours: 8),
    IntakeTypeDBO.lunch: Duration(hours: 12, minutes: 30),
    IntakeTypeDBO.dinner: Duration(hours: 19),
    IntakeTypeDBO.snack: Duration(hours: 16),
  };

  /// How long a profile's removal waits for the health store before going
  /// ahead without it.
  @visibleForTesting
  static Duration clearTimeout = const Duration(seconds: 15);

  /// Stored for a day while its replacement is under way; matches no
  /// fingerprint, so the day is rewritten until one completes. Like a
  /// fingerprint it follows the id of the profile the entries belong to, or
  /// the ids: until one profile's day is replaced by another's in full, the
  /// store may hold entries of both.
  static const _pending = 'pending';

  /// Stored for a day this app cleared and has nothing to write for. Kept
  /// rather than forgotten: the record is device-wide, so a day one profile
  /// clears may still have entries in another's diary, and that profile has
  /// to find the day again however old it is.
  static const _empty = 'empty';

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  final _log = Logger('ExportDiaryToHealthUsecase');

  /// The pass in flight and the one queued behind it. Passes never overlap,
  /// whichever profile each is for: two at once would interleave one's
  /// deletion of a day with the other's writes. A request made while a pass
  /// runs queues one follow-up, which reads the diary afresh when it starts,
  /// so an edit made meanwhile is not lost to the running pass's snapshot;
  /// every request until then shares it.
  Future<Object>? _running;
  Future<int>? _queued;

  /// The profile [_running] is for.
  String? _runningFor;

  /// The profile of every write that was given up on and may still take
  /// effect, once per write.
  final _unanswered = <String>[];

  final HealthExportRepository _healthExportRepository;
  final ConfigRepository _configRepository;
  final IntakeRepository _intakeRepository;
  final WaterIntakeRepository _waterIntakeRepository;
  final WeightLogRepository _weightLogRepository;
  final HiveDBProvider _hiveDBProvider;

  ExportDiaryToHealthUsecase(
    this._healthExportRepository,
    this._configRepository,
    this._intakeRepository,
    this._waterIntakeRepository,
    this._weightLogRepository,
    this._hiveDBProvider,
  );

  /// The background entry point — launch, resume and pause — where a refusal
  /// is logged rather than shown.
  Future<int> exportIfDue() async {
    try {
      return await exportNow();
    } on HealthExportPermissionException catch (error) {
      // Nothing is broken: the user took the access back in the health app.
      _log.warning('Skipping the health export: $error');
      return 0;
    } catch (error, stackTrace) {
      _log.severe('Background health export failed', error, stackTrace);
      return 0;
    }
  }

  /// Writes every day that is out of step and returns how many. Returns 0
  /// without touching the platform when the user has not opted in; throws
  /// [HealthExportPermissionException], with nothing deleted, when a write
  /// grant is missing, and otherwise what the health store throws.
  Future<int> exportNow() {
    if (_queued case final queued?) return queued;
    if (_running == null) return _start();
    return _queued = _startQueued();
  }

  Future<int> _startQueued() async {
    while (_running != null) {
      await _settled(_running!);
    }
    _queued = null;
    return _start();
  }

  /// Starts a pass for the profile active now, not when it was requested.
  Future<int> _start() {
    final profileId = _hiveDBProvider.activeProfileId;
    return _run(profileId, _export(profileId));
  }

  /// Holds the store for [run], started by a caller that found it free.
  Future<T> _run<T extends Object>(String profileId, Future<T> run) {
    _running = run;
    _runningFor = profileId;
    return run.whenComplete(() {
      if (!identical(_running, run)) return;
      _running = null;
      _runningFor = null;
    });
  }

  /// How a pass went is for its own callers to hear, not for the next one.
  static Future<void> _settled(Future<Object> run) =>
      run.then((_) {}, onError: (_) {});

  /// Notes that a weight was saved for [date] in the profile active at
  /// [startedOn], for the next pass to write.
  ///
  /// While the export is off it takes the day's weight out of the export
  /// instead: one saved then is not to be written once the export is on again,
  /// and neither is the one it replaced.
  Future<void> weightSaved(DateTime date, {required ProfileStamp startedOn}) =>
      _noteWeight(
        date,
        startedOn,
        (config, day) => config.healthExportEnabled
            ? config.healthWeightTimes[day] ?? _weightTime(date)
            : null,
      );

  /// Notes that the weight filed under [date] is gone, or that it is not to
  /// be exported after all.
  Future<void> weightRemoved(
    DateTime date, {
    required ProfileStamp startedOn,
  }) => _noteWeight(date, startedOn, (_, _) => null);

  /// Looks up how the weight filed under [date] stands in the export and
  /// returns what puts it back so, for a change to it that fails: whether it
  /// was part of the export, and the time it is written with. Never throws, as
  /// [weightSaved] never does; what cannot be looked up is left as it is.
  Future<Future<void> Function()> rememberWeight(
    DateTime date, {
    required ProfileStamp startedOn,
  }) async {
    try {
      final config = await _configRepository.getConfig();
      final time = config.healthWeightTimes[date.toParsedDay()];
      return () => _noteWeight(date, startedOn, (_, _) => time);
    } catch (error, stackTrace) {
      _log.severe('Could not look up an exported weight', error, stackTrace);
      return () async {};
    }
  }

  /// Never throws: the weight log has changed by now, and the health store
  /// must not make that look like a failure.
  Future<void> _noteWeight(
    DateTime date,
    ProfileStamp startedOn,
    DateTime? Function(ConfigEntity config, String day) timeOf,
  ) async {
    try {
      if (!startedOn.isCurrent) return;
      final config = await _configRepository.getConfig();
      if (!startedOn.isCurrent) return;
      final day = date.toParsedDay();
      final time = timeOf(config, day);
      if (time == config.healthWeightTimes[day]) return;
      await _configRepository.setConfigHealthWeightTime(day, time);
    } catch (error, stackTrace) {
      _log.severe('Could not note a weight for export', error, stackTrace);
    }
  }

  /// Now for a weight of today, noon for one entered for another day: the log
  /// keeps the day only, and noon stays on it in most time zones. Never in the
  /// future, which Health Connect refuses. To the millisecond, as it is stored:
  /// a finer one would read as changed after a restart.
  static DateTime _weightTime(DateTime date) {
    final now = DateTime.fromMillisecondsSinceEpoch(
      clock().millisecondsSinceEpoch,
    );
    if (date.toParsedDay() == now.toParsedDay()) return now;
    final noon = DateTime(date.year, date.month, date.day, 12);
    return noon.isAfter(now) ? now : noon;
  }

  /// Puts the recent days down to be written again, for an export that is
  /// being switched on: while it was off the user may have deleted the entries
  /// in the health app, and nothing on record here tells.
  Future<void> rewriteRecentDays() async {
    // The pass in flight holds its own copy of the records and would write
    // over the marks.
    for (var running = _running; running != null; running = _running) {
      await _settled(running);
    }
    // Under the lock for the reason [_distrustWhenFree] gives.
    await _run(
      _hiveDBProvider.activeProfileId,
      withTrackedDayLock(_distrustRecentDays),
    );
  }

  Future<bool> _distrustRecentDays() async {
    final config = await _configRepository.getConfig();
    final offset = config.dayStartOffsetTotalMinutes;
    final cutoff = _firstDayOfBackfill(clock(), offset);
    final marks = <String, String>{};
    for (final MapEntry(key: day, :value)
        in config.healthExportedDays.entries) {
      if (_isEmpty(value) || DateTime.parse(day).isBefore(cutoff)) continue;
      // Its window stays on record: it may still have to be cleared there.
      final (from, to) = _recordedWindow(day, value, offset);
      marks[day] = _pendingRecord(_ownersOf(value), _tag(from, to));
    }
    await _configRepository.setConfigHealthExportedDays(marks);
    return true;
  }

  /// Removes from the health store what [profileId] exported, for a profile
  /// about to be reset or deleted. The entries would otherwise outlive the
  /// diary, with nothing in the app left to remove them.
  ///
  /// Never throws, so that a store that is gone or refuses cannot keep the
  /// user's own data from being deleted. Returns false when entries may
  /// still be there, for the caller to say so.
  Future<bool> clearProfile(String profileId) async {
    try {
      // Off first: a pass under way stops at the day in hand, and one that a
      // resume starts during the wipe does not write the diary back.
      if (_hiveDBProvider.activeProfileId == profileId &&
          (await _configRepository.getConfig()).healthExportEnabled) {
        await _configRepository.setConfigHealthExportEnabled(false);
      }
      final cleared = await answerWithin(
        clearTimeout,
        _clearWhenFree(profileId),
        onSilence: () => throw TimeoutException('Still clearing', clearTimeout),
      );
      return cleared && !_unanswered.contains(profileId);
    } catch (error, stackTrace) {
      _log.warning('Could not clear the exported days', error, stackTrace);
      return false;
    }
  }

  Future<bool> _clearWhenFree(String profileId) async {
    for (var running = _running; running != null; running = _running) {
      // Another profile's pass has nothing of this one's in hand unless a
      // record says so, and only a pass of this one's own could add any.
      if (_runningFor != profileId && !await _hasExported(profileId)) {
        return true;
      }
      await _settled(running);
    }
    return _run(profileId, _clear(profileId));
  }

  Future<bool> _hasExported(String profileId) async =>
      (await _configRepository.getConfig()).healthExportedDays.values.any(
        (record) => _ownersOf(record).contains(profileId),
      );

  Future<bool> _clear(String profileId) async {
    final config = await _configRepository.getConfig();
    final offset = config.dayStartOffsetTotalMinutes;
    final records = {...config.healthExportedDays};
    Future<void> record(Map<String, String> values) async {
      records.addAll(values);
      await _configRepository.setConfigHealthExportedDays(values);
    }

    final owned = [
      for (final MapEntry(key: day, :value) in records.entries)
        if (_ownersOf(value).contains(profileId))
          (day: day, window: _recordedWindow(day, value, offset)),
    ]..sort((a, b) => a.window.$1.compareTo(b.window.$1));

    // Adjoining days go in one call: the user is waiting, and a long history
    // day by day could use up the store's request quota.
    final spans = <({DateTime from, DateTime to, List<String> days})>[];
    for (final (:day, window: (from, to)) in owned) {
      if (spans.isEmpty || from.isAfter(spans.last.to)) {
        spans.add((from: from, to: to, days: [day]));
        continue;
      }
      final last = spans.removeLast();
      spans.add((
        from: last.from,
        to: to.isAfter(last.to) ? to : last.to,
        days: [...last.days, day],
      ));
    }

    var cleared = true;
    for (final span in spans) {
      try {
        // Marked before the store is touched, as a rewrite is: a clear that
        // is refused partway or cut short leaves the days matching no
        // fingerprint, and still found if this profile, or another one that
        // exports, gets to them later.
        await record(_reachedBy(span.from, span.to, offset, records));
        await _settle(
          _healthExportRepository.clear(from: span.from, to: span.to),
          from: span.from,
          to: span.to,
          profileId: profileId,
        );
        // On record as empty, not forgotten: see [_empty].
        await record({
          for (final day in span.days)
            day: '$_empty@${_currentTag(day, offset)}',
        });
      } on HealthStoreSilentException catch (error) {
        _log.warning('Giving up on clearing the exported days: $error');
        return false;
      } catch (error, stackTrace) {
        _log.warning('Could not clear exported days', error, stackTrace);
        cleared = false;
      }
    }
    return cleared;
  }

  /// [call], which changes what the store holds from [from] to [to]. One
  /// that goes unanswered and is given up on may still do so later, under a
  /// day recorded as settled by then. Once it ends, every day it reached is
  /// put down to be written again.
  ///
  /// [day] is the one it writes entries of [profileId] for, if it does.
  Future<void> _settle(
    Future<void> call, {
    required DateTime from,
    required DateTime to,
    required String profileId,
    String? day,
  }) async {
    try {
      await call;
    } on HealthStoreSilentException catch (silence) {
      // One that was only clearing the day never came to write it.
      final written = silence.mayWrite ? day : null;
      if (written != null) _unanswered.add(profileId);
      unawaited(
        silence.outstanding.then((_) async {
          await _distrustWhenFree(from, to, profileId, written);
          if (written != null) _unanswered.remove(profileId);
        }),
      );
      rethrow;
    }
  }

  /// Waits for the pass in flight, which holds its own copy of the records
  /// and would write over the marks.
  Future<void> _distrustWhenFree(
    DateTime from,
    DateTime to,
    String profileId,
    String? day,
  ) async {
    try {
      for (var running = _running; running != null; running = _running) {
        await _settled(running);
      }
      // Under the lock that a profile switch holds, during which there is no
      // config to read.
      await _run(
        profileId,
        withTrackedDayLock(() => _distrust(from, to, profileId, day)),
      );
    } catch (error, stackTrace) {
      _log.warning('Could not mark the days to rewrite', error, stackTrace);
    }
  }

  Future<bool> _distrust(
    DateTime from,
    DateTime to,
    String profileId,
    String? written,
  ) async {
    final config = await _configRepository.getConfig();
    final offset = config.dayStartOffsetTotalMinutes;
    final records = config.healthExportedDays;
    final marks = _writtenIn(from, to, offset, records);
    if (written != null) {
      var (start, end) = (from, to);
      final known = records[written];
      if (known != null && !_isEmpty(known)) {
        // Written again since, maybe in another window: both are to go.
        final (since, until) = _recordedWindow(written, known, offset);
        if (since.isBefore(start)) start = since;
        if (until.isAfter(end)) end = until;
      }
      marks[written] = _pendingRecord({
        if (known != null) ..._ownersOf(known),
        profileId,
      }, _tag(start, end));
    }
    await _configRepository.setConfigHealthExportedDays(marks);
    return true;
  }

  Future<int> _export(String profileId) async {
    final config = await _configRepository.getConfig();
    if (!config.healthExportEnabled) return 0;
    final offset = config.dayStartOffsetTotalMinutes;

    final intakesByDay = <String, List<IntakeEntity>>{};
    for (final dbo in await _intakeRepository.getAllIntakesDBO()) {
      final intake = IntakeEntity.fromIntakeDBO(dbo);
      final day = DayBoundaryCalc.dayKeyOf(intake.dateTime, offset);
      (intakesByDay[day] ??= []).add(intake);
    }
    final waterByDay = <String, List<WaterIntakeEntity>>{};
    for (final entry in await _waterIntakeRepository.getAllEntries()) {
      final day = DayBoundaryCalc.dayKeyOf(
        entry.dateTime,
        offset,
        clockReading: true,
      );
      (waterByDay[day] ??= []).add(entry);
    }
    // By the time each is written with, not by the day the log has it under:
    // one from the small hours belongs to the diary day before.
    final weightsByDay = <String, List<ExportedWeight>>{};
    for (final entry in await _weightLogRepository.getAllEntries()) {
      final time = config
          .healthWeightTimes[(entry.filedDay ?? entry.date).toParsedDay()];
      final kilograms = _inRange(entry.weightKg, _maxWeightKg);
      if (time == null || kilograms == null) continue;
      final day = DayBoundaryCalc.dayKeyOf(time, offset, clockReading: true);
      (weightsByDay[day] ??= []).add(
        ExportedWeight(time: time, kilograms: kilograms),
      );
    }

    // Left out of the fingerprint as well: one that is allowed or refused
    // later in the health app brings back the days it has a figure for.
    final writable = intakesByDay.isEmpty
        ? const <ExportedNutrient>{}
        : await _healthExportRepository.writableNutrients();

    // A day is cleared before it is rewritten, so a grant that has gone
    // missing would cost the day what it held: with water refused and meals
    // still allowed, the meals would be deleted and nothing written. Asked
    // once there is something to write, and again after a refusal, which may
    // be a grant taken back during the pass.
    var permitted = false;
    Future<void> requirePermissions() async {
      if (permitted) return;
      if (!await _healthExportRepository.hasPermissions()) {
        throw const HealthExportPermissionException();
      }
      permitted = true;
    }

    final records = {...config.healthExportedDays};
    Future<void> record(String day, String value) async {
      records[day] = value;
      await _configRepository.setConfigHealthExportedDay(day, value);
    }

    Future<void> recordAll(Map<String, String> values) async {
      records.addAll(values);
      await _configRepository.setConfigHealthExportedDays(values);
    }

    // Each record names the absolute window it was written in. A boundary
    // change, or a move to another time zone, gives a day a different one,
    // and what was written in the old window has to be cleared. That has to
    // happen before the day itself is rewritten, and before any other day the
    // old window reaches into is, or the clear would take that day's fresh
    // records with it. So each day lists the moved days to clear before it.
    final movedOnto = <String, List<String>>{};
    for (final MapEntry(key: day, :value) in records.entries) {
      if (_namesCurrentWindow(day, value, offset)) continue;
      final (from, to) = _recordedWindow(day, value, offset);
      for (final reached in {day, ..._daysOverlapping(from, to, offset)}) {
        (movedOnto[reached] ??= []).add(day);
      }
    }

    // Recent days, plus any day the store may still hold something for, and
    // every day with a weight of the export: each was entered for it, however
    // old its day is or however long it had to wait. Newest first: once the store's request quota is spent every further day is
    // refused, and today must not be one of those.
    final now = clock();
    final cutoff = _firstDayOfBackfill(now, offset);
    final days = {
      for (final day in {...intakesByDay.keys, ...waterByDay.keys})
        if (!DateTime.parse(day).isBefore(cutoff)) day,
      ...weightsByDay.keys,
      ...records.keys,
      ...movedOnto.keys,
    }.toList()..sort((a, b) => b.compareTo(a));

    var written = 0;
    // A day the store refuses is skipped, not fatal: stopping at it would
    // hold back every day after it.
    // Its fingerprint is not saved, so it is retried next run, and the pass
    // still throws at the end so "Export now" reports it.
    (Object, StackTrace)? refusal;
    for (final day in days) {
      // Cleared here, a day at a time and with each clear on record, rather
      // than all up front: a pass that is cut short or refused partway goes
      // on from there next time, and only the days in hand are missing from
      // the store meanwhile.
      try {
        for (final moved in movedOnto[day] ?? const <String>[]) {
          // Cleared already, for an earlier day it reached into.
          if (_namesCurrentWindow(moved, records[moved]!, offset)) continue;
          if (!await _mayContinue(profileId)) return written;
          if (!_isEmpty(records[moved]!)) await requirePermissions();
          await _clearOldWindow(moved, offset, profileId, records, recordAll);
        }
      } on HealthExportPermissionException {
        rethrow;
      } on HealthStoreSilentException {
        // Every further day would only wait as long.
        rethrow;
      } catch (error, stackTrace) {
        _log.warning(
          'The health store refused to move $day',
          error,
          stackTrace,
        );
        refusal ??= (error, stackTrace);
        permitted = false;
        continue;
      }
      final (from, to) = _window(day, offset);
      // Health Connect refuses a record from the future, so an entry filed
      // for later today waits: left out of the fingerprint as well, it brings
      // the day back on the first run after its time.
      final meals = [
        for (final intake in intakesByDay[day] ?? const <IntakeEntity>[])
          _meal(intake, from, to, writable),
      ].where((meal) => !meal.time.isAfter(now)).toList();
      final water = [
        for (final entry in waterByDay[day] ?? const <WaterIntakeEntity>[])
          if (!entry.dateTime.isAfter(now) &&
              entry.amountMl >= 0 &&
              entry.amountMl <= _maxWaterMl)
            ExportedWater(
              time: _clamp(entry.dateTime, from, to),
              millilitres: entry.amountMl,
            ),
      ];
      final weights = [
        for (final weight in weightsByDay[day] ?? const <ExportedWeight>[])
          // In the window, as meals and water are: a clear of the day has to
          // reach it, also on a night the clock changes.
          if (_clamp(weight.time, from, to) case final time
              when !time.isAfter(now))
            ExportedWeight(time: time, kilograms: weight.kilograms),
      ];
      final tag = _tag(from, to);
      final empty = meals.isEmpty && water.isEmpty && weights.isEmpty;
      final fingerprint = empty
          ? '$_empty@$tag'
          : '$profileId/${_fingerprint(profileId, meals, water, weights)}@$tag';
      final stored = records[day];
      // Up to date, or nothing to write and nothing ever written.
      if (stored == fingerprint || (empty && stored == null)) continue;
      if (!await _mayContinue(profileId)) return written;
      await requirePermissions();
      // Marked before the store is touched: a replacement clears the day
      // first, so one that fails or is cut short leaves the store matching
      // no fingerprint, and the day must be rewritten even if the diary
      // goes back to what was last written in full. Whoever the day belonged
      // to stays on record until then, as what they exported may.
      await record(
        day,
        _pendingRecord({
          if (stored != null) ..._ownersOf(stored),
          if (!empty) profileId,
        }, tag),
      );
      try {
        await _settle(
          _healthExportRepository.replaceDay(
            from: from,
            to: to,
            meals: meals,
            water: water,
            weights: weights,
          ),
          from: from,
          to: to,
          profileId: profileId,
          day: empty ? null : day,
        );
      } on HealthStoreSilentException {
        rethrow;
      } catch (error, stackTrace) {
        _log.warning('The health store refused $day', error, stackTrace);
        refusal ??= (error, stackTrace);
        permitted = false;
        continue;
      }
      // Recorded even if the pass is abandoned next: the store now holds
      // this write, and the record is device-wide, so the profile switched
      // to must see it to know the day is no longer its own.
      await record(day, fingerprint);
      written++;
      if (!await _mayContinue(profileId)) return written;
    }
    if (written > 0) _log.info('Exported $written diary day(s) to health');
    if (refusal case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (await _mayContinue(profileId)) {
      await _configRepository.setConfigHealthLastExportAt(clock());
    }
    return written;
  }

  /// Clears what [day] wrote in the window its record names, and moves the
  /// record to the window the day has now, so that no later pass clears the
  /// old one again.
  ///
  /// The days the old window reaches into go on record first, see
  /// [_reachedBy].
  Future<void> _clearOldWindow(
    String day,
    int offset,
    String profileId,
    Map<String, String> records,
    Future<void> Function(Map<String, String> values) record,
  ) async {
    final old = records[day]!;
    final (from, to) = _recordedWindow(day, old, offset);
    if (_isEmpty(old)) {
      // Nothing to clear, but an entry may file under a day it reaches into.
      // Those first, so that a pass cut short here still finds them.
      await record(_unknownIn(from, to, offset, records));
      await record({day: '$_empty@${_currentTag(day, offset)}'});
      return;
    }
    // Before the clear, [day] included, so that one cut short is done again.
    await record(_reachedBy(from, to, offset, records));
    await _settle(
      _healthExportRepository.replaceDay(
        from: from,
        to: to,
        meals: const [],
        water: const [],
        weights: const [],
      ),
      from: from,
      to: to,
      profileId: profileId,
    );
    await record({
      day: _pendingRecord(_ownersOf(old), _currentTag(day, offset)),
    });
  }

  /// What to put on record for the days that [from]–[to] reaches, before the
  /// store is cleared there.
  ///
  /// One that wrote entries there loses them to the clear, so it is marked
  /// to be written again. One that was never written may be where an entry
  /// files now, here or in another profile's diary, and nothing but its
  /// record brings back a day older than the backfill.
  static Map<String, String> _reachedBy(
    DateTime from,
    DateTime to,
    int offset,
    Map<String, String> records,
  ) => {
    ..._unknownIn(from, to, offset, records),
    ..._writtenIn(from, to, offset, records),
  };

  /// The days that [from]–[to] reaches and nothing is recorded for, as empty.
  static Map<String, String> _unknownIn(
    DateTime from,
    DateTime to,
    int offset,
    Map<String, String> records,
  ) => {
    for (final day in _daysOverlapping(from, to, offset))
      if (!records.containsKey(day)) day: '$_empty@${_currentTag(day, offset)}',
  };

  /// The days that wrote entries somewhere in [from]–[to], as pending.
  static Map<String, String> _writtenIn(
    DateTime from,
    DateTime to,
    int offset,
    Map<String, String> records,
  ) {
    final written = <String, String>{};
    for (final MapEntry(key: day, :value) in records.entries) {
      if (_isEmpty(value)) continue;
      final (start, end) = _recordedWindow(day, value, offset);
      if (!start.isBefore(to) || !from.isBefore(end)) continue;
      written[day] = _pendingRecord(_ownersOf(value), _tag(start, end));
    }
    return written;
  }

  static DateTime _firstDayOfBackfill(DateTime now, int offsetMinutes) =>
      DayBoundaryCalc.logicalDayOfMinutes(
        now,
        offsetMinutes,
      ).subtract(const Duration(days: ConfigEntity.healthExportBackfillDays));

  static String _pendingRecord(Set<String> owners, String tag) =>
      '${owners.join('|')}/$_pending@$tag';

  /// The ids of the profiles that a `profiles/kind@window` record says the
  /// store may hold entries of; none for one that names no profile.
  static Set<String> _ownersOf(String record) {
    final end = record.lastIndexOf('/');
    return end <= 0 ? const {} : record.substring(0, end).split('|').toSet();
  }

  /// Whether [record] says the store holds nothing for its day.
  static bool _isEmpty(String record) => record.startsWith('$_empty@');

  /// Whether the run that started under [profileId] may still write: the
  /// profile is unchanged and the user has not switched the export off.
  Future<bool> _mayContinue(String profileId) async {
    if (_hiveDBProvider.activeProfileId != profileId) {
      _log.info('Abandoning the health export: the active profile changed');
      return false;
    }
    return (await _configRepository.getConfig()).healthExportEnabled;
  }

  /// Whether [record] for [day] was written in the window [day] has now.
  static bool _namesCurrentWindow(String day, String record, int offset) {
    final (from, to) = _recordedWindow(day, record, offset);
    final (start, end) = _window(day, offset);
    return from.isAtSameMomentAs(start) && to.isAtSameMomentAs(end);
  }

  /// How a record names the absolute window it was written in.
  static String _tag(DateTime from, DateTime to) =>
      '${from.millisecondsSinceEpoch}-${to.millisecondsSinceEpoch}';

  /// [_tag] of the window [day] has now.
  static String _currentTag(String day, int offsetMinutes) {
    final (from, to) = _window(day, offsetMinutes);
    return _tag(from, to);
  }

  /// The absolute window a stored `kind@from-to` record for [day] was
  /// written in. A record that names a day boundary in minutes instead, as
  /// builds before the window was recorded wrote, is read as that
  /// boundary's window here; one that names neither, as the current one.
  static (DateTime, DateTime) _recordedWindow(
    String day,
    String stored,
    int offsetMinutes,
  ) {
    final tag = stored.substring(stored.lastIndexOf('@') + 1);
    final bounds = tag.split('-').map(int.tryParse).toList();
    if (bounds case [final int from, final int to]) {
      return (
        DateTime.fromMillisecondsSinceEpoch(from),
        DateTime.fromMillisecondsSinceEpoch(to),
      );
    }
    return _window(day, int.tryParse(tag) ?? offsetMinutes);
  }

  /// The days whose window under [offsetMinutes] overlaps [from]–[to], the
  /// window a day was written in. Searched from the window's own bounds, not
  /// from the day it was filed under: a time-zone move and a boundary change
  /// together can shift it by days.
  static Iterable<String> _daysOverlapping(
    DateTime from,
    DateTime to,
    int offsetMinutes,
  ) sync* {
    // A day's window starts within a day of its date, whatever the boundary.
    final last = DateTime(to.year, to.month, to.day + 1);
    for (
      var date = DateTime(from.year, from.month, from.day - 1);
      !date.isAfter(last);
      date = DateTime(date.year, date.month, date.day + 1)
    ) {
      final day = date.toIso8601String().substring(0, 10);
      final (start, end) = _window(day, offsetMinutes);
      if (start.isBefore(to) && from.isBefore(end)) yield day;
    }
  }

  /// The wall-clock span of diary day [day] under the configured boundary.
  static (DateTime, DateTime) _window(String day, int offsetMinutes) {
    final date = DateTime.parse(day);
    final offset = Duration(minutes: offsetMinutes);
    return (
      date.add(offset),
      DateTime(date.year, date.month, date.day + 1).add(offset),
    );
  }

  static ExportedMeal _meal(
    IntakeEntity intake,
    DateTime from,
    DateTime to,
    Set<ExportedNutrient> writable,
  ) {
    final nutriments = intake.meal.nutriments;
    double? perIntake(
      double? per100, {
      double unitsPerGram = 1,
      double max = _maxNutrientGram,
    }) => per100 == null
        ? null
        : _inRange(intake.amount * per100 / 100 / unitsPerGram, max);
    double? ofMilligrams(double? per100) =>
        perIntake(per100, unitsPerGram: 1e3, max: _maxMicronutrientGram);
    double? ofMicrograms(double? per100) =>
        perIntake(per100, unitsPerGram: 1e6, max: _maxMicronutrientGram);
    // In the units MealNutrimentsEntity keeps each in.
    final nutrients = {
      ExportedNutrient.monounsaturatedFat: perIntake(
        nutriments.monounsaturatedFat100,
      ),
      ExportedNutrient.polyunsaturatedFat: perIntake(
        nutriments.polyunsaturatedFat100,
      ),
      ExportedNutrient.transFat: perIntake(nutriments.transFat100),
      ExportedNutrient.cholesterol: ofMilligrams(nutriments.cholesterol100),
      ExportedNutrient.potassium: ofMilligrams(nutriments.potassium100),
      ExportedNutrient.magnesium: ofMilligrams(nutriments.magnesium100),
      ExportedNutrient.calcium: ofMilligrams(nutriments.calcium100),
      ExportedNutrient.iron: ofMilligrams(nutriments.iron100),
      ExportedNutrient.zinc: ofMilligrams(nutriments.zinc100),
      ExportedNutrient.phosphorus: ofMilligrams(nutriments.phosphorus100),
      ExportedNutrient.vitaminA: ofMicrograms(nutriments.vitaminA100),
      ExportedNutrient.vitaminC: ofMilligrams(nutriments.vitaminC100),
      ExportedNutrient.vitaminD: ofMicrograms(nutriments.vitaminD100),
      ExportedNutrient.vitaminB6: ofMilligrams(nutriments.vitaminB6100),
      ExportedNutrient.vitaminB12: ofMicrograms(nutriments.vitaminB12100),
      ExportedNutrient.niacin: ofMilligrams(nutriments.niacin100),
    };
    final logged = intake.dateTime;
    final time = DayBoundaryCalc.isDayLabel(logged)
        ? DateTime(
            logged.year,
            logged.month,
            logged.day,
          ).add(_slotTime[intake.type.storedType]!)
        : logged;
    return ExportedMeal(
      slot: ExportedMealSlot.values.byName(intake.type.storedType.name),
      time: _clamp(time, from, to),
      name: intake.meal.name,
      // Not the intake's totals, which count an unknown value as 0: the
      // store would then hold a figure the food never gave.
      energyKcal: perIntake(nutriments.energyKcal100, max: _maxEnergyKcal),
      carbsGram: perIntake(nutriments.carbohydrates100),
      proteinGram: perIntake(nutriments.proteins100),
      fatGram: perIntake(nutriments.fat100),
      fiberGram: perIntake(nutriments.fiber100),
      sugarGram: perIntake(nutriments.sugars100),
      saturatedFatGram: perIntake(nutriments.saturatedFat100),
      sodiumGram: ofMilligrams(nutriments.sodium100),
      nutrients: {
        for (final MapEntry(key: nutrient, value: grams) in nutrients.entries)
          if (grams != null && writable.contains(nutrient)) nutrient: grams,
      },
    );
  }

  /// What Health Connect takes for one record (`NutritionRecord`,
  /// `HydrationRecord` and `WeightRecord` of connect-client 1.2.0-alpha06). A
  /// value outside refuses the whole record, and with it the rest of its day.
  static const _maxEnergyKcal = 100000.0;
  static const _maxNutrientGram = 100000.0;
  static const _maxMicronutrientGram = 100.0;
  static const _maxWaterMl = 100000;
  static const _maxWeightKg = 1000.0;

  /// Null, as for a value the food does not give, when [value] is not a
  /// figure the store can hold.
  static double? _inRange(double value, double max) =>
      value.isFinite && value >= 0 && value <= max ? value : null;

  static DateTime _clamp(DateTime time, DateTime from, DateTime to) {
    if (time.isBefore(from)) return from;
    if (!time.isBefore(to)) return to.subtract(const Duration(seconds: 1));
    return time;
  }

  /// Order-independent, so a reordered box reads as unchanged. The profile
  /// is part of it: the store is one person's and the cache device-wide, so
  /// a day written by another profile reads as changed and is rewritten.
  static String _fingerprint(
    String profileId,
    List<ExportedMeal> meals,
    List<ExportedWater> water,
    List<ExportedWeight> weights,
  ) => IdGenerator.getContentID(
    [
      profileId,
      ...[
        for (final meal in meals) jsonEncode(meal.fields),
        for (final entry in water) jsonEncode(entry.fields),
        for (final entry in weights) jsonEncode(entry.fields),
      ]..sort(),
    ].join('\n'),
  );
}
