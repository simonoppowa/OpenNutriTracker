import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_sender.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_payload.dart';
import 'package:opennutritracker/features/settings/domain/entity/daily_totals_status_entity.dart';
import 'package:synchronized/synchronized.dart';

/// Sends the totals of a day to an address the user entered, off by default
/// (#1674, #1293).
///
/// **When.** A change to a day's totals or water marks that day as pending
/// and starts [delay] over; leaving the app ends the wait early. There is no
/// background service: with the app closed nothing is sent, and what is
/// pending goes out the next time it is opened.
///
/// **What.** [dailyTotalsPayload] for each pending day, today and the
/// [daysBack] days before it only, so that restoring a backup does not send
/// a whole history. The receiver replaces what it holds for the same date.
///
/// **Which profile.** Only the active one: its boxes are the open ones. The
/// address is stored per profile, and each day's totals are read in one step
/// that first checks that the profile the address belongs to is still active.
///
/// **Failures** never reach the code that logs a meal. They are stored for
/// the settings page; temporary ones are tried again after each of
/// [retryDelays], then only after the next change, on the next return to the
/// app, or when the user asks.
class DailyTotalsService extends ChangeNotifier {
  static final _log = Logger('DailyTotalsService');

  /// How far back a changed day is still sent.
  static const daysBack = 6;

  static const _switchPatience = Duration(seconds: 3);

  final HiveDBProvider _hive;
  final ConfigDataSource _config;
  final ProfileRepository _profiles;
  final DailyTotalsTargetStorage _targets;
  final DailyTotalsSender _sender;

  /// The goals of a day that has no row yet.
  final Future<TrackedDayGoals> Function() _currentGoals;
  final Duration delay;
  final List<Duration> retryDelays;

  /// One run at a time. Never taken while holding the tracked-day lock.
  final _running = Lock();

  /// Where [start] ran. Timers and box listeners are created in it: a
  /// profile switch notifies from inside the reentrant tracked-day lock, and
  /// a callback born in that zone would count as holding it for ever.
  Zone _zone = Zone.current;

  final _boxes = <StreamSubscription<BoxEvent>>[];
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  bool _started = false;
  bool _disposed = false;
  bool _isSending = false;
  int _retries = 0;

  /// Raised when the address changes or goes, so that a run started before
  /// neither sends more nor stores its outcome.
  int _generation = 0;

  /// Days that changed since their totals were last read for sending.
  final _changed = <String>{};

  DailyTotalsStatusEntity _state = const DailyTotalsStatusEntity();

  DailyTotalsService(
    this._hive,
    this._config,
    this._profiles,
    this._targets,
    this._sender,
    this._currentGoals, {
    this.delay = const Duration(seconds: 10),
    this.retryDelays = const [
      Duration(seconds: 30),
      Duration(minutes: 2),
      Duration(minutes: 10),
    ],
  });

  /// The active profile's setting.
  DailyTotalsStatusEntity get state => _state;

  bool get isSending => _isSending;

