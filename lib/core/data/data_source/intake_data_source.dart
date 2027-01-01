import 'dart:async';

import 'package:collection/collection.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/box_put_back.dart';
import 'package:opennutritracker/core/data/data_source/box_upsert.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/utils/barcode_validator.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/logged_time.dart';
import 'package:opennutritracker/core/utils/diary_import_meal_code.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

class IntakeDataSource {
  final log = Logger('IntakeDataSource');
  final HiveDBProvider _db;

  IntakeDataSource(this._db);

  Box<IntakeDBO> get _intakeBox => _db.intakeBox;

  /// Calls [onChange] after every change to the active profile's log, however
  /// it was made, and when another profile becomes the active one. Runs for
  /// as long as the app does.
  void listen(void Function() onChange) {
    StreamSubscription<BoxEvent>? changes;
    void follow() {
      unawaited(changes?.cancel());
      changes = _intakeBox.watch().listen((_) => onChange());
    }

    follow();
    _db.addListener(() {
      // A switch closed the box this was following and opened another.
      follow();
      onChange();
    });
  }

  /// Whether anything is logged on the day labelled [day], given the day
  /// start in minutes after midnight (#139).
  Future<bool> hasIntakeOn(DateTime day, int dayStartMinutes) async =>
      _intakeBox.values.any(
        (intake) => DayBoundaryCalc.isMomentInLogicalDayMinutes(
          day,
          intake.loggedWallClock,
          dayStartMinutes,
        ),
      );

  Future<void> addIntake(IntakeDBO intakeDBO) async {
    log.fine('Adding new intake item to db');
    await _intakeBox.add(intakeDBO);
  }

  /// Upserts by [IntakeDBO.id]: an intake whose id is already stored
  /// replaces it, so importing a bundle twice leaves one copy (#1357).
  /// Where a bundle holds an id twice the first row wins — the old edit
  /// rewrote the first copy in place. A row with a blank id gets one
  /// derived from its content first ([withContentIds]).
  ///
  /// A snack without an extra meal does not take a stored entry out of its
  /// extra meal (#1562): such a row usually went through a build that does
  /// not know the name.
  Future<void> upsertAllIntakes(List<IntakeDBO> intakeDBOList) async {
    log.fine('Upserting intake items into db');
    final storedExtraMeals = {
      for (final dbo in _intakeBox.values)
        if (!isBlankId(dbo.id)) dbo.id: ?ExtraMealName.clean(dbo.extraMeal),
    };
    IntakeDBO copyOf(IntakeDBO dbo, {String? id, String? extraMeal}) =>
        IntakeDBO(
          id: id ?? dbo.id,
          unit: dbo.unit,
          amount: dbo.amount,
          type: dbo.type,
          meal: dbo.meal,
          dateTime: dbo.dateTime,
          loggedUtcOffsetMinutes: dbo.loggedUtcOffsetMinutes,
          extraMeal: extraMeal ?? dbo.extraMeal,
        );
    // Before the blank ids are filled in: of two equal rows without an id,
    // one in an extra meal, only the file tells which is which.
    final rows = [
      for (final dbo in intakeDBOList)
        dbo.type == IntakeTypeDBO.snack &&
                ExtraMealName.clean(dbo.extraMeal) == null &&
                storedExtraMeals.containsKey(dbo.id)
            ? copyOf(dbo, extraMeal: storedExtraMeals[dbo.id])
            : dbo,
    ];
    await _intakeBox.upsertAllBy(
      withContentIds(
        rows,
        idOf: (dbo) => dbo.id,
        contentOf: _contentOf,
        withId: (dbo, id) => copyOf(dbo, id: id),
      ),
      (dbo) => isBlankId(dbo.id) ? null : dbo.id,
      winner: UpsertWinner.first,
    );
  }

