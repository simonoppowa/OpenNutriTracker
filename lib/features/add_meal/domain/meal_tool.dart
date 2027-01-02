/// A tool a model is made to call: its name, what it is for, and the JSON
/// schema of its arguments. Each client writes it in its own wire format.
class MealTool {
  final String name;
  final String description;
  final Map<String, Object?> schema;

  /// Raises for a raw `items` value the caller could not use. A client asks
  /// it about a reply that hit its length limit, to report that as cut off
  /// rather than as malformed. Null where a missing entry is no failure.
  final void Function(Object? items)? check;

  const MealTool({
    required this.name,
    required this.description,
    required this.schema,
    this.check,
  });
}
