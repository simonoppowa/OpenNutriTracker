import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:opennutritracker/features/add_meal/data/anthropic_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';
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

ModelMealPhotoInterpreter interpreterWith(
  http.Client client, {
  Duration timeout = AnthropicMealItemsApi.defaultTimeout,
}) => ModelMealPhotoInterpreter(
  AnthropicMealItemsApi(client, () => 'test-key', timeout: timeout),
);

final _photo = MealPhoto(
  bytes: Uint8List.fromList([1, 2, 3, 4]),
  mediaType: 'image/webp',
);

/// The user message's content blocks from a captured request.
List<dynamic> contentBlocksOf(FakeClient client) =>
    (client.sentBody!['messages'] as List).first['content'] as List;

void main() {
  group('request shape', () {
    test('sends the photo as a base64 image block', () async {
      final client = FakeClient(body: toolReply([]));
      await interpreterWith(client).interpret(_photo);

      final image = contentBlocksOf(client).first as Map;
      expect(image['type'], 'image');
      final source = image['source'] as Map;
      expect(source['type'], 'base64');
      expect(source['media_type'], 'image/webp');
      expect(source['data'], base64Encode([1, 2, 3, 4]));
    });

    test(
      'puts the image before the text, as the vision guidance asks',
      () async {
        final client = FakeClient(body: toolReply([]));
        await interpreterWith(client).interpret(_photo);

        final blocks = contentBlocksOf(client);
        expect(blocks, hasLength(2));
        expect((blocks[0] as Map)['type'], 'image');
        expect((blocks[1] as Map)['type'], 'text');
      },
    );

    test('carries the media type it was given, not a hardcoded one', () async {
      final client = FakeClient(body: toolReply([]));
      await interpreterWith(client).interpret(
        MealPhoto(bytes: Uint8List.fromList([9]), mediaType: 'image/jpeg'),
      );

      final source = (contentBlocksOf(client).first as Map)['source'] as Map;
      expect(source['media_type'], 'image/jpeg');
    });

    test('forces the tool call so the reply is always parseable', () async {
      final client = FakeClient(body: toolReply([]));
      await interpreterWith(client).interpret(_photo);

      expect(client.sentBody!['tool_choice'], {
        'type': 'tool',
        'name': 'log_meal_items',
      });
    });

    test('passes the locale hint to the model', () async {
      final client = FakeClient(body: toolReply([]));
      await interpreterWith(client).interpret(_photo, localeCode: 'de');

      expect(client.sentBody!['system'], contains('"de"'));
    });

    test(
      'asks for English queries where the search reads English names',
      () async {
        final client = FakeClient(body: toolReply([]));
        await interpreterWith(client).interpret(_photo, localeCode: 'es');

        expect(
          client.sentBody!['system'],
          contains('Write "query" in English'),
        );
      },
    );

    test('keeps the query in the app language where translated names are '
        'searched', () async {
      final client = FakeClient(body: toolReply([]));
      await interpreterWith(client).interpret(_photo, localeCode: 'de');

      expect(
        client.sentBody!['system'],
        isNot(contains('Write "query" in English')),
      );
    });

    test('sends the key as a header, never in the body', () async {
      final client = FakeClient(body: toolReply([]));
      await interpreterWith(client).interpret(_photo);

      expect(client.sentHeaders!['x-api-key'], 'test-key');
      expect(jsonEncode(client.sentBody), isNot(contains('test-key')));
    });
  });

  group('the schema cannot carry nutrition', () {
    test('no macro or energy field exists anywhere in it', () {
      final schema = jsonEncode(mealItemsToolSchema);

      for (final banned in [
        'kcal',
        'calorie',
        'energy',
        'protein',
        'carbohydrate',
        'fat',
        'sugar',
        'fiber',
        'nutriment',
      ]) {
        expect(
          schema.toLowerCase(),
          isNot(contains(banned)),
          reason:
              'The provenance guarantee is that the model has nowhere to put '
              'a nutrition value. Adding "$banned" to the schema removes it.',
        );
      }
    });

    test(
      'the photo path shares that one schema, it does not copy it',
      () async {
        final client = FakeClient(body: toolReply([]));
        await interpreterWith(client).interpret(_photo);

        final tool = (client.sentBody!['tools'] as List).single as Map;
        expect(tool['input_schema'], mealItemsToolSchema);
      },
    );
  });

  group('a photo may count, never measure', () {
    test('a bare count survives', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'egg', 'quantity': 2},
        ]),
      );

      final result = await interpreterWith(client).interpret(_photo);

      expect(result.items.single.query, 'egg');
      expect(result.items.single.quantity, 2);
      expect(result.items.single.unit, isNull);
    });

    test('a measured amount loses both its unit and its number', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'rice', 'quantity': 200, 'unit': 'g'},
        ]),
      );

      final result = await interpreterWith(client).interpret(_photo);

      // Not 200-with-no-unit: downstream that reads as a *count*, and the
      // bulk-add bloc turns a bare count into servings. Estimating 200 g of
      // rice and logging 200 servings is the worse of the two failures.
      expect(result.items.single.query, 'rice');
      expect(result.items.single.quantity, isNull);
      expect(result.items.single.unit, isNull);
    });

    test('a measured volume is dropped the same way', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'orange juice', 'quantity': 250, 'unit': 'ml'},
        ]),
      );

      final result = await interpreterWith(client).interpret(_photo);

      expect(result.items.single.quantity, isNull);
      expect(result.items.single.unit, isNull);
    });

    test(
      'one measured item does not discard the counted ones beside it',
      () async {
        final client = FakeClient(
          body: toolReply([
            {'query': 'egg', 'quantity': 2},
            {'query': 'rice', 'quantity': 150, 'unit': 'g'},
            {'query': 'toast', 'quantity': 1},
          ]),
        );

        final result = await interpreterWith(client).interpret(_photo);

        expect(result.items.map((i) => i.query), ['egg', 'rice', 'toast']);
        expect(result.items.map((i) => i.quantity), [2, null, 1]);
      },
    );

    test('a fractional amount is not a count, so it goes too', () async {
      // You cannot see one and a half of something and call it counting.
      // `1.5` with no unit would otherwise sail through and become
      // "1.5 serving" downstream — a proportion the model estimated,
      // presented with the confidence of something it counted.
      final client = FakeClient(
        body: toolReply([
          {'query': 'pizza', 'quantity': 1.5},
        ]),
      );

      final result = await interpreterWith(client).interpret(_photo);

      expect(result.items.single.query, 'pizza');
      expect(result.items.single.quantity, isNull);
    });

    test('a whole number expressed as a decimal still counts', () async {
      // JSON gives no way to tell 2 from 2.0, so the check has to be on the
      // value, not on how it was written.
      final client = FakeClient(
        body: toolReply([
          {'query': 'egg', 'quantity': 2.0},
        ]),
      );

      final result = await interpreterWith(client).interpret(_photo);

      expect(result.items.single.quantity, 2);
    });

    test('a serving is a measurement here, not a count', () async {
      // `serving` scales against the food record, so it is exactly the kind
      // of amount a photo cannot establish.
      final client = FakeClient(
        body: toolReply([
          {'query': 'lasagne', 'quantity': 1, 'unit': 'serving'},
        ]),
      );

      final result = await interpreterWith(client).interpret(_photo);

      expect(result.items.single.quantity, isNull);
    });

    test('an item with no amount at all comes back untouched', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'salad'},
        ]),
      );

      final result = await interpreterWith(client).interpret(_photo);

      expect(result.items.single.query, 'salad');
      expect(result.items.single.quantity, isNull);
    });
  });

  group('a photo may size a counted thing, never name a container (#1156)', () {
    Future<ParsedMealItem> readOne(Map<String, dynamic> item) async {
      final client = FakeClient(body: toolReply([item]));
      return (await interpreterWith(client).interpret(_photo)).items.single;
    }

    test('a size on a whole count is kept', () async {
      // The one honest thing a photograph can say about a portion: an
      // attribute of a thing it counted. The grams still come from the
      // food's own "1 large" row downstream, never from the model.
      final item = await readOne({
        'query': 'egg',
        'quantity': 2,
        'portion': 'large',
      });

      expect(item.quantity, 2);
      expect(item.portion, 'large');
    });

    test('a container word is dropped and the count is kept', () async {
      // On every uncountable the app can see, the default row already *is*
      // the cup, so "cup" could only add a count of cups — 2 cups of rice
      // is 316 g, which is the measurement a photo may not state. The
      // count itself is still a count, so it stays.
      final item = await readOne({
        'query': 'rice',
        'quantity': 2,
        'portion': 'cup',
      });

      expect(item.quantity, 2);
      expect(item.portion, isNull);
    });

    test('a fraction takes the size down with the number', () async {
      // The size is the size of a counted thing. Once the number goes for
      // not being a count, there is nothing for "large" to describe.
      final item = await readOne({
        'query': 'banana',
        'quantity': 1.5,
        'portion': 'large',
      });

      expect(item.quantity, isNull);
      expect(item.unit, isNull);
      expect(item.portion, isNull);
    });

    test('a unit takes the size down with the number too', () async {
      final item = await readOne({
        'query': 'rice',
        'quantity': 200,
        'unit': 'g',
        'portion': 'large',
      });

      expect(item.quantity, isNull);
      expect(item.unit, isNull);
      expect(item.portion, isNull);
    });

    test('a size with no count is dropped', () async {
      // A model that sized what it could not count has slipped. The matcher
      // only runs under a stated quantity anyway; this makes the two gates
      // one rule rather than a coincidence.
      final item = await readOne({'query': 'apple', 'portion': 'large'});

      expect(item.quantity, isNull);
      expect(item.portion, isNull);
    });

    test('case and whitespace are normalised, not refused', () async {
      // "LARGE " is the word; a guard that dropped it over its casing would
      // be holding the model to a stricter contract than the prompt states.
      final item = await readOne({
        'query': 'egg',
        'quantity': 2,
        'portion': 'LARGE ',
      });

      expect(item.portion, 'large');
    });

    test('"extra large" is not one of the three', () async {
      // Exactly the three words, not anything containing one: the food's
      // rows say "1 large", and "extra large" would land on nothing — or,
      // worse, on the wrong rung if the matcher ever loosened.
      final item = await readOne({
        'query': 'egg',
        'quantity': 2,
        'portion': 'extra large',
      });

      expect(item.quantity, 2);
      expect(item.portion, isNull);
    });

    test('"mini" is not one of the three either', () async {
      final item = await readOne({
        'query': 'muffin',
        'quantity': 3,
        'portion': 'mini',
      });

      expect(item.quantity, 3);
      expect(item.portion, isNull);
    });

    test('one dropped word does not touch the sizes beside it', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'egg', 'quantity': 2, 'portion': 'large'},
          {'query': 'rice', 'quantity': 1, 'portion': 'bowl'},
          {'query': 'apple', 'quantity': 1, 'portion': 'small'},
        ]),
      );

      final result = await interpreterWith(client).interpret(_photo);

      expect(result.items.map((i) => i.portion), ['large', null, 'small']);
      expect(result.items.map((i) => i.quantity), [2, 1, 1]);
    });
  });

  group('answers and failures', () {
    test('an empty list is an answer, not a failure', () async {
      final client = FakeClient(body: toolReply([]));

      final result = await interpreterWith(client).interpret(_photo);

      expect(result.items, isEmpty);
      expect(result.errors, isEmpty);
    });

    test(
      'a rejected key raises with its status so the caller can say so',
      () async {
        final client = FakeClient(status: 401, body: '{}');

        await expectLater(
          interpreterWith(client).interpret(_photo),
          throwsA(
            isA<MealInterpreterException>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.failure, 'failure', MealInterpreterFailure.auth),
          ),
        );
      },
    );

    test('a refused image is not offered as retryable', () async {
      // Measured, not assumed: a JPEG carrying Adobe APP14 markers is
      // refused with a 400 every single time, while the same picture
      // re-encoded goes through. "Try again" is advice that can never work.
      final client = FakeClient(status: 400, body: '{}');

      await expectLater(
        interpreterWith(client).interpret(_photo),
        throwsA(
          isA<MealInterpreterException>().having(
            (e) => e.failure,
            'failure',
            MealInterpreterFailure.rejected,
          ),
        ),
      );
    });

    test('no credit is told apart from a rate limit', () async {
      final client = FakeClient(status: 402, body: '{}');

      await expectLater(
        interpreterWith(client).interpret(_photo),
        throwsA(
          isA<MealInterpreterException>().having(
            (e) => e.failure,
            'failure',
            MealInterpreterFailure.billing,
          ),
        ),
      );
    });

    test('403 is still a key problem on the direct Anthropic path', () async {
      // `permission_error` here, so it belongs with 401 — unlike on
      // OpenRouter, where the body has to say what a 403 is. The divergence is
      // the reason each client owns its own mapping.
      final client = FakeClient(status: 403, body: '{}');

      await expectLater(
        interpreterWith(client).interpret(_photo),
        throwsA(
          isA<MealInterpreterException>().having(
            (e) => e.failure,
            'failure',
            MealInterpreterFailure.auth,
          ),
        ),
      );
    });

    test('a rate limit is transient, not an auth failure', () async {
      final client = FakeClient(status: 429, body: '{}');

      await expectLater(
        interpreterWith(client).interpret(_photo),
        throwsA(
          isA<MealInterpreterException>()
              .having(
                (e) => e.failure,
                'failure',
                MealInterpreterFailure.transient,
              ),
        ),
      );
    });

    test('a malformed body raises rather than guessing', () async {
      final client = FakeClient(body: 'not json');

      await expectLater(
        interpreterWith(client).interpret(_photo),
        throwsA(isA<MealInterpreterException>()),
      );
    });

    test('a reply with no tool call raises', () async {
      final client = FakeClient(
        body: jsonEncode({
          'content': [
            {'type': 'text', 'text': 'I see two eggs.'},
          ],
        }),
      );

      await expectLater(
        interpreterWith(client).interpret(_photo),
        throwsA(isA<MealInterpreterException>()),
      );
    });

    test('a socket failure carries no payload into the exception', () async {
      final client = FakeClient(throwOnSend: StateError('connection reset'));

      await expectLater(
        interpreterWith(client).interpret(_photo),
        throwsA(
          isA<MealInterpreterException>()
              .having((e) => e.reason, 'reason', 'request failed')
              .having((e) => e.statusCode, 'statusCode', isNull)
              // Pins the default. A socket failure classified as anything
              // else would tell the user their key is wrong every time
              // their connection drops.
              .having(
                (e) => e.failure,
                'failure',
                MealInterpreterFailure.transient,
              ),
        ),
      );
    });

    test('a stalled connection gives up instead of hanging', () async {
      final client = FakeClient(hangs: true);

      await expectLater(
        interpreterWith(
          client,
          timeout: const Duration(milliseconds: 20),
        ).interpret(_photo),
        throwsA(isA<MealInterpreterException>()),
      );
    });
  });

  group('saved recipe names', () {
    test('are quoted once each, up to the limit', () {
      final prompt = savedDishesPrompt([
        'Sklandu rauši (sklandrausis)',
        ' pelmeni ',
        'Pelmeni',
        '',
        'Grey peas "with bacon"',
      ])!;
      expect(
        prompt,
        startsWith(
          'The user has saved these dishes: "Sklandu rauši (sklandrausis)", '
          '"pelmeni", "Grey peas \\"with bacon\\"". ',
        ),
      );

      final many = savedDishesPrompt([
        for (var i = 0; i < 100; i++) 'dish $i',
      ])!;
      expect(many, contains('"dish ${savedDishesLimit - 1}"'));
      expect(many, isNot(contains('"dish $savedDishesLimit"')));
    });

    test('none saved: no line', () {
      expect(savedDishesPrompt(const []), isNull);
      expect(savedDishesPrompt(const [' ']), isNull);
    });

    test('go in the photo prompt, after the language', () async {
      final client = FakeClient(body: toolReply([]));
      await ModelMealPhotoInterpreter(
        AnthropicMealItemsApi(client, () => 'test-key'),
        savedDishes: () => ['Pelmeni'],
      ).interpret(_photo, localeCode: 'de');

      expect(
        client.sentBody!['system'],
        endsWith(
          'The user\'s app language is "de".\n'
          '${savedDishesPrompt(['Pelmeni'])}',
        ),
      );
    });

    test('without them the prompt is as before', () async {
      final client = FakeClient(body: toolReply([]));
      await interpreterWith(client).interpret(_photo, localeCode: 'de');

      expect(
        client.sentBody!['system'],
        endsWith('The user\'s app language is "de".'),
      );
    });

    test('a photo is still read when they cannot be read', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'Pelmeni', 'quantity': 12},
        ]),
      );
      final result = await ModelMealPhotoInterpreter(
        AnthropicMealItemsApi(client, () => 'test-key'),
        savedDishes: () => throw StateError('box closed'),
      ).interpret(_photo, localeCode: 'de');

      expect(result.items.single.query, 'Pelmeni');
      expect(
        client.sentBody!['system'],
        endsWith('The user\'s app language is "de".'),
      );
    });
  });

  group('with a note from the user', () {
    test('sends the note after the prompt, quoted as theirs', () async {
      final client = FakeClient(body: toolReply([]));
      await interpreterWith(
        client,
      ).interpret(_photo, note: ' the cheese is sulguni ');

      final text = (contentBlocksOf(client).last as Map)['text'];
      expect(
        text,
        '$mealPhotoContentPrompt\n'
        'The user\'s note: "the cheese is sulguni"',
      );
    });

    test('a blank note sends the prompt alone', () {
      expect(mealPhotoContentText('  '), mealPhotoContentPrompt);
      expect(mealPhotoContentText(null), mealPhotoContentPrompt);
    });

    test('an amount the note states is kept', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'rice', 'quantity': 200, 'unit': 'g'},
          {'query': 'egg', 'quantity': 2},
        ]),
      );

      final result = await interpreterWith(
        client,
      ).interpret(_photo, note: '200g rice, 2 eggs');

      expect(
        [for (final i in result.items) (i.query, i.quantity, i.unit)],
        [('rice', 200.0, 'g'), ('egg', 2.0, null)],
      );
    });

    test('an amount the note does not state is still dropped', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'rice', 'quantity': 200, 'unit': 'g'},
          {'query': 'sauce', 'quantity': 50, 'unit': 'ml'},
        ]),
      );

      // No unit in the note, and a unit in it that is not the model's.
      for (final note in ['the rice is basmati', '100 g rice']) {
        final result = await interpreterWith(
          client,
        ).interpret(_photo, note: note);

        expect([
          for (final i in result.items) (i.quantity, i.unit),
        ], [(null, null), (null, null)], reason: note);
      }
    });

    test('an amount the note states once is kept once', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'rice', 'quantity': 200, 'unit': 'g'},
          {'query': 'chicken', 'quantity': 200, 'unit': 'g'},
        ]),
      );

      final result = await interpreterWith(
        client,
      ).interpret(_photo, note: '200 g rice');

      expect(
        [for (final i in result.items) (i.query, i.quantity, i.unit)],
        [('rice', 200.0, 'g'), ('chicken', null, null)],
      );
    });

    test('a stated amount goes to the food the note names', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'chicken', 'quantity': 200, 'unit': 'g'},
          {'query': 'white rice', 'quantity': 200, 'unit': 'g'},
        ]),
      );

      final result = await interpreterWith(
        client,
      ).interpret(_photo, note: '200 g rice');

      expect(
        [for (final i in result.items) (i.query, i.quantity, i.unit)],
        [('chicken', null, null), ('white rice', 200.0, 'g')],
      );
    });

    test('and to the food the note names in the language of the user', () async {
      final client = FakeClient(
        body: toolReply([
          {
            'query': 'chicken',
            'user_query': 'pollo',
            'quantity': 200,
            'unit': 'g',
          },
          {
            'query': 'rice',
            'user_query': 'arroz',
            'quantity': 200,
            'unit': 'g',
          },
        ]),
      );

      final result = await interpreterWith(
        client,
      ).interpret(_photo, localeCode: 'es', note: '200 g arroz');

      expect(
        [for (final i in result.items) (i.nameForUser, i.quantity, i.unit)],
        [('pollo', null, null), ('arroz', 200.0, 'g')],
      );
    });

    test('a stated amount copied without its unit takes the unit back', () async {
      final client = FakeClient(
        body: toolReply([
          {'query': 'rice', 'quantity': 200},
          {'query': 'egg', 'quantity': 2},
        ]),
      );

      final result = await interpreterWith(
        client,
      ).interpret(_photo, note: '200 g rice');

      // Not 200 servings of rice; the eggs' count is the model's own.
      expect(
        [for (final i in result.items) (i.query, i.quantity, i.unit)],
        [('rice', 200.0, 'g'), ('egg', 2.0, null)],
      );
    });
  });
}
