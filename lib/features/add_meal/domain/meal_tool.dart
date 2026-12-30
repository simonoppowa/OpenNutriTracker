/// A tool a model is made to call: its name, what it is for, and the JSON
/// schema of its arguments. Each client writes it in its own wire format.
class MealTool {
  final String name;
  final String description;
  final Map<String, Object?> schema;

  const MealTool({
    required this.name,
    required this.description,
    required this.schema,
  });
}