  /// What a blank-id intake's derived id is made of: when, which meal
  /// slot, how much of which food. These fields are in every export ever
  /// written. The nutriments are left out — the import rescales old Open
  /// Food Facts values (#1152), so they are not a fixed property of the
  /// backup row — and two rows that differ only there still both stay, as
  /// any two equal rows do. The extra meal's name (#1562) is left out
  /// because a build that does not know it derives the id without it.
  /// Changing this list moves every derived id, and
  /// re-importing an old backup would then duplicate its blank-id rows.
  static List<String?> _contentOf(IntakeDBO dbo) => [
    LoggedTime.exportText(dbo.dateTime, dbo.loggedUtcOffsetMinutes),
    dbo.type.name,
    contentNumber(dbo.amount),
    dbo.unit,
    dbo.meal.source.name,
    dbo.meal.code,
    dbo.meal.name,
    dbo.meal.brands,
  ];

  Future<void> deleteIntakeFromId(String intakeId) async {
    log.fine('Deleting intake item from db');
    // By key, not through the entry: one that Hive put back after a failed
    // write no longer knows its box, and its own delete throws.
    await _intakeBox.deleteAll([
      for (final MapEntry(:key, :value) in _intakeBox.toMap().entries)
        if (value.id == intakeId) key,
    ]);
  }

  /// Deletes every stored copy of [intakeIds] in one write: a write that
  /// fails deletes none of them.
  Future<void> deleteIntakes(Set<String> intakeIds) async {
    log.fine('Deleting ${intakeIds.length} intake items from db');
    await _intakeBox.deleteAll([
      for (final entry in _intakeBox.toMap().entries)
        if (intakeIds.contains(entry.value.id)) entry.key,
    ]);
  }

  /// Applies [fields] to every stored copy of [intakeId], so an install
  /// the old import doubled (#1357) ends up with copies that agree.
  ///
  /// `amount`, `unit` and `dateTime` are the fields an edit can change. A new
  /// `dateTime` is picked on this phone's clock, so the zone the entry was
  /// logged in goes with the old one (#1309). It can list the entry under
  /// another day; the caller moves its totals to that day's row.
  Future<IntakeDBO?> updateIntake(
    String intakeId,
    Map<String, dynamic> fields,
  ) async {
    log.fine(
      'Updating intake $intakeId with fields ${fields.toString()} in db',
    );
    final copies = _intakeBox
        .toMap()
        .entries
        .where((entry) => entry.value.id == intakeId)
        .toList();
    if (copies.isEmpty) {
      log.fine('Cannot update intake $intakeId as it is non existent');
      return null;
    }
    final DateTime? dateTime = fields['dateTime'];
    for (final copy in copies) {
      copy.value.amount = fields['amount'] ?? copy.value.amount;
      copy.value.unit = fields['unit'] ?? copy.value.unit;
      if (dateTime != null) {
        copy.value
          ..dateTime = dateTime
          ..loggedUtcOffsetMinutes = LoggedTime.offsetOf(dateTime);
      }
    }
    await _intakeBox.putAll({for (final copy in copies) copy.key: copy.value});
    return _intakeBox.get(copies.first.key);
  }

  /// Runs [change] and puts every stored copy of [intakeId] back as it was
  /// when that fails. See [BoxPutBack.putBackOnFailure].
  Future<T> putBackOnFailure<T>(
    String intakeId,
    Future<T> Function() change,
  ) => _intakeBox.putBackOnFailure(
    change,
    where: (dbo) => dbo.id == intakeId,
    remember: (dbo) {
      final IntakeDBO(
        :unit,
        :amount,
        :dateTime,
        :loggedUtcOffsetMinutes,
      ) = dbo;
      return () => dbo
        ..unit = unit
        ..amount = amount
        ..dateTime = dateTime
        ..loggedUtcOffsetMinutes = loggedUtcOffsetMinutes;
    },
  );

  Future<IntakeDBO?> getIntakeById(String intakeId) async {
    return _intakeBox.values.firstWhereOrNull(
      (intake) => intake.id == intakeId,
    );
  }

  Future<List<IntakeDBO>> getAllIntakes() async {
    return _intakeBox.values.toList();
  }

