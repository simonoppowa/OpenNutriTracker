import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';

import '../../settings/daily_totals/daily_totals_harness.dart';

void main() {
  group('a typed address', () {
    test('needs a scheme and a host, and carries no password', () {
      for (final typed in [
        '',
        '192.168.1.5:9925',
        'mealie.lan',
        'ftp://mealie.lan',
        'http://',
        'https://user:pass@mealie.lan',
      ]) {
        expect(MealieConnection.parseUrl(typed), isNull, reason: typed);
      }
    });

    test('is cut down to where Mealie itself lives', () {
      for (final (typed, base) in [
        ('http://192.168.1.5:9925', 'http://192.168.1.5:9925'),
        (' https://mealie.example/ ', 'https://mealie.example'),
        ('https://mealie.example/g/home', 'https://mealie.example'),
        (
          'https://mealie.example/g/home/r/bread?x=1#top',
          'https://mealie.example',
        ),
        ('https://mealie.example/login', 'https://mealie.example'),
        ('https://mealie.example/api/', 'https://mealie.example'),
        ('https://mealie.example/api/recipes', 'https://mealie.example'),
        // Where the token is made.
        (
          'https://mealie.example/user/profile/api-tokens',
          'https://mealie.example',
        ),
        (
          'https://mealie.example/admin/site-settings',
          'https://mealie.example',
        ),
        ('https://mealie.example/household/mealplan', 'https://mealie.example'),
        ('https://home.example/group-3/user', 'https://home.example/group-3'),
        ('https://home.example/mealie/', 'https://home.example/mealie'),
        ('https://home.example/mealie/g/home', 'https://home.example/mealie'),
        ('https://home.example/blog', 'https://home.example/blog'),
        ('http://[fe80::1]:9925/', 'http://[fe80::1]:9925'),
      ]) {
        expect('${MealieConnection.parseUrl(typed)}', base, reason: typed);
      }
    });
  });

  test('a connection names neither its address nor its token', () {
    final connection = MealieConnection(
      url: Uri.parse('https://mealie.example'),
      token: 't0ken',
    );
    expect('$connection', isNot(contains('mealie.example')));
    expect('$connection', isNot(contains('t0ken')));
  });

  group('the keystore', () {
    late MemoryKeystore keystore;
    late MealieConnectionStorage storage;

    setUp(() {
      keystore = MemoryKeystore();
      storage = MealieConnectionStorage(keystore);
    });

    MealieConnection connection(String host, String token) =>
        MealieConnection(url: Uri.parse('https://$host'), token: token);

    test('keeps one address and token per profile', () async {
      await storage.write('a', connection('a.example', 'ta'));
      await storage.write('b', connection('b.example', 'tb'));

      expect(keystore.store, hasLength(2));
      expect('${(await storage.read('a'))!.url}', 'https://a.example');
      expect((await storage.read('a'))!.token, 'ta');

      await storage.delete('a');
      expect(await storage.read('a'), isNull);
      expect((await storage.read('b'))!.token, 'tb');
    });

    test('does not share an entry with the daily totals', () async {
      await storage.write('a', connection('a.example', 'ta'));
      expect(keystore.store.keys.single, isNot(contains('DailyTotals')));
    });

    test('reads anything broken as nothing stored', () async {
      await storage.write('a', connection('a.example', 'ta'));
      final key = keystore.store.keys.single;
      for (final broken in [
        '',
        'x',
        '[]',
        '{}',
        '{"url":3,"token":"t"}',
        '{"url":"x","token":"t"}',
        '{"url":"https://a.example"}',
        '{"url":"https://a.example","token":7}',
        '{"url":"https://a.example","token":"two words"}',
      ]) {
        keystore.store[key] = broken;
        expect(await storage.read('a'), isNull, reason: broken);
      }
    });
  });
}
