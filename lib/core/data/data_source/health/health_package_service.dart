import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' show max;

import 'package:health/health.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:opennutritracker/core/data/data_source/health/calorie_record.dart';
import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_connect_workout_reader.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/utils/answer_within.dart';

/// Which platform's health store rules apply.
///
/// Injected into [HealthPackageService] rather than read from [Platform] at
/// every branch, because the two platforms now diverge in what they read and
/// a host test is neither of them.
enum HealthTargetPlatform {
  android,
  ios,
  unsupported;

  static HealthTargetPlatform get current {
    if (Platform.isAndroid) return HealthTargetPlatform.android;
    if (Platform.isIOS) return HealthTargetPlatform.ios;
    return HealthTargetPlatform.unsupported;
  }
}

/// What one app's calorie records of one kind say about a session: the energy, how much
/// of the session they cover, and whether part of it came from a record
/// without a duration, which covers no time.
typedef _SourceEnergy = ({double kcal, Duration covered, bool hasPoint});

/// The part of a calorie record that lies inside a session.
class _RecordShare {
  final DateTime from;
  final DateTime to;

  /// How much of the record lies outside the session.
  final Duration overhang;
  final double kcalPerMicrosecond;

  _RecordShare(
    CalorieRecord record, {
    required DateTime start,
    required DateTime end,
  }) : this._(
         record,
         record.start.isAfter(start) ? record.start : start,
         record.end.isBefore(end) ? record.end : end,
       );

  _RecordShare._(CalorieRecord record, this.from, this.to)
    : overhang = record.end.difference(record.start) - to.difference(from),
      kcalPerMicrosecond =
          record.kcal / record.end.difference(record.start).inMicroseconds;

  double get kcal => kcalPerMicrosecond * to.difference(from).inMicroseconds;

  /// How well the record's own bounds match those of the session: the time
  /// both hold over the time either holds, 1 when they are the same.
  double matchWith(DateTime start, DateTime end) =>
      to.difference(from).inMicroseconds /
      (end.difference(start) + overhang).inMicroseconds;
}

/// [HealthService] backed by the `health` plugin — Health Connect on
/// Android, HealthKit on iOS.
///
/// Deliberately free of business logic: it asks for the data types the
/// feature needs, hands back plain [ExternalWorkout] records, and leaves
/// every decision about what to do with them to the import use case.
///
/// The two platforms are not symmetric, and the asymmetry is a policy
/// consequence rather than a technical one. Play's Health Connect permissions
/// policy refused this app READ_BODY_FAT, READ_DISTANCE and READ_STEPS as
/// excessive (enforced 8 Sept 2026), so on Android:
///
///  * workouts are read outside the plugin, by
///    [HealthConnectWorkoutReader] — the plugin's own workout read pulls
///    distance and steps for every session and fails entirely without them.
///    Their calorie records come through the same reader, because the
///    plugin's calorie read answers any failure with an empty list (#1459);
///  * body fat is not read at all, and the calorie-credit suggestion falls
///    back to the BMI-derived percentile it already used for anyone whose
///    health store had no body fat on record.
///
/// HealthKit is not subject to that policy and keeps both.
class HealthPackageService implements HealthService {
  /// Workouts, on every platform that has a health store. On Android this is
  /// requested (it is what grants READ_EXERCISE) but read through
  /// [HealthConnectWorkoutReader] rather than the plugin.
  static const _workoutType = HealthDataType.WORKOUT;

  /// Health Connect sessions carry no energy of their own — apps write
  /// separate calorie records — so the calorie read is what gives an imported
  /// workout its kcal. TOTAL_CALORIES_BURNED is the fallback every writer
  /// offers; [_androidActiveEnergyType] is preferred where a writer logs it.
  /// HealthKit puts the total on the workout itself, so asking for this on
  /// iOS would add a permission row the feature never uses. Requested through
  /// the plugin, read through [HealthConnectWorkoutReader].
  static const _androidEnergyType = HealthDataType.TOTAL_CALORIES_BURNED;

  /// ACTIVE_CALORIES_BURNED, which some writers (Zepp) log per session while
  /// their TOTAL records come in chunks that do not line up with it.
  ///
  /// Requested but optional: it is not in [_workoutReadTypes], because users
  /// who granted before it was asked for hold only exercise and total, and an
  /// import must not fail until they re-grant. An ungranted read answers with
  /// no records, which leaves the total.
  static const _androidActiveEnergyType = HealthDataType.ACTIVE_ENERGY_BURNED;

  /// Body fat personalises the calorie-credit suggestion. iOS only; see the
  /// class doc.
  static const _iosBodyCompositionType = HealthDataType.BODY_FAT_PERCENTAGE;

