import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';

class METCalc {
  /// Calculates total kcal with formula by the
  /// '2024 Adult Compendium of Physical Activities'
  /// https://pubmed.ncbi.nlm.nih.gov/38242596/
  /// by Herrmann et al.
  /// kcal = MET x weight in kg x duration in hours
  ///
  /// Null when the user hasn't entered a weight (#1754)
  static double? getTotalBurnedKcal(
    UserEntity userEntity,
    PhysicalActivityEntity physicalActivityEntity,
    double durationMin,
  ) {
    final weightKG = userEntity.weightKG;
    if (weightKG == null) return null;
    return physicalActivityEntity.mets * weightKG * durationMin / 60;
  }
}
