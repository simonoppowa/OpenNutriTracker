import 'dart:async';

import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';

/// Answers without a network, for tests that run on the fake clock.
class FakeMealieClient implements MealieClient {
  final names = <String>[];

  /// Counted in the total but left out of their page, as the real client does
  /// with an entry it cannot open.
  final unusable = <String>{};
  final searches = <(String, int)>[];
  final tokens = <String>[];
  final probed = <Uri>[];
  final opened = <String>[];
  int pageSize = 2;

  /// Thrown by the next calls until reset.
  MealieError? versionError;
  MealieError? listError;
  MealieError? recipeError;
  RecipeFileContent? content;

  /// Holds list answers back, by search text.
  final gates = <String, Completer<void>>{};
  Completer<void>? versionGate;
  Completer<void>? recipeGate;

  void _throwIf(MealieError? error) {
    if (error != null) throw MealieException(error);
  }

  @override
  Future<String> readVersion(Uri url) async {
    probed.add(url);
    await versionGate?.future;
    _throwIf(versionError);
    return 'v3.33.0';
  }

  @override
  Future<void> checkToken(MealieConnection connection) => recipes(connection);

  @override
  Future<MealieRecipePage> recipes(
    MealieConnection connection, {
    String search = '',
    int page = 1,
  }) async {
    searches.add((search, page));
    tokens.add(connection.token);
    await gates[search]?.future;
    _throwIf(listError);
    final found = names.where((n) => n.contains(search)).toList();
    return MealieRecipePage(
      recipes: [
        for (final name in found.skip((page - 1) * pageSize).take(pageSize))
          if (!unusable.contains(name))
            MealieRecipeSummary(slug: name.toLowerCase(), name: name),
      ],
      total: found.length,
      hasMore: page * pageSize < found.length,
    );
  }

  @override
  Future<RecipeFileContent> recipe(
    MealieConnection connection,
    String slug,
  ) async {
    opened.add(slug);
    await recipeGate?.future;
    _throwIf(recipeError);
    return content!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