  /// Follows the active profile from here on. Called once at app start.
  void start() {
    if (_started) return;
    _started = true;
    _zone = Zone.current;
    _hive.addListener(_followActiveProfile);
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(_send()),
      onResume: () {
        _retries = 0;
        unawaited(_send());
      },
    );
    _followActiveProfile();
  }

  @override
  void dispose() {
    _disposed = true;
    _hive.removeListener(_followActiveProfile);
    _lifecycle?.dispose();
    _stopRun();
    _stopWatching();
    super.dispose();
  }

  /// A delivery can still be ending when the service is disposed.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  void _followActiveProfile() => _zone.run(() {
    _timer?.cancel();
    _retries = 0;
    _changed.clear();
    _state = _read();
    _watch();
    notifyListeners();
    if (!_state.enabled) return;
    if (_profiles.getAllProfiles().length > 1) {
      // Another profile may have copied a meal into this one, on any day,
      // which was not watched then. Sending the same totals once more only
      // replaces them.
      final profileId = _hive.activeProfileId;
      final oldest = _oldest();
      final today = _today();
      _onChange(profileId, _today);
      for (final day in _hive.trackedDayBox.keys.cast<String>()) {
        if (day.compareTo(oldest) >= 0 && day.compareTo(today) < 0) {
          _onChange(profileId, () => day);
        }
      }
    } else if (_state.pending.isNotEmpty) {
      _schedule(delay);
    }
  });

  // --- What the user does -------------------------------------------------

  /// The active profile's address and secret, or null.
  Future<DailyTotalsTarget?> readTarget() =>
      _targets.read(_hive.activeProfileId);

  /// Whether the app would send to [url]: `http` only to private addresses.
  Future<bool> isAllowed(Uri url) => _sender.isAllowed(url);

  /// Starts sending to [target], today's totals at once, so that an address
  /// that does not work shows right away. Also changes the address of a
  /// profile that already sends.
  Future<void> turnOn(DailyTotalsTarget target) async {
    final profileId = _hive.activeProfileId;
    _stopRun();
    await _targets.write(profileId, target);
    var stored = false;
    try {
      stored = await _save(
        profileId,
        // Days the old address or secret did not get through with stay.
        (current) => DailyTotalsStatusEntity(
          enabled: true,
          pending: {...current.pending, _today()},
        ),
      );
    } finally {
      // Without the switch nothing would ever remove the address again.
      if (!stored) await _targets.delete(profileId);
    }
    if (!stored) return;
    _zone.run(() {
      _watch();
      // Not awaited: the page shows [isSending], and the user can already
      // turn it off again.
      unawaited(_send());
    });
  }

  /// Stops sending and removes the address and the secret.
  Future<void> turnOff() async {
    final profileId = _hive.activeProfileId;
    _stopRun();
    _stopWatching();
    try {
      await _save(profileId, (_) => const DailyTotalsStatusEntity());
    } finally {
      await _targets.delete(profileId);
    }
  }

  /// Sends today's totals and whatever else is pending. Never throws; the
  /// outcome is in [state].
  Future<void> sendNow() async {
    _retries = 0;
    await _mark(_hive.activeProfileId, _today);
    await _send();
  }

  /// Today's totals, formatted for reading. What the page shows as an example
  /// is what would be sent.
  Future<String> example() => withTrackedDayLock(
    () async =>
        const JsonEncoder.withIndent('  ').convert(await _payload(_today())),
  );

  // --- Hooks for the profile use cases ------------------------------------

  /// Sends a waiting change while the outgoing profile is still open. Not
  /// after a failure, and only for a few seconds: a switch may not hang on a
  /// server that is off. What is left goes out on that profile's next turn.
  Future<void> beforeProfileSwitch() async {
    if (_state.lastError != null) return;
    await _send().timeout(_switchPatience, onTimeout: () {});
  }

  /// Removes [profile]'s address and secret, ahead of its deletion.
  Future<void> forgetProfile(ProfileEntity profile) =>
      profile.id == _hive.activeProfileId
      ? turnOff()
      : _targets.delete(profile.id);

  // --- Noticing changes ---------------------------------------------------

  void _watch() {
    _stopWatching();
    if (!_state.enabled) return;
    final profileId = _hive.activeProfileId;
    var settings = _settingsOf(_config.getConfigNow());
    _boxes
      ..add(
        _hive.trackedDayBox.watch().listen(
          (event) => _onChange(profileId, () => '${event.key}'),
        ),
      )
      ..add(
        _hive.waterIntakeBox.watch().listen((event) {
          // Set for a deleted entry too.
          final at = event.value?.dateTime;
          if (at is DateTime) _onChange(profileId, () => _waterDay(at));
        }),
      )
      // A day without a row takes its goals from the profile, and no row
      // changes when only the start of the day does.
      ..add(_hive.userBox.watch().listen((_) => _onChange(profileId, _today)))
      ..add(
        _hive.configBox.watch().listen((event) {
          final config = event.value;
          if (config is! ConfigDBO) return;
          final now = _settingsOf(config);
          // This service stores its state in the same box.
          if (now == settings) return;
          settings = now;
          _onChange(profileId, _today);
        }),
      );
  }

  /// The settings that change what is sent for today. As text, since two
  /// lists or maps with the same entries are not equal.
  static String _settingsOf(ConfigDBO config) => [
    ConfigEntity.fromConfigDBO(config).dayStartOffsetTotalMinutes,
    config.energyEquation,
    config.userKcalAdjustment,
    config.userFixedKcalGoal,
    config.weekdayKcalTargets,
    config.userCarbGoalPct,
    config.userFatGoalPct,
    config.userProteinGoalPct,
    config.userMacroGoalsInGrams,
    config.userCarbGoalGrams,
    config.userFatGoalGrams,
    config.userProteinGoalGrams,
    // Not the energy itself, which is not sent.
    _isGoalFromActiveEnergyToday(ConfigEntity.fromConfigDBO(config)),
  ].join('|');

  static bool _isGoalFromActiveEnergyToday(ConfigEntity config) =>
      config.isGoalFromActiveEnergyOn(
        DayBoundaryCalc.currentLogicalDayMinutes(
          config.dayStartOffsetTotalMinutes,
        ),
      );

  void _stopWatching() {
    for (final box in _boxes) {
      unawaited(box.cancel());
    }
    _boxes.clear();
  }

  void _onChange(String profileId, String Function() day) {
    if (!_state.enabled) return;
    _retries = 0;
    unawaited(_mark(profileId, day));
    _schedule(delay);
  }

  /// Adds a day to the pending ones, unless it is too far back. Never throws.
  Future<void> _mark(String profileId, String Function() day) async {
    try {
      await _save(profileId, (current) {
        final key = day();
        if (!current.enabled || key.compareTo(_oldest()) < 0) return current;
        _changed.add(key);
        return current.withPending({...current.pending, key});
      });
    } catch (error, stackTrace) {
      _log.warning(
        'Could not mark a day (${error.runtimeType})',
        null,
        stackTrace,
      );
    }
  }

  void _schedule(Duration wait) {
    _timer?.cancel();
    _timer = _zone.run(() => Timer(wait, () => unawaited(_send())));
  }

  // --- State --------------------------------------------------------------

  DailyTotalsStatusEntity _read() {
    final config = _config.getConfigNow();
    return DailyTotalsStatusEntity.fromStored(
      config.dailyTotalsEnabled,
      config.dailyTotalsState,
    );
  }

  /// Stores a change to [profileId]'s state. False when another profile has
  /// become the active one.
  Future<bool> _save(
    String profileId,
    DailyTotalsStatusEntity Function(DailyTotalsStatusEntity current) change,
  ) => withTrackedDayLock(() async {
    if (_hive.activeProfileId != profileId) return false;
    final current = _read();
    final next = change(current);
    if (next != current) {
      await _config.setDailyTotals(next.enabled ? true : null, next.toStored());
    }
    if (next != _state) {
      _state = next;
      notifyListeners();
    }
    return true;
  });

  int get _offset => ConfigEntity.fromConfigDBO(
    _config.getConfigNow(),
  ).dayStartOffsetTotalMinutes;

  String _today() => DayBoundaryCalc.dayKeyOf(
    DayBoundaryCalc.currentLogicalDayMinutes(_offset),
    0,
  );

  /// The first day still sent.
  String _oldest() {
    final today = DateTime.parse(_today());
    // By date, not by 24-hour steps, which a clock change would shift.
    final oldest = DateTime.utc(today.year, today.month, today.day - daysBack);
    return DayBoundaryCalc.dayKeyOf(oldest, 0);
  }

  String _waterDay(DateTime at) =>
      DayBoundaryCalc.dayKeyOf(at, _offset, clockReading: true);

  // --- Sending ------------------------------------------------------------

  void _stopRun() {
    _generation++;
    _retries = 0;
    _timer?.cancel();
    _sender.cancel();
  }

  /// Sends every pending day that has come. Never throws.
  Future<void> _send() => _running.synchronized(() async {
    if (!_state.enabled) return;
    // Before the wait below: a change noticed during it is marked only after
    // it, and needs its own timer.
    _timer?.cancel();
    // Behind a change that is still being marked, and behind a profile switch
    // that is under way.
    await withTrackedDayLock(() async {});
    final generation = _generation;
    final profileId = _hive.activeProfileId;
    if (!_state.enabled || _state.pending.isEmpty) return;
    bool isCurrent() =>
        generation == _generation && profileId == _hive.activeProfileId;

    _setSending(true);
    try {
      final target = await _targets.read(profileId);
      if (!isCurrent()) return;
      if (target == null) {
        throw const DailyTotalsException(DailyTotalsError.targetMissing);
      }
      final done = <String>{};
      while (isCurrent()) {
        final next = await _nextDay(profileId, done);
        if (next == null || !isCurrent()) break;
        done.add(next.day);
        await _sender.send(target, next.body);
        if (!isCurrent()) return;
        await _save(profileId, (current) {
          if (generation != _generation) return current;
          return current.sent(
            at: DateTime.now(),
            pending: _changed.contains(next.day)
                ? current.pending
                : ({...current.pending}..remove(next.day)),
          );
        });
      }
      _retries = 0;
    } catch (error, stackTrace) {
      if (!isCurrent()) return;
      final reason = error is DailyTotalsException
          ? error.error
          : DailyTotalsError.failed;
      // The type at most: the message can name the user's address.
      _log.warning(
        'Could not send daily totals: ${reason.code} (${error.runtimeType})',
        null,
        stackTrace,
      );
      await _storeFailure(profileId, generation, reason);
      if (reason.isTemporary && _retries < retryDelays.length) {
        _schedule(retryDelays[_retries++]);
      }
    } finally {
      _setSending(false);
    }
  });

  Future<void> _storeFailure(
    String profileId,
    int generation,
    DailyTotalsError reason,
  ) async {
    try {
      await _save(
        profileId,
        (current) => current.enabled && generation == _generation
            ? current.failed(reason)
            : current,
      );
    } catch (error, stackTrace) {
      _log.severe(
        'Could not store a failure (${error.runtimeType})',
        null,
        stackTrace,
      );
    }
  }

  /// The latest pending day not in [done], with its totals, all read in one
  /// step under the tracked-day lock. The latest first, so that a server that
  /// refuses an old day still gets today. Drops days that are too far back; a
  /// day still ahead waits until it comes.
  Future<({String day, String body})?> _nextDay(
    String profileId,
    Set<String> done,
  ) => withTrackedDayLock(() async {
    if (_hive.activeProfileId != profileId || !_read().enabled) return null;
    final oldest = _oldest();
    final today = _today();
    await _save(
      profileId,
      (current) => current.withPending({
        for (final day in current.pending)
          if (day.compareTo(oldest) >= 0) day,
      }),
    );
    final due =
        _state.pending
            .where((day) => day.compareTo(today) <= 0 && !done.contains(day))
            .toList()
          ..sort();
    if (due.isEmpty) return null;
    final day = due.last;
    _changed.remove(day);
    return (day: day, body: jsonEncode(await _payload(day)));
  });

  Future<Map<String, Object?>> _payload(String day) async {
    final offset = _offset;
    final config = _config.getConfigNow();
    final settings = ConfigEntity.fromConfigDBO(config);
    final row = _hive.trackedDayBox.get(day);
    var importedKcal = 0.0;
    for (final activity in _hive.userActivityBox.values) {
      // Only the imported entry has the record's id; a copy of it has the
      // energy that was reported.
      final imported = activity.externalId != null;
      if (!imported && activity.sourceReportedKcal == null ||
          !activity.burnedKcal.isFinite) {
        continue;
      }
      final activityDay = DayBoundaryCalc.dayKeyOf(
        activity.loggedWallClock,
        offset,
        clockReading: imported,
      );
      if (activityDay == day) {
        importedKcal += activity.burnedKcal;
      }
    }
    return dailyTotalsPayload(
      day: day,
      dayStartMinutes: offset,
      row: row,
      // Yesterday's goals are not known once the profile has moved on.
      emptyDayGoals: row == null && day == _today()
          ? await _currentGoals()
          : null,
      emptyDayGoalFromActiveEnergy: _isGoalFromActiveEnergyToday(settings),
      emptyDayMacroGoalsInGrams: settings.macroGramGoals != null,
      importedWorkoutKcal: importedKcal,
      macroSplit: (
        carbs: config.userCarbGoalPct,
        fat: config.userFatGoalPct,
        protein: config.userProteinGoalPct,
      ),
      waterMl: _hive.waterIntakeBox.values
          .where((entry) => _waterDay(entry.dateTime) == day)
          .fold(0, (sum, entry) => sum + entry.amountMl),
    );
  }

  void _setSending(bool value) {
    _isSending = value;
    notifyListeners();
  }
}