  List<HealthDataType> get _readTypes => [
    _workoutType,
    if (_platform == HealthTargetPlatform.android) ...[
      _androidEnergyType,
      _androidActiveEnergyType,
    ],
    if (_platform == HealthTargetPlatform.ios) _iosBodyCompositionType,
  ];

  /// The types a workout read touches — [requestPermissions] asks for all of
  /// [_readTypes], but a revoked body-fat grant only costs the suggestion,
  /// so the workout guard must not fail on it.
  List<HealthDataType> get _workoutReadTypes => [
    _workoutType,
    if (_platform == HealthTargetPlatform.android) _androidEnergyType,
  ];

  /// How far back to look for the latest body fat reading. A year is long
  /// enough that a user who steps on a smart scale occasionally still gets a
  /// personalised suggestion, and short enough that a stale composition from
  /// several years ago doesn't drive it.
  static const _bodyFatLookback = Duration(days: 365);

  /// How far the Android calorie read reaches beyond the sessions it is for.
  ///
  /// A calorie record can begin before the session it covers, and so before
  /// the import window too. Whether Health Connect's time filter returns a
  /// record that only overlaps the window is not something its documentation
  /// settles, so the read starts a day before the earliest session and ends a
  /// day after the latest one, which holds such a record either way.
  /// Attribution only counts the part of a record that overlaps a session, so
  /// the wider read adds nothing to any workout on its own.
  static const _calorieReadMargin = Duration(days: 1);

  /// A calorie record up to this long is attributed to any session it
  /// overlaps: the buckets writers keep are an hour or less.
  static const _bucketLength = Duration(hours: 1);

  /// How much longer than a session a record may be and still describe it.
  /// See [_describesSession].
  static const _maxRecordSlack = Duration(hours: 1);

  /// How far a record may stick out of a session, both ends together, and
  /// still be about nothing but the session. A tenth of a longer session.
  /// See [_sessionEnergy].
  static const _maxRecordOverhang = Duration(minutes: 5);

  /// How far two records of one description may run into each other, up to a
  /// tenth of the later one. Writers round the bounds of a workout's parts.
  static const _maxPartOverlap = Duration(minutes: 1);

  /// More than a body burns at rest: 2880 kcal a day. A total may exceed the
  /// active energy next to it by this much. See [_isPlausibleActive].
  static const _maxRestingKcalPerMinute = 2;

  /// The nutrients every meal write may carry. HealthKit asks the user per
  /// type, so iOS requests exactly these and [_iosNutrientTypes] rather than
  /// the plugin's whole nutrition umbrella; Health Connect has one nutrition
  /// permission.
  static const _mealNutrientTypes = [
    HealthDataType.DIETARY_ENERGY_CONSUMED,
    HealthDataType.DIETARY_CARBS_CONSUMED,
    HealthDataType.DIETARY_PROTEIN_CONSUMED,
    HealthDataType.DIETARY_FATS_CONSUMED,
    HealthDataType.DIETARY_FIBER,
    HealthDataType.DIETARY_SUGAR,
    HealthDataType.DIETARY_FAT_SATURATED,
    HealthDataType.DIETARY_SODIUM,
  ];

  /// The further nutrients, by the type HealthKit asks the user for. It has
  /// none for trans fat.
  ///
  /// Requested but optional, as each has its own switch there: one left off
  /// only costs its own figure. See [writableNutrients].
  static const _iosNutrientTypes = {
    ExportedNutrient.monounsaturatedFat:
        HealthDataType.DIETARY_FAT_MONOUNSATURATED,
    ExportedNutrient.polyunsaturatedFat:
        HealthDataType.DIETARY_FAT_POLYUNSATURATED,
    ExportedNutrient.cholesterol: HealthDataType.DIETARY_CHOLESTEROL,
    ExportedNutrient.potassium: HealthDataType.DIETARY_POTASSIUM,
    ExportedNutrient.magnesium: HealthDataType.DIETARY_MAGNESIUM,
    ExportedNutrient.calcium: HealthDataType.DIETARY_CALCIUM,
    ExportedNutrient.iron: HealthDataType.DIETARY_IRON,
    ExportedNutrient.zinc: HealthDataType.DIETARY_ZINC,
    ExportedNutrient.phosphorus: HealthDataType.DIETARY_PHOSPHORUS,
    ExportedNutrient.vitaminA: HealthDataType.DIETARY_VITAMIN_A,
    ExportedNutrient.vitaminC: HealthDataType.DIETARY_VITAMIN_C,
    ExportedNutrient.vitaminD: HealthDataType.DIETARY_VITAMIN_D,
    ExportedNutrient.vitaminB6: HealthDataType.DIETARY_VITAMIN_B6,
    ExportedNutrient.vitaminB12: HealthDataType.DIETARY_VITAMIN_B12,
    ExportedNutrient.niacin: HealthDataType.DIETARY_NIACIN,
  };

