import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/barcode_validator.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

class GetIntakeUsecase {
  final IntakeRepository _intakeRepository;
  final RecipeRepository _recipeRepository;
  final HiddenRecentDataSource _hiddenRecent;

  /// The saved foods [getRecentIntake] reads. Left out where a test has none.
  final CustomMealDataSource? _customMeals;

  GetIntakeUsecase(
    this._intakeRepository,
    this._recipeRepository,
    this._hiddenRecent, [
    this._customMeals,
  ]);

  /// The day label the `getToday…` reads below filter on. The queries
  /// take a label, so the boundary has to be resolved here rather than
  /// handed a raw `DateTime.now()` — otherwise a 02:00 reading on a
  /// 06:00 boundary would ask for the wrong day (#586).
  DateTime _logicalToday(int offsetHours, int offsetMinutes) =>
      DayBoundaryCalc.currentLogicalDayLabel(offsetHours, offsetMinutes);

  Future<List<IntakeEntity>> _getIntakeByDay(
    IntakeTypeEntity type,
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    return await _intakeRepository.getIntakeByDateAndType(
      type,
      day,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );
  }

  // #139: callers pass [dayStartOffsetHours] (and, since the follow-up,
  // [dayStartOffsetMinutes]) when they have the user's configured boundary.
  // Both default to 0 so every existing caller keeps wall-clock-midnight
  // behaviour exactly the same.
  Future<List<IntakeEntity>> getBreakfastIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async =>
      await _getIntakeByDay(IntakeTypeEntity.breakfast, day,
          dayStartOffsetHours: dayStartOffsetHours,
          dayStartOffsetMinutes: dayStartOffsetMinutes);

  Future<List<IntakeEntity>> getTodayBreakfastIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async =>
      getBreakfastIntakeByDay(
          _logicalToday(dayStartOffsetHours, dayStartOffsetMinutes),
          dayStartOffsetHours: dayStartOffsetHours,
          dayStartOffsetMinutes: dayStartOffsetMinutes);

  Future<List<IntakeEntity>> getLunchIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async =>
      await _getIntakeByDay(IntakeTypeEntity.lunch, day,
          dayStartOffsetHours: dayStartOffsetHours,
          dayStartOffsetMinutes: dayStartOffsetMinutes);

  Future<List<IntakeEntity>> getTodayLunchIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async =>
      await getLunchIntakeByDay(
          _logicalToday(dayStartOffsetHours, dayStartOffsetMinutes),
          dayStartOffsetHours: dayStartOffsetHours,
          dayStartOffsetMinutes: dayStartOffsetMinutes);

  Future<List<IntakeEntity>> getDinnerIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async =>
      await _getIntakeByDay(IntakeTypeEntity.dinner, day,
          dayStartOffsetHours: dayStartOffsetHours,
          dayStartOffsetMinutes: dayStartOffsetMinutes);

  Future<List<IntakeEntity>> getTodayDinnerIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async =>
      await getDinnerIntakeByDay(
          _logicalToday(dayStartOffsetHours, dayStartOffsetMinutes),
          dayStartOffsetHours: dayStartOffsetHours,
          dayStartOffsetMinutes: dayStartOffsetMinutes);

  Future<List<IntakeEntity>> getSnackIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async =>
      await _getIntakeByDay(IntakeTypeEntity.snack, day,
          dayStartOffsetHours: dayStartOffsetHours,
          dayStartOffsetMinutes: dayStartOffsetMinutes);

  Future<List<IntakeEntity>> getTodaySnackIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async =>
      await getSnackIntakeByDay(
          _logicalToday(dayStartOffsetHours, dayStartOffsetMinutes),
          dayStartOffsetHours: dayStartOffsetHours,
          dayStartOffsetMinutes: dayStartOffsetMinutes);

