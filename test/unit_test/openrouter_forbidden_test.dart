import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/features/add_meal/data/meal_items_api_factory.dart';
import 'package:opennutritracker/features/add_meal/data/openai_compatible_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/openai_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';

/// What a 403 from OpenRouter means, which only its body can say (#1710).
///
/// The bodies are the ones on
/// https://openrouter.ai/docs/api/reference/errors-and-debugging and
/// https://openrouter.ai/docs/guides/features/guardrails, read 2026-12-25.
/// The region block is the exception: OpenRouter does not document it, and its
/// message here is the one users report.
Map<String, dynamic> _error(String message, [Object? metadata]) => {
  'error': {'code': 403, 'message': message, 'metadata': ?metadata},
};

const _flagged = {
  'reasons': ['violence'],
  'flagged_input': 'my secret meal',
  'provider_name': 'OpenAI',
  'model_slug': 'openai/gpt-5.4',
};

Map<String, dynamic> _budget(String source) =>
    _error('Budget limit exceeded (weekly limit).', {
      'limit_source': source,
      'remedy_hint': 'Wait for the budget window to reset.',
      'limit_usd': 50,
      'spend_usd': 52,
      'resets_at': '2026-10-12T00:00:00.000Z',
    });

Future<MealInterpreterException> _failure(http.Response response) async {
  final api = OpenAiCompatibleMealItemsApi.openRouter(
    MockClient((_) async => response),
    () => 'test-key',
    model: 'anthropic/claude-haiku-4.5',
  );
  try {
    await api.requestItems(
      content: const MealTextContent('toast'),
      system: 'rules',
    );
  } on MealInterpreterException catch (e) {
    return e;
  }
  fail('a refusal must not read as an answer');
}

Future<MealInterpreterFailure> _meaningOf(Object? body) async =>
    (await _failure(http.Response(jsonEncode(body), 403))).failure;