  /// What an export cannot do without.
  List<HealthDataType> get _exportTypes => [
    if (_platform == HealthTargetPlatform.ios)
      ..._mealNutrientTypes
    else
      HealthDataType.NUTRITION,
    HealthDataType.WATER,
    HealthDataType.WEIGHT,
  ];

  /// What an export is asked for but does without. Empty on Android, where
  /// the one nutrition permission covers every nutrient.
  Iterable<HealthDataType> get _optionalExportTypes =>
      _platform == HealthTargetPlatform.ios
      ? _iosNutrientTypes.values
      : const [];

  /// What an export may have left in the store.
  ///
  /// A HealthKit meal is a correlation over one sample per nutrient, and
  /// deleting the correlation is not documented to delete those samples.
  Set<HealthDataType> get _exportedTypes => {
    HealthDataType.NUTRITION,
    ..._exportTypes,
    ..._optionalExportTypes,
  };

  static List<HealthDataAccess> _writesTo(List<HealthDataType> types) =>
      List.filled(types.length, HealthDataAccess.WRITE);

  static final _log = Logger('HealthPackageService');
  final Health _health;
  final HealthConnectWorkoutReader _workoutReader;
  final HealthTargetPlatform _platform;

  HealthPackageService(
    this._health, {
    HealthConnectWorkoutReader? workoutReader,
    HealthTargetPlatform? platform,
  }) : _workoutReader = workoutReader ?? HealthConnectWorkoutReader(),
       _platform = platform ?? HealthTargetPlatform.current;

  /// Builds a configured service. [Health.configure] resolves the device id
  /// and has to run before any query, so it happens here rather than lazily
  /// on the first import.
  static Future<HealthPackageService> create() async {
    final health = Health();
    await health.configure();
    return HealthPackageService(health);
  }

  @override
  Future<bool> isAvailable() async {
    if (_platform == HealthTargetPlatform.unsupported) return false;
    return await _health.isHealthConnectAvailable();
  }

  @override
  Future<bool> requestPermissions() async {
    final granted = await _health.requestAuthorization(
      _readTypes,
      permissions: List.filled(_readTypes.length, HealthDataAccess.READ),
    );
    if (!granted) return false;
    // Android answers the request with "was anything at all granted", so a
    // user who ticked calories and left exercise unticked would switch the
    // feature on with nothing importable behind it. Re-check the types a
    // workout read actually needs; on iOS body fat only costs the suggestion,
    // so a refusal there is not a failure. hasPermissions answers null where
    // the platform will not say (iOS never reports read grants) — same rule
    // as [readWorkouts], only a definite refusal counts.
    return await _hasWorkoutReadPermissions() != false;
  }

  /// Whether the grants a workout read needs are held; null where the
  /// platform will not say (iOS never reports read grants).
  ///
  /// On Android this goes through [HealthConnectWorkoutReader] rather than
  /// the plugin, whose own answer comes from an unguarded coroutine that
  /// takes the process down when Health Connect refuses the call — see
  /// [HealthConnectWorkoutReader.hasWorkoutReadPermissions].
  Future<bool?> _hasWorkoutReadPermissions() async {
    if (_platform == HealthTargetPlatform.android) {
      return await _workoutReader.hasWorkoutReadPermissions();
    }
    return await _health.hasPermissions(
      _workoutReadTypes,
      permissions: List.filled(_workoutReadTypes.length, HealthDataAccess.READ),
    );
  }

  @override
  Future<bool> isActiveCaloriesGrantMissing() async =>
      _platform == HealthTargetPlatform.android &&
      !await _workoutReader.hasActiveCaloriesPermission();