  /// The name of every extra meal (#1562) with entries, on any day.
  Future<List<String>> getExtraMealNames() async => ExtraMealName.cleanAll([
    for (final intake in _intakeBox.values) ?intake.extraMeal,
  ]);

  /// Gives the entries of each extra meal in [renames] (old key to new name)
  /// the new name, on all days and in one write, then runs [andThen]. When
  /// either fails they get the old name back.
  Future<void> renameExtraMeals(
    Map<String, String> renames, {
    required Future<void> Function() andThen,
  }) {
    String? newNameOf(IntakeDBO dbo) =>
        renames[ExtraMealName.keyOf(dbo.extraMeal ?? '')];
    return _intakeBox.putBackOnFailure(
      () async {
        await _intakeBox.putAll({
          for (final MapEntry(:key, :value) in _intakeBox.toMap().entries)
            if (newNameOf(value) case final name?) key: value..extraMeal = name,
        });
        await andThen();
      },
      where: (dbo) => newNameOf(dbo) != null,
      remember: (dbo) {
        final extraMeal = dbo.extraMeal;
        return () => dbo.extraMeal = extraMeal;
      },
    );
  }

  /// Files every stored copy of [intakeId] under the meal [type], and an
  /// [extraMeal] of that name (#1562) or none, in one write: all of them move or none. Returns false when there is none.
  Future<bool> moveIntake(
    String intakeId,
    IntakeTypeDBO type, {
    String? extraMeal,
  }) async {
    final copies = {
      for (final MapEntry(:key, :value) in _intakeBox.toMap().entries)
        if (value.id == intakeId) key: value,
    };
    if (copies.isEmpty) return false;
    final before = [
      for (final copy in copies.values) (copy, copy.type, copy.extraMeal),
    ];
    // Changed in place: Hive detaches an object that another one replaces,
    // and does not attach it again when the write fails. It could not be
    // deleted after that.
    for (final copy in copies.values) {
      copy.type = type;
      copy.extraMeal = extraMeal;
    }
    try {
      await _intakeBox.putAll(copies);
    } catch (_) {
      for (final (copy, type, extraMeal) in before) {
        copy.type = type;
        copy.extraMeal = extraMeal;
      }
      rethrow;
    }
    return true;
  }

  /// Intakes of [intakeType] filed under the calendar day [day].
  ///
  /// [day] is a day label — the date the user is looking at — not a
  /// moment in time. #139: when a non-zero day-start offset is
  /// configured, an entry logged before that time rolls into the
  /// previous day; the label itself must stay put (#586). The follow-up
  /// to #139 adds a minutes companion, which composes additively into a
  /// single total-minutes value here. A zero total offset reduces to the
  /// original wall-clock-day behaviour.
  Future<List<IntakeDBO>> getAllIntakesByDate(
    IntakeTypeDBO intakeType,
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    final totalMinutes = DayBoundaryCalc.totalMinutesOf(
      dayStartOffsetHours,
      dayStartOffsetMinutes,
    );
    return _intakeBox.values
        .where(
          (intake) =>
              DayBoundaryCalc.isMomentInLogicalDayMinutes(
                day,
                intake.loggedWallClock,
                totalMinutes,
              ) &&
              intake.type == intakeType &&
              ExtraMealName.clean(intake.extraMeal) == null,
        )
        .toList();
  }

  /// Intakes of every extra meal (#1562) filed under the calendar day [day],
  /// by the rules of [getAllIntakesByDate], which leaves them out.
  Future<List<IntakeDBO>> getExtraMealIntakesByDate(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    final totalMinutes = DayBoundaryCalc.totalMinutesOf(
      dayStartOffsetHours,
      dayStartOffsetMinutes,
    );
    return _intakeBox.values
        .where(
          (intake) =>
              ExtraMealName.clean(intake.extraMeal) != null &&
              DayBoundaryCalc.isMomentInLogicalDayMinutes(
                day,
                intake.loggedWallClock,
                totalMinutes,
              ),
        )
        .toList();
  }

