import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';

/// A barcode search that always fails with [error], and records every
/// barcode it was asked for in [calls].
class FailingBarcodeSearchUseCase implements SearchProductByBarcodeUseCase {
  FailingBarcodeSearchUseCase(this.error);

  final Object error;
  final List<String> calls = [];

  @override
  Future<MealEntity> searchProductByBarcode(String barcode) async {
    calls.add(barcode);
    throw error;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

/// A config lookup that succeeds. The values are placeholders; the only field
/// the scanner bloc reads is `usesImperialFoodUnits`.
class FakeGetConfigUsecase implements GetConfigUsecase {
  FakeGetConfigUsecase({this.usesImperialFoodUnits = false});

  final bool usesImperialFoodUnits;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    usesImperialFoodUnits: usesImperialFoodUnits,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

/// A config lookup that always fails.
class ThrowingGetConfigUsecase implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async => throw Exception('Hive read');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
