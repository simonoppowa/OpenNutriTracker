import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_connect_workout_reader.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/health_import_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/workout_import_report.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Pulls finished workouts out of Health Connect / Apple Health and files
/// them as activities, crediting a user-tunable share of the energy the
/// device reported.
///
/// Imported activities are ordinary [UserActivityEntity] rows: they raise the
/// day's calorie and macro goals exactly as a manually logged workout does
/// (see [LogUserActivityUsecase]), they are editable, and they are deletable.
/// The only thing that marks them is [UserActivityEntity.externalId], which
/// is what stops the same platform record being imported twice.
class ImportWorkoutsUsecase {
  /// Read window pushed back beyond the watermark on every run. Fitness apps
  /// routinely sync a session to the health store minutes or hours after it
  /// finished, so a window that started exactly where the last one ended
  /// would miss them permanently. Re-reading is free — the external id
  /// dedupe absorbs the overlap.
  static const overlapTolerance = Duration(hours: 24);

  /// Debounce for [importIfDue]. Startup and every app resume ask for an
  /// import; without this a user switching apps would trigger a platform read
  /// every few seconds.
  static const minimumInterval = Duration(minutes: 15);

  /// How long [importIfDue] stays away from the platform after Health Connect
  /// answered with its request-quota error. The quota is hourly, so retrying
  /// at every resume only keeps spending it; waiting an hour lets it refill.
  static const rateLimitBackoff = Duration(hours: 1);

  /// The clock the import window is measured against. Pinned by tests so a
  /// watermark, a backfill window and a debounce can be exercised without
  /// waiting; production never assigns it. Mirrors [DayBoundaryCalc.clock].
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  final _log = Logger('ImportWorkoutsUsecase');

  /// Until when [importIfDue] leaves the platform alone because Health
  /// Connect rate limited the last read. In memory on purpose: a restart is a
  /// fresh start, and the quota will usually have refilled by then.
  DateTime? _rateLimitedUntil;

  /// The run currently in flight, if any.
  ///
  /// App start and every app resume land in [importNow], the settings
  /// screen's "import now" in [syncNow], and there are several awaits between
  /// reading the window and writing the watermark. Two overlapping runs would
  /// each read the same workouts, each find nothing filed against them yet,
  /// and each write them — the same session logged twice, raising the day's
  /// goal twice. A caller arriving while a run is under way waits on that run
  /// instead of starting a second one next to it, so the whole read → dedupe → write →
  /// watermark sequence is effectively serialized.
  Future<WorkoutImportReport>? _inFlight;

  /// Whether [_inFlight] reads the whole backfill window, see [syncNow].
  bool _inFlightIsFull = false;

  /// The profile [_inFlight] belongs to.
  ///
  /// The serialization above is only sound for callers asking the same
  /// question. A profile switch makes it a different question: joining the
  /// previous profile's run would report its count as this profile's and skip
  /// the import this caller actually asked for, so a caller on another
  /// profile starts its own run (#944).
  String? _inFlightProfileId;

  final HealthImportRepository _healthImportRepository;
  final ConfigRepository _configRepository;
  final UserActivityRepository _userActivityRepository;
  final GetPhysicalActivityUsecase _getPhysicalActivityUsecase;
  final LogUserActivityUsecase _logUserActivityUsecase;

  /// Consulted only for [HiveDBProvider.activeProfileId] — see
  /// [_stillOnProfile]. The repositories above already resolve their boxes
  /// through it; this use case needs to know *which* profile they resolved
  /// to, which nothing else exposes.
  final HiveDBProvider _hiveDBProvider;

  ImportWorkoutsUsecase(
    this._healthImportRepository,
    this._configRepository,
    this._userActivityRepository,
    this._getPhysicalActivityUsecase,
    this._logUserActivityUsecase,
    this._hiveDBProvider,
  );

