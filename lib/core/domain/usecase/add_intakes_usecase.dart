import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';

/// Stores several new intakes in one write: a write that fails leaves none
/// of them behind.
class AddIntakesUsecase {
  final IntakeRepository _intakeRepository;

  AddIntakesUsecase(this._intakeRepository);

  Future<void> addIntakes(List<IntakeEntity> intakes) => _intakeRepository
      .upsertAllIntakeDBOs(intakes.map(IntakeDBO.fromIntakeEntity).toList());
}
