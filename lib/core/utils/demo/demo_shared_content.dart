import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// Every version of the sample recipes that a release has stored, as
/// [_describeRecipe] writes them.
///
/// The samples carry no mark in the box, and the ones an older build stored
/// never will, so they are recognised by what is in them. When a sample in
/// `demo_content.dart` changes, add the new version here and keep the old
/// one: a demo started before the update is left after it.
const _sampleRecipes = {
  'Protein Power Bowl|Grilled chicken over brown rice, meal-prep friendly.|'
      'Chicken breast 200.0 g|Brown rice 150.0 g|350.0|147.00|11.14|2.49|19.00|2|high-protein|null',
  'Salmon & Greens Bowl|Pan-seared salmon with rice and steamed broccoli — an easy omega-3-rich dinner for two.|'
      'Salmon fillet 180.0 g|Brown rice 150.0 g|Broccoli 100.0 g|430.0|138.12|10.70|5.88|9.98|2|omega-3,high-protein|null',
  'Morning Oat Bowl|Oatmeal topped with banana and almonds.|'
      'Oatmeal 200.0 g|Banana 100.0 g|Almonds 20.0 g|320.0|157.75|25.44|5.09|4.78|1|breakfast,vegetarian|null',
  'Greek Yogurt Parfait|Greek yogurt layered with banana and a scattering of almonds.|'
      'Greek yogurt 200.0 g|Banana 80.0 g|Almonds 15.0 g|295.0|93.58|9.80|2.89|8.15|1|breakfast,high-protein|null',
};

/// The sample activity template, by the same rule.
const _sampleTemplates = {'Gym session|400.0|Full-body strength training'};

/// Takes the demo's recipes and activity template back out of the libraries
/// every profile shares.
///
/// Only samples nobody changed: everything else in there is someone's own,
/// including a sample a user edited. The demo never writes a custom meal, so
/// that library is not touched.
Future<void> removeSampleContent(HiveDBProvider db) async {
  await db.recipeBox.deleteAll([
    for (final MapEntry(:key, :value) in db.recipeBox.toMap().entries)
      if (_sampleRecipes.contains(_describeRecipe(value))) key,
  ]);
  await db.customActivityTemplateBox.deleteAll([
    for (final MapEntry(:key, :value)
        in db.customActivityTemplateBox.toMap().entries)
      if (_sampleTemplates.contains(_describeTemplate(value))) key,
  ]);
}

/// All a user can change in the recipe builder. The nutrition stands in for
/// the foods behind the ingredient names, so swapping one for a food of the
/// same name shows too.
String _describeRecipe(RecipeDBO recipe) {
  final per100 = recipe.aggregatedNutrimentsPer100;
  return [
    recipe.name,
    recipe.description,
    for (final ingredient in recipe.ingredients)
      '${ingredient.snapshotMeal.name} ${ingredient.amount} ${ingredient.unit}',
    recipe.totalWeightG,
    for (final value in [
      per100.energyKcal100,
      per100.carbohydrates100,
      per100.fat100,
      per100.proteins100,
    ])
      value?.toStringAsFixed(2),
    recipe.servingsCount,
    recipe.tags?.join(','),
    recipe.imagePath,
  ].join('|');
}

String _describeTemplate(CustomActivityTemplateDBO template) =>
    [template.name, template.typicalKcal, template.notes].join('|');
