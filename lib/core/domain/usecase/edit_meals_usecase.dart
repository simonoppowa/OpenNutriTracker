import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/meal_list_draft.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Reads and stores which meals the active profile has, their names and
/// their order (#1562).
class EditMealsUsecase {
  final ConfigRepository _configRepository;
  final IntakeRepository _intakeRepository;
  final KeptBarcodeRepository _keptBarcodeRepository;

  EditMealsUsecase(
    this._configRepository,
    this._intakeRepository,
    this._keptBarcodeRepository,
  );

  Future<MealListDraft> load() async =>
      MealListDraft((await _configRepository.getConfig()).meals, [
        ...await _intakeRepository.getExtraMealNames(),
        for (final kept in _keptBarcodeRepository.getAll())
          ?kept.intakeType.extraMeal,
      ]);

  /// Stores [meals] in their order. Every entry in a meal of [renames], whose
  /// keys are `ExtraMealName.keyOf` the old names, moves to the new name, on
  /// all days; so does a barcode kept for later.
  ///
  /// A write that fails undoes the ones before it and throws. The entries go
  /// first: an app that is stopped halfway then shows them under the new
  /// name, in a section of their own, and the old meal is still on the list.
  ///
  /// False, with nothing changed, when the profile was switched since
  /// [startedOn].
  Future<bool> save(
    List<IntakeTypeEntity> meals, {
    Map<String, String> renames = const {},
    ProfileStamp? startedOn,
  }) async {
    Future<void> saveList() =>
        _configRepository.setConfigMeals(meals, renames: renames);
    final saved = await withTrackedDayLockOnProfile(() async {
      if (renames.isEmpty) {
        await saveList();
      } else {
        await _intakeRepository.renameExtraMeals(
          renames,
          andThen: () => _keptBarcodeRepository.renameExtraMeals(
            renames,
            andThen: saveList,
          ),
        );
      }
      return true;
    }, startedOn: startedOn);
    return saved ?? false;
  }
}
