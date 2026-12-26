import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/domain/entity/daily_totals_status_entity.dart';

import 'daily_totals_harness.dart';

void main() {
  group('an address', () {
    test('needs a scheme and a host, and carries no password', () {
      for (final typed in [
        '',
        '   ',
        '192.168.1.5:8080',
        'dash.lan/totals',
        'ftp://dash.lan/x',
        'http://',
        'https:///path',
        'http://user:pass@dash.lan/x',
        'http://[::1',
      ]) {
        expect(DailyTotalsTarget.parseUrl(typed), isNull, reason: typed);
      }
    });

    test('keeps path and query, and shows only host and port', () {
      final url = DailyTotalsTarget.parseUrl(
        ' http://192.168.1.5:8123/api/webhook/abc?k=1#top ',
      )!;
      expect('$url', 'http://192.168.1.5:8123/api/webhook/abc?k=1');
      expect(DailyTotalsTarget(url: url).host, '192.168.1.5:8123');
      expect(DailyTotalsTarget(url: url).isEncrypted, isFalse);
    });
  });

  test('a secret must fit into a header', () {
    expect(DailyTotalsTarget.isValidSecret('aZ9_-.~+/='), isTrue);
    for (final secret in ['', 'two words', 'line\nbreak', 'Schlüssel']) {
      expect(DailyTotalsTarget.isValidSecret(secret), isFalse, reason: secret);
    }
  });

  group('the keystore', () {
    late MemoryKeystore keystore;
    late DailyTotalsTargetStorage storage;

    setUp(() {
      keystore = MemoryKeystore();
      storage = DailyTotalsTargetStorage(keystore);
    });

    test('keeps one address and secret per profile', () async {
      final a = DailyTotalsTarget(
        url: Uri.parse('https://a.example/x'),
        secret: 'sa',
      );
      await storage.write('a', a);
      await storage.write(
        'b',
        DailyTotalsTarget(url: Uri.parse('https://b.example/x')),
      );

      expect((await storage.read('a'))!.url, a.url);
      expect((await storage.read('a'))!.secret, 'sa');
      expect((await storage.read('b'))!.secret, isNull);

      await storage.delete('a');
      expect(await storage.read('a'), isNull);
      expect(await storage.read('b'), isNotNull);
    });

    test('reads anything broken as nothing stored', () async {
      await storage.write(
        'a',
        DailyTotalsTarget(url: Uri.parse('https://a.example')),
      );
      final key = keystore.store.keys.single;
      for (final broken in ['', 'x', '[]', '{}', '{"url":3}', '{"url":"x"}']) {
        keystore.store[key] = broken;
        expect(await storage.read('a'), isNull, reason: broken);
      }
    });
  });

  group('the stored state', () {
    test('survives a round trip', () {
      final state = DailyTotalsStatusEntity(
        enabled: true,
        lastSuccess: DateTime(2026, 12, 24, 18),
        lastError: DailyTotalsError.timeout,
        pending: const {'2026-12-24', '2026-12-23'},
      );
      expect(DailyTotalsStatusEntity.fromStored(true, state.toStored()), state);
    });

    test('is off and empty for a profile that predates it', () {
      expect(
        DailyTotalsStatusEntity.fromStored(null, null),
        const DailyTotalsStatusEntity(),
      );
      expect(
        DailyTotalsStatusEntity.fromStored(null, const {
          'pending': '2026-12-24',
        }),
        const DailyTotalsStatusEntity(),
      );
      expect(const DailyTotalsStatusEntity(enabled: true).toStored(), isNull);
    });

    test('ignores what it cannot read', () {
      final state = DailyTotalsStatusEntity.fromStored(true, const {
        'lastSuccess': 'yesterday',
        'error': 'from_a_newer_build',
        'pending': ',2026-12-24,x,2026-1-1',
      });
      expect(state.lastSuccess, isNull);
      expect(state.lastError, DailyTotalsError.failed);
      expect(state.pending, {'2026-12-24'});
    });
  });
}