  /// Runs an import if one is due, swallowing failures.
  ///
  /// Returns how many diary rows changed: workouts imported plus
  /// [WorkoutImportReport.energyUpdated]. Zero means there is nothing to
  /// reload.
  ///
  /// This is the background entry point — app start and app resume — where
  /// there is no user waiting on an answer and nowhere to show an error, so a
  /// platform that refuses the read is logged and shrugged off. A refusal for
  /// quota reasons also parks background imports for [rateLimitBackoff]. The
  /// user-initiated path calls [syncNow] instead and gets the exception.
  Future<int> importIfDue() async {
    final rateLimitedUntil = _rateLimitedUntil;
    if (rateLimitedUntil != null && clock().isBefore(rateLimitedUntil)) {
      return 0;
    }
    try {
      // A run already under way covers this call too, and joining it beats
      // reading the platform again the moment it finishes.
      final inFlight = _inFlight;
      if (inFlight != null &&
          _inFlightProfileId == _hiveDBProvider.activeProfileId) {
        return _changedRows(await inFlight);
      }
      final config = await _configRepository.getConfig();
      if (!config.healthImportEnabled) return 0;
      final lastImportAt = config.healthLastImportAt;
      if (lastImportAt != null &&
          clock().difference(lastImportAt) < minimumInterval) {
        return 0;
      }
      return _changedRows(await _joinOrStart());
    } catch (error, stackTrace) {
      if (HealthConnectWorkoutReader.isRateLimited(error)) {
        // Not a fault in the import: Health Connect is metering this app.
        // The watermark has not moved, so the next run after the back-off
        // covers the same window.
        _rateLimitedUntil = clock().add(rateLimitBackoff);
        _log.warning(
          'Health Connect rate limited the workout import; '
          'skipping until $_rateLimitedUntil',
        );
        return 0;
      }
      _log.severe('Background workout import failed', error, stackTrace);
      return 0;
    }
  }

  /// Imports every workout in the window that isn't already filed, and
  /// returns how many were written.
  ///
  /// Returns 0 without touching the platform when the user has not opted in.
  /// Throws whatever the health store throws — a revoked permission or an
  /// uninstalled Health Connect is something the user needs to be told about,
  /// not something to silently absorb.
  ///
  /// Serialized against every other entry point — a call made while a run is
  /// in flight answers with that run's outcome rather than importing the same
  /// window a second time (see [_inFlight]).
  Future<int> importNow() async => (await _joinOrStart()).imported;

  Future<WorkoutImportReport> _joinOrStart() =>
      _inFlightForActiveProfile ?? _start(fullWindow: false);

  static int _changedRows(WorkoutImportReport report) =>
      report.imported + report.energyUpdated;

  /// The import a user asked for and is waiting on. Throws like [importNow],
  /// and accounts for every workout it found.
  ///
  /// Reads the whole backfill window instead of starting at the watermark. A
  /// background run moves the watermark even when it finds nothing, and
  /// [overlapTolerance] only covers workouts that reach the health store
  /// within a day. One that arrives later, say because the watch was out of
  /// reach or its app was connected to Health Connect after this one, lies
  /// before every window a background run will ask for (#1638). The external
  /// ids and the tombstones, which are kept for longer than this window,
  /// absorb the overlap.
  ///
  /// Joins a run in flight only when that one reads the whole window too; the
  /// outcome of a shorter one would not answer what the user asked.
  Future<WorkoutImportReport> syncNow() async {
    final profileId = _hiveDBProvider.activeProfileId;
    for (
      var inFlight = _inFlightForActiveProfile;
      inFlight != null;
      inFlight = _inFlightForActiveProfile
    ) {
      if (_inFlightIsFull) return await inFlight;
      try {
        await inFlight;
      } catch (_) {
        // Its own caller deals with that; this run makes its own attempt.
      }
    }
    // The user asked for the profile they were on, not for the one they
    // switched to while this waited.
    if (!_stillOnProfile(profileId)) {
      return const WorkoutImportReport(completed: false);
    }
    return await _start(fullWindow: true);
  }

  Future<WorkoutImportReport>? get _inFlightForActiveProfile =>
      _inFlightProfileId == _hiveDBProvider.activeProfileId ? _inFlight : null;

