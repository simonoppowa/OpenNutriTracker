import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:opennutritracker/features/add_meal/data/anthropic_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_text_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_text_interpreter.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// Captures the outgoing request and replays a canned reply. Nothing in this
/// file touches the network.
class FakeClient extends http.BaseClient {
  final int status;
  final String body;
  final Object? throwOnSend;

  /// Never completes, standing in for a connection that stalls.
  final bool hangs;

  Map<String, dynamic>? sentBody;
  Map<String, String>? sentHeaders;

  FakeClient({
    this.status = 200,
    this.body = '{}',
    this.throwOnSend,
    this.hangs = false,
  });

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (throwOnSend != null) throw throwOnSend!;
    if (hangs) return Completer<http.StreamedResponse>().future;
    sentHeaders = request.headers;
    sentBody =
        jsonDecode((request as http.Request).body) as Map<String, dynamic>;
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      request: request,
    );
  }
}

/// A well-formed Messages reply carrying one forced tool call.
String toolReply(List<Map<String, dynamic>> items) => jsonEncode({
  'id': 'msg_1',
  'type': 'message',
  'role': 'assistant',
  'content': [
    {
      'type': 'tool_use',
      'id': 'tu_1',
      'name': 'log_meal_items',
      'input': {'items': items},
    },
  ],
});

/// The interpreter over the Anthropic wire format. The prompt is
/// provider-neutral, so these tests pin the Anthropic request shape; the
/// OpenRouter shape has its own file.
ModelMealTextInterpreter interpreterWith(
  FakeClient client, {
  Duration timeout = AnthropicMealItemsApi.defaultTimeout,
}) => ModelMealTextInterpreter(
  AnthropicMealItemsApi(client, () => 'test-key', timeout: timeout),
);