  /// The day [intake] was logged on, as a number that sorts like the date.
  static int _dayNumberOf(IntakeDBO intake) {
    final clock = intake.loggedWallClock;
    return (clock.year * 100 + clock.month) * 100 + clock.day;
  }

  /// One entry per food, newest first. A food is [recentKeyOf] its meal.
  ///
  /// With [isHidden], a food is left out while every entry behind it is
  /// hidden (#1198), so a new entry for it brings it back.
  Future<List<IntakeDBO>> getRecentlyAddedIntake({
    int number = 100000,
    bool Function(String intakeId)? isHidden,
  }) async {
    // Newest day first and, within a day, last added first. The time of day
    // says nothing about the order here: an entry logged from the Diary has
    // its day's midnight, one logged from Home the time it was logged. The
    // first copy of a food is the one kept, so going by the time brought a
    // food corrected and logged again back uncorrected (#506).
    final byDay = [
      for (final intake in _intakeBox.values.toList().reversed)
        // A meal's total from another app is a record of that day, not a food
        // to log again, and an import brings thousands of them (#1641).
        if (!isDiaryImportMealCode(intake.meal.code))
          (day: _dayNumberOf(intake), intake: intake),
    ];
    // Unlike List.sort, this keeps the order of equal days.
    mergeSort(byDay, compare: (a, b) => b.day.compareTo(a.day));
    final intakeList = byDay.map((entry) => entry.intake);

    final newestByKey = <String, IntakeDBO>{};
    final shownKeys = <String>{};
    for (final intake in intakeList) {
      final key = recentKeyOf(intake.meal);
      newestByKey.putIfAbsent(key, () => intake);
      if (isHidden == null || !isHidden(intake.id)) shownKeys.add(key);
    }

    return newestByKey.entries
        .where((entry) => shownKeys.contains(entry.key))
        .map((entry) => entry.value)
        .take(number)
        .toList();
  }

  /// What makes two entries one row in the Recently list: the food's code,
  /// with a UPC-A and its EAN-13 form as one ([barcodeKey]), or its name
  /// when it has none.
  static String recentKeyOf(MealDBO meal) => recentKeyFor(meal.code, meal.name);

  /// [recentKeyOf] for a food known by [code] and [name].
  static String recentKeyFor(String? code, String? name) =>
      code != null ? barcodeKey(code) : name ?? "";

  /// The [recentKeyOf] of every food all of whose entries [isHidden] hides
  /// (#1198): the foods removed from the Recently list. One pass over the
  /// box, without sorting or copying it.
  Set<String> getHiddenRecentKeys(bool Function(String intakeId) isHidden) {
    final logged = <String>{};
    final shown = <String>{};
    for (final intake in _intakeBox.values) {
      final key = recentKeyOf(intake.meal);
      logged.add(key);
      if (!isHidden(intake.id)) shown.add(key);
    }
    return logged.difference(shown);
  }

  /// The id of every entry behind the Recently row for [recentKey].
  Future<List<String>> getIntakeIdsByRecentKey(String recentKey) async {
    return _intakeBox.values
        .where((intake) => recentKeyOf(intake.meal) == recentKey)
        .map((intake) => intake.id)
        .toList();
  }

  /// The newest intake of the food [source] knows as [code] in the active
  /// profile, or null when it was never logged there (#1265).
  ///
  /// Newest by the entry's day; of two on the same day, the one added last,
  /// for the reason in [getRecentlyAddedIntake]. Matched by source and code only, never by name: two foods can
  /// share a name, and a name is not a stable key. One pass over the box,
  /// without sorting or copying it.
  ///
  /// A custom food also matches the entries of the database food with its
  /// code: it is that food, corrected (#506).
  IntakeDBO? getLatestIntakeOfMeal(MealSourceDBO source, String code) {
    IntakeDBO? latest;
    var latestDay = 0;
    for (final intake in _intakeBox.values) {
      if (intake.meal.code != code) continue;
      if (intake.meal.source != source &&
          (source != MealSourceDBO.custom ||
              intake.meal.source == MealSourceDBO.recipe)) {
        continue;
      }
      final day = _dayNumberOf(intake);
      if (latest == null || day >= latestDay) {
        latest = intake;
        latestDay = day;
      }
    }
    return latest;
  }

