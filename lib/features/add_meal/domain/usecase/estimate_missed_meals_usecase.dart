import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// Asks the configured model to estimate the foods no database had (#1640).
///
/// A second request rather than extra fields on the first one. The first
/// reads every meal, and with numbers in its schema a food that matches
/// would be estimated as well, only to be thrown away. This one is made only
/// after a miss, so an ordinary meal costs what it did, and it sends names
/// and amounts the same provider returned a moment ago, never the photo.
///
/// Every failure is an absent estimate. The row it was for already says that
/// nothing matched and offers Quick add, so there is nothing to report.
class EstimateMissedMealsUseCase {
  static final _log = Logger('EstimateMissedMealsUseCase');

  final AiCredentialStorage _credentials;

  /// Built per call, so a key is never held for the life of a singleton.
  final MealItemsApi Function(AiSelection selection) _apiFactory;

  EstimateMissedMealsUseCase(this._credentials, this._apiFactory);

  /// Estimates keyed by index into [foods]; a food without one is absent.
  Future<Map<int, MealEstimate>> estimate(List<ParsedMealItem> foods) async {
    if (foods.isEmpty) return const {};
    try {
      // Read again rather than carried over from the first request: the
      // feature may have been switched off or hidden in between.
      final selection = await _credentials.readSelection();
      if (selection == null) return const {};
      return await _apiFactory(
        selection,
      ).requestEstimates(foods.take(maxEstimatedFoods).toList());
    } on MealInterpreterException catch (e) {
      _log.info('No estimates: ${e.reason}');
    } catch (e, stackTrace) {
      // The type alone: a message could quote what the user ate.
      _log.warning('Estimating failed: ${e.runtimeType}', null, stackTrace);
    }
    return const {};
  }
}