  Future<WorkoutImportReport> _start({required bool fullWindow}) {
    final run = _import(fullWindow: fullWindow);
    _inFlight = run;
    _inFlightIsFull = fullWindow;
    _inFlightProfileId = _hiveDBProvider.activeProfileId;
    return run.whenComplete(() {
      // Not necessarily this run: a switch mid-flight lets a second run start
      // and take the slot, and that one is the live one now.
      if (identical(_inFlight, run)) {
        _inFlight = null;
        _inFlightProfileId = null;
      }
    });
  }

  /// Where a run reads from: [overlapTolerance] before the watermark. Without
  /// one, the start of the backfill window takes its place.
  ///
  /// [fullWindow] reaches back at least [ConfigEntity.healthImportBackfillDays].
  /// It leaves out the tolerance when there is no older watermark, because
  /// Health Connect documents an error for reads from more than 30 days before
  /// access was granted.
  DateTime _windowStart(
    DateTime to,
    DateTime? lastImportAt, {
    required bool fullWindow,
  }) {
    final backfillStart = to.subtract(
      const Duration(days: ConfigEntity.healthImportBackfillDays),
    );
    final start = (lastImportAt ?? backfillStart).subtract(overlapTolerance);
    if (!fullWindow) return start;
    return lastImportAt != null && start.isBefore(backfillStart)
        ? start
        : backfillStart;
  }

  Future<WorkoutImportReport> _import({required bool fullWindow}) async {
    final profileId = _hiveDBProvider.activeProfileId;
    final config = await _configRepository.getConfig();
    if (!config.healthImportEnabled) {
      return const WorkoutImportReport(completed: false);
    }

    final to = clock();
    final from = _windowStart(
      to,
      config.healthLastImportAt,
      fullWindow: fullWindow,
    );

    final workouts = await _healthImportRepository.getWorkouts(
      from: from,
      to: to,
    );
    // The platform read is the long await, and the likeliest place for a
    // switch to land. Everything past this point writes.
    if (!_stillOnProfile(profileId)) {
      return const WorkoutImportReport(completed: false);
    }

    final seenIds = await _userActivityRepository.getExternalIdsSince(from);
    // Deleting an imported workout has to stick. The dedupe set above is
    // built from the activities on file, so a deleted one leaves nothing
    // behind to recognise it by and the overlapping re-read would file it
    // all over again. Read after the activities, not taken from the config
    // this run started with: a workout deleted during the platform read would
    // be in neither set.
    final deletedIds =
        (await _configRepository.getConfig()).healthDeletedExternalIds;
    final activityByCode = {
      for (final activity
          in await _getPhysicalActivityUsecase.getAllPhysicalActivities())
        activity.code: activity,
    };

    var imported = 0;
    var alreadyImported = 0;
    var deletedEarlier = 0;
    var withoutEnergy = 0;
    var withoutDuration = 0;
    var energyUpdated = 0;
    WorkoutImportReport report({required bool completed}) =>
        WorkoutImportReport(
          completed: completed,
          from: from,
          imported: imported,
          alreadyImported: alreadyImported,
          deletedEarlier: deletedEarlier,
          withoutEnergy: withoutEnergy,
          withoutDuration: withoutDuration,
          energyUpdated: energyUpdated,
        );

    for (final workout in workouts) {
      // Known workouts first: whatever is missing from the record by now, the
      // reason it is skipped is that the user already has it or deleted it.
      if (seenIds.contains(workout.id)) {
        alreadyImported++;
        if (await _refreshEnergy(workout, profileId)) energyUpdated++;
        continue;
      }
      if (deletedIds.contains(workout.id)) {
        deletedEarlier++;
        continue;
      }
      // Anything without a duration or energy would land as a zero-calorie
      // entry that only adds noise.
      if (!workout.end.isAfter(workout.start)) {
        withoutDuration++;
        continue;
      }
      if ((workout.energyBurnedKcal ?? 0) <= 0) {
        withoutEnergy++;
        continue;
      }
      seenIds.add(workout.id);
      // Re-checked per workout rather than once before the loop: logging an
      // activity is itself several awaits, so a long import has a switch
      // window between every row. Rows already written went to the right
      // profile; abandoning here leaves the watermark unmoved, so the next
      // run re-reads the same window and the external-id dedupe absorbs it.
      if (!_stillOnProfile(profileId)) return report(completed: false);
      // Null for a workout deleted since this run started.
      final logged = await withTrackedDayLock<bool?>(() async {
        // Checked again once the lock is held: a profile switch holds it
        // from the box swap on, so a workout waiting behind one would
        // otherwise be filed into the profile it switched to (#1317).
        if (!_stillOnProfile(profileId)) return false;
        // The boundary is read again under the lock, not taken from the
        // config this run started with: a boundary move in between would
        // otherwise credit the day the workout was listed under before
        // it (#1317). So are the deletions: a backup restored since then
        // may have brought this workout's (#1422).
        final current = await _configRepository.getConfig();
        if (current.healthDeletedExternalIds.contains(workout.id)) return null;
        final offsetMinutes = current.dayStartOffsetTotalMinutes;
        await _logUserActivityUsecase.logActivity(
          _toUserActivity(workout, config, activityByCode),
          // A workout that started at 00:30 under an 03:00 day boundary
          // belongs to the previous diary column, and its calories have to
          // raise that day's goal, not today's.
          day: DayBoundaryCalc.logicalDayOfMinutes(
            workout.start,
            offsetMinutes,
          ),
        );
        return true;
      });
      if (logged == null) {
        deletedEarlier++;
        continue;
      }
      if (!logged) return report(completed: false);
      imported++;
    }

    if (!_stillOnProfile(profileId)) return report(completed: false);

    // Written even when nothing was imported: the watermark is also what
    // debounces the next run, and an empty window is still a window covered.
    await _configRepository.setConfigHealthLastImportAt(to);

    // Drop tombstones whose workouts can no longer be returned by any window
    // a future run will ask for (#768). Done here rather than on deletion
    // because this is where the window is already known, and after the
    // watermark is written so the cutoff reflects the run that just finished.
    await _configRepository.pruneConfigHealthDeletedWorkouts(
      ConfigEntity.oldestUsefulTombstone(
        now: to,
        lastImportAt: to,
        overlapTolerance: overlapTolerance,
      ),
    );
    final outcome = report(completed: true);
    _logOutcome(outcome);
    return outcome;
  }