  @override
  Future<List<ExternalWorkout>> readWorkouts({
    required DateTime from,
    required DateTime to,
  }) async {
    // Check first, so that a partially-revoked grant is reported as one. An
    // empty list in its place would be filed as "nothing new" upstream and
    // advance the watermark.
    // hasPermissions answers null where the platform will not say (iOS never
    // reports read grants); only a definite refusal aborts.
    final hasPermissions = await _hasWorkoutReadPermissions();
    if (hasPermissions == false) {
      throw HealthAccessDeniedError(
        'Missing health read permissions for a workout import; '
        'needed: $_workoutReadTypes',
      );
    }
    if (_platform == HealthTargetPlatform.android) {
      return await _readAndroidWorkouts(from: from, to: to);
    }
    final points = await _health.getHealthDataFromTypes(
      types: const [_workoutType],
      startTime: from,
      endTime: to,
    );
    final workouts = <ExternalWorkout>[];
    for (final point in points) {
      final value = point.value;
      if (value is! WorkoutHealthValue) {
        // The platform answered a WORKOUT query with something that isn't a
        // workout — worth knowing about, not worth failing the import over.
        _log.warning(
          'Skipping health point ${point.uuid}: expected a workout value, '
          'got ${value.runtimeType}',
        );
        continue;
      }
      workouts.add(
        ExternalWorkout(
          id: point.uuid,
          start: point.dateFrom,
          end: point.dateTo,
          activityTypeName: value.workoutActivityType.name,
          // A HealthKit workout carries its own total.
          energyBurnedKcal: _energyInKcal(
            value.totalEnergyBurned,
            value.totalEnergyBurnedUnit,
          ),
          sourceAppName: point.sourceName,
        ),
      );
    }
    return workouts;
  }

  /// Workouts from Health Connect, read outside the plugin.
  ///
  /// A session record carries no energy, so the active and total calorie
  /// records around all the sessions are read once and attributed per workout
  /// by [androidWorkoutEnergyKcal]. Every read throws when Health Connect
  /// refuses it; a refused calorie read must not turn into workouts without energy,
  /// which the import would skip and then never read again (#1459).
  Future<List<ExternalWorkout>> _readAndroidWorkouts({
    required DateTime from,
    required DateTime to,
  }) async {
    final sessions = await _workoutReader.readExerciseSessions(
      from: from,
      to: to,
    );
    if (sessions.isEmpty) return const <ExternalWorkout>[];
    var earliestStart = sessions.first.start;
    var latestEnd = sessions.first.end;
    for (final session in sessions) {
      if (session.start.isBefore(earliestStart)) earliestStart = session.start;
      if (session.end.isAfter(latestEnd)) latestEnd = session.end;
    }
    final calorieFrom = earliestStart.subtract(_calorieReadMargin);
    final calorieTo = latestEnd.add(_calorieReadMargin);
    final totalRecords = await _workoutReader.readTotalCaloriesBurned(
      from: calorieFrom,
      to: calorieTo,
    );
    final activeRecords = await _workoutReader.readActiveCaloriesBurned(
      from: calorieFrom,
      to: calorieTo,
    );
    return [
      for (final session in sessions)
        ExternalWorkout(
          id: session.id,
          start: session.start,
          end: session.end,
          activityTypeName: session.activityTypeName,
          energyBurnedKcal: androidWorkoutEnergyKcal(
            start: session.start,
            end: session.end,
            sourceName: session.sourceAppName ?? '',
            totalRecords: totalRecords,
            activeRecords: activeRecords,
          ),
          sourceAppName: session.sourceAppName,
        ),
    ];
  }

