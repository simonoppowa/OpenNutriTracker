import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';

class UpdateIntakeUsecase {
  final IntakeRepository _intakeRepository;

  UpdateIntakeUsecase(this._intakeRepository);

  Future<IntakeEntity?> updateIntake(
    String intakeId,
    Map<String, dynamic> intakeFields,
  ) async {
    return await _intakeRepository.updateIntake(intakeId, intakeFields);
  }

  /// Moves a logged food to the [type] meal of its day. Returns false when it
  /// is no longer stored.
  Future<bool> moveIntake(String intakeId, IntakeTypeEntity type) =>
      _intakeRepository.moveIntake(intakeId, type);
}
