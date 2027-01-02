import 'dart:async';
import 'dart:convert';
import 'dart:io' show TlsException;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';

enum MealieError {
  unreachable,
  timeout,
  certificate,

  /// `http` to an address that is not private.
  insecureDestination,
  redirected,

  /// Something answered, but not the way Mealie does.
  notMealie,
  unsupportedVersion,
  unauthorized,
  recipeGone,
  serverError,
  tooLarge,
  malformed,
}

/// Carries only the reason. The error behind it can name the address, so it
/// is never kept.
class MealieException implements Exception {
  final MealieError error;

  const MealieException(this.error);

  @override
  String toString() => 'MealieException(${error.name})';
}

class MealieRecipeSummary {
  /// What the server knows the recipe by.
  final String slug;
  final String name;

  const MealieRecipeSummary({required this.slug, required this.name});
}

class MealieRecipePage {
  final List<MealieRecipeSummary> recipes;

  /// How many recipes match in all, over every page.
  final int total;
  final bool hasMore;

  const MealieRecipePage({
    required this.recipes,
    required this.total,
    required this.hasMore,
  });
}

/// Reads recipes from the user's own Mealie server (#503). It only ever sends
/// `GET`. `docs/recipe-manager-import.md` lists the requests and the versions.
///
/// Every request goes through [GuardedPlaintextClient]: `http` only to
/// private addresses, checked per request, and no redirect is followed, so
/// the token never reaches a second host. The replies are untrusted.
class MealieClient {
  static const pageSize = 50;

  /// Of the unpacked reply. A page of the list has about 50 KB.
  static const maxReplyBytes = 5 * 1024 * 1024;

  static const _oldestMajorVersion = 1;

  final http.Client Function() _newClient;
  final PlaintextDestinationGuard _guard;

  /// For a whole request, until the last byte of the reply.
  final Duration timeout;

  MealieClient({
    http.Client Function()? newClient,
    PlaintextDestinationGuard? guard,
    this.timeout = const Duration(seconds: 20),
  }) : _newClient = newClient ?? http.Client.new,
       _guard = guard ?? PlaintextDestinationGuard();

  /// The version of the Mealie server at [url]. Sent without a token, so a
  /// mistyped address does not get to see it.
  Future<String> readVersion(Uri url) async {
    final Object? about;
    try {
      about = await _getJson(_api(url, ['app', 'about']));
    } on MealieException catch (e) {
      // Mealie gives this page to anybody. Whoever asks for a login here, or
      // answers with something else, is another server or stands in front.
      throw switch (e.error) {
        MealieError.unauthorized ||
        MealieError.malformed => const MealieException(MealieError.notMealie),
        _ => e,
      };
    }
    final version = about is Map ? about['version'] : null;
    if (version is! String) throw const MealieException(MealieError.notMealie);
    // Builds between releases are called "nightly" or "develop".
    final major = RegExp(r'^v?(\d{1,6})\.').firstMatch(version)?[1];
    if (major != null && int.parse(major) < _oldestMajorVersion) {
      throw const MealieException(MealieError.unsupportedVersion);
    }
    return SchemaOrgRecipeParser.readText(version, max: 40);
  }

  /// Throws [MealieError.unauthorized] unless the server takes the token.
  Future<void> checkToken(MealieConnection connection) => recipes(connection);

  Future<MealieRecipePage> recipes(
    MealieConnection connection, {
    String search = '',
    int page = 1,
  }) async {
    final query = search.trim();
    final reply = await _getJson(
      _api(
        connection.url,
        ['recipes'],
        {
          'page': '$page',
          'perPage': '$pageSize',
          'orderBy': 'name',
          'orderDirection': 'asc',
          if (query.isNotEmpty) 'search': query,
        },
      ),
      token: connection.token,
    );
    if (reply case {
      'items': final List items,
      'total': final int total,
      'total_pages': final int pages,
    }) {
      return MealieRecipePage(
        recipes: [for (final item in items) ?_summary(item)],
        total: total,
        hasMore: page < pages,
      );
    }
    throw const MealieException(MealieError.malformed);
  }

  static MealieRecipeSummary? _summary(Object? item) {
    final slug = item is Map ? item['slug'] : null;
    // "." and ".." would leave the path they are put into.
    if (slug is! String || slug.isEmpty || slug == '.' || slug == '..') {
      return null;
    }
    final name = SchemaOrgRecipeParser.readText((item as Map)['name']);
    return MealieRecipeSummary(
      slug: slug,
      name: name.isEmpty ? SchemaOrgRecipeParser.readText(slug) : name,
    );
  }

  /// One recipe, or the problem that keeps it from being imported.
  Future<RecipeFileContent> recipe(
    MealieConnection connection,
    String slug,
  ) async {
    final String reply;
    try {
      reply = await _get(
        _api(connection.url, ['recipes', slug]),
        token: connection.token,
      );
    } on _NotFound {
      throw const MealieException(MealieError.recipeGone);
    }
    final content = SchemaOrgRecipeParser.parse(reply);
    if (content == null) throw const MealieException(MealieError.malformed);
    return content;
  }

  static Uri _api(Uri base, List<String> path, [Map<String, String>? query]) =>
      base.replace(
        pathSegments: [
          ...base.pathSegments.where((s) => s.isNotEmpty),
          'api',
          ...path,
        ],
        queryParameters: query,
      );

  Future<Object?> _getJson(Uri url, {String? token}) async {
    final reply = await _get(url, token: token);
    try {
      return jsonDecode(reply);
    } on FormatException {
      throw const MealieException(MealieError.malformed);
    }
  }

  Future<String> _get(Uri url, {String? token}) async {
    // One client per request, so that closing it also drops a connection
    // that hangs or still sends.
    final client = GuardedPlaintextClient(_newClient(), guard: _guard);
    try {
      return await _read(client, url, token).timeout(timeout);
    } on MealieException {
      rethrow;
    } on InsecureDestinationException {
      throw const MealieException(MealieError.insecureDestination);
    } on TimeoutException {
      throw const MealieException(MealieError.timeout);
    } on TlsException {
      throw const MealieException(MealieError.certificate);
    } on FormatException {
      throw const MealieException(MealieError.malformed);
    } on Exception {
      throw const MealieException(MealieError.unreachable);
    } on ArgumentError {
      // From dart:io, for a port above 65535.
      throw const MealieException(MealieError.unreachable);
    } finally {
      client.close();
    }
  }

  static Future<String> _read(
    http.Client client,
    Uri url,
    String? token,
  ) async {
    final request = http.Request('GET', url)
      ..headers['accept'] = 'application/json';
    if (token != null) request.headers['authorization'] = 'Bearer $token';

    final response = await client.send(request);
    switch (response.statusCode) {
      case 200:
        break;
      case >= 300 && < 400:
        throw const MealieException(MealieError.redirected);
      case 401 || 403:
        throw const MealieException(MealieError.unauthorized);
      case 404:
        throw const _NotFound();
      case 408 || 429 || >= 500:
        throw const MealieException(MealieError.serverError);
      default:
        throw const MealieException(MealieError.notMealie);
    }
    // For a path it does not know, Mealie gives its web page and a 200.
    final type = response.headers['content-type'] ?? '';
    if (!type.toLowerCase().contains('json')) {
      throw const MealieException(MealieError.notMealie);
    }

    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > maxReplyBytes) {
        throw const MealieException(MealieError.tooLarge);
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }
}

/// A 404. For a recipe it means that the recipe is gone, anywhere else that
/// this is not Mealie's API.
class _NotFound extends MealieException {
  const _NotFound() : super(MealieError.notMealie);
}
