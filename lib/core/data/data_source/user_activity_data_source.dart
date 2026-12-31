import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/box_put_back.dart';
import 'package:opennutritracker/core/data/data_source/box_upsert.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/logged_time.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

class UserActivityDataSource {
  final log = Logger('UserActivityDataSource');
  final HiveDBProvider _db;

  UserActivityDataSource(this._db);

  Box<UserActivityDBO> get _userActivityBox => _db.userActivityBox;

  Future<void> addUserActivity(UserActivityDBO userActivityDBO) async {
    log.fine('Adding new user activity to db');
    await _userActivityBox.add(userActivityDBO);
  }

  /// Upserts by [UserActivityDBO.id]: an activity whose id is already
  /// stored replaces it, so importing a bundle twice leaves one copy
  /// (#1357). Where a bundle holds an id twice the last row wins — the old
  /// edit deleted the first copy and appended the edited one. A row with a
  /// blank id gets one derived from its content first ([withContentIds]).
  Future<void> upsertAllUserActivities(
    List<UserActivityDBO> userActivityDBOList,
  ) async {
    log.fine('Upserting user activities into db');
    await _userActivityBox.upsertAllBy(
      withContentIds(
        userActivityDBOList,
        idOf: (dbo) => dbo.id,
        contentOf: _contentOf,
        withId: (dbo, id) => UserActivityDBO(
          id,
          dbo.duration,
          dbo.burnedKcal,
          dbo.date,
          dbo.physicalActivityDBO,
          userKcal: dbo.userKcal,
          externalId: dbo.externalId,
          sourceReportedKcal: dbo.sourceReportedKcal,
          loggedUtcOffsetMinutes: dbo.loggedUtcOffsetMinutes,
        ),
      ),
      (dbo) => isBlankId(dbo.id) ? null : dbo.id,
      winner: UpsertWinner.last,
    );
  }

  /// What a blank-id activity's derived id is made of: when, which
  /// activity, for how long and for how many kcal. These fields are in
  /// every export ever written; the optional ones added later (`userKcal`,
  /// `externalId`, `sourceReportedKcal`) are left out so a backup reads
  /// the same before and after them. Changing this list moves every
  /// derived id, and re-importing an old backup would then duplicate its
  /// blank-id rows.
  static List<String?> _contentOf(UserActivityDBO dbo) => [
    LoggedTime.exportText(dbo.date, dbo.loggedUtcOffsetMinutes),
    dbo.physicalActivityDBO.code,
    dbo.physicalActivityDBO.specificActivity,
    contentNumber(dbo.duration),
    contentNumber(dbo.burnedKcal),
  ];

  /// Rewrites every stored copy of [id], so an install the old import
  /// doubled (#1357) ends up with copies that agree. The fields an edit
  /// does not set come from the last copy, which is the one the old edit
  /// appended. [sourceReportedKcal] is set only by the workout import, when
  /// the health store itself corrects what it reported.
  Future<UserActivityDBO?> updateUserActivity(
    String id,
    double newDuration,
    double newBurnedKcal, {
    double? userKcal,
    double? sourceReportedKcal,
  }) async {
    log.fine('Updating user activity in db');
    final keys = [
      for (final entry in _userActivityBox.toMap().entries)
        if (entry.value.id == id) entry.key,
    ];
    if (keys.isEmpty) return null;
    final existing = _userActivityBox.get(keys.last)!;
    // A Hive object lives under one key, so each copy gets its own.
    UserActivityDBO edited() => UserActivityDBO(
      existing.id,
      newDuration,
      newBurnedKcal,
      existing.date,
      existing.physicalActivityDBO,
      userKcal: userKcal ?? existing.userKcal,
      // Carried over rather than dropped: losing the external id would make
      // an edited imported workout eligible for a second import.
      externalId: existing.externalId,
      sourceReportedKcal: sourceReportedKcal ?? existing.sourceReportedKcal,
      loggedUtcOffsetMinutes: existing.loggedUtcOffsetMinutes,
    );
    await _userActivityBox.putAll({for (final key in keys) key: edited()});
    return _userActivityBox.get(keys.first);
  }

  /// The activity stored under [id], or null when there is none. Of several
  /// copies, the last: the one [updateUserActivity] builds an edit on.
  Future<UserActivityDBO?> getUserActivityById(String id) async =>
      _userActivityBox.values.where((dbo) => dbo.id == id).lastOrNull;

  /// Runs [change] and puts every stored copy of [id] back as it was when
  /// that fails. See [BoxPutBack.putBackOnFailure].
  Future<T> putBackOnFailure<T>(String id, Future<T> Function() change) =>
      _userActivityBox.putBackOnFailure(change, where: (dbo) => dbo.id == id);

  Future<void> deleteIntakeFromId(String activityId) async {
    log.fine('Deleting activity item from db');
    final toDelete = _userActivityBox.values
        .where((dbo) => dbo.id == activityId)
        .toList();
    for (final element in toDelete) {
      await element.delete();
    }
  }

  Future<List<UserActivityDBO>> getAllUserActivities() async {
    return _userActivityBox.values.toList();
  }

  /// Activities filed under the calendar day [day].
  ///
  /// [day] is a day label, not a moment — see [IntakeDataSource
  /// .getAllIntakesByDate] for the rationale (#139, #586).
  Future<List<UserActivityDBO>> getAllUserActivitiesByDate(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    final totalMinutes = DayBoundaryCalc.totalMinutesOf(
      dayStartOffsetHours,
      dayStartOffsetMinutes,
    );
    return _userActivityBox.values
        .where(
          (activity) => DayBoundaryCalc.isMomentInLogicalDayMinutes(
            day,
            activity.loggedWallClock,
            totalMinutes,
            clockReading: activity.externalId != null,
          ),
        )
        .toList();
  }

  /// External record ids of activities dated at or after [from].
  ///
  /// The workout importer checks membership in this set before writing, so
  /// re-reading an overlapping window from Health Connect / Apple Health
  /// cannot produce a duplicate entry.
  Future<Set<String>> getExternalIdsSince(DateTime from) async {
    return _userActivityBox.values
        .where(
          (activity) =>
              activity.externalId != null && !activity.date.isBefore(from),
        )
        .map((activity) => activity.externalId!)
        .toSet();
  }

  /// Every row imported from the platform record [externalId].
  Future<List<UserActivityDBO>> getUserActivitiesByExternalId(
    String externalId,
  ) async {
    return _userActivityBox.values
        .where((activity) => activity.externalId == externalId)
        .toList();
  }

  Future<List<UserActivityDBO>> getRecentlyAddedUserActivity({
    int number = 100,
  }) async {
    final userActivities = _userActivityBox.values.toList();

    //  sort list by date descending and filter unique activities
    userActivities.sort((a, b) => b.date.compareTo(a.date));

    // Every Custom activity has the same code, so those are told apart by
    // the name they were given (#512).
    final seenActivities = <(String, String?)>{};
    final uniqueUserActivities = userActivities.where((activity) {
      final physicalActivity = activity.physicalActivityDBO;
      final isCustom =
          physicalActivity.code == PhysicalActivityEntity.customCode;
      return seenActivities.add((
        physicalActivity.code,
        isCustom ? physicalActivity.specificActivity : null,
      ));
    }).toList();

    // return range or full list
    try {
      return uniqueUserActivities.getRange(0, number).toList();
    } on RangeError catch (_) {
      return uniqueUserActivities.toList();
    }
  }
}