  /// The entries of every extra meal (#1562) on [day], in one list. The four
  /// reads above leave them out, so a caller that sums a day needs both.
  Future<List<IntakeEntity>> getExtraMealIntakesByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) => _intakeRepository.getExtraMealIntakesByDate(
    day,
    dayStartOffsetHours: dayStartOffsetHours,
    dayStartOffsetMinutes: dayStartOffsetMinutes,
  );

  Future<List<IntakeEntity>> getTodayExtraMealIntakes({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) => getExtraMealIntakesByDay(
    _logicalToday(dayStartOffsetHours, dayStartOffsetMinutes),
    dayStartOffsetHours: dayStartOffsetHours,
    dayStartOffsetMinutes: dayStartOffsetMinutes,
  );

  /// Recents are built from the meal snapshot each intake stored, which is
  /// right for the diary and wrong for re-logging: after a recipe is edited,
  /// its old name, nutrition and servings kept being offered (#1276). A
  /// recipe or custom meal still in its library is offered as it is now; a
  /// deleted one keeps its last snapshot, and the intakes themselves are never
  /// rewritten.
  ///
  /// A custom meal also stands in for the database food it was corrected from,
  /// which has the same code (#506). By name it only stands in for a custom
  /// meal: two foods of different origin can share one.
  ///
  /// This is the add-meal Recently list, so a food the user removed from it
  /// is left out until it is logged again (#1198).
  Future<List<IntakeEntity>> getRecentIntake() async {
    return _asTheyAreNow(
      await _intakeRepository.getRecentIntake(
        isHidden: _hiddenRecent.hiddenIntakes(),
      ),
    );
  }

  /// Whether a food is one this profile removed from Recently (#1198), so
  /// that a list which adds foods from elsewhere, such as the foods other
  /// profiles share (#1250), leaves it out as well.
  Future<bool Function(MealEntity meal)> getRemovedFromRecent() async {
    final keys = _intakeRepository.getHiddenRecentKeys(
      _hiddenRecent.hiddenIntakes(),
    );
    if (keys.isEmpty) return (_) => false;
    return (meal) => keys.contains(IntakeRepository.recentKeyOf(meal));
  }

  /// [getRecentIntake] with the foods removed from Recently kept in. Search
  /// draws on this: removing a food from Recently does not unfind it.
  Future<List<IntakeEntity>> getRecentIntakeIncludingHidden() async {
    return _asTheyAreNow(await _intakeRepository.getRecentIntake());
  }

  List<IntakeEntity> _asTheyAreNow(List<IntakeEntity> recent) {
    final byCode = <String, MealDBO>{};
    final byName = <String, MealDBO>{};
    for (final saved in _customMeals?.getAllCustomMeals() ?? const []) {
      if (saved.code case final code?) {
        byCode[barcodeKey(code)] = saved;
      } else if (saved.name case final name?) {
        byName[name] = saved;
      }
    }
    MealEntity? current(MealEntity logged) {
      final code = logged.code;
      if (logged.source == MealSourceEntity.recipe) {
        return code == null
            ? null
            : _recipeRepository.getRecipeById(code)?.toMealEntity();
      }
      final saved = code != null
          ? byCode[barcodeKey(code)]
          : logged.source == MealSourceEntity.custom
          ? byName[logged.name]
          : null;
      return saved == null ? null : MealEntity.fromMealDBO(saved);
    }

    return recent.map((intake) {
      final meal = current(intake.meal);
      if (meal == null) return intake;
      return IntakeEntity(
        id: intake.id,
        unit: intake.unit,
        amount: intake.amount,
        type: intake.type,
        meal: meal,
        dateTime: intake.dateTime,
      );
    }).toList();
  }

  Future<IntakeEntity?> getIntakeById(String intakeId) async {
    return _intakeRepository.getIntakeById(intakeId);
  }

  Future<List<IntakeEntity>> getCustomMealIntakes() async {
    return _intakeRepository.getCustomMealIntakes();
  }

  /// The key of every day the Diary lists at least one entry on at
  /// [offsetTotalMinutes], by the [DayBoundaryCalc.dayKeyOf] rule the
  /// tracked-day rows are keyed by.
  ///
  /// Whether something was logged, not whether it counted anything: a
  /// zero-calorie drink is still an entry, and a row's totals can keep a
  /// rounding residue after its last entry is deleted (#1440).
  Future<Set<String>> getDayKeysWithIntakes(int offsetTotalMinutes) async => {
    for (final dbo in await _intakeRepository.getAllIntakesDBO())
      DayBoundaryCalc.dayKeyOf(dbo.loggedWallClock, offsetTotalMinutes),
  };

  /// The last time [meal] was logged in the active profile, for the
  /// meal-detail screen to open on that amount (#1265). Null for a food
  /// never logged, and for one without a code: a name is not enough to
  /// tell two foods apart.
  ///
  /// The intake's own meal snapshot is returned as stored, so its serving
  /// is the one the amount was logged against.
  Future<IntakeEntity?> getLastIntakeOfMeal(MealEntity meal) async {
    final code = meal.code;
    if (code == null || code.isEmpty) return null;
    return _intakeRepository.getLatestIntakeOfMeal(meal, code);
  }
}