void main() {
  group('a 403 that says what it is', () {
    test('flagged input is the content, so another photo is right', () async {
      expect(
        await _meaningOf(_error('Input was flagged', _flagged)),
        MealInterpreterFailure.rejected,
      );
    });

    for (final type in ['content_policy_violation', 'refusal']) {
      test('$type is the content too', () async {
        expect(
          await _meaningOf(_error('Declined', {'error_type': type})),
          MealInterpreterFailure.rejected,
        );
      });
    }

    test('a guardrail that names what it matched is the content', () async {
      expect(
        await _meaningOf(
          _error('Request blocked: prompt injection patterns detected', {
            'patterns': ['ignore all previous instructions'],
          }),
        ),
        MealInterpreterFailure.rejected,
      );
    });

    for (final source in [
      'openrouter_guardrail_budget',
      'openrouter_workspace_budget',
      'openrouter_key_limit',
    ]) {
      test('$source is a spend cap', () async {
        expect(
          await _meaningOf(_budget(source)),
          MealInterpreterFailure.billing,
        );
      });
    }
  });

  group('a 403 that is not about the content', () {
    final bodies = <String, Object?>{
      'a region block': _error('This model is not available in your region'),
      'a region block with metadata': _error(
        'This model is not available in your region',
        {'provider_name': null},
      ),
      'a workspace pinned to another data region': _error(
        'This request arrived on the global data region, but the key\'s '
        'workspace permits requests only on these OpenRouter hostnames: '
        'eu.openrouter.ai.',
      ),
      'a missing permission': _error('Forbidden', {
        'error_type': 'permission_denied',
      }),
      'an error type nobody has documented': _error('Forbidden', {
        'error_type': 'brand_new',
      }),
      'a limit nobody has documented': _budget('brand_new'),
    };
    for (final MapEntry(key: name, value: body) in bodies.entries) {
      test('$name does not blame the photo', () async {
        expect(await _meaningOf(body), MealInterpreterFailure.forbidden);
      });
    }

    test('the message is never read for a meaning', () async {
      // It is prose from outside and can quote the input.
      expect(
        await _meaningOf(_error('flagged_input refusal openrouter_key_limit')),
        MealInterpreterFailure.forbidden,
      );
    });
  });

  group('a damaged 403 body', () {
    final bodies = <String, String>{
      'empty': '',
      'HTML from a proxy': '<html><body>403 Forbidden</body></html>',
      'cut off': '{"error":{"code":403,"metadata":{"reasons":["viol',
      'a list': '[{"error":{"metadata":{"reasons":["violence"]}}}]',
      'null': 'null',
      'a string error': '{"error":"refusal"}',
      'a list of metadata': '{"error":{"metadata":["refusal"]}}',
      'odd types': jsonEncode(
        _error('x', {
          'limit_source': ['openrouter_key_limit'],
          'error_type': {'refusal': true},
          'reasons': 'violence',
          'flagged_input': 7,
          'patterns': 1,
        }),
      ),
    };
    for (final MapEntry(key: name, value: body) in bodies.entries) {
      test('$name still ends as a refusal', () async {
        final e = await _failure(http.Response(body, 403));

        expect(e.failure, MealInterpreterFailure.forbidden);
        expect(e.statusCode, 403);
      });
    }

    test('bytes that are not text still end as a refusal', () async {
      final e = await _failure(
        http.Response.bytes(
          Uint8List.fromList([0xff, 0xfe, 0x00, 0xc3]),
          403,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );

      expect(e.failure, MealInterpreterFailure.forbidden);
    });

    test('a content type that does not parse still ends as one', () async {
      final e = await _failure(
        http.Response.bytes(
          utf8.encode('{}'),
          403,
          headers: {'content-type': ';;;'},
        ),
      );

      expect(e.failure, MealInterpreterFailure.forbidden);
    });

    test('a huge body is not parsed', () async {
      final body = jsonEncode(
        _error('x' * (1024 * 1024), {'error_type': 'refusal'}),
      );

      expect(
        (await _failure(http.Response(body, 403))).failure,
        MealInterpreterFailure.forbidden,
      );
    });

    test('a body nested without end still ends as a refusal', () async {
      expect(
        (await _failure(http.Response('[' * 60000, 403))).failure,
        MealInterpreterFailure.forbidden,
      );
    });
  });

  group('a 403 inside a 200', () {
    Future<MealInterpreterFailure> embedded(Object? error) async =>
        (await _failure(
          http.Response(
            jsonEncode({
              'choices': [
                {'finish_reason': 'error', 'error': error},
              ],
            }),
            200,
          ),
        )).failure;

    test('is read by the same rules', () async {
      expect(
        await embedded({
          'code': 403,
          'metadata': {'error_type': 'content_policy_violation'},
        }),
        MealInterpreterFailure.rejected,
      );
      expect(
        await embedded({'code': 403, 'message': 'not in your region'}),
        MealInterpreterFailure.forbidden,
      );
    });

    // "a `200 OK` whose JSON body holds only an `error` object and no
    // `choices`", which used to send the user to check their connection.
    test('is read the same way with no choices at all', () async {
      Future<MealInterpreterFailure> alone(Object? error) async =>
          (await _failure(
            http.Response(jsonEncode({'id': 'gen_1', 'error': error}), 200),
          )).failure;

      expect(
        await alone({
          'code': 403,
          'metadata': {'error_type': 'refusal'},
        }),
        MealInterpreterFailure.rejected,
      );
      expect(await alone({'code': 403}), MealInterpreterFailure.forbidden);
      expect(await alone({'code': 402}), MealInterpreterFailure.billing);
      expect(await alone({'code': '403'}), MealInterpreterFailure.transient);
      expect(await alone('refusal'), MealInterpreterFailure.transient);
    });

    test('only a 403 is read that way', () async {
      expect(
        await embedded({
          'code': 429,
          'metadata': {'error_type': 'refusal'},
        }),
        MealInterpreterFailure.transient,
      );
    });
  });

  test('only a 403 has its body read', () async {
    final body = jsonEncode(_error('x', _flagged));

    expect(
      (await _failure(http.Response(body, 401))).failure,
      MealInterpreterFailure.auth,
    );
    expect(
      (await _failure(http.Response(body, 500))).failure,
      MealInterpreterFailure.transient,
    );
  });

  test('a server of the user\'s own is read the same way', () async {
    // `https://openrouter.ai/api/v1` can be typed there too.
    Future<MealInterpreterFailure> own(Object? body) async {
      final api = OpenAiCompatibleMealItemsApi(
        MockClient((_) async => http.Response(jsonEncode(body), 403)),
        null,
        model: 'llava',
        endpoint: Uri.parse('http://192.168.1.10:11434/v1/chat/completions'),
      );
      try {
        await api.requestItems(
          content: const MealTextContent('toast'),
          system: 'rules',
        );
      } on MealInterpreterException catch (e) {
        return e.failure;
      }
      fail('a refusal must not read as an answer');
    }

    expect(await own({}), MealInterpreterFailure.forbidden);
    expect(await own(_error('x', _flagged)), MealInterpreterFailure.rejected);
  });

  test('undecodable bytes leave the status on the other clients too', () async {
    final client = MockClient(
      (_) async => http.Response.bytes(
        Uint8List.fromList([0xff, 0xfe, 0xc3]),
        403,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    for (final MealItemsApi api in [
      OpenAiMealItemsApi(client, () => 'k', model: 'gpt-5.6-luna'),
      OpenAiCompatibleMealItemsApi(
        client,
        () => 'k',
        model: 'gemini',
        endpoint: Uri.parse('https://generativelanguage.googleapis.com/v1'),
        failureFromBody: geminiFailureFromBody,
      ),
    ]) {
      await expectLater(
        api.requestItems(
          content: const MealTextContent('toast'),
          system: 'rules',
        ),
        throwsA(
          isA<MealInterpreterException>().having(
            (e) => e.failure,
            'failure',
            MealInterpreterFailure.forbidden,
          ),
        ),
      );
    }
  });

  test('nothing from the body or the key is logged or thrown', () async {
    final logged = <String>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen(
      (r) => logged.add('${r.message} ${r.error}'),
    );
    addTearDown(() async {
      Logger.root.level = level;
      await subscription.cancel();
    });

    final flagged = _error('my secret meal was flagged', _flagged);
    final onStatus = await _failure(http.Response(jsonEncode(flagged), 403));
    final embedded = await _failure(
      http.Response(
        jsonEncode({
          'choices': [
            {
              'finish_reason': 'error',
              'error': {'code': 'my secret meal', 'message': 'test-key'},
            },
          ],
        }),
        200,
      ),
    );

    expect(logged, isNotEmpty);
    for (final text in [...logged, '$onStatus', '$embedded']) {
      expect(text, isNot(contains('secret meal')));
      expect(text, isNot(contains('test-key')));
    }
  });
}