  /// Energy attributable to one Android workout session.
  ///
  /// A Health Connect session record carries no calories of its own; apps
  /// write separate active and total calorie records. The app is chosen
  /// first: the session's own writer when its records are about this session
  /// ([_isAboutSession]), otherwise the app with the largest figure. Its
  /// active energy is used when that is plausible next to its total
  /// ([_isPlausibleActive]), or when it has no total. Active energy that covers
  /// half the session or less, and has no total beside it, is the last resort:
  /// a neighbouring record reaching a minute into the session would otherwise
  /// stand in for the whole workout.
  ///
  /// The plugin fills a
  /// workout's total by summing every such record overlapping the session
  /// window regardless of who wrote it. Alongside an all-day calorie stream
  /// (Fitbit and Google Fit write basal+activity in 15-minute buckets —
  /// energy the calorie goal already models) that inflates a real workout by
  /// whatever the background stream put into the same window. Only the
  /// records the session's own writer produced are the workout's energy, so
  /// the sum is per-source: [sourceName]'s own records when it wrote any for
  /// this session ([_isAboutSession]), otherwise the largest single-source sum
  /// in the window (some setups track sessions in one app and calories in
  /// another) — never the cross-source total. Without that condition the
  /// writer's previous activity, running a minute into this one, would stand
  /// in for the whole workout.
  ///
  /// Each record counts for the share of it that overlaps `[start, end)`,
  /// spread evenly over the record's own interval: a 15-minute record that
  /// began five minutes before the session counts two thirds. Counting only
  /// records that START inside the session (as this did before #948) gave a
  /// short session that began partway through a bucket nothing, and a workout
  /// with no energy is never imported. Records far longer than the session
  /// are left out ([_describesSession]), and records of one source that
  /// overlap each other count the shared time once ([_sessionEnergy]).
  @visibleForTesting
  static double? androidWorkoutEnergyKcal({
    required DateTime start,
    required DateTime end,
    required String sourceName,
    required List<CalorieRecord> totalRecords,
    List<CalorieRecord> activeRecords = const [],
  }) {
    final active = _energyBySource(activeRecords, start: start, end: end);
    final total = _energyBySource(totalRecords, start: start, end: end);
    final session = end.difference(start);

    /// What [source] says the session burned, null when it only has active
    /// energy of a neighbour.
    _SourceEnergy? energyOf(String source) {
      final ofActive = active[source];
      final ofTotal = total[source];
      if (ofActive == null) return ofTotal;
      if (ofTotal == null) {
        return _isAboutSession(ofActive, session) ? ofActive : null;
      }
      return _isPlausibleActive(ofActive, ofTotal) ? ofActive : ofTotal;
    }

    final own = energyOf(sourceName);
    final ownTotal = total[sourceName];
    if (own != null &&
        (_isAboutSession(own, session) ||
            ownTotal != null && _isAboutSession(ownTotal, session))) {
      return own.kcal;
    }

    double? kcal;
    var largestFigure = 0.0;
    for (final source in {...active.keys, ...total.keys}) {
      final energy = energyOf(source);
      if (energy == null) continue;
      final figure = max(total[source]?.kcal ?? 0, energy.kcal);
      if (figure > largestFigure) {
        kcal = energy.kcal;
        largestFigure = figure;
      }
    }
    if (kcal != null) return kcal;

    // Active energy that covers little of the session, with no total at all.
    final little =
        active[sourceName]?.kcal ??
        active.values.fold<double>(0, (kcal, energy) => max(kcal, energy.kcal));
    return little > 0 ? little : null;
  }

  /// Whether [active] can be what one app's [total] holds beyond resting
  /// energy: it covers about the same time, and what it leaves of the total
  /// is no more than a body burns at rest. Six active kilocalories next to a
  /// total of 450 are a step count, not the workout. More active than total
  /// energy means that the total missed the workout.
  static bool _isPlausibleActive(_SourceEnergy active, _SourceEnergy total) =>
      active.kcal >= total.kcal ||
      active.covered >= total.covered * 0.9 &&
          total.kcal - active.kcal <=
              _maxRestingKcalPerMinute * total.covered.inSeconds / 60;

  /// Each source's energy over one calorie type.
  static Map<String, _SourceEnergy> _energyBySource(
    List<CalorieRecord> records, {
    required DateTime start,
    required DateTime end,
  }) {
    final recordsBySource = <String, List<CalorieRecord>>{};
    for (final record in records) {
      if (record.kcal <= 0) continue;
      if (!_describesSession(record, start: start, end: end)) continue;
      recordsBySource.putIfAbsent(record.sourceName, () => []).add(record);
    }
    return recordsBySource.map(
      (source, records) =>
          MapEntry(source, _sessionEnergy(records, start: start, end: end)),
    );
  }

  /// Whether [energy] is about a session of length [session] rather than
  /// about a neighbour that reaches into it: it covers more than half, or
  /// came as a record without a duration, which covers no time.
  static bool _isAboutSession(_SourceEnergy energy, Duration session) =>
      energy.covered > session ~/ 2 || energy.hasPoint;

  /// Whether [record] touches the session `[start, end)` and is short enough
  /// to say something about it.
  ///
  /// A daily total, or today's total so far, says how much the whole day
  /// burned. The session's slice of it is mostly resting energy, which the
  /// calorie goal already counts, and is the same for a run and for
  /// stretching; next to a real workout record it would only distort that
  /// one. So a record longer than [_bucketLength] is ignored when it is more
  /// than twice as long as the session, or more than [_maxRecordSlack] longer
  /// than it. The second limit is what keeps a day out of a 21-hour workout,
  /// and the total so far out of one that ended at 08:00. A total that passes
  /// both has at most an hour in it that was not the workout.
  static bool _describesSession(
    CalorieRecord record, {
    required DateTime start,
    required DateTime end,
  }) {
    final length = record.end.difference(record.start);
    if (length <= Duration.zero) {
      return !record.start.isBefore(start) && record.start.isBefore(end);
    }
    if (_overlap(record, start: start, end: end) <= Duration.zero) return false;
    if (length <= _bucketLength) return true;
    final session = end.difference(start);
    final slack = session < _maxRecordSlack ? session : _maxRecordSlack;
    return length <= session + slack;
  }

