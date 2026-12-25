import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/dbo/prepared_food_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The active profile's prepared food, keyed by [PreparedFoodDBO.id].
class PreparedFoodDataSource {
  final HiveDBProvider _db;

  PreparedFoodDataSource(this._db);

  Box<PreparedFoodDBO> get _box => _db.preparedFoodBox;

  List<PreparedFoodDBO> getAll() => _box.values.toList();

  PreparedFoodDBO? get(String id) => _box.get(id);

  Future<void> put(PreparedFoodDBO food) => _box.put(food.id, food);

  Future<void> delete(String id) => _box.delete(id);
}
