import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Records a weight reading for a particular day in the historical log.
///
/// When the entry is for today, the user's current weight on [UserDBO]
/// is updated in the same operation so the rest of the app (BMI on the
/// profile, the kcal goal calculator) stays in sync. Backdated entries
/// are stored without touching the current weight — adding "what I
/// weighed last Tuesday" should not rewrite today's value.
class AddWeightLogUsecase {
  static final _log = Logger('AddWeightLogUsecase');

  final WeightLogRepository _weightLogRepository;
  final UserRepository _userRepository;
  final ExportWeightsToHealthUsecase? _exportToHealth;

  /// [exportToHealth] is null only in tests that are not about it.
  AddWeightLogUsecase(
    this._weightLogRepository,
    this._userRepository, {
    ExportWeightsToHealthUsecase? exportToHealth,
  }) : _exportToHealth = exportToHealth;

  /// Changes only the weight of [day]: a note its entry has stays. For the
  /// places that ask for a weight and don't show the note. [addEntry] replaces
  /// the whole entry, which is how the weight history clears a note.
  Future<void> changeWeight(DateTime day, double weightKg) async {
    final before = await _weightLogRepository.getEntry(day);
    await addEntry(
      WeightLogEntity(date: day, weightKg: weightKg, note: before?.note),
    );
  }

  Future<void> addEntry(WeightLogEntity entry) async {
    final startedOn = ProfileStamp.now();
    await _weightLogRepository.addEntry(entry);
    await _exportToHealth?.weightSaved(entry, startedOn: startedOn);

    final today = DateTime.now().toParsedDay();
    if (entry.date.toParsedDay() == today) {
      final user = await _userRepository.getUserData();
      user.weightKG = entry.weightKg;
      await _userRepository.updateUserData(user);
    }
  }

  /// Runs [save], which adds an entry for [day] and may do more, and rethrows
  /// if any of it fails, with the log's entry of [day] put back as it was, for
  /// the health store too. The user's current weight is the caller's to put
  /// back.
  ///
  /// Putting back can fail too. That is logged, and the caller gets the first
  /// error, which explains this one.
  Future<void> putBackOnFailure(
    DateTime day,
    Future<void> Function() save,
  ) async {
    final startedOn = ProfileStamp.now();
    final before = await _weightLogRepository.getEntry(day);
    try {
      await save();
    } catch (_) {
      try {
        if (before == null) {
          final added = await _weightLogRepository.getEntry(day);
          await _weightLogRepository.deleteEntry(day);
          if (added != null) {
            await _exportToHealth?.weightDeleted(added, startedOn: startedOn);
          }
        } else {
          // Under [day], where it was found: its own date can show another
          // day after a time-zone change.
          final restored = WeightLogEntity(
            date: day,
            weightKg: before.weightKg,
            note: before.note,
          );
          await _weightLogRepository.addEntry(restored);
          await _exportToHealth?.weightSaved(restored, startedOn: startedOn);
        }
      } catch (error, stackTrace) {
        _log.severe('Putting the weight entry back failed', error, stackTrace);
      }
      rethrow;
    }
  }
}