  /// One source's energy inside `[start, end)`, and how much of that time its
  /// records cover.
  ///
  /// A person burns the energy of a given minute once, so where [records]
  /// overlap each other only one of them counts for it. A writer may keep
  /// hourly or 15-minute records next to the workout's own, so the choice
  /// goes by what a record is about, not by how much of the session it covers:
  ///
  ///  1. Records that lie inside the session ([_maxRecordOverhang] aside) are
  ///     about nothing else. They may describe it more than once, as a whole,
  ///     in parts, or as a background stream that knows nothing of the
  ///     workout. The description that adds up to the most is the one that
  ///     holds the workout ([_largestDescription]).
  ///  2. The time it leaves open is filled from the other records inside.
  ///  3. What is still open is filled from records that stick out, the one
  ///     whose bounds match the session best first. Such a record is also
  ///     about the time around the session, so it never displaces one that is
  ///     not.
  ///
  /// A zero-length record has no interval to compare and counts in full.
  static _SourceEnergy _sessionEnergy(
    List<CalorieRecord> records, {
    required DateTime start,
    required DateTime end,
  }) {
    var kcal = 0.0;
    var covered = Duration.zero;
    var hasPoint = false;
    final inside = <_RecordShare>[];
    final stickingOut = <_RecordShare>[];
    final tenth = end.difference(start) ~/ 10;
    final overhang = tenth > _maxRecordOverhang ? tenth : _maxRecordOverhang;
    for (final record in records) {
      if (!record.end.isAfter(record.start)) {
        kcal += record.kcal;
        hasPoint = true;
        continue;
      }
      final share = _RecordShare(record, start: start, end: end);
      (share.overhang > overhang ? stickingOut : inside).add(share);
    }
    final description = _largestDescription(inside);
    final ranked = [
      ...description,
      ...inside.where((share) => !description.contains(share)).toList()
        ..sort((a, b) => b.kcalPerMicrosecond.compareTo(a.kcalPerMicrosecond)),
      ...stickingOut..sort((a, b) {
        final byMatch = b
            .matchWith(start, end)
            .compareTo(a.matchWith(start, end));
        return byMatch != 0
            ? byMatch
            : b.kcalPerMicrosecond.compareTo(a.kcalPerMicrosecond);
      }),
    ];
    final cuts = {
      for (final share in ranked) ...[share.from, share.to],
    }.toList()..sort();
    for (var i = 0; i + 1 < cuts.length; i++) {
      for (final share in ranked) {
        if (share.from.isAfter(cuts[i]) || !share.to.isAfter(cuts[i])) continue;
        final time = cuts[i + 1].difference(cuts[i]);
        covered += time;
        kcal += share.kcalPerMicrosecond * time.inMicroseconds;
        break;
      }
    }
    return (kcal: kcal, covered: covered, hasPoint: hasPoint);
  }

  /// The records out of [shares] that add up to the most energy without any
  /// two of them overlapping by more than [_maxPartOverlap] (weighted
  /// interval scheduling).
  ///
  /// Picking whole records rather than the higher figure minute by minute
  /// keeps the peaks of one description from being added to the average of
  /// another.
  static Set<_RecordShare> _largestDescription(List<_RecordShare> shares) {
    final byEnd = [...shares]..sort((a, b) => a.to.compareTo(b.to));
    // most[n] is the most the first n records can add up to; before[n] is how
    // many of them end by the time the n-th record begins.
    final most = List.filled(byEnd.length + 1, 0.0);
    final before = List.filled(byEnd.length + 1, 0);
    for (var n = 1; n <= byEnd.length; n++) {
      final share = byEnd[n - 1];
      final tenth = share.to.difference(share.from) ~/ 10;
      final earliest = share.from.add(
        tenth < _maxPartOverlap ? tenth : _maxPartOverlap,
      );
      var fits = n - 1;
      while (fits > 0 && byEnd[fits - 1].to.isAfter(earliest)) {
        fits--;
      }
      before[n] = fits;
      most[n] = max(most[n - 1], most[fits] + share.kcal);
    }
    final picked = <_RecordShare>{};
    for (var n = byEnd.length; n > 0;) {
      if (most[n] == most[n - 1]) {
        n--;
        continue;
      }
      picked.add(byEnd[n - 1]);
      n = before[n];
    }
    return picked;
  }

  /// How much of [record] lies inside `[start, end)`; negative when they are
  /// apart.
  static Duration _overlap(
    CalorieRecord record, {
    required DateTime start,
    required DateTime end,
  }) {
    final from = record.start.isAfter(start) ? record.start : start;
    final to = record.end.isBefore(end) ? record.end : end;
    return to.difference(from);
  }

