import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/kept_barcode_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';

/// The "look up later" list in memory.
class FakeKeptBarcodeRepository extends Fake implements KeptBarcodeRepository {
  final _rows = <KeptBarcodeEntity>[];
  final _changes = StreamController<void>.broadcast();
  int _nextId = 0;

  /// Makes [keep] and [remove] throw.
  bool fails = false;

  /// Holds [keep] open while set.
  Completer<void>? gate;

  @override
  Future<void> keep({
    required String barcode,
    required DateTime day,
    required IntakeTypeEntity intakeType,
    double? amount,
    bool amountInOunces = false,
  }) async {
    await gate?.future;
    if (fails) throw StateError('disk full');
    _rows.add(
      KeptBarcodeEntity(
        id: _nextId++,
        barcode: barcode,
        day: day,
        intakeType: intakeType,
        amount: amount,
        amountInOunces: amountInOunces,
      ),
    );
    _changes.add(null);
  }

  @override
  Future<void> remove(int id) async {
    if (fails) throw StateError('disk full');
    _rows.removeWhere((row) => row.id == id);
    _changes.add(null);
  }

  @override
  List<KeptBarcodeEntity> getAll() => List.of(_rows);

  @override
  Stream<void> watch() => _changes.stream;
}

/// Answers a barcode from [stored] or, counted in [requests], from
/// [answers]: a [MealEntity], a [Future] of one, or an error to throw.
class FakeBarcodeSearch extends Fake implements SearchProductByBarcodeUseCase {
  final stored = <String, MealEntity>{};
  final answers = <String, Object>{};
  final requests = <String>[];

  /// Barcodes [findStored] fails for.
  final unreadable = <String>{};

  @override
  Future<MealEntity?> findStored(String barcode) async {
    if (unreadable.contains(barcode)) throw StateError('no settings');
    return stored[barcode];
  }

  @override
  Future<MealEntity> searchProductByBarcode(String barcode) async {
    final local = stored[barcode];
    if (local != null) return local;
    requests.add(barcode);
    final answer = answers[barcode]!;
    if (answer is Future<MealEntity>) return answer;
    if (answer is MealEntity) return stored[barcode] = answer;
    throw answer;
  }
}

class FakeGetConfig extends Fake implements GetConfigUsecase {
  final bool imperial;
  final bool fails;

  FakeGetConfig({this.imperial = false, this.fails = false});

  @override
  Future<ConfigEntity> getConfig() async {
    if (fails) throw StateError('no config');
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      usesImperialFoodUnits: imperial,
    );
  }
}

MealEntity offProduct(String code, {String? name, String unit = 'g'}) =>
    MealEntity(
      code: code,
      name: name ?? 'Product $code',
      url: null,
      mealQuantity: '500',
      mealUnit: unit,
      servingQuantity: null,
      servingUnit: unit,
      servingSize: null,
      detailed: true,
      source: MealSourceEntity.off,
      nutriments: const MealNutrimentsEntity(
        energyKcal100: 100,
        carbohydrates100: 10,
        fat100: 5,
        proteins100: 5,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
    );