  /// Brings the row filed for [workout] in line with the energy the health
  /// store reports now, and returns whether it changed.
  ///
  /// A session can reach the health store before all of its calories have, so
  /// a run in between files a fraction of them. The window of every run
  /// reaches back [overlapTolerance], which is when the rest is seen.
  ///
  /// A row the user edited is left alone. An edit always writes the duration:
  /// the new one, or 0 for a Custom activity, whose dialog asks for kcal (see
  /// `UpdateUserActivityUsecase`). The import writes the session's own length,
  /// so a row still holding exactly that was not edited.
  ///
  /// Nor is one whose record has lost its energy or its length since.
  Future<bool> _refreshEnergy(ExternalWorkout workout, String profileId) =>
      withTrackedDayLock(() async {
        final reportedNow = workout.energyBurnedKcal;
        if (reportedNow == null ||
            reportedNow <= 0 ||
            !workout.end.isAfter(workout.start)) {
          return false;
        }
        // Under the lock for the same reasons as a new workout: the profile,
        // the row and the day boundary can all change while waiting for it.
        if (!_stillOnProfile(profileId)) return false;
        final rows = await _userActivityRepository
            .getUserActivitiesByExternalId(workout.id);
        // None: the workout was deleted. Several: an old import doubled it,
        // and which of them its day was credited for is not on record.
        if (rows.length != 1) return false;
        final row = rows.single;
        final reportedBefore = row.sourceReportedKcal;
        if (reportedBefore == null || reportedBefore <= 0) return false;
        final edited =
            (row.duration - _durationMinutes(workout)).abs() >
            _durationToleranceMinutes;
        if (edited) return false;
        if ((reportedNow - reportedBefore).abs() < _minEnergyChangeKcal) {
          return false;
        }
        // At the credit share the row was filed with. Moving the slider does
        // not change workouts already on file, and neither should this.
        final creditedKcal = row.burnedKcal * reportedNow / reportedBefore;
        await _userActivityRepository.updateUserActivity(
          row.id,
          row.duration,
          creditedKcal,
          userKcal: creditedKcal,
          sourceReportedKcal: reportedNow,
        );
        final offsetMinutes =
            (await _configRepository.getConfig()).dayStartOffsetTotalMinutes;
        await _logUserActivityUsecase.changeDayGoals(
          DayBoundaryCalc.logicalDayOfMinutes(row.date, offsetMinutes),
          creditedKcal - row.burnedKcal,
        );
        return true;
      });