void main() {
  group('the request', () {
    test('forces the tool so the reply is always parseable', () async {
      final client = FakeClient(body: toolReply(const []));
      await interpreterWith(client).interpret('toast');

      expect(client.sentBody!['tool_choice'], {
        'type': 'tool',
        'name': 'log_meal_items',
      });
    });

    test('sends the key as a header and never in the body', () async {
      final client = FakeClient(body: toolReply(const []));
      await interpreterWith(client).interpret('toast');

      expect(client.sentHeaders!['x-api-key'], 'test-key');
      expect(client.sentHeaders!['anthropic-version'], isNotEmpty);
      expect(jsonEncode(client.sentBody), isNot(contains('test-key')));
    });

    test('pins the model rather than tracking a moving alias', () async {
      final client = FakeClient(body: toolReply(const []));
      await interpreterWith(client).interpret('toast');

      expect(client.sentBody!['model'], AnthropicMealItemsApi.defaultModel);
      expect(client.sentBody!['model'], isNot(contains('latest')));
    });

    test(
      'passes the locale so names come back in the search language',
      () async {
        final client = FakeClient(body: toolReply(const []));
        await interpreterWith(client).interpret('toast', localeCode: 'de');

        expect(client.sentBody!['system'], contains('de'));
      },
    );

    test(
      'asks for English queries where the search reads English names',
      () async {
        final client = FakeClient(body: toolReply(const []));
        await interpreterWith(
          client,
        ).interpret('dos huevos y una tostada', localeCode: 'es');

        expect(client.sentBody!['system'], contains('"es"'));
        expect(
          client.sentBody!['system'],
          contains('Write "query" in English'),
        );
      },
    );

    test('keeps the query in the user\'s language where translated names '
        'are searched', () async {
      final client = FakeClient(body: toolReply(const []));
      await interpreterWith(client).interpret('Toast', localeCode: 'de');

      expect(
        client.sentBody!['system'],
        isNot(contains('Write "query" in English')),
      );
    });

    test('does not call out at all for empty input', () async {
      final client = FakeClient(body: toolReply(const []));
      final result = await interpreterWith(client).interpret('   ');

      expect(client.sentBody, isNull);
      expect(result.items, isEmpty);
    });
  });

  group('the schema cannot carry nutrition', () {
    // The provenance guarantee for tier 1b is structural: the model has
    // nowhere to put a calorie. If someone adds a macro field to the tool
    // schema, this fails — which is the review question we want asked.
    test('exposes only the two names, quantity, unit and portion', () async {
      final client = FakeClient(body: toolReply(const []));
      await interpreterWith(client).interpret('toast');

      final schema =
          (client.sentBody!['tools'] as List).single as Map<String, dynamic>;
      final itemProps =
          (((schema['input_schema'] as Map)['properties'] as Map)['items']
                  as Map)['items']
              as Map;

      // `portion` joined the set in #864. It is a lookup key rather than a
      // measurement — the model names a portion, the gram weight comes from
      // the food's own record — so the provenance guarantee is unchanged.
      // Kept exact rather than loosened to "contains no macros", because
      // exact is what caught this addition and has to catch the next one.
      expect(((itemProps['properties']) as Map).keys.toSet(), {
        'query',
        'user_query',
        'quantity',
        'unit',
        'portion',
      });
      expect(itemProps['additionalProperties'], isFalse);
    });

    test('a macro smuggled into the reply is discarded, not stored', () async {
      // Even if a future model returns extra fields, ParsedMealItem has
      // nowhere to hold them, so they cannot reach the diary.
      final client = FakeClient(
        body: toolReply([
          {'query': 'toast', 'quantity': 100, 'unit': 'g', 'kcal': 265},
        ]),
      );

      final result = await interpreterWith(client).interpret('100g toast');

      final item = result.items.single;
      expect(item.query, 'toast');
      expect(item.quantity, 100);
      expect(item.unit, 'g');
      expect(item.toString(), isNot(contains('265')));
    });
  });

  group('the reply', () {
    test('maps items through to parsed items', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'toast', 'quantity': 100, 'unit': 'g'},
          {'query': 'eggs', 'quantity': 2},
          {'query': 'black coffee'},
        ]),
      );

      final result = await interpreterWith(client).interpret('anything');

      expect(result.items, hasLength(3));
      expect(result.items[1].quantity, 2);
      expect(result.items[1].unit, isNull);
      expect(result.items[2].quantity, isNull);
      expect(result.errors, isEmpty);
    });

    test('accepts a quantity written as a string or a decimal', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'milk', 'quantity': '1,5', 'unit': 'ml'},
          {'query': 'flour', 'quantity': 2.5, 'unit': 'g'},
        ]),
      );

      final result = await interpreterWith(client).interpret('anything');

      expect(result.items[0].quantity, 1.5);
      expect(result.items[1].quantity, 2.5);
    });

    test('a litre is converted, not silently downgraded', () async {
      // The model can now say `l`. Before the enum offered one it answered
      // `1.5 l milk` as 1.5 *ml* and kept the number.
      final client = FakeClient(
        body: toolReply([
          {'query': 'milk', 'quantity': 1.5, 'unit': 'l'},
        ]),
      );

      final result = await interpreterWith(client).interpret('1.5 l milk');

      expect(result.items.single.quantity, 1500);
      expect(result.items.single.unit, 'ml');
    });

    test('the schema offers only units the app can convert', () async {
      final client = FakeClient(body: toolReply(const []));
      await interpreterWith(client).interpret('toast');

      final schema =
          (client.sentBody!['tools'] as List).single as Map<String, dynamic>;
      final unitEnum =
          ((((schema['input_schema'] as Map)['properties'] as Map)['items']
                      as Map)['items']
                  as Map)['properties']
              as Map;
      // Every entry must be one `validateParsedMealItems` can normalize or
      // pass through; offering a unit the app cannot convert is what made
      // the model map a litre onto `ml` and keep the number.
      expect((unitEnum['unit'] as Map)['enum'], [
        'g',
        'kg',
        'lb',
        'ml',
        'l',
        'g/ml',
        'oz',
        'fl.oz',
        'serving',
      ]);
    });

    test('a quantity of "NaN" does not reach the row', () async {
      // double.tryParse('NaN') succeeds, so this is a shape a model can
      // actually produce.
      final client = FakeClient(
        body: toolReply([
          {'query': 'toast', 'quantity': 'NaN', 'unit': 'g'},
        ]),
      );

      final result = await interpreterWith(client).interpret('anything');

      expect(result.items.single.query, 'toast');
      expect(result.items.single.quantity, isNull);
    });

    test('drops an unusable entry without failing the batch', () async {
      final client = FakeClient(
        body: toolReply([
          {'quantity': 100},
          {'query': 'toast', 'quantity': 100, 'unit': 'g'},
        ]),
      );

      final result = await interpreterWith(client).interpret('anything');

      expect(result.items.single.query, 'toast');
    });

    test('drops a unit the app cannot convert, keeping the food', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'flour', 'quantity': 2, 'unit': 'cups'},
        ]),
      );

      final result = await interpreterWith(client).interpret('2 cups flour');

      expect(result.items.single.query, 'flour');
      expect(result.items.single.unit, isNull);
      expect(result.items.single.quantity, 2);
    });
  });

  group('model output is held to the parser bounds', () {
    test('a quantity over the maximum is rejected, not clamped', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'flour', 'quantity': 15000, 'unit': 'g'},
        ]),
      );

      final result = await interpreterWith(client).interpret('anything');

      expect(result.items, isEmpty);
      expect(result.errors, [const QuantityTooLargeError(1, 10000)]);
    });

    test('a zero or negative quantity is rejected', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'water', 'quantity': 0, 'unit': 'ml'},
        ]),
      );

      final result = await interpreterWith(client).interpret('anything');

      expect(result.errors, [const QuantityTooSmallError(1)]);
    });

    test('a query with no letters is rejected', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': '123'},
        ]),
      );

      final result = await interpreterWith(client).interpret('anything');

      expect(result.errors, [const InvalidFoodNameError(1)]);
    });
  });

  group('failures', () {
    test('a rejected key is reported as not worth retrying', () async {
      final client = FakeClient(status: 401, body: '{"error":"bad key"}');

      await expectLater(
        interpreterWith(client).interpret('toast'),
        throwsA(
          isA<MealInterpreterException>().having(
            (e) => e.failure,
            'failure',
            MealInterpreterFailure.auth,
          ),
        ),
      );
    });

    test('a rate limit is reported as transient', () async {
      final client = FakeClient(status: 429, body: '{}');

      await expectLater(
        interpreterWith(client).interpret('toast'),
        throwsA(
          isA<MealInterpreterException>().having(
            (e) => e.failure,
            'failure',
            MealInterpreterFailure.transient,
          ),
        ),
      );
    });

    test('a network error raises without echoing the request', () async {
      final client = FakeClient(throwOnSend: const SocketExceptionStub());

      await expectLater(
        interpreterWith(client).interpret('my private meal note'),
        throwsA(
          isA<MealInterpreterException>().having(
            (e) => e.toString(),
            'toString',
            isNot(contains('private')),
          ),
        ),
      );
    });

    test('a reply with no tool call raises rather than guessing', () async {
      final client = FakeClient(
        body: jsonEncode({
          'content': [
            {'type': 'text', 'text': 'I think you ate toast.'},
          ],
        }),
      );

      await expectLater(
        interpreterWith(client).interpret('toast'),
        throwsA(isA<MealInterpreterException>()),
      );
    });

    test('an unexpected tool-input shape raises, not a TypeError', () async {
      // Must arrive as MealInterpreterException, or #635 cannot fall
      // back to the deterministic parser and the caller crashes instead.
      final client = FakeClient(
        body: jsonEncode({
          'content': [
            {'type': 'tool_use', 'name': 'log_meal_items', 'input': 'oops'},
          ],
        }),
      );

      await expectLater(
        interpreterWith(client).interpret('toast'),
        throwsA(isA<MealInterpreterException>()),
      );
    });

    test('a stalled connection does not hang forever', () async {
      // A short timeout so this costs milliseconds rather than the real
      // twenty seconds; `defaultTimeout` is asserted separately.
      final client = FakeClient(hangs: true);

      await expectLater(
        interpreterWith(
          client,
          timeout: const Duration(milliseconds: 50),
        ).interpret('toast'),
        throwsA(isA<MealInterpreterException>()),
      );
    });

    test('the shipped timeout matches the other remote data sources', () {
      // The injectable timeout is for tests; this pins what production uses.
      expect(AnthropicMealItemsApi.defaultTimeout, const Duration(seconds: 20));
    });

    test('a malformed body raises rather than guessing', () async {
      final client = FakeClient(body: 'not json');

      await expectLater(
        interpreterWith(client).interpret('toast'),
        throwsA(isA<MealInterpreterException>()),
      );
    });
  });
}

class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
  @override
  String toString() => 'connection failed to api.anthropic.com';
}
