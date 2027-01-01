import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/waist_log_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hip_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/hip_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/data/repository/hip_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';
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

WaistLogEntity _measured(DateTime day, double waistCm) =>
    WaistLogEntity(day: day, waistCm: waistCm);

/// The waist and hip logs (#1629) on the app's real, encrypted box-set.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late PathProviderPlatform originalPathProvider;
  late HiveDBProvider db;
  late WaistLogRepository repository;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('waist_log_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    db = HiveDBProvider();
    await db.initHiveDB(Uint8List.fromList(List.filled(32, 7)));
    await db.openProfileBoxes('a', '');
    repository = WaistLogRepository(WaistLogDataSource(db));
  });

  tearDown(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    dir.deleteSync(recursive: true);
  });

  test('a day keeps one measurement, the last one saved', () async {
    final day = DateTime(2026, 3, 12);
    await repository.addEntry(_measured(day, 82.5));
    await repository.addEntry(_measured(day, 82.1));
    await repository.addEntry(_measured(DateTime(2026, 3, 13, 23, 59), 82));

    final entries = await repository.getAllEntries();
    expect(entries, [
      _measured(day, 82.1),
      _measured(DateTime(2026, 3, 13), 82),
    ]);
  });

  test('deleting takes that day only, and a missing day is no error', () async {
    await repository.addEntry(_measured(DateTime(2026, 3, 12), 82.5));
    await repository.addEntry(_measured(DateTime(2026, 3, 13), 82));

    await repository.deleteEntry(DateTime(2026, 3, 12));
    await repository.deleteEntry(DateTime(2026, 3, 20));

    expect(await repository.getAllEntries(), [
      _measured(DateTime(2026, 3, 13), 82),
    ]);
  });

  test('measurements belong to their profile, survive a switch and go with '
      'the profile', () async {
    final day = DateTime(2026, 3, 12);
    await repository.addEntry(_measured(day, 82.5));

    await db.switchProfile('b', 'b');
    expect(await repository.getAllEntries(), isEmpty);
    await repository.addEntry(_measured(day, 91));

    await db.switchProfile('a', '');
    expect(await repository.getAllEntries(), [_measured(day, 82.5)]);

    await db.deleteProfileBoxes('b');
    await db.switchProfile('b', 'b');
    expect(await repository.getAllEntries(), isEmpty);
  });

  test('the hip log is its own log, with one measurement a day, per profile, '
      'and goes with the profile', () async {
    final hips = HipLogRepository(HipLogDataSource(db));
    HipLogEntity hip(int day, double cm) =>
        HipLogEntity(day: DateTime(2026, 3, day), hipCm: cm);
    await repository.addEntry(_measured(DateTime(2026, 3, 12), 82.5));
    await hips.addEntry(hip(12, 99));
    await hips.addEntry(hip(12, 98.5));
    await hips.addEntry(hip(13, 98));
    await hips.deleteEntry(DateTime(2026, 3, 13));
    await hips.deleteEntry(DateTime(2026, 3, 20));

    await db.switchProfile('b', 'b');
    expect(await hips.getAllEntries(), isEmpty);
    await hips.addEntry(hip(12, 110));

    await db.switchProfile('a', '');
    expect(await hips.getAllEntries(), [hip(12, 98.5)]);
    expect(await repository.getAllEntries(), [
      _measured(DateTime(2026, 3, 12), 82.5),
    ]);

    await db.deleteProfileBoxes('b');
    await db.switchProfile('b', 'b');
    expect(await hips.getAllEntries(), isEmpty);
  });

  group('a hip backup row', () {
    test('reads back what was written', () {
      final json = HipLogDBO.fromEntity(
        HipLogEntity(day: DateTime(2026, 3, 12), hipCm: 98.5),
      ).toJson();
      expect(json, {'day': '2026-03-12', 'hipCm': 98.5});
      final dbo = HipLogDBO.fromJson(json);
      expect((dbo.day, dbo.hipCm), ('2026-03-12', 98.5));
      expect(
        HipLogDBO.fromJson({'day': '2026-03-12', 'hipCm': 98}).hipCm,
        98.0,
      );
    });

    for (final (reason, row) in <(String, Map<String, dynamic>)>[
      ('no day', {'hipCm': 98.5}),
      ('no value', {'day': '2026-03-12'}),
      ('a waist value', {'day': '2026-03-12', 'waistCm': 98.5}),
      ('a day that does not exist', {'day': '2026-02-31', 'hipCm': 98.5}),
      ('a time', {'day': '2026-03-12T00:00:00.000', 'hipCm': 98.5}),
      ('text as value', {'day': '2026-03-12', 'hipCm': '98.5'}),
      ('a misplaced decimal mark', {'day': '2026-03-12', 'hipCm': 9.85}),
      ('a missing decimal mark', {'day': '2026-03-12', 'hipCm': 985}),
      ('not a number', {'day': '2026-03-12', 'hipCm': double.nan}),
    ]) {
      test('with $reason is refused', () {
        expect(
          () => HipLogDBO.fromJson(row),
          throwsA(anyOf(isA<FormatException>(), isA<TypeError>())),
        );
      });
    }
  });

  group('a backup row', () {
    test('reads back what was written', () {
      final json = WaistLogDBO.fromEntity(
        _measured(DateTime(2026, 3, 12), 82.5),
      ).toJson();
      expect(json, {'day': '2026-03-12', 'waistCm': 82.5});
      final dbo = WaistLogDBO.fromJson(json);
      expect((dbo.day, dbo.waistCm), ('2026-03-12', 82.5));
      // A whole number is written without a decimal by other tools.
      expect(
        WaistLogDBO.fromJson({'day': '2026-03-12', 'waistCm': 82}).waistCm,
        82.0,
      );
    });

    for (final (reason, row) in <(String, Map<String, dynamic>)>[
      ('no day', {'waistCm': 82.5}),
      ('no value', {'day': '2026-03-12'}),
      ('a day that does not exist', {'day': '2026-02-31', 'waistCm': 82.5}),
      ('a time', {'day': '2026-03-12T00:00:00.000', 'waistCm': 82.5}),
      ('text as day', {'day': 'yesterday', 'waistCm': 82.5}),
      ('text as value', {'day': '2026-03-12', 'waistCm': '82.5'}),
      ('a misplaced decimal mark', {'day': '2026-03-12', 'waistCm': 8.25}),
      ('a missing decimal mark', {'day': '2026-03-12', 'waistCm': 825}),
      ('not a number', {'day': '2026-03-12', 'waistCm': double.nan}),
    ]) {
      test('with $reason is refused', () {
        expect(
          () => WaistLogDBO.fromJson(row),
          throwsA(anyOf(isA<FormatException>(), isA<TypeError>())),
        );
      });
    }
  });
}
