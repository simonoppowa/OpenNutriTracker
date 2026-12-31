import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';

/// Stores several new activities in one write: a write that fails leaves
/// none of them behind.
class AddUserActivitiesUsecase {
  final UserActivityRepository _userActivityRepository;

  AddUserActivitiesUsecase(this._userActivityRepository);

  Future<void> addUserActivities(List<UserActivityEntity> activities) =>
      _userActivityRepository.upsertAllUserActivityDBOs(
        activities.map(UserActivityDBO.fromUserActivityEntity).toList(),
      );
}
