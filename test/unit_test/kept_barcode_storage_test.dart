import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/kept_barcode_data_source.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// #1692: the "look up later" list on the real provider and encrypted boxes
/// on disk.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const code = '4006381333931';
  final key = Uint8List.fromList(List.generate(32, (i) => i));

  late Directory dir;
  late HiveDBProvider db;
  late KeptBarcodeRepository kept;

  Future<void> start() async {
    db = HiveDBProvider();
    await db.initHiveDB(key);
    await db.openProfileBoxes('first', '');
    kept = KeptBarcodeRepository(KeptBarcodeDataSource(db));
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kept_barcodes_1692');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    await start();
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> keep(
    DateTime day, {
    IntakeTypeEntity intakeType = IntakeTypeEntity.dinner,
    double? amount,
    bool ounces = false,
  }) => kept.keep(
    barcode: code,
    day: day,
    intakeType: intakeType,
    amount: amount,
    amountInOunces: ounces,
  );

  test('a kept barcode survives the app being killed, day and time '
      'unchanged', () async {
    // Ten minutes before midnight, logged some other day.
    final day = DateTime(2026, 12, 24, 23, 50);
    await keep(day, amount: 150);

    await Hive.close();
    await start();

    final row = kept.getAll().single;
    expect(row.barcode, code);
    expect(row.day, day);
    expect(row.intakeType, IntakeTypeEntity.dinner);
    expect(row.amount, 150);
    expect(row.amountInOunces, isFalse);
  });

  test('an amount in ounces and a missing amount are told apart', () async {
    await keep(DateTime(2026, 12, 24), amount: 5, ounces: true);
    await keep(DateTime(2026, 12, 24));

    final rows = kept.getAll();
    expect(rows.first.amount, 5);
    expect(rows.first.amountInOunces, isTrue);
    expect(rows.last.amount, isNull);
  });

  test('a barcode kept for an extra meal stays in it (#1562)', () async {
    final supper = IntakeTypeEntity.extra('Supper');
    await keep(DateTime(2026, 12, 24), intakeType: supper);
    await keep(DateTime(2026, 12, 24), intakeType: IntakeTypeEntity.snack);

    await Hive.close();
    await start();

    expect(
      [for (final row in kept.getAll()) row.intakeType],
      [supper, IntakeTypeEntity.snack],
    );
  });

  test('the same code twice is two rows, removed one at a time', () async {
    await keep(DateTime(2026, 12, 24), amount: 1);
    await keep(DateTime(2026, 12, 24), amount: 2);

    await kept.remove(kept.getAll().first.id);

    expect(kept.getAll().single.amount, 2);
  });

  test('each profile has its own list', () async {
    await keep(DateTime(2026, 12, 24));

    await db.switchProfile('second', 'p2');
    expect(kept.getAll(), isEmpty);
    await keep(DateTime(2026, 12, 25), amount: 7);

    await db.switchProfile('first', '');
    expect(kept.getAll().single.amount, isNull);
  });

  test('deleting a profile deletes its list and no other', () async {
    await keep(DateTime(2026, 12, 24));
    await db.switchProfile('second', 'p2');
    await keep(DateTime(2026, 12, 25));
    await db.switchProfile('first', '');

    await db.deleteProfileBoxes('p2');

    expect(await Hive.boxExists('KeptBarcodeBox_p2'), isFalse);
    expect(kept.getAll(), hasLength(1));
  });

  test('an install from before the list opens with an empty one', () async {
    await db.waterIntakeBox.put(
      'glass',
      WaterIntakeDBO(
        id: 'glass',
        dateTime: DateTime(2026, 12, 24),
        amountMl: 250,
      ),
    );
    await keep(DateTime(2026, 12, 24));
    await Hive.close();
    final files = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.toLowerCase().contains('keptbarcodebox'));
    expect(files, isNotEmpty);
    for (final file in files.toList()) {
      file.deleteSync();
    }
    await start();

    expect(kept.getAll(), isEmpty);
    expect(db.waterIntakeBox.length, 1);
    await keep(DateTime(2026, 12, 25));
    expect(kept.getAll(), hasLength(1));
  });
}
