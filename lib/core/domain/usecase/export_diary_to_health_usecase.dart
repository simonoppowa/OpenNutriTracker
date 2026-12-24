import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/health_export_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';

/// Mirrors the diary's meals and water into Health Connect / Apple Health.
///
/// Each run fingerprints what every diary day would tell the store and
/// rewrites only the days whose fingerprint differs from the one saved after
/// their last write. Adds, edits, deletions and imports all reach the store
/// through this one path, and a run with nothing changed never touches the
/// platform.
class ExportDiaryToHealthUsecase {
  /// Where a date-only entry — one added from the diary calendar — is placed
  /// within its day.
  static const _slotTime = {
    IntakeTypeEntity.breakfast: Duration(hours: 8),
    IntakeTypeEntity.lunch: Duration(hours: 12, minutes: 30),
    IntakeTypeEntity.dinner: Duration(hours: 19),
    IntakeTypeEntity.snack: Duration(hours: 16),
  };

  /// How long a profile's removal waits for the health store before going
  /// ahead without it.
  @visibleForTesting
  static Duration clearTimeout = const Duration(seconds: 15);

  /// Stored for a day while its replacement is under way; matches no
  /// fingerprint, so the day is rewritten until one completes. Like a
  /// fingerprint it follows the id of the profile it was written for.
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

  final HealthExportRepository _healthExportRepository;
  final ConfigRepository _configRepository;
  final IntakeRepository _intakeRepository;
  final WaterIntakeRepository _waterIntakeRepository;
  final HiveDBProvider _hiveDBProvider;