  Future<List<IntakeDBO>> getCustomMealIntakes() async {
    return _intakeBox.values.where((dbo) => dbo.meal.source == MealSourceDBO.custom).toList();
  }

  /// Replace the denormalised [MealDBO] snapshot on every intake whose
  /// `(meal.code ?? meal.name)` matches [fromMealKey] *and* whose meal source
  /// is custom. Used by the custom-meal merge flow: callers compute the
  /// kcal/macro deltas before invoking this and apply them to TrackedDay
  /// totals separately.
  ///
  /// An entry whose amount counts servings while [toMeal] is measured in g or
  /// ml, or the other way round, takes only its code and name (#1751). There
  /// is no weight to convert the amount with, so it keeps its own values.
  ///
  /// Returns the list of `(oldIntake, newIntake)` pairs that were rewritten,
  /// so the caller can recompute totals from the diff.
  Future<List<(IntakeDBO, IntakeDBO)>> remapCustomMealOnIntakes({
    required String fromMealKey,
    required MealDBO toMeal,
  }) {
    bool counted(MealDBO meal) =>
        MealEntity.fromMealDBO(meal).isCountedInServings;
    final toCounted = counted(toMeal);
    return _rewriteCustomMeal(
      _intakeBox,
      fromMealKey,
      (logged) => counted(logged) == toCounted
          ? toMeal
          : _withIdentityOf(toMeal, logged),
    );
  }

  /// [logged] under the barcode and name of [toMeal], the rest as it was.
  static MealDBO _withIdentityOf(MealDBO toMeal, MealDBO logged) {
    return MealDBO(
      code: toMeal.code,
      name: toMeal.name,
      brands: logged.brands,
      thumbnailImageUrl: logged.thumbnailImageUrl,
      mainImageUrl: logged.mainImageUrl,
      url: logged.url,
      mealQuantity: logged.mealQuantity,
      mealUnit: logged.mealUnit,
      servingQuantity: logged.servingQuantity,
      servingUnit: logged.servingUnit,
      servingSize: logged.servingSize,
      nutriments: logged.nutriments,
      source: logged.source,
      localImagePath: logged.localImagePath,
      detailed: logged.detailed,
      backendSource: logged.backendSource,
      machineTranslatedName: logged.machineTranslatedName,
      dataVersion: logged.dataVersion,
      fixedTotals: logged.fixedTotals,
    );
  }

  /// Moves the entries logged with the custom meal known as [fromMealKey]
  /// to [toMeal]'s identity — its barcode, or its name when it has none —
  /// in every profile: the active one and each other one in the registry.
  /// Returns how many entries moved.
  ///
  /// Only the meal's `code` and `name` change. Each entry keeps the rest of
  /// the meal as it was logged, its nutrients included, the way an edit
  /// that keeps the identity leaves past entries alone; so no tracked-day
  /// total changes either.
  ///
  /// The custom-meal library is shared by every profile while each logs its
  /// own entries, so an edit in one profile changes the meal behind the
  /// others' entries too (#1417). Run it under the tracked-day lock, which
  /// excludes a profile switch, so the active box is the same throughout.
  ///
  /// All or nothing: every profile's box is opened before any entry is
  /// rewritten, and a write that fails puts back the entries already
  /// rewritten, so a failed move leaves no entry on an identity the library
  /// does not have.
  Future<int> moveCustomMealInEveryProfile({
    required String fromMealKey,
    required MealDBO toMeal,
  }) async {
    MealDBO moved(MealDBO logged) => _withIdentityOf(toMeal, logged);

    final suffixes = [
      for (final profile in _db.profileBox.values)
        if (profile.id != _db.activeProfileId) profile.boxSuffix,
    ];
    final opened = <String>[];
    try {
      final boxes = [_intakeBox];
      for (final suffix in suffixes) {
        boxes.add(
          await _db.openScopedBox<IntakeDBO>(
            HiveDBProvider.intakeBoxName,
            suffix,
          ),
        );
        opened.add(suffix);
      }
      final undo = <Future<void> Function()>[];
      try {
        var count = 0;
        for (final box in boxes) {
          count += (await _rewriteCustomMeal(
            box,
            fromMealKey,
            moved,
            undo: undo,
          )).length;
        }
        return count;
      } catch (_) {
        for (final step in undo.reversed) {
          await step();
        }
        rethrow;
      }
    } finally {
      for (final suffix in opened) {
        await _db.closeScopedBox<IntakeDBO>(
          HiveDBProvider.intakeBoxName,
          suffix,
        );
      }
    }
  }

