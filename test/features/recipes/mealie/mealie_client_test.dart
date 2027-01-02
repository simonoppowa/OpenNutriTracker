import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';

import 'fake_mealie_server.dart';

/// Against servers on this machine only.
void main() {
  late FakeMealieServer server;

  setUp(() async => server = await FakeMealieServer.start());
  tearDown(() => server.stop());

  Matcher failsWith(MealieError error) =>
      throwsA(isA<MealieException>().having((e) => e.error, 'error', error));

  MealieConnection connection({Uri? url, String? token}) =>
      MealieConnection(url: url ?? server.url, token: token ?? server.token);

  final client = MealieClient(timeout: const Duration(seconds: 5));

  void answer(String path, FutureOr<void> Function(HttpResponse) reply) =>
      server.overrides[path] = reply;

  group('looking for Mealie', () {
    test('reads the version without showing the token', () async {
      expect(await client.readVersion(server.url), 'v3.33.0');
      expect(server.requests.single.path, '/api/app/about');
      expect(server.requests.single.auth, isNull);
    });

    test('keeps a path in front of the API', () async {
      answer(
        '/mealie/api/app/about',
        (r) => FakeMealieServer.json(r, {'version': 'v3.0.0'}),
      );
      final url = server.url.replace(path: '/mealie');
      expect(await client.readVersion(url), 'v3.0.0');
    });

    test('takes every release since 1.0 and the unnumbered builds', () async {
      for (final version in [
        'v1.0.0',
        '3.1.0',
        'v12.4.1',
        'nightly',
        'develop',
      ]) {
        server.version = version;
        expect(await client.readVersion(server.url), version);
      }
    });

    test('refuses a version from before 1.0', () async {
      for (final version in ['v0.5.6', '0.4.3']) {
        server.version = version;
        await expectLater(
          client.readVersion(server.url),
          failsWith(MealieError.unsupportedVersion),
        );
      }
    });

    test('is not misled by other servers', () async {
      for (final reply in <void Function(HttpResponse)>[
        FakeMealieServer.html,
        (r) => FakeMealieServer.html(r, status: 404),
        (r) => FakeMealieServer.html(r, status: 401),
        (r) => FakeMealieServer.json(r, {'detail': 'Not Found'}, status: 404),
        (r) => FakeMealieServer.json(r, {'status': 'ok'}),
        (r) => FakeMealieServer.json(r, {'version': 4}),
        (r) => FakeMealieServer.json(r, ['v3.0.0']),
        (r) => FakeMealieServer.json(r, null),
        (r) => r.statusCode = 204,
      ]) {
        answer('/api/app/about', reply);
        await expectLater(
          client.readVersion(server.url),
          failsWith(MealieError.notMealie),
        );
      }
    });
  });

  group('the token', () {
    test('goes along as a bearer token', () async {
      await client.checkToken(connection());
      expect(server.requests.single.path, '/api/recipes');
      expect(server.requests.single.auth, 'Bearer good-token');
    });

    test('that is wrong or expired is named as the cause', () async {
      await expectLater(
        client.checkToken(connection(token: 'old')),
        failsWith(MealieError.unauthorized),
      );
      await expectLater(
        client.recipe(connection(token: 'old'), 'bread'),
        failsWith(MealieError.unauthorized),
      );
      answer(
        '/api/recipes',
        (r) => FakeMealieServer.json(r, {'detail': 'no'}, status: 403),
      );
      await expectLater(
        client.checkToken(connection()),
        failsWith(MealieError.unauthorized),
      );
    });

    test('does not follow a redirect, to another host or the same', () async {
      final other = await FakeMealieServer.start();
      addTearDown(other.stop);
      for (final to in ['${other.url}/api/recipes', '/login']) {
        for (final status in [301, 302, 303, 307, 308]) {
          answer('/api/recipes', (r) {
            r.statusCode = status;
            r.headers.set('location', to);
          });
          await expectLater(
            client.recipes(connection()),
            failsWith(MealieError.redirected),
          );
        }
      }
      expect(other.requests, isEmpty);
      expect(server.requests.map((r) => r.path).toSet(), {'/api/recipes'});
    });

    test('is not sent by http to a public address', () async {
      for (final (url, names) in [
        ('http://203.0.113.7:9925', <String, String>{}),
        ('http://mealie.example', {'mealie.example': '203.0.113.7'}),
      ]) {
        final guarded = MealieClient(
          guard: PlaintextDestinationGuard(
            lookup: (host) async => [InternetAddress(names[host]!)],
          ),
        );
        await expectLater(
          guarded.recipes(connection(url: Uri.parse(url))),
          failsWith(MealieError.insecureDestination),
        );
      }
    });
  });

  group('the list', () {
    test('comes in pages, sorted by name', () async {
      server.recipes = [
        for (var i = 0; i < MealieClient.pageSize + 5; i++)
          mealieRecipe('Recipe $i'),
      ];
      final first = await client.recipes(connection());
      expect(first.recipes, hasLength(MealieClient.pageSize));
      expect(first.recipes.first.name, 'Recipe 0');
      expect(first.recipes.first.slug, 'recipe-0');
      expect(first.total, MealieClient.pageSize + 5);
      expect(first.hasMore, isTrue);

      final second = await client.recipes(connection(), page: 2);
      expect(second.recipes, hasLength(5));
      expect(second.hasMore, isFalse);

      final query = server.requests.last.query;
      expect(query['page'], '2');
      expect(query['perPage'], '${MealieClient.pageSize}');
      expect(query['orderBy'], 'name');
      expect(query['orderDirection'], 'asc');
      expect(query.containsKey('search'), isFalse);
    });

    test('is searched on the server', () async {
      server.recipes = [mealieRecipe('Bread'), mealieRecipe('Käse & Brot')];
      final found = await client.recipes(connection(), search: ' käse & ');
      expect(found.recipes.single.name, 'Käse & Brot');
      expect(server.requests.single.query['search'], 'käse &');
    });

    test('can be empty', () async {
      final page = await client.recipes(connection());
      expect(page.recipes, isEmpty);
      expect(page.total, 0);
      expect(page.hasMore, isFalse);
    });

    test('leaves out entries that cannot be opened', () async {
      answer(
        '/api/recipes',
        (r) => FakeMealieServer.json(r, {
          'page': 1,
          'total': 7,
          'total_pages': 1,
          'items': [
            null,
            'x',
            {'name': 'No slug'},
            {'name': 'Up', 'slug': '..'},
            {'name': 'Here', 'slug': '.'},
            {'name': null, 'slug': 'only-slug'},
            {'name': 'Lone \ud800 surrogate\n', 'slug': 'odd'},
          ],
        }),
      );
      final page = await client.recipes(connection());
      expect(page.recipes.map((r) => r.name), ['only-slug', 'Lone  surrogate']);
    });

    test('that is not one is reported, not guessed at', () async {
      for (final (reply, error) in <(void Function(HttpResponse), MealieError)>[
        (FakeMealieServer.html, MealieError.notMealie),
        (
          (r) => FakeMealieServer.json(r, {'detail': 'x'}, status: 404),
          MealieError.notMealie,
        ),
        ((r) => FakeMealieServer.json(r, {'items': 3}), MealieError.malformed),
        ((r) => FakeMealieServer.json(r, <Object>[]), MealieError.malformed),
        (
          (r) => r
            ..headers.contentType = ContentType.json
            ..write('{"items": ['),
          MealieError.malformed,
        ),
        (
          (r) => r
            ..headers.contentType = ContentType('application', 'json')
            ..add([0x22, 0xff, 0x22]),
          MealieError.malformed,
        ),
        (
          (r) => FakeMealieServer.json(r, {'detail': 'x'}, status: 500),
          MealieError.serverError,
        ),
        ((r) => FakeMealieServer.html(r, status: 502), MealieError.serverError),
        (
          (r) => FakeMealieServer.json(r, {'detail': 'x'}, status: 429),
          MealieError.serverError,
        ),
      ]) {
        answer('/api/recipes', reply);
        await expectLater(client.recipes(connection()), failsWith(error));
      }
    });
  });

  group('a recipe', () {
    test('is read into what the review takes', () async {
      server.recipes = [
        mealieRecipe('Bread', servings: 2, yieldText: '1 loaf'),
      ];
      final content = await client.recipe(connection(), 'bread');
      final recipe = content.recipes.single;
      expect(recipe.name, 'Bread');
      expect(recipe.ingredients, ['200 gram flour', '1 pinch of salt']);
      expect(recipe.servings, 2);
      expect(recipe.yieldText, '1 loaf');
      expect(recipe.nutrition!.kcal, 320);
      expect(server.requests.single.path, '/api/recipes/bread');
    });

    test('without servings has none', () async {
      server.recipes = [mealieRecipe('Bread', servings: 0)];
      final content = await client.recipe(connection(), 'bread');
      expect(content.recipes.single.servings, isNull);
    });

    test('without ingredients is a problem with its name', () async {
      server.recipes = [mealieRecipe('Bread', ingredients: [])];
      final content = await client.recipe(connection(), 'bread');
      expect(content.recipes, isEmpty);
      expect(content.problems.single.kind, RecipeFileProblemKind.noIngredients);
      expect(content.problems.single.name, 'Bread');
    });

    test('is asked for by its own name only', () async {
      server.recipes = [mealieRecipe('Odd', slug: 'a/../b?x=1#y')];
      await client.recipe(connection(), 'a/../b?x=1#y');
      expect(server.requests.single.path, startsWith('/api/recipes/a%2F'));
      expect(server.requests.single.query, isEmpty);
    });

    test('that is gone, or not a recipe, is reported', () async {
      await expectLater(
        client.recipe(connection(), 'gone'),
        failsWith(MealieError.recipeGone),
      );
      for (final body in <Object?>[
        null,
        <Object>[],
        {'name': 'Bread'},
        'x',
      ]) {
        answer('/api/recipes/x', (r) => FakeMealieServer.json(r, body));
        await expectLater(
          client.recipe(connection(), 'x'),
          failsWith(MealieError.malformed),
        );
      }
    });
  });

  group('the connection', () {
    test('that does not answer in time is given up', () async {
      final gate = Completer<void>();
      addTearDown(gate.complete);
      final hasty = MealieClient(timeout: const Duration(milliseconds: 300));
      answer('/api/recipes', (_) => gate.future);
      await expectLater(
        hasty.recipes(connection()),
        failsWith(MealieError.timeout),
      );
      // Headers at once, and then nothing.
      answer('/api/recipes', (r) async {
        r.headers.contentType = ContentType.json;
        r.write('{"items":');
        await r.flush();
        await gate.future;
      });
      await expectLater(
        hasty.recipes(connection()),
        failsWith(MealieError.timeout),
      );
    });

    test('to a closed port or an unknown name is unreachable', () async {
      final url = server.url;
      await server.stop();
      await expectLater(
        client.readVersion(url),
        failsWith(MealieError.unreachable),
      );
      final offline = MealieClient(
        guard: PlaintextDestinationGuard(
          lookup: (_) async => throw const SocketException('no such name'),
        ),
      );
      await expectLater(
        offline.readVersion(Uri.parse('http://mealie.lan')),
        failsWith(MealieError.unreachable),
      );
      await expectLater(
        client.readVersion(Uri.parse('http://127.0.0.1:99999')),
        failsWith(MealieError.unreachable),
      );
    });

    test('that breaks off halfway is unreachable', () async {
      answer('/api/recipes', (r) async {
        r.contentLength = 1000;
        r.headers.contentType = ContentType.json;
        final socket = await r.detachSocket();
        socket.write('{"items":');
        await socket.flush();
        socket.destroy();
      });
      await expectLater(
        client.recipes(connection()),
        failsWith(MealieError.unreachable),
      );
    });

    test('stops reading a reply that is too large', () async {
      const chunk = 256 * 1024;
      var sent = 0;
      answer('/api/recipes', (r) async {
        r.headers.contentType = ContentType.json;
        while (sent < 100 * 1024 * 1024) {
          r.add(List.filled(chunk, 0x20));
          sent += chunk;
          await r.flush();
        }
      });
      await expectLater(
        client.recipes(connection()),
        failsWith(MealieError.tooLarge),
      );
      expect(sent, lessThan(50 * 1024 * 1024));
    });

    test('counts what a compressed reply unpacks to', () async {
      answer('/api/recipes', (r) {
        r.headers
          ..contentType = ContentType.json
          ..set('content-encoding', 'gzip');
        r.add(gzip.encode(utf8.encode(' ' * (30 * 1024 * 1024))));
      });
      await expectLater(
        client.recipes(connection()),
        failsWith(MealieError.tooLarge),
      );
    });

    test('with a self-signed certificate is refused', () async {
      final dir = Directory.systemTemp.createTempSync('mealie_tls');
      addTearDown(() => dir.deleteSync(recursive: true));
      final made = await Process.run('openssl', [
        ...['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2'],
        ...['-subj', '/CN=127.0.0.1'],
        ...['-keyout', '${dir.path}/key.pem', '-out', '${dir.path}/cert.pem'],
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      final tls = await FakeMealieServer.start(
        SecurityContext()
          ..useCertificateChain('${dir.path}/cert.pem')
          ..usePrivateKey('${dir.path}/key.pem'),
      );
      addTearDown(tls.stop);
      final url = Uri.parse('https://127.0.0.1:${tls.port}');
      await expectLater(
        client.readVersion(url),
        failsWith(MealieError.certificate),
      );
      await expectLater(
        client.recipes(connection(url: url)),
        failsWith(MealieError.certificate),
      );
      expect(tls.requests, isEmpty);
    });

    test('names neither address nor token when it fails', () async {
      try {
        await client.recipes(connection(token: 's3cret'));
        fail('should have been refused');
      } on MealieException catch (e) {
        expect('$e', isNot(contains('127.0.0.1')));
        expect('$e', isNot(contains('s3cret')));
      }
    });
  });
}
