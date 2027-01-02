import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/features/add_activity/domain/activity_tool.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';

/// Has a model find the activities in a typed description (#1757).
///
/// Everything about the request lives in the [MealItemsApi], which meals use
/// too. Sent are the text and the app's own list of activities, and nothing
/// about the user.
class ModelActivityTextInterpreter implements ActivityTextInterpreter {
  final MealItemsApi _api;

  ModelActivityTextInterpreter(this._api);

  @override
  Future<List<InterpretedActivity>> interpret(
    String text,
    List<PhysicalActivityEntity> activities,
  ) async => interpretedActivitiesFromJson(
    await _api.callTool(
      tool: activitiesTool,
      content: MealTextContent(text),
      system: activitiesSystemPrompt(activities),
    ),
  );
}