  /// Gives the active profile's intakes logged with the custom meal known as
  /// [mealKey], those that [where] picks, [toMeal] in place of the meal they
  /// were logged with (#1467). Only the meal is replaced, on the stored
  /// intake itself, so no other field can get lost on the way.
  ///
  /// Written in one batch: either all of them change or, when the write
  /// fails, none. The `undo` it returns puts the meals back, for a caller
  /// whose next step fails.
  Future<({int count, Future<void> Function() undo})>
  replaceCustomMealOnIntakes({
    required String mealKey,
    required MealDBO toMeal,
    required bool Function(IntakeDBO intake) where,
  }) async {
    final box = _intakeBox;
    final intakes = {
      for (final MapEntry(:key, :value) in box.toMap().entries)
        if (value.meal.source == MealSourceDBO.custom &&
            (value.meal.code ?? value.meal.name) == mealKey &&
            where(value))
          key: value,
    };
    final loggedMeals = {
      for (final MapEntry(:key, :value) in intakes.entries) key: value.meal,
    };
    void restoreMeals() => intakes.forEach(
      (key, intake) => intake.meal = loggedMeals[key]!,
    );
    Future<void> undo() {
      restoreMeals();
      return box.putAll(intakes);
    }

    if (intakes.isEmpty) return (count: 0, undo: undo);
    for (final intake in intakes.values) {
      intake.meal = toMeal;
    }
    try {
      await box.putAll(intakes);
    } catch (_) {
      // Most often nothing reached the disk, but Hive also compacts its file
      // after a write, and when that fails the new meals are stored already.
      // So the old ones are written back, and not only restored in memory.
      try {
        await undo();
      } catch (e, st) {
        log.severe('Could not write back intakes after a failure', e, st);
      }
      rethrow;
    }
    return (count: intakes.length, undo: undo);
  }

  /// Gives every custom-meal intake in [box] logged as [fromMealKey] the
  /// meal [rewrite] makes of its own, keeping the rest of the intake. Each
  /// rewrite adds a step to [undo] that puts the intake back.
  static Future<List<(IntakeDBO, IntakeDBO)>> _rewriteCustomMeal(
    Box<IntakeDBO> box,
    String fromMealKey,
    MealDBO Function(MealDBO logged) rewrite, {
    List<Future<void> Function()>? undo,
  }) async {
    final rewrites = <(IntakeDBO, IntakeDBO)>[];
    final entries = box.toMap().entries.toList();
    for (final entry in entries) {
      final dbo = entry.value;
      if (dbo.meal.source != MealSourceDBO.custom) continue;
      final key = dbo.meal.code ?? dbo.meal.name;
      if (key != fromMealKey) continue;
      final updated = IntakeDBO(
        id: dbo.id,
        unit: dbo.unit,
        amount: dbo.amount,
        type: dbo.type,
        meal: rewrite(dbo.meal),
        dateTime: dbo.dateTime,
        loggedUtcOffsetMinutes: dbo.loggedUtcOffsetMinutes,
        extraMeal: dbo.extraMeal,
      );
      await box.put(entry.key, updated);
      undo?.add(() => box.put(entry.key, dbo));
      rewrites.add((dbo, updated));
    }
    return rewrites;
  }
}
