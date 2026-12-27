import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';

class UserActivityRepository {
  final UserActivityDataSource _userActivityDataSource;

  UserActivityRepository(this._userActivityDataSource);

  Future<void> addUserActivity(UserActivityEntity activityEntity) async {
    final activityDBO = UserActivityDBO.fromUserActivityEntity(activityEntity);

    await _userActivityDataSource.addUserActivity(activityDBO);
  }

  Future<void> upsertAllUserActivityDBOs(
    List<UserActivityDBO> userActivityDBOs,
  ) async {
    await _userActivityDataSource.upsertAllUserActivities(userActivityDBOs);
  }

  Future<UserActivityEntity?> updateUserActivity(
    String id,
    double newDuration,
    double newBurnedKcal, {
    double? userKcal,
    double? sourceReportedKcal,
  }) async {
    final dbo = await _userActivityDataSource.updateUserActivity(
      id,
      newDuration,
      newBurnedKcal,
      userKcal: userKcal,
      sourceReportedKcal: sourceReportedKcal,
    );
    return dbo == null ? null : UserActivityEntity.fromUserActivityDBO(dbo);
  }

  Future<UserActivityEntity?> getUserActivityById(String id) async {
    final dbo = await _userActivityDataSource.getUserActivityById(id);
    return dbo == null ? null : UserActivityEntity.fromUserActivityDBO(dbo);
  }

  Future<void> deleteUserActivity(UserActivityEntity userActivityEntity) async {
    await _userActivityDataSource.deleteIntakeFromId(userActivityEntity.id);
  }

  Future<List<UserActivityDBO>> getAllUserActivityDBO() async {
    return await _userActivityDataSource.getAllUserActivities();
  }

  Future<List<UserActivityEntity>> getAllUserActivityByDate(
    DateTime dateTime, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    final userActivityDBOList =
        await _userActivityDataSource.getAllUserActivitiesByDate(
      dateTime,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );

    return userActivityDBOList
        .map(
          (userActivityDBO) =>
              UserActivityEntity.fromUserActivityDBO(userActivityDBO),
        )
        .toList();
  }

  Future<Set<String>> getExternalIdsSince(DateTime from) async {
    return await _userActivityDataSource.getExternalIdsSince(from);
  }

  Future<List<UserActivityEntity>> getUserActivitiesByExternalId(
    String externalId,
  ) async {
    final dbos = await _userActivityDataSource.getUserActivitiesByExternalId(
      externalId,
    );
    return dbos.map(UserActivityEntity.fromUserActivityDBO).toList();
  }

  Future<List<UserActivityEntity>> getRecentUserActivity() async {
    final userActivityDBOList =
        await _userActivityDataSource.getRecentlyAddedUserActivity();
    return userActivityDBOList
        .map(
          (userActivityDBO) =>
              UserActivityEntity.fromUserActivityDBO(userActivityDBO),
        )
        .toList();
  }
}
