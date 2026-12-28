part of 'products_bloc.dart';

abstract class ProductsState extends Equatable {
  const ProductsState();
}

class ProductsInitial extends ProductsState {
  @override
  List<Object> get props => [];
}

class ProductsLoadingState extends ProductsState {
  @override
  List<Object?> get props => [];
}

class ProductsLoadedState extends ProductsState {
  final List<MealEntity> products;
  final bool usesImperialUnits;

  /// True when the remote OFF source returned zero results (or failed
  /// silently — e.g. rate limit). The UI uses this to show a "no results"
  /// hint below any custom-meal matches.
  final bool remoteSourceEmpty;

  /// True when the remote OFF source threw (timeout, rate limit, network)
  /// rather than answering — the use case still returns local matches, so
  /// this is a loaded state, but the "All" view flags the gap.
  final bool remoteSourceFailed;

  /// The raw search input these results answer. The UI compares it with
  /// the current text-field value to tell "no results for what you typed"
  /// apart from "results for an older query while yours is still
  /// debouncing/in flight" — the latter shows a spinner, not "no results".
  final String query;

  /// Keys of the [products] the user has logged — see
  /// `SearchProductsResult.recentlyLoggedKeys`. The "All" view ranks them
  /// above the rest of the merged list (#576).
  final Set<String> recentlyLoggedKeys;

  /// Differs from one load to the next. MealEntity == compares code and name
  /// only, so a list with a custom meal whose calories were edited would
  /// equal the last one and the bloc would drop it.
  final int load;

  const ProductsLoadedState({
    required this.products,
    this.usesImperialUnits = false,
    this.remoteSourceEmpty = false,
    this.remoteSourceFailed = false,
    this.query = '',
    this.recentlyLoggedKeys = const {},
    this.load = 0,
  });

  @override
  List<Object?> get props => [
    products,
    remoteSourceEmpty,
    remoteSourceFailed,
    query,
    recentlyLoggedKeys,
    load,
  ];
}

class ProductsFailedState extends ProductsState {
  @override
  List<Object?> get props => [];
}
