import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/body_fat_log_data_source.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/body_fat_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/body_fat_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

BodyFatLogEntity _reading(DateTime day, double percent) =>
    BodyFatLogEntity(day: day, percent: percent);

/// The body fat log (#1287) on the app's real, encrypted box-set.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late PathProviderPlatform originalPathProvider;
  late HiveDBProvider db;
  late BodyFatLogRepository repository;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('body_fat_log_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    db = HiveDBProvider();
    await db.initHiveDB(Uint8List.fromList(List.filled(32, 7)));
    await db.openProfileBoxes('a', '');
    repository = BodyFatLogRepository(BodyFatLogDataSource(db));
  });

  tearDown(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    dir.deleteSync(recursive: true);
  });

  test('a day keeps one reading, the last one saved', () async {
    final day = DateTime(2026, 3, 12);
    await repository.addEntry(_reading(day, 22.5));
    await repository.addEntry(_reading(day, 22.1));
    await repository.addEntry(_reading(DateTime(2026, 3, 13, 23, 59), 22));

    final entries = await repository.getAllEntries();
    expect(entries, [_reading(day, 22.1), _reading(DateTime(2026, 3, 13), 22)]);
  });

  test('deleting takes that day only, and a missing day is no error', () async {
    await repository.addEntry(_reading(DateTime(2026, 3, 12), 22.5));
    await repository.addEntry(_reading(DateTime(2026, 3, 13), 22));

    await repository.deleteEntry(DateTime(2026, 3, 12));
    await repository.deleteEntry(DateTime(2026, 3, 20));

    expect(await repository.getAllEntries(), [
      _reading(DateTime(2026, 3, 13), 22),
    ]);
  });

  test('readings belong to their profile, survive a switch and go with '
      'the profile', () async {
    final day = DateTime(2026, 3, 12);
    await repository.addEntry(_reading(day, 22.5));

    await db.switchProfile('b', 'b');
    expect(await repository.getAllEntries(), isEmpty);
    await repository.addEntry(_reading(day, 31));

    await db.switchProfile('a', '');
    expect(await repository.getAllEntries(), [_reading(day, 22.5)]);

    await db.deleteProfileBoxes('b');
    await db.switchProfile('b', 'b');
    expect(await repository.getAllEntries(), isEmpty);
  });

  group('the target', () {
    late ConfigDataSource config;

    setUp(() async {
      config = ConfigDataSource(db);
      await config.initializeConfig();
    });

    double? target() =>
        ConfigEntity.fromConfigDBO(config.getConfigNow()).bodyFatTargetPercent;

    test('is none at first, and can be set, changed and removed', () async {
      expect(target(), isNull);
      await config.setConfigBodyFatTargetPercent(18.5);
      expect(target(), 18.5);
      await config.setConfigBodyFatTargetPercent(17);
      // Another setting saved later keeps it.
      await config.setConfigDailyWaterGoalMl(2000);
      expect(target(), 17);
      await config.setConfigBodyFatTargetPercent(null);
      expect(target(), isNull);
    });

    test('is still there after the boxes were closed', () async {
      await config.setConfigBodyFatTargetPercent(18.5);
      await db.switchProfile('b', 'b');
      await db.switchProfile('a', '');
      expect(target(), 18.5);
    });

    test('belongs to its profile and goes with it', () async {
      await config.setConfigBodyFatTargetPercent(18.5);

      // A profile without a config of its own must not read the other's.
      await db.switchProfile('b', 'b');
      expect(target(), isNull);
      await config.initializeConfig();
      expect(target(), isNull);
      await config.setConfigBodyFatTargetPercent(30);

      await db.switchProfile('a', '');
      expect(target(), 18.5);

      await db.deleteProfileBoxes('b');
      await db.switchProfile('b', 'b');
      expect(target(), isNull);
    });

    for (final damaged in [double.nan, double.infinity, -5.0, 0.185, 185.0]) {
      test('stored as $damaged reads as none', () async {
        await config.setConfigBodyFatTargetPercent(damaged);
        expect(target(), isNull);
      });
    }
  });

  group('a backup row', () {
    test('reads back what was written', () {
      final json = BodyFatLogDBO.fromEntity(
        _reading(DateTime(2026, 3, 12), 22.5),
      ).toJson();
      expect(json, {'day': '2026-03-12', 'percent': 22.5});
      final dbo = BodyFatLogDBO.fromJson(json);
      expect((dbo.day, dbo.percent), ('2026-03-12', 22.5));
      // A whole number is written without a decimal by other tools.
      expect(
        BodyFatLogDBO.fromJson({'day': '2026-03-12', 'percent': 22}).percent,
        22.0,
      );
    });

    for (final (reason, row) in <(String, Map<String, dynamic>)>[
      ('no day', {'percent': 22.5}),
      ('no percent', {'day': '2026-03-12'}),
      ('a day that does not exist', {'day': '2026-02-31', 'percent': 22.5}),
      ('a time', {'day': '2026-03-12T00:00:00.000', 'percent': 22.5}),
      ('text as day', {'day': 'yesterday', 'percent': 22.5}),
      ('text as percent', {'day': '2026-03-12', 'percent': '22.5'}),
      ('a fraction', {'day': '2026-03-12', 'percent': 0.225}),
      ('a missing decimal mark', {'day': '2026-03-12', 'percent': 225}),
      ('not a number', {'day': '2026-03-12', 'percent': double.nan}),
    ]) {
      test('with $reason is refused', () {
        expect(
          () => BodyFatLogDBO.fromJson(row),
          throwsA(anyOf(isA<FormatException>(), isA<TypeError>())),
        );
      });
    }
  });
}
