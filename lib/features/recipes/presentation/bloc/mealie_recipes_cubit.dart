import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';

enum MealieListStatus { loading, notConnected, ready, failed }

/// Holds neither the address nor the token, so that no log of a state does.
class MealieRecipesState extends Equatable {
  final MealieListStatus status;

  /// What the list was searched for, `''` for all recipes.
  final String query;
  final List<MealieRecipeSummary> recipes;
  final int total;

  /// The last page in [recipes].
  final int page;
  final bool hasMore;
  final bool isLoadingMore;

  /// Why the list failed, or, while it is [MealieListStatus.ready], why its
  /// next page did.
  final MealieError? error;

  const MealieRecipesState({
    this.status = MealieListStatus.loading,
    this.query = '',
    this.recipes = const [],
    this.total = 0,
    this.page = 0,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.error,
  });

  /// The same list with another state of its next page.
  MealieRecipesState withMore({bool isLoading = false, MealieError? error}) =>
      MealieRecipesState(
        status: status,
        query: query,
        recipes: recipes,
        total: total,
        page: page,
        hasMore: hasMore,
        isLoadingMore: isLoading,
        error: error,
      );

  @override
  List<Object?> get props => [
    status,
    query,
    recipes,
    total,
    page,
    hasMore,
    isLoadingMore,
    error,
  ];
}

/// The recipes on the Mealie server of one profile (#503). Loads only what
/// the user asks for: a page, a search, a recipe.
class MealieRecipesCubit extends Cubit<MealieRecipesState> {
  final MealieConnectionStorage _storage;
  final MealieClient _client;
  final String _profileId;
  late final StreamSubscription<String> _changes;

  MealieConnection? _connection;

  /// Raised by every new list. An answer that was asked for under an older
  /// one is dropped.
  int _list = 0;

  /// Follows the stored connection, however the page that changes it was left.
  MealieRecipesCubit(this._storage, this._client, this._profileId)
    : super(const MealieRecipesState()) {
    _changes = _storage.changes
        .where((profileId) => profileId == _profileId)
        .listen((_) => connect());
  }

  @override
  Future<void> close() async {
    await _changes.cancel();
    return super.close();
  }

  /// Reads the stored connection and loads the list.
  Future<void> connect() async {
    final list = ++_list;
    _connection = null;
    emit(MealieRecipesState(query: state.query));
    MealieConnection? connection;
    try {
      connection = await _storage.read(_profileId);
    } on Exception {
      // A keystore that cannot be read is like an address that is gone.
    }
    if (isClosed || list != _list) return;
    _connection = connection;
    await _load(state.query);
  }

  Future<void> retry() => _load(state.query);

  Future<void> search(String text) async {
    final query = text.trim();
    if (query == state.query && state.status != MealieListStatus.failed) return;
    if (_connection == null) {
      // Still being read: [connect] then loads what was typed.
      if (state.status == MealieListStatus.loading) {
        emit(MealieRecipesState(query: query));
      }
      return;
    }
    await _load(query);
  }

  Future<void> _load(String query) async {
    final list = ++_list;
    final connection = _connection;
    if (connection == null) {
      emit(
        MealieRecipesState(status: MealieListStatus.notConnected, query: query),
      );
      return;
    }
    emit(MealieRecipesState(query: query));
    MealieRecipesState next;
    try {
      final page = await _client.recipes(connection, search: query);
      next = MealieRecipesState(
        status: MealieListStatus.ready,
        query: query,
        recipes: page.recipes,
        total: page.total,
        page: 1,
        hasMore: page.hasMore,
      );
    } on MealieException catch (e) {
      next = MealieRecipesState(
        status: MealieListStatus.failed,
        query: query,
        error: e.error,
      );
    }
    if (!isClosed && list == _list) emit(next);
  }

  Future<void> loadMore() async {
    final before = state;
    if (!before.hasMore || before.isLoadingMore) return;
    final list = _list;
    emit(before.withMore(isLoading: true));
    MealieRecipesState next;
    try {
      final page = await _client.recipes(
        _connection!,
        search: before.query,
        page: before.page + 1,
      );
      final known = {for (final recipe in before.recipes) recipe.slug};
      next = MealieRecipesState(
        status: MealieListStatus.ready,
        query: before.query,
        recipes: [
          ...before.recipes,
          // One added on the server meanwhile moves the others down a place.
          for (final recipe in page.recipes)
            if (known.add(recipe.slug)) recipe,
        ],
        total: page.total,
        page: before.page + 1,
        hasMore: page.hasMore,
      );
    } on MealieException catch (e) {
      next = before.withMore(error: e.error);
    }
    if (!isClosed && list == _list) emit(next);
  }

  /// Null when the connection was changed or removed meanwhile. Throws a
  /// [MealieException].
  Future<RecipeFileContent?> open(MealieRecipeSummary recipe) async {
    final connection = _connection;
    if (connection == null) return null;
    try {
      final content = await _client.recipe(connection, recipe.slug);
      return identical(connection, _connection) ? content : null;
    } on MealieException {
      if (identical(connection, _connection)) rethrow;
      return null;
    }
  }
}