  @override
  Future<double?> readLatestBodyFatPercent() async {
    // Android holds no body-fat permission — Play refused it as excessive for
    // what this app does. Null is the same answer the calculator already got
    // for the many users whose health store has no body fat on record, and it
    // falls back to the BMI-derived percentile.
    if (_platform == HealthTargetPlatform.android) return null;
    final now = DateTime.now();
    final points = await _health.getHealthDataFromTypes(
      types: const [HealthDataType.BODY_FAT_PERCENTAGE],
      startTime: now.subtract(_bodyFatLookback),
      endTime: now,
    );
    HealthDataPoint? latest;
    for (final point in points) {
      if (latest == null || point.dateTo.isAfter(latest.dateTo)) {
        latest = point;
      }
    }
    final value = latest?.value;
    if (value is! NumericHealthValue) return null;
    return _bodyFatAsPercent(value.numericValue.toDouble());
  }

  @override
  Future<bool> requestExportPermissions() async {
    final types = [..._exportTypes, ..._optionalExportTypes];
    final granted = await _health.requestAuthorization(
      types,
      permissions: _writesTo(types),
    );
    if (!granted) return false;
    // Health Connect answers "was anything granted", so one type alone reads
    // as success, and every day would then fail on the types left out.
    return await hasExportPermissions();
  }

  @override
  Future<bool> hasExportPermissions() async {
    // Through the app's own channel on Android: the plugin's check takes the
    // process down when Health Connect refuses the call (see
    // HealthConnectWorkoutReader.hasWorkoutReadPermissions).
    if (_platform == HealthTargetPlatform.android) {
      return await _answer(_workoutReader.hasExportWritePermissions());
    }
    return await _mayWrite(_exportTypes);
  }

  /// Whether all of [types] may be written on iOS, which reports write
  /// grants, unlike read grants.
  Future<bool> _mayWrite(List<HealthDataType> types) async =>
      await _answer(
        _health.hasPermissions(types, permissions: _writesTo(types)),
      ) !=
      false;

  @override
  Future<Set<ExportedNutrient>> writableNutrients() async {
    if (_platform == HealthTargetPlatform.android) {
      return ExportedNutrient.values.toSet();
    }
    // All of them in one question, which is most often enough.
    if (await _mayWrite([..._iosNutrientTypes.values])) {
      return _iosNutrientTypes.keys.toSet();
    }
    return {
      for (final MapEntry(key: nutrient, value: type)
          in _iosNutrientTypes.entries)
        if (await _mayWrite([type])) nutrient,
    };
  }

