import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// What the user can do about [error]. Names no address.
String mealieErrorText(S s, MealieError error) => switch (error) {
  MealieError.unreachable => s.dailyTotalsErrorUnreachable,
  MealieError.timeout => s.dailyTotalsErrorTimeout,
  MealieError.certificate => s.dailyTotalsErrorCertificate,
  MealieError.insecureDestination => s.aiAssistEndpointPublicPlaintextLabel,
  MealieError.redirected => s.dailyTotalsErrorRedirected,
  MealieError.notMealie => s.mealieErrorNotMealie,
  MealieError.unsupportedVersion => s.mealieErrorUnsupportedVersion,
  MealieError.unauthorized => s.mealieErrorUnauthorized,
  MealieError.recipeGone => s.mealieErrorRecipeGone,
  MealieError.serverError => s.dailyTotalsErrorServer,
  MealieError.tooLarge => s.mealieErrorTooLarge,
  MealieError.malformed => s.mealieErrorMalformed,
};