  static double _durationMinutes(ExternalWorkout workout) =>
      workout.end.difference(workout.start).inSeconds / 60;

  /// Half a second. Durations are filed in whole seconds, so anything beyond
  /// rounding is a different length.
  static const _durationToleranceMinutes = 1 / 120;

  /// Below this a changed figure would not show anywhere.
  static const _minEnergyChangeKcal = 0.5;

  /// Whether the run that started under [profileId] may still write.
  ///
  /// Every box the writes go through is resolved from [HiveDBProvider] at the
  /// moment of the call, and switching profiles swaps that box-set in place.
  /// A run that began under one profile and came back from the platform under
  /// another would file the first profile's workouts — and its watermark —
  /// into the second, which never opted in: the flag this run checked was the
  /// first profile's (#944).
  ///
  /// Abandoning is the cheap half of the trade. Nothing is written after the
  /// switch, the watermark stays where it was, and the next launch or resume
  /// reads the same window again for whichever profile is active by then.
  bool _stillOnProfile(String profileId) {
    if (_hiveDBProvider.activeProfileId == profileId) return true;
    _log.info(
      'Abandoning the workout import: the active profile changed mid-run',
    );
    return false;
  }

  /// One line per finished run, in counts only: no workout's type, time or
  /// energy reaches the log.
  ///
  /// Written for every run, an empty one included, because a run that files
  /// nothing looks the same from outside whatever the reason. The device pass
  /// for #948 saw "Last import" stamped, no workout in the Diary and nothing
  /// in logcat, and could not tell an empty window from workouts dropped for
  /// having no energy.
  void _logOutcome(WorkoutImportReport report) {
    if (report.found == 0) {
      _log.info('Workout import read 0 workout(s)');
      return;
    }
    final unchanged =
        report.alreadyImported - report.energyUpdated + report.deletedEarlier;
    _log.info(
      'Workout import read ${report.found} workout(s): '
      '${report.imported} imported, '
      '${report.energyUpdated} updated, '
      '${report.withoutEnergy + report.withoutDuration} '
      'without energy or duration, '
      '$unchanged already imported or deleted',
    );
  }

  UserActivityEntity _toUserActivity(
    ExternalWorkout workout,
    ConfigEntity config,
    Map<String, PhysicalActivityEntity> activityByCode,
  ) {
    final reportedKcal = workout.energyBurnedKcal!;
    final creditedKcal =
        reportedKcal * config.effectiveHealthWorkoutKcalMultiplier;
    return UserActivityEntity(
      IdGenerator.getUniqueID(),
      _durationMinutes(workout),
      creditedKcal,
      workout.start,
      _physicalActivityFor(workout, activityByCode),
      // Mirrored into burnedKcal above because the aggregation layer sums
      // that field; userKcal records that the figure is a measured one rather
      // than something the MET formula produced, so editing prefills it.
      userKcal: creditedKcal,
      externalId: workout.id,
      sourceReportedKcal: reportedKcal,
    );
  }

