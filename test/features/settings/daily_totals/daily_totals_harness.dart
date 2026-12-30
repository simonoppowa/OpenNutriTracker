import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_sender.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';

import '../../../helpers/fake_hive_db_provider.dart';

/// The platform keystore, in memory. [broken] makes every call fail.
class MemoryKeystore implements FlutterSecureStorage {
  final store = <String, String>{};
  bool broken = false;

  void _check() {
    if (broken) throw Exception('keystore');
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _check();
    return store[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _check();
    store[key] = value!;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _check();
    store.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A server on this machine that records what reaches it.
class FakeReceiver {
  final HttpServer _server;
  final requests = <({HttpHeaders headers, String method, String path})>[];
  final bodies = <Map<String, dynamic>>[];

  /// What it answers. A redirect needs [location] too.
  int status = 204;
  String? location;

  /// Holds every answer back until completed.
  Completer<void>? gate;

  FakeReceiver._(this._server) {
    _server.listen((request) async {
      final body = await utf8.decodeStream(request);
      requests.add((
        headers: request.headers,
        method: request.method,
        path: request.uri.path,
      ));
      if (body.isNotEmpty) {
        bodies.add(jsonDecode(body) as Map<String, dynamic>);
      }
      final answer = status;
      await gate?.future;
      request.response.statusCode = answer;
      if (location case final to?) {
        request.response.headers.set('location', to);
      }
      try {
        await request.response.close();
      } on Exception {
        // The app hung up first.
      }
    });
  }

  static Future<FakeReceiver> start([SecurityContext? tls]) async {
    final loopback = InternetAddress.loopbackIPv4;
    return FakeReceiver._(
      tls == null
          ? await HttpServer.bind(loopback, 0)
          : await HttpServer.bindSecure(loopback, 0, tls),
    );
  }

  int get port => _server.port;

  Uri get url => Uri.parse('http://127.0.0.1:$port/totals');

  /// The `date` of each delivery, in order.
  List<String> get dates => [for (final body in bodies) body['date'] as String];

  Future<void> stop() => _server.close(force: true);
}

ProfileEntity testProfile(String id) =>
    ProfileEntity(id: id, name: id, createdAt: DateTime(2026), boxSuffix: id);

/// Real boxes in memory: a config, days, water and activities per profile.
class TotalsTestDb extends FakeHiveDBProvider {
  final configs = <String, Box<ConfigDBO>>{};
  final days = <String, Box<TrackedDayDBO>>{};
  final water = <String, Box<WaterIntakeDBO>>{};
  final activities = <String, Box<UserActivityDBO>>{};
  final users = <String, Box<UserDBO>>{};

  /// The food boxes stay empty: the repairs of a profile switch read them.
  TotalsTestDb._({
    required super.appConfigBox,
    required super.profileBox,
    required super.intakeBox,
    required super.favouriteMealBox,
    required super.recipeBox,
    required super.customMealBox,
    required super.cachedOffMealBox,
  }) : super(activeProfileId: 'a');

  static Future<TotalsTestDb> open(List<String> profiles) async {
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>(name, bytes: Uint8List(0));
    final db = TotalsTestDb._(
      appConfigBox: await box<ConfigDBO>('app'),
      profileBox: await box<ProfileDBO>('profiles'),
      intakeBox: await box<IntakeDBO>('intakes'),
      favouriteMealBox: await box<FavouriteMealDBO>('favourites'),
      recipeBox: await box<RecipeDBO>('recipes'),
      customMealBox: await box<MealDBO>('meals'),
      cachedOffMealBox: await box<MealDBO>('cached'),
    );
    for (final id in profiles) {
      db.configs[id] = await box<ConfigDBO>('config_$id');
      db.days[id] = await box<TrackedDayDBO>('days_$id');
      db.water[id] = await box<WaterIntakeDBO>('water_$id');
      db.activities[id] = await box<UserActivityDBO>('activities_$id');
      db.users[id] = await box<UserDBO>('users_$id');
      await db.profileBox.put(
        id,
        ProfileDBO.fromProfileEntity(testProfile(id)),
      );
      db.activeProfileId = id;
      await ConfigDataSource(db).initializeConfig();
    }
    db.activeProfileId = profiles.first;
    return db;
  }

  @override
  Box<ConfigDBO> get configBox => configs[activeProfileId]!;
  @override
  Box<TrackedDayDBO> get trackedDayBox => days[activeProfileId]!;
  @override
  Box<WaterIntakeDBO> get waterIntakeBox => water[activeProfileId]!;
  @override
  Box<UserActivityDBO> get userActivityBox => activities[activeProfileId]!;
  @override
  Box<UserDBO> get userBox => users[activeProfileId]!;

  @override
  Future<void> switchProfile(String profileId, String boxSuffix) async {
    activeProfileId = profileId;
    notifyListeners();
  }

  @override
  Future<void> deleteProfileBoxes(String boxSuffix) async {}

  Future<void> logDay(String day, double kcal) =>
      trackedDayBox.put(day, totalsRow(day, kcal: kcal));

  Future<void> logWater(DateTime at, int ml) => waterIntakeBox.put(
    '$at',
    WaterIntakeDBO(id: '$at', dateTime: at, amountMl: ml),
  );
}

TrackedDayDBO totalsRow(
  String day, {
  double kcal = 0,
  double kcalGoal = 2000,
}) => TrackedDayDBO(
  day: DateTime.parse(day),
  calorieGoal: kcalGoal,
  caloriesTracked: kcal,
  carbsGoal: 300,
  carbsTracked: 100,
  fatGoal: 55.56,
  fatTracked: 20.04,
  proteinGoal: 75,
  proteinTracked: 30,
);

class TotalsHarness {
  final TotalsTestDb db;
  final keystore = MemoryKeystore();
  late final targets = DailyTotalsTargetStorage(keystore);
  late DailyTotalsService service = newService();

  TotalsHarness(this.db);

  /// A second one stands for the app after a restart.
  DailyTotalsService newService({
    Duration delay = const Duration(hours: 1),
    List<Duration> retryDelays = const [],
    Duration timeout = const Duration(seconds: 5),
    Future<TrackedDayGoals> Function()? currentGoals,
  }) => DailyTotalsService(
    db,
    ConfigDataSource(db),
    ProfileRepository(ProfileDataSource(db)),
    targets,
    DailyTotalsSender(timeout: timeout),
    currentGoals ??
        () async => (
          kcal: 1800.0,
          carbs: 270.0,
          fat: 50.0,
          protein: 67.5,
          weightGoal: null,
        ),
    delay: delay,
    retryDelays: retryDelays,
  );

  /// Waits until [done], for work the service starts by itself.
  Future<void> until(bool Function() done) async {
    final limit = DateTime.now().add(const Duration(seconds: 10));
    while (!done()) {
      if (DateTime.now().isAfter(limit)) {
        throw TimeoutException('the service did not get there');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// Turns the service on and waits for the first delivery's outcome.
  Future<void> turnOn(Uri url, {String? secret}) async {
    await service.turnOn(DailyTotalsTarget(url: url, secret: secret));
    await until(
      () =>
          !service.isSending &&
          (service.state.lastSuccess ?? service.state.lastError) != null,
    );
  }
}

/// The config stored for a
/// profile that is not active.
ConfigDBO? storedConfig(TotalsTestDb db, String profile) =>
    db.configs[profile]!.values.firstOrNull;
