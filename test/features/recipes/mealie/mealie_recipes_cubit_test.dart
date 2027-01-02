import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/mealie_recipes_cubit.dart';

import '../../settings/daily_totals/daily_totals_harness.dart';
import 'fake_mealie_client.dart';

void main() {
  late MemoryKeystore keystore;
  late MealieConnectionStorage storage;
  late FakeMealieClient client;
  late MealieRecipesCubit cubit;

  setUp(() async {
    keystore = MemoryKeystore();
    storage = MealieConnectionStorage(keystore);
    client = FakeMealieClient()..names.addAll(['A', 'B', 'BB', 'C', 'D']);
    await storage.write(
      'p',
      MealieConnection(url: Uri.parse('https://m.example'), token: 't0ken'),
    );
    cubit = MealieRecipesCubit(storage, client, 'p');
  });
  tearDown(() => cubit.close());

  List<String> names() => [for (final r in cubit.state.recipes) r.name];

  test('without a connection it asks for one and contacts nobody', () async {
    await storage.delete('p');
    await pumpEventQueue();
    await cubit.connect();
    expect(cubit.state.status, MealieListStatus.notConnected);
    expect(client.searches, isEmpty);
  });

  test('another profile\'s connection is not used', () async {
    final other = MealieRecipesCubit(storage, client, 'q');
    addTearDown(other.close);
    await other.connect();
    expect(other.state.status, MealieListStatus.notConnected);
  });

  test('a keystore that cannot be read is like no connection', () async {
    keystore.broken = true;
    await cubit.connect();
    expect(cubit.state.status, MealieListStatus.notConnected);
  });

  test('shows the first page and adds the next ones', () async {
    await cubit.connect();
    expect(cubit.state.status, MealieListStatus.ready);
    expect(names(), ['A', 'B']);
    expect((cubit.state.total, cubit.state.hasMore), (5, true));

    await cubit.loadMore();
    await cubit.loadMore();
    expect(names(), ['A', 'B', 'BB', 'C', 'D']);
    expect(cubit.state.hasMore, isFalse);

    await cubit.loadMore();
    expect(client.searches, [('', 1), ('', 2), ('', 3)]);
  });

  test('a recipe that moved to the next page is listed once', () async {
    await cubit.connect();
    client.names.insert(0, '0');
    await cubit.loadMore();
    expect(names(), ['A', 'B', 'BB']);
  });

  test('asking for more twice loads one page', () async {
    await cubit.connect();
    await Future.wait([cubit.loadMore(), cubit.loadMore()]);
    expect(names(), ['A', 'B', 'BB', 'C']);
  });

  test('a failed next page keeps the list and can be repeated', () async {
    await cubit.connect();
    client.listError = MealieError.timeout;
    await cubit.loadMore();
    expect(names(), ['A', 'B']);
    expect(cubit.state.status, MealieListStatus.ready);
    expect(cubit.state.error, MealieError.timeout);
    expect(cubit.state.isLoadingMore, isFalse);

    client.listError = null;
    await cubit.loadMore();
    expect(names(), ['A', 'B', 'BB', 'C']);
    expect(cubit.state.error, isNull);
  });

  test('a failed first page says why and can be repeated', () async {
    client.listError = MealieError.unauthorized;
    await cubit.connect();
    expect(cubit.state.status, MealieListStatus.failed);
    expect(cubit.state.error, MealieError.unauthorized);

    client.listError = null;
    await cubit.retry();
    expect(names(), ['A', 'B']);
    expect(cubit.state.error, isNull);
  });

  test('a search replaces the list, and pages within itself', () async {
    client.pageSize = 1;
    await cubit.connect();
    await cubit.search('B');
    expect(names(), ['B']);
    await cubit.loadMore();
    expect(names(), ['B', 'BB']);
    expect(client.searches.last, ('B', 2));
  });

  test('a search typed while the keystore is read is kept', () async {
    final connecting = cubit.connect();
    await cubit.search('C');
    await connecting;
    expect(names(), ['C']);
    expect(client.searches, [('C', 1)]);
  });

  test('the same search, spaces aside, is not repeated', () async {
    await cubit.connect();
    await cubit.search('B');
    await cubit.search(' B ');
    expect(client.searches, hasLength(2));
  });

  test('a slow answer does not replace a newer one', () async {
    await cubit.connect();
    client.gates['A'] = Completer();
    final slow = cubit.search('A');
    await cubit.search('C');
    client.gates['A']!.complete();
    await slow;
    expect(names(), ['C']);
    expect(cubit.state.query, 'C');
  });

  test('a next page that lands after a new search is dropped', () async {
    await cubit.connect();
    client.gates[''] = Completer();
    final more = cubit.loadMore();
    await cubit.search('C');
    client.gates['']!.complete();
    await more;
    expect(names(), ['C']);
    expect(cubit.state.isLoadingMore, isFalse);
  });

  test('a stored or removed connection replaces the old one at once', () async {
    await cubit.connect();
    final other = MealieConnection(
      url: Uri.parse('https://n.example'),
      token: 'new',
    );
    await storage.write('q', other);
    await pumpEventQueue();
    expect(client.tokens, ['t0ken']);

    await storage.write('p', other);
    await pumpEventQueue();
    expect(client.tokens, ['t0ken', 'new']);

    await storage.delete('p');
    await pumpEventQueue();
    expect(cubit.state.status, MealieListStatus.notConnected);
    expect(names(), isEmpty);
    await cubit.search('B');
    expect(client.tokens, ['t0ken', 'new']);
  });

  test('a search does not bring a removed connection back', () async {
    await cubit.connect();
    await storage.delete('p');
    final reading = cubit.connect();
    await cubit.search('B');
    await reading;
    await pumpEventQueue();
    expect(cubit.state.status, MealieListStatus.notConnected);
    expect(client.searches, [('', 1)]);
  });

  test('the search outlives a removed connection', () async {
    await cubit.connect();
    await cubit.search('B');
    final connection = (await storage.read('p'))!;
    await storage.delete('p');
    await pumpEventQueue();
    await storage.write('p', connection);
    await pumpEventQueue();
    expect(cubit.state.query, 'B');
    expect(names(), ['B', 'BB']);
  });

  test('a recipe of a removed connection is dropped', () async {
    await cubit.connect();
    client
      ..recipeGate = Completer()
      ..content = const RecipeFileContent(recipes: [], problems: []);
    final good = cubit.open(cubit.state.recipes.first);
    await storage.delete('p');
    await pumpEventQueue();
    client.recipeGate!.complete();
    expect(await good, isNull);
  });

  test('so is the failure to read one', () async {
    await cubit.connect();
    client
      ..recipeGate = Completer()
      ..recipeError = MealieError.unauthorized;
    final bad = cubit.open(cubit.state.recipes.first);
    await storage.delete('p');
    await pumpEventQueue();
    client.recipeGate!.complete();
    expect(await bad, isNull);
  });

  test('closing while a request runs is fine', () async {
    client.gates[''] = Completer();
    final loading = cubit.connect();
    await pumpEventQueue();
    await cubit.close();
    client.gates['']!.complete();
    await loading;
  });

  test('the state names neither address nor token', () async {
    await cubit.connect();
    expect('${cubit.state}', isNot(contains('m.example')));
    expect('${cubit.state}', isNot(contains('t0ken')));
  });
}