  /// Picks the compendium activity an imported workout is filed under. Only
  /// its name and icon matter — the MET value is never consulted, because the
  /// device's own energy figure overrides it.
  ///
  /// Workout types with no honest compendium counterpart become Custom
  /// activities labelled with the platform's own type name, which reads
  /// better than filing a rowing machine session under canoeing.
  PhysicalActivityEntity _physicalActivityFor(
    ExternalWorkout workout,
    Map<String, PhysicalActivityEntity> activityByCode,
  ) {
    final code = _compendiumCodeByWorkoutType[workout.activityTypeName];
    final activity = code == null ? null : activityByCode[code];
    if (activity != null) return activity;
    return PhysicalActivityEntity.customNamed(
      _readableTypeName(workout.activityTypeName),
    );
  }

  /// `HIGH_INTENSITY_INTERVAL_TRAINING` reads as "High intensity interval
  /// training". Not localized: this is the platform's label for the record,
  /// carried through the way a user-typed Quick Add name is.
  String _readableTypeName(String activityTypeName) {
    final words = activityTypeName.toLowerCase().replaceAll('_', ' ').trim();
    if (words.isEmpty) return activityTypeName;
    return words[0].toUpperCase() + words.substring(1);
  }
}

/// `HealthWorkoutActivityType` name to '2024 Adult Compendium of Physical
/// Activities' code, for the types that have a fair counterpart in the
/// activity list this app ships. Codes are the ones from
/// `PhysicalActivityDataSource`; unlisted types fall back to a Custom
/// activity.
const _compendiumCodeByWorkoutType = <String, String>{
  'AMERICAN_FOOTBALL': '15230',
  'ARCHERY': '15010',
  'BADMINTON': '15030',
  'BASEBALL': '15620',
  'BASKETBALL': '15055',
  'BIKING': '01015',
  'BIKING_STATIONARY': '02010',
  'BOWLING': '15090',
  'BOXING': '15100',
  'CALISTHENICS': '02030',
  'CARDIO_DANCE': '03015',
  'CLIMBING': '15533',
  'CRICKET': '15150',
  'CROSS_COUNTRY_SKIING': '19080',
  'CURLING': '15170',
  'DANCING': '03015',
  'DOWNHILL_SKIING': '19075',
  'EQUESTRIAN_SPORTS': '15370',
  'FENCING': '15200',
  'FITNESS_GAMING': '15750',
  'FLEXIBILITY': '02170',
  'FRISBEE_DISC': '15240',
  'FUNCTIONAL_STRENGTH_TRAINING': '02050',
  'GOLF': '15255',
  'GYMNASTICS': '15300',
  'HANDBALL': '15320',
  'HIGH_INTENSITY_INTERVAL_TRAINING': '02210',
  'HIKING': '17080',
  'HOCKEY': '15350',
  'ICE_SKATING': '19030',
  'JUMP_ROPE': '02068',
  'KICKBOXING': '15430',
  'LACROSSE': '15460',
  'MARTIAL_ARTS': '15430',
  'PICKLEBALL': '15740',
  'PILATES': '02165',
  'RACQUETBALL': '15530',
  'ROCK_CLIMBING': '15533',
  'RUGBY': '15560',
  'RUNNING': '12150',
  'RUNNING_TREADMILL': '12180',
  'SAILING': '18120',
  'SCUBA_DIVING': '18200',
  'SKATING': '15590',
  'SKIING': '19075',
  'SNOWSHOEING': '19260',
  'SOCCER': '15610',
  'SOCIAL_DANCE': '03015',
  'SOFTBALL': '15620',
  'SQUASH': '15652',
  'STRENGTH_TRAINING': '02050',
  'SURFING': '18220',
  'SWIMMING': '18350',
  'SWIMMING_OPEN_WATER': '18350',
  'SWIMMING_POOL': '18350',
  'TABLE_TENNIS': '15660',
  'TAI_CHI': '15670',
  'TENNIS': '15675',
  'TRACK_AND_FIELD': '15732',
  'TRADITIONAL_STRENGTH_TRAINING': '02050',
  'UNDERWATER_DIVING': '18200',
  'VOLLEYBALL': '15710',
  'WALKING': '17160',
  'WALKING_TREADMILL': '17160',
  'WATER_FITNESS': '18355',
  'WATER_POLO': '18360',
  'WEIGHTLIFTING': '02055',
  'WRESTLING': '15730',
};