  @override
  Future<void> replaceExportedDay({
    required DateTime from,
    required DateTime to,
    required List<ExportedMeal> meals,
    required List<ExportedWater> water,
    required List<ExportedWeight> weights,
  }) async {
    for (final type in _exportedTypes) {
      final deleted = await _answer(
        _health.delete(type: type, startTime: from, endTime: to),
      );
      // HealthKit does not let go of a nutrient it does not allow. Nothing is
      // written to it either, so the rest of the day can still go ahead.
      if (!deleted &&
          _optionalExportTypes.contains(type) &&
          !await _mayWrite([type])) {
        _log.info('Leaving $type as it is: not allowed');
        continue;
      }
      _check(deleted, 'delete $type');
    }
    // Health Connect refuses an interval that ends when it starts; HealthKit
    // takes a point sample as it is.
    final span = _platform == HealthTargetPlatform.android
        ? const Duration(seconds: 1)
        : Duration.zero;
    for (final meal in meals) {
      // A HealthKit meal is made of its nutrient samples, so one with none
      // has nothing to hold it.
      if (_platform == HealthTargetPlatform.ios && !meal.hasNutrients) continue;
      _check(
        await _answer(
          _health.writeMeal(
            mealType: MealType.values.byName(meal.slot.name.toUpperCase()),
            startTime: meal.time,
            endTime: meal.time.add(span),
            name: meal.name,
            caloriesConsumed: meal.energyKcal,
            carbohydrates: meal.carbsGram,
            protein: meal.proteinGram,
            fatTotal: meal.fatGram,
            fiber: meal.fiberGram,
            sugar: meal.sugarGram,
            fatSaturated: meal.saturatedFatGram,
            sodium: meal.sodiumGram,
            fatMonounsaturated:
                meal.nutrients[ExportedNutrient.monounsaturatedFat],
            fatPolyunsaturated:
                meal.nutrients[ExportedNutrient.polyunsaturatedFat],
            // Health Connect's one field for trans fat, whatever its name here.
            fatTransMonoenoic: meal.nutrients[ExportedNutrient.transFat],
            cholesterol: meal.nutrients[ExportedNutrient.cholesterol],
            potassium: meal.nutrients[ExportedNutrient.potassium],
            magnesium: meal.nutrients[ExportedNutrient.magnesium],
            calcium: meal.nutrients[ExportedNutrient.calcium],
            iron: meal.nutrients[ExportedNutrient.iron],
            zinc: meal.nutrients[ExportedNutrient.zinc],
            phosphorus: meal.nutrients[ExportedNutrient.phosphorus],
            vitaminA: meal.nutrients[ExportedNutrient.vitaminA],
            vitaminC: meal.nutrients[ExportedNutrient.vitaminC],
            vitaminD: meal.nutrients[ExportedNutrient.vitaminD],
            b6Pyridoxine: meal.nutrients[ExportedNutrient.vitaminB6],
            b12Cobalamin: meal.nutrients[ExportedNutrient.vitaminB12],
            b3Niacin: meal.nutrients[ExportedNutrient.niacin],
            recordingMethod: RecordingMethod.manual,
          ),
          writes: true,
        ),
        'write a meal',
      );
    }
    for (final entry in water) {
      // Litres on both platforms: Health Connect ignores the unit and takes
      // litres, HealthKit honours it.
      _check(
        await _answer(
          _health.writeHealthData(
            value: entry.millilitres / 1000,
            unit: HealthDataUnit.LITER,
            type: HealthDataType.WATER,
            startTime: entry.time,
            endTime: entry.time.add(span),
            recordingMethod: RecordingMethod.manual,
          ),
          writes: true,
        ),
        'write water',
      );
    }
    for (final entry in weights) {
      _check(
        await _answer(
          _health.writeHealthData(
            value: entry.kilograms,
            unit: HealthDataUnit.KILOGRAM,
            type: HealthDataType.WEIGHT,
            startTime: entry.time,
            recordingMethod: RecordingMethod.manual,
          ),
          writes: true,
        ),
        'write a weight',
      );
    }
  }

  @override
  Future<void> clearExported({
    required DateTime from,
    required DateTime to,
  }) async {
    final refused = <HealthDataType>[];
    for (final type in _exportedTypes) {
      try {
        final deleted = await _answer(
          _health.delete(type: type, startTime: from, endTime: to),
        );
        if (!deleted) refused.add(type);
      } on HealthStoreSilentException {
        // The next type would only wait as long.
        rethrow;
      } catch (error, stackTrace) {
        _log.warning('Could not delete $type', error, stackTrace);
        refused.add(type);
      }
    }
    _check(refused.isEmpty, 'delete $refused');
  }

  /// How long one call to the store may go unanswered. An export holds up
  /// every later one, so a call that never ends would stop them all until
  /// the app is restarted.
  @visibleForTesting
  static Duration patience = const Duration(minutes: 2);

  /// What [call] answers, or a [HealthStoreSilentException] if nothing.
  static Future<T> _answer<T>(Future<T> call, {bool writes = false}) =>
      answerWithin(
        patience,
        call,
        onSilence: () => throw HealthStoreSilentException(
          call.then((_) {}, onError: (_) {}),
          mayWrite: writes,
        ),
      );

  static void _check(bool success, String step) {
    if (!success) throw StateError('The health store refused to $step');
  }

  /// Both platform bridges report workout energy in kilocalories, but the
  /// unit travels with the value, so honour it rather than assuming. An
  /// energy unit we can't convert is dropped: a workout with no usable
  /// figure is skipped upstream, which is safer than importing a number that
  /// is off by a factor of four thousand.
  static double? _energyInKcal(num? energy, HealthDataUnit? unit) {
    if (energy == null) return null;
    switch (unit) {
      case null:
      case HealthDataUnit.KILOCALORIE:
      case HealthDataUnit.LARGE_CALORIE:
        return energy.toDouble();
      case HealthDataUnit.SMALL_CALORIE:
        return energy / 1000;
      case HealthDataUnit.JOULE:
        return energy / 4184;
      default:
        _log.warning('Dropping workout energy in unsupported unit $unit');
        return null;
    }
  }

  /// Health Connect stores body fat as a 0..100 percentage while HealthKit's
  /// percent unit is a 0..1 fraction, and the plugin passes each through
  /// as-is. No living adult is under 1% body fat, so a value at or below 1 is
  /// unambiguously the fractional spelling.
  double _bodyFatAsPercent(double raw) => raw <= 1 ? raw * 100 : raw;
}