  ExportDiaryToHealthUsecase(
    this._healthExportRepository,
    this._configRepository,
    this._intakeRepository,
    this._waterIntakeRepository,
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
  Future<int> _start() => _run(_export(_hiveDBProvider.activeProfileId));

  /// Holds the store for [run], started by a caller that found it free.
  Future<T> _run<T extends Object>(Future<T> run) {
    _running = run;
    return run.whenComplete(() {
      if (identical(_running, run)) _running = null;
    });
  }

  /// How a pass went is for its own callers to hear, not for the next one.
  static Future<void> _settled(Future<Object> run) =>
      run.then((_) {}, onError: (_) {});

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
      return await _clearWhenFree(profileId).timeout(clearTimeout);
    } catch (error, stackTrace) {
      _log.warning('Could not clear the exported days', error, stackTrace);
      return false;
    }
  }

  Future<bool> _clearWhenFree(String profileId) async {
    while (_running != null) {
      await _settled(_running!);
    }
    return _run(_clear(profileId));
  }

  Future<bool> _clear(String profileId) async {
    final config = await _configRepository.getConfig();
    final offset = config.dayStartOffsetTotalMinutes;
    final owned = [
      for (final MapEntry(key: day, :value)
          in config.healthExportedDays.entries)
        if (_ownerOf(value) == profileId)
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
        await _healthExportRepository.replaceDay(
          from: span.from,
          to: span.to,
          meals: const [],
          water: const [],
        );
      } catch (error, stackTrace) {
        // The records stay, so the days are still found if this profile, or
        // another one that exports, gets to them later.
        _log.warning('The health store refused a clear', error, stackTrace);
        cleared = false;
        continue;
      }
      // On record as empty, not forgotten: see [_empty].
      await _configRepository.setConfigHealthExportedDays({
        for (final day in span.days) day: '$_empty@${_currentTag(day, offset)}',
      });
    }
    return cleared;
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

    // Recent days, plus any day the store may still hold something for.
    final now = clock();
    final cutoff = DayBoundaryCalc.logicalDayOfMinutes(
      now,
      offset,
    ).subtract(const Duration(days: ConfigEntity.healthExportBackfillDays));
    final days = {
      for (final day in {...intakesByDay.keys, ...waterByDay.keys})
        if (!DateTime.parse(day).isBefore(cutoff)) day,
      ...records.keys,
      ...movedOnto.keys,
    }.toList()..sort();

    var written = 0;
    // A day the store refuses (a value out of its range, say) is skipped,
    // not fatal: days run oldest first, so stopping at it would hold back
    // every newer day, today included, until it aged out of the backfill.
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
          await _clearOldWindow(moved, offset, records, record);
        }
      } on HealthExportPermissionException {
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
          _meal(intake, from, to),
      ].where((meal) => !meal.time.isAfter(now)).toList();
      final water = [
        for (final entry in waterByDay[day] ?? const <WaterIntakeEntity>[])
          if (!entry.dateTime.isAfter(now))
            ExportedWater(
              time: _clamp(entry.dateTime, from, to),
              millilitres: entry.amountMl,
            ),
      ];
      final tag = _tag(from, to);
      final empty = meals.isEmpty && water.isEmpty;
      final fingerprint = empty
          ? '$_empty@$tag'
          : '$profileId/${_fingerprint(profileId, meals, water)}@$tag';
      final stored = records[day];
      // Up to date, or nothing to write and nothing ever written.
      if (stored == fingerprint || (empty && stored == null)) continue;
      if (!await _mayContinue(profileId)) return written;
      await requirePermissions();
      // Marked before the store is touched: a replacement clears the day
      // first, so one that fails or is cut short leaves the store matching
      // no fingerprint, and the day must be rewritten even if the diary
      // goes back to what was last written in full.
      await record(day, '$profileId/$_pending@$tag');
      try {
        await _healthExportRepository.replaceDay(
          from: from,
          to: to,
          meals: meals,
          water: water,
        );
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
  /// The days the old window reaches into go on record first. One that was
  /// written there loses records to the clear, so it is marked to be written
  /// again. One that was never written may be where an entry files now,
  /// here or in another profile's diary, and nothing but its record brings
  /// back a day older than the backfill.
  Future<void> _clearOldWindow(
    String day,
    int offset,
    Map<String, String> records,
    Future<void> Function(String day, String value) record,
  ) async {
    final old = records[day]!;
    final (from, to) = _recordedWindow(day, old, offset);
    for (final reached in _daysOverlapping(from, to, offset)) {
      if (reached == day) continue;
      final known = records[reached];
      if (known == null) {
        await record(reached, '$_empty@${_currentTag(reached, offset)}');
      } else if (!_isEmpty(old) &&
          !_isEmpty(known) &&
          _namesCurrentWindow(reached, known, offset)) {
        await record(
          reached,
          '${_ownerOf(known)}/$_pending@${_currentTag(reached, offset)}',
        );
      }
    }
    if (_isEmpty(old)) {
      await record(day, '$_empty@${_currentTag(day, offset)}');
      return;
    }
    // Before the clear, so that one cut short is done again.
    final pending = '${_ownerOf(old)}/$_pending';
    await record(day, '$pending@${_tag(from, to)}');
    await _healthExportRepository.replaceDay(
      from: from,
      to: to,
      meals: const [],
      water: const [],
    );
    await record(day, '$pending@${_currentTag(day, offset)}');
  }

  /// The id of the profile a `profile/kind@window` record was written for;
  /// empty for one that names none.
  static String _ownerOf(String record) {
    final end = record.lastIndexOf('/');
    return end < 0 ? '' : record.substring(0, end);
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

  static ExportedMeal _meal(IntakeEntity intake, DateTime from, DateTime to) {
    final nutriments = intake.meal.nutriments;
    double? perIntake(double? per100, [double unitsPerGram = 1]) =>
        per100 == null
        ? null
        : _finite(intake.amount * per100 / 100 / unitsPerGram);
    final logged = intake.dateTime;
    final time = DayBoundaryCalc.isDayLabel(logged)
        ? DateTime(
            logged.year,
            logged.month,
            logged.day,
          ).add(_slotTime[intake.type]!)
        : logged;
    return ExportedMeal(
      slot: ExportedMealSlot.values.byName(intake.type.name),
      time: _clamp(time, from, to),
      name: intake.meal.name,
      // Not the intake's totals, which count an unknown value as 0: the
      // store would then hold a figure the food never gave.
      energyKcal: perIntake(nutriments.energyKcal100),
      carbsGram: perIntake(nutriments.carbohydrates100),
      proteinGram: perIntake(nutriments.proteins100),
      fatGram: perIntake(nutriments.fat100),
      fiberGram: perIntake(nutriments.fiber100),
      sugarGram: perIntake(nutriments.sugars100),
      saturatedFatGram: perIntake(nutriments.saturatedFat100),
      sodiumGram: perIntake(nutriments.sodium100, 1000), // stored in mg
    );
  }

  static double? _finite(double value) => value.isFinite ? value : null;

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
  ) => IdGenerator.getContentID(
    [
      profileId,
      ...[
        for (final meal in meals) jsonEncode(meal.fields),
        for (final entry in water) jsonEncode(entry.fields),
      ]..sort(),
    ].join('\n'),
  );
}
