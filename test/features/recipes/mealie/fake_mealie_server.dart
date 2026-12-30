import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A Mealie server on this machine. Its replies have the shape of Mealie
/// 3.33's schemas (`schema/response/pagination.py`, `schema/recipe/`). They
/// were put together by hand, not recorded from a running server.
class FakeMealieServer {
  final HttpServer _server;
  final requests = <({String path, Map<String, String> query, String? auth})>[];

  String token = 'good-token';
  String version = 'v3.33.0';
  List<Map<String, dynamic>> recipes = [];

  /// Replaces the answer to a path.
  final overrides = <String, FutureOr<void> Function(HttpResponse)>{};

  FakeMealieServer._(this._server) {
    _server.listen((request) async {
      final path = request.uri.path;
      requests.add((
        path: path,
        query: request.uri.queryParameters,
        auth: request.headers.value('authorization'),
      ));
      final response = request.response;
      try {
        if (overrides[path] case final override?) {
          await override(response);
        } else {
          _answer(
            path,
            request.uri.queryParameters,
            requests.last.auth,
            response,
          );
        }
        await response.close();
      } on Exception {
        // The app hung up first.
      }
    });
  }

  static Future<FakeMealieServer> start([SecurityContext? tls]) async {
    final loopback = InternetAddress.loopbackIPv4;
    return FakeMealieServer._(
      tls == null
          ? await HttpServer.bind(loopback, 0)
          : await HttpServer.bindSecure(loopback, 0, tls),
    );
  }

  int get port => _server.port;
  Uri get url => Uri.parse('http://127.0.0.1:$port');
  Future<void> stop() => _server.close(force: true);

  void _answer(
    String path,
    Map<String, String> query,
    String? auth,
    HttpResponse response,
  ) {
    if (path == '/api/app/about') {
      return json(response, {
        'production': true,
        'version': version,
        'demoStatus': false,
        'allowSignup': false,
      });
    }
    if (!path.startsWith('/api/recipes')) return html(response);
    if (auth != 'Bearer $token') {
      response.headers.set('www-authenticate', 'Bearer');
      return json(response, {
        'detail': 'Could not validate credentials',
      }, status: 401);
    }
    if (path == '/api/recipes') {
      final search = (query['search'] ?? '').toLowerCase();
      final found = [
        for (final recipe in recipes)
          if ('${recipe['name']}'.toLowerCase().contains(search)) recipe,
      ];
      final page = int.parse(query['page'] ?? '1');
      final perPage = int.parse(query['perPage'] ?? '50');
      final pages = (found.length / perPage).ceil();
      return json(response, {
        'page': page,
        'per_page': perPage,
        'total': found.length,
        'total_pages': pages,
        'items': [
          for (final recipe in found.skip((page - 1) * perPage).take(perPage))
            {...recipe}
              ..remove('recipeIngredient')
              ..remove('nutrition'),
        ],
        'next': page < pages ? '/recipes?page=${page + 1}' : null,
        'previous': null,
      });
    }
    final slug = Uri.decodeComponent(path.split('/').last);
    final recipe = recipes.where((r) => r['slug'] == slug).firstOrNull;
    if (recipe == null) {
      return json(response, {
        'detail': {'message': 'No Entry Found', 'error': true},
      }, status: 404);
    }
    json(response, recipe);
  }

  static void json(HttpResponse response, Object? body, {int status = 200}) {
    response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
  }

  /// What Mealie's own web page gives for a path it does not know.
  static void html(HttpResponse response, {int status = 200}) {
    response
      ..statusCode = status
      ..headers.contentType = ContentType.html
      ..write('<!doctype html><title>Mealie</title>');
  }
}

/// A recipe as `GET /api/recipes/{slug}` gives it.
Map<String, dynamic> mealieRecipe(
  String name, {
  String? slug,
  List<Map<String, dynamic>>? ingredients,
  double servings = 4,
  String? yieldText,
}) => {
  'id': '6f1c2f0e-8a55-4b0e-9d0a-0d5f0c1b2a31',
  'name': name,
  'slug': slug ?? name.toLowerCase().replaceAll(' ', '-'),
  'image': 'aB3d',
  'recipeServings': servings,
  'recipeYieldQuantity': 0.0,
  'recipeYield': yieldText,
  'description': 'About $name',
  'tags': <Object>[],
  'orgURL': 'https://example.com/recipe',
  'recipeIngredient':
      ingredients ??
      [
        mealieIngredient(quantity: 200, unit: 'gram', food: 'flour'),
        mealieIngredient(note: '1 pinch of salt'),
      ],
  'nutrition': {'calories': '320', 'fatContent': '10.5'},
  'settings': {'public': true, 'showNutrition': true},
};

Map<String, dynamic> mealieIngredient({
  double quantity = 0,
  String? unit,
  String? food,
  String note = '',
  String? title,
  Map<String, dynamic>? recipe,
}) => {
  'quantity': quantity,
  'unit': unit == null ? null : {'name': unit, 'abbreviation': ''},
  'food': food == null ? null : {'name': food},
  'referencedRecipe': recipe,
  'note': note,
  'display': '$quantity',
  'title': title,
  'originalText': null,
};
