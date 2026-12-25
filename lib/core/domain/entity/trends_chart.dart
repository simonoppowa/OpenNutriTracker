/// The charts on the Trends page, in their default order (#531).
///
/// The names are what `ConfigDBO.trendsChartOrder` stores: renaming one makes
/// a saved order forget that chart's place.
enum TrendsChart {
  calories,
  macros,
  water,
  weight;

  /// The order to show for a [stored] list of names. The result always holds
  /// every chart once: an unknown, repeated or damaged entry is skipped, and
  /// a chart the list does not name (added in a later version) follows at the
  /// end.
  /// A null, empty or unreadable list therefore gives the default order.
  static List<TrendsChart> resolveOrder(List<Object?>? stored) {
    final byName = values.asNameMap();
    return {
      for (final name in stored ?? const []) ?byName[name],
      ...values,
    }.toList();
  }
}
