import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' show max;

import 'package:health/health.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_connect_workout_reader.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';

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
///    distance and steps for every session and fails entirely without them;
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
  /// separate TOTAL_CALORIES_BURNED records — so the calorie read is what
  /// gives an imported workout its kcal. HealthKit puts the total on the
  /// workout itself, so asking for this on iOS would add a permission row the
  /// feature never uses.
  static const _androidEnergyType = HealthDataType.TOTAL_CALORIES_BURNED;

  /// Body fat personalises the calorie-credit suggestion. iOS only; see the
  /// class doc.
  static const _iosBodyCompositionType = HealthDataType.BODY_FAT_PERCENTAGE;

  List<HealthDataType> get _readTypes => [
    _workoutType,
    if (_platform == HealthTargetPlatform.android) _androidEnergyType,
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

  /// The nutrients a meal write carries. HealthKit asks the user per type,
  /// so iOS requests exactly these rather than the plugin's whole nutrition
  /// umbrella; Health Connect has one nutrition permission.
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

  List<HealthDataType> get _exportTypes => [
    if (_platform == HealthTargetPlatform.ios)
      ..._mealNutrientTypes
    else
      HealthDataType.NUTRITION,
    HealthDataType.WATER,
  ];

  /// What an export may have left in the store.
  ///
  /// A HealthKit meal is a correlation over one sample per nutrient, and
  /// deleting the correlation is not documented to delete those samples.
  Set<HealthDataType> get _exportedTypes => {
    HealthDataType.NUTRITION,
    ..._exportTypes,
  };

  List<HealthDataAccess> get _exportWrites =>
      List.filled(_exportTypes.length, HealthDataAccess.WRITE);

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
  Future<List<ExternalWorkout>> readWorkouts({
    required DateTime from,
    required DateTime to,
  }) async {
    // The plugin swallows a SecurityException from a partially-revoked grant
    // and answers with an empty list, which upstream would file as "nothing
    // new" and advance the watermark. Check first and fail loudly instead.
    // hasPermissions answers null where the platform will not say (iOS never
    // reports read grants); only a definite refusal aborts.
    final hasPermissions = await _hasWorkoutReadPermissions();
    if (hasPermissions == false) {
      throw StateError(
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
  /// A session record carries no energy, so the calorie records for the whole
  /// window are read once and attributed per workout by
  /// [androidWorkoutEnergyKcal] — which is also why the plugin's own totals
  /// were never used here even when they were available.
  Future<List<ExternalWorkout>> _readAndroidWorkouts({
    required DateTime from,
    required DateTime to,
  }) async {
    final sessions = await _workoutReader.readExerciseSessions(
      from: from,
      to: to,
    );
    if (sessions.isEmpty) return const <ExternalWorkout>[];
    final calorieRecords = await _health.getHealthDataFromTypes(
      types: const [_androidEnergyType],
      startTime: from,
      endTime: to,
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
            calorieRecords: calorieRecords,
          ),
          sourceAppName: session.sourceAppName,
        ),
    ];
  }

  /// Energy attributable to one Android workout session.
  ///
  /// A Health Connect session record carries no calories of its own; apps
  /// write separate TOTAL_CALORIES_BURNED records, and the plugin fills a
  /// workout's total by summing every such record overlapping the session
  /// window regardless of who wrote it. Alongside an all-day calorie stream
  /// (Fitbit and Google Fit write basal+activity in 15-minute buckets —
  /// energy the calorie goal already models) that inflates a real workout by
  /// whatever the background stream put into the same window. Only the
  /// records the session's own writer produced are the workout's energy, so
  /// the sum is per-source: [sourceName]'s own records when it wrote any,
  /// otherwise the largest single-source sum in the window (some setups
  /// track sessions in one app and calories in another) — never the
  /// cross-source total.
  ///
  /// A record belongs to the window when it STARTS inside it ([start]
  /// inclusive, [end] exclusive) — the same startTime-based semantics Health
  /// Connect's own between() filter applies.
  @visibleForTesting
  static double? androidWorkoutEnergyKcal({
    required DateTime start,
    required DateTime end,
    required String sourceName,
    required List<HealthDataPoint> calorieRecords,
  }) {
    final kcalBySource = <String, double>{};
    for (final record in calorieRecords) {
      if (record.dateFrom.isBefore(start) || !record.dateFrom.isBefore(end)) {
        continue;
      }
      final value = record.value;
      if (value is! NumericHealthValue) continue;
      final kcal = _energyInKcal(value.numericValue, record.unit);
      if (kcal == null) continue;
      kcalBySource.update(
        record.sourceName,
        (sum) => sum + kcal,
        ifAbsent: () => kcal,
      );
    }
    final ownKcal = kcalBySource[sourceName] ?? 0;
    if (ownKcal > 0) return ownKcal;
    final largestKcal = kcalBySource.values.fold(0.0, max);
    return largestKcal > 0 ? largestKcal : null;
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
    final granted = await _health.requestAuthorization(
      _exportTypes,
      permissions: _exportWrites,
    );
    if (!granted) return false;
    // Health Connect answers "was anything granted", so nutrition alone or
    // hydration alone reads as success, and every day would then fail on the
    // type left out.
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
    // iOS reports write grants, unlike read grants.
    return await _answer(
          _health.hasPermissions(_exportTypes, permissions: _exportWrites),
        ) !=
        false;
  }

  @override
  Future<void> replaceExportedDay({
    required DateTime from,
    required DateTime to,
    required List<ExportedMeal> meals,
    required List<ExportedWater> water,
  }) async {
    for (final type in _exportedTypes) {
      _check(
        await _answer(_health.delete(type: type, startTime: from, endTime: to)),
        'delete $type',
      );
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
            recordingMethod: RecordingMethod.manual,
          ),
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
        ),
        'write water',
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

  /// [patience] is waited in this many turns, each started when the one
  /// before it ends. An app suspended during a call wakes to an overdue
  /// timer and to the answer at once; the turns left give the answer time
  /// to come in.
  static const _turns = 6;

  /// What [call] answers, or a [HealthStoreSilentException] if nothing.
  static Future<T> _answer<T>(Future<T> call) {
    final answer = Completer<T>();
    var turns = 0;
    late Timer timer;
    void wait() => timer = Timer(patience ~/ _turns, () {
      if (++turns < _turns) return wait();
      answer.completeError(
        HealthStoreSilentException(call.then((_) {}, onError: (_) {})),
      );
    });
    wait();
    call.then(
      (value) {
        timer.cancel();
        if (!answer.isCompleted) answer.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        timer.cancel();
        if (!answer.isCompleted) answer.completeError(error, stackTrace);
      },
    );
    return answer.future;
  }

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
