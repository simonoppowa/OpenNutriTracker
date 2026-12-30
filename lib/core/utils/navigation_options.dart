class NavigationOptions {
  static const splashRoute = "splash";
  static const mainRoute = "main";
  static const onboardingRoute = "onboarding";
  static const settingsRoute = "settings";
  static const addMealRoute = "addMeal";
  static const bulkAddRoute = "bulkAdd";
  static const scannerRoute = "scanner";
  static const mealDetailRoute = "mealDetail";
  static const editMealRoute = "editMeal";
  static const addActivityRoute = "addActivity";
  static const describeActivityRoute = "describeActivity";
  static const activityDetailRoute = "activityDetail";
  static const imageFullScreenRoute = "imageFullScreen";
  static const importMealScannerRoute = "importMealScanner";
  static const importActivityScannerRoute = "importActivityScanner";
  static const recipesRoute = "recipes";
  static const recipeBuilderRoute = "recipeBuilder";
  static const recipeDetailRoute = "recipeDetail";
  static const importRecipeScannerRoute = "importRecipeScanner";
  static const recipeFileImportRoute = "recipeFileImport";
  static const recipeImportReviewRoute = "recipeImportReview";
  static const mealieRecipesRoute = "mealieRecipes";
  static const mealieConnectionRoute = "mealieConnection";
  static const weightHistoryRoute = "weightHistory";
  static const waistHistoryRoute = "waistHistory";
  static const bodyFatHistoryRoute = "bodyFatHistory";
  static const manageCustomTrackersRoute = "manageCustomTrackers";
  static const fastingRoute = "fasting";
  static const accentColourRoute = "accentColour";

  /// Named rather than pushed directly because Health Connect can ask for this
  /// screen from outside the app — see `HealthRationaleService` (#927).
  static const healthSyncRoute = "healthSync";
  static const autoExportRoute = "autoExport";
  static const dailyTotalsRoute = "dailyTotals";
  static const manageProfilesRoute = "manageProfiles";
  static const keptBarcodesRoute = "keptBarcodes";
  static const periodSummaryRoute = "periodSummary";
}
