import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/ai_model_catalogue.dart';
import 'package:opennutritracker/features/add_meal/data/anthropic_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/meal_items_api_factory.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_text_interpreter.dart';
import 'package:opennutritracker/features/add_meal/data/openai_compatible_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/openai_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';

/// Records where a request actually went. Everything else in this suite
/// checks a shape; this checks a destination.
class CapturingClient extends http.BaseClient {
  Uri? url;
  Map<String, String>? headers;
  Map<String, dynamic>? body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    url = request.url;
    headers = request.headers;
    body = jsonDecode((request as http.Request).body) as Map<String, dynamic>;
    // Enough of a reply to get past parsing; the assertions are on the way
    // out, not the way back.
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          jsonEncode({
            'content': [
              {
                'type': 'tool_use',
                'name': 'log_meal_items',
                'input': {'items': []},
              },
            ],
            'choices': [
              {
                'finish_reason': 'tool_calls',
                'message': {
                  'tool_calls': [
                    {
                      'function': {
                        'name': 'log_meal_items',
                        'arguments': '{"items":[]}',
                      },
                    },
                  ],
                },
              },
            ],
            // OpenAI's Responses shape, so one canned body satisfies all
            // three clients and the assertions stay on the way out.
            'output': [
              {
                'type': 'function_call',
                'name': 'log_meal_items',
                'arguments': '{"items":[]}',
              },
            ],
          }),
        ),
      ),
      200,
      request: request,
    );
  }
}

/// Answers every request with [status] and [body].
class _ErrorClient extends http.BaseClient {
  final int status;
  final String body;

  _ErrorClient(this.status, this.body);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        status,
        request: request,
      );
}

Future<CapturingClient> send(AiSelection selection) async {
  final client = CapturingClient();
  await mealItemsApiFor(
    client,
    selection,
  ).requestItems(content: const MealTextContent('toast'), system: 'system');
  return client;
}

/// Every string in [json], line breaks collapsed, so a prompt can be searched
/// wherever a provider's wire format puts it.
String _allText(Object? json) => switch (json) {
  final String text => text.replaceAll(RegExp(r'\s+'), ' '),
  final Map<dynamic, dynamic> map => map.values.map(_allText).join('\n'),
  final List<dynamic> list => list.map(_allText).join('\n'),
  _ => '',
};

/// The description of the `query` field, wherever the tool sits in [json].
String? _queryDescription(Object? json) {
  if (json is Map) {
    final query = json['query'];
    if (query is Map) return query['description'] as String?;
    return json.values.map(_queryDescription).nonNulls.firstOrNull;
  }
  if (json is List) return json.map(_queryDescription).nonNulls.firstOrNull;
  return null;
}

void main() {
  group('the provider the user picked is the provider that is used', () {
    test('Anthropic goes direct, with its own auth header', () async {
      final client = await send(
        const AiSelection(provider: AiProvider.anthropic, apiKey: 'sk-ant'),
      );

      expect(client.url!.host, 'api.anthropic.com');
      expect(client.headers!['x-api-key'], 'sk-ant');
      expect(client.headers!.containsKey('authorization'), isFalse);
      expect(client.body!.containsKey('provider'), isFalse);
    });

    test('OpenRouter goes to the broker, with a bearer token', () async {
      final client = await send(
        const AiSelection(provider: AiProvider.openrouter, apiKey: 'sk-or'),
      );

      expect(client.url!.host, 'openrouter.ai');
      expect(client.headers!['authorization'], 'Bearer sk-or');
      expect(client.headers!.containsKey('x-api-key'), isFalse);
    });

    test('OpenAI goes direct, with a bearer token', () async {
      final client = await send(
        const AiSelection(provider: AiProvider.openai, apiKey: 'sk-oa'),
      );

      expect(client.url!.host, 'api.openai.com');
      expect(client.url!.path, '/v1/responses');
      expect(client.headers!['authorization'], 'Bearer sk-oa');
      expect(client.headers!.containsKey('x-api-key'), isFalse);
      expect(
        client.headers!.containsKey('x-openrouter-metadata'),
        isFalse,
        reason: 'there is no broker on this path to ask about',
      );
    });

    test('one provider\'s key never reaches another\'s endpoint', () async {
      // The reason AiSelection is read as a unit: a provider switch landing
      // between two reads must not be able to produce this.
      final anthropic = await send(
        const AiSelection(provider: AiProvider.anthropic, apiKey: 'sk-ant'),
      );
      final openrouter = await send(
        const AiSelection(provider: AiProvider.openrouter, apiKey: 'sk-or'),
      );
      final openai = await send(
        const AiSelection(provider: AiProvider.openai, apiKey: 'sk-oa'),
      );

      expect(jsonEncode(anthropic.headers), isNot(contains('sk-or')));
      expect(jsonEncode(anthropic.headers), isNot(contains('sk-oa')));
      expect(jsonEncode(openrouter.headers), isNot(contains('sk-ant')));
      expect(jsonEncode(openrouter.headers), isNot(contains('sk-oa')));
      expect(jsonEncode(openai.headers), isNot(contains('sk-ant')));
      expect(jsonEncode(openai.headers), isNot(contains('sk-or')));
    });
  });

  group('the model the settings screen named is the model that is sent', () {
    test('defaults to the curated first entry', () async {
      final client = await send(
        const AiSelection(provider: AiProvider.openrouter, apiKey: 'sk-or'),
      );

      expect(client.body!['model'], AiModelCatalogue.openrouter.first.id);
      expect(client.body!['model'], 'anthropic/claude-sonnet-5.5');
    });

    test('OpenAI defaults to the screened conservative reader', () async {
      // luna leads because #686 measured it as the more conservative of the
      // two clean candidates: 3 rows where terra returned 7 on the same
      // plate. Pinned here so a reordering of the list is a visible change.
      final client = await send(
        const AiSelection(provider: AiProvider.openai, apiKey: 'sk-oa'),
      );

      expect(client.body!['model'], AiModelCatalogue.openai.first.id);
      expect(client.body!['model'], 'gpt-6-luna');
    });

    test('honours a stored choice', () async {
      final client = await send(
        const AiSelection(
          provider: AiProvider.openrouter,
          apiKey: 'sk-or',
          modelId: 'anthropic/claude-haiku-5.5',
        ),
      );

      expect(client.body!['model'], 'anthropic/claude-haiku-5.5');
    });

    test('falls back when the stored model has been retired', () async {
      // What a user sees after an update drops a model. Sending the dead id
      // would 404 every time; falling back to the default keeps the feature
      // working and the settings screen still shows what is really in use.
      final client = await send(
        const AiSelection(
          provider: AiProvider.openrouter,
          apiKey: 'sk-or',
          modelId: 'anthropic/claude-retired-in-2027',
        ),
      );

      expect(client.body!['model'], AiModelCatalogue.openrouter.first.id);
    });

    test('a model id is never carried across providers', () async {
      // An OpenRouter slug sent to api.anthropic.com is a 404 with a
      // confusing message. The catalogue resolves per provider, so a stale
      // cross-provider value cannot survive.
      final client = await send(
        const AiSelection(
          provider: AiProvider.anthropic,
          apiKey: 'sk-ant',
          modelId: 'anthropic/claude-sonnet-5.5',
        ),
      );

      expect(client.body!['model'], AnthropicMealItemsApi.defaultModel);
      expect(client.body!['model'], isNot(contains('/')));
    });
  });

  group('pinning', () {
    test('every curated OpenRouter model is pinned, fallbacks off; only a '
        'model asked not to think skips the parameter filter', () async {
      // #656: the policy fit that justified Anthropic survives only under
      // provider.only. An unpinned entry on this list would silently be a
      // different company's terms. OpenRouter's filter refuses a forced
      // tool_choice to Haiku 5.5 on every endpoint (404); the pin still
      // names who serves it.
      for (final model in AiModelCatalogue.openrouter) {
        final client = await send(
          AiSelection(
            provider: AiProvider.openrouter,
            apiKey: 'sk-or',
            modelId: model.id,
          ),
        );

        final provider = client.body!['provider'] as Map;
        expect(provider['only'], isNotEmpty, reason: model.id);
        expect(provider['allow_fallbacks'], false, reason: model.id);
        expect(
          provider['require_parameters'],
          model.toolCall == AiToolCall.forcedThinkingOff ? isNull : true,
          reason: model.id,
        );
      }
    });

    test('the pin matches the vendor settings names', () async {
      // The screen says "Served by Anthropic". If the pin said otherwise the
      // label would be a claim the request does not keep.
      for (final model in AiModelCatalogue.openrouter) {
        expect(
          model.providers.single.toLowerCase(),
          model.servedBy.toLowerCase(),
          reason: model.id,
        );
      }
    });

    test('no OpenAI entry is pinned', () async {
      // `providers` pins an OpenRouter route. A direct path has no broker to
      // constrain, and a non-empty list here would be a routing instruction
      // sent to something that cannot honour it.
      for (final model in AiModelCatalogue.openai) {
        expect(model.providers, isEmpty, reason: model.id);
      }
    });

    test('the OpenAI client carries no routing block either', () async {
      final client = await send(
        const AiSelection(provider: AiProvider.openai, apiKey: 'sk-oa'),
      );

      expect(client.body!.containsKey('provider'), isFalse);
      expect(client.body!['store'], isFalse);
      expect(client.body!['tool_choice'], {
        'type': 'function',
        'name': 'log_meal_items',
      });
    });

    test('the direct client carries no OpenRouter routing block', () async {
      final client = await send(
        const AiSelection(provider: AiProvider.anthropic, apiKey: 'sk-ant'),
      );

      expect(client.body!.containsKey('provider'), isFalse);
      expect(client.body!['tool_choice'], {
        'type': 'tool',
        'name': 'log_meal_items',
      });
    });
  });

  group('how long each destination is given to answer', () {
    // #774. One constant for all four was wrong in a way that only showed up
    // against real hardware: 20s failed two of three requests to an Ollama on
    // an M4 Mac mini whose model had been unloaded, and Ollama unloads after
    // five idle minutes, so that is the ordinary first request of a meal.
    const ownServer = AiSelection(
      provider: AiProvider.ownServer,
      endpoint: 'http://192.168.1.5:11434/v1/chat/completions',
      modelId: 'gemma3:4b',
    );

    OpenAiCompatibleMealItemsApi ownServerApi() =>
        mealItemsApiFor(CapturingClient(), ownServer)
            as OpenAiCompatibleMealItemsApi;

    test('a server the user runs gets the measured budget', () {
      expect(ownServerApi().timeout, ownServerTimeout);
    });

    test('which clears a cold load by a margin, not by a whisker', () {
      // 22-24s was the cold measurement on an M4 — good hardware for this.
      // The provider exists to serve people running the same model on an old
      // laptop or a Pi, so a budget tuned to the fast end excludes exactly
      // the users it was built for. Asserted as a floor rather than as the
      // exact number so tuning it upward does not have to touch this test.
      expect(ownServerTimeout.inSeconds, greaterThan(24 * 2));
    });

    test('and it is longer than the hosted one, not merely different', () {
      // The relation, not the pair of literals: dropping `defaultTimeout` to
      // 10s or raising it to 200s must not silently invert this.
      expect(
        ownServerTimeout,
        greaterThan(OpenAiCompatibleMealItemsApi.defaultTimeout),
      );
    });

    test('the hosted three keep the 20s that was deliberate for them', () {
      // A slow answer from a hosted API means something is wrong, and a
      // two-minute wait for one would be a regression dressed as a fix.
      final anthropic =
          mealItemsApiFor(
                CapturingClient(),
                const AiSelection(
                  provider: AiProvider.anthropic,
                  apiKey: 'sk-ant',
                ),
              )
              as AnthropicMealItemsApi;
      final openrouter =
          mealItemsApiFor(
                CapturingClient(),
                const AiSelection(
                  provider: AiProvider.openrouter,
                  apiKey: 'sk-or',
                ),
              )
              as OpenAiCompatibleMealItemsApi;
      final openai =
          mealItemsApiFor(
                CapturingClient(),
                const AiSelection(
                  provider: AiProvider.openai,
                  apiKey: 'sk-oa',
                ),
              )
              as OpenAiMealItemsApi;

      // The literal, not each class's own `defaultTimeout` — comparing a
      // client against the constant it was built from is a tautology, and
      // #774's constraint is specifically that this number does not move
      // under the hosted three as a side effect of the fourth.
      const hosted = Duration(seconds: 20);
      expect(anthropic.timeout, hosted);
      expect(openrouter.timeout, hosted);
      expect(openai.timeout, hosted);
    });

    test('only the user\'s own server calls a timeout a timeout', () {
      // The classification travels with the budget, and only together do
      // they mean anything: the longer wait stops a cold load failing at
      // all, and the label stops what is left being described as a network
      // problem. On the hosted three both stay as they were.
      expect(ownServerApi().timeoutFailure, MealInterpreterFailure.timeout);

      final openrouter =
          mealItemsApiFor(
                CapturingClient(),
                const AiSelection(
                  provider: AiProvider.openrouter,
                  apiKey: 'sk-or',
                ),
              )
              as OpenAiCompatibleMealItemsApi;
      expect(openrouter.timeoutFailure, MealInterpreterFailure.transient);
    });
  });

  group('how hard a server the user runs is asked for the tool call', () {
    Future<CapturingClient> sendTo(String endpoint) => send(
      AiSelection(
        provider: AiProvider.ownServer,
        apiKey: 'key',
        endpoint: endpoint,
        modelId: 'some-model',
      ),
    );

    test('Gemini is asked for the tool by name', () async {
      // #1257: Google's OpenAI-compatible layer returns the meal only when
      // the function is named.
      final client = await sendTo(
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
      );

      expect(client.body!['tool_choice'], {
        'type': 'function',
        'function': {'name': 'log_meal_items'},
      });
    });

    test('however the host is capitalised', () async {
      final client = await sendTo(
        'https://GenerativeLanguage.GoogleApis.com/v1beta/openai/chat/completions',
      );

      expect(client.body!['tool_choice'], isA<Map<String, dynamic>>());
    });

    test('llama.cpp and LM Studio keep "required"', () async {
      // #733: llama.cpp parses `tool_choice` as a string and downgrades an
      // object to "auto", and nothing in the prompt asks for the tool, so a
      // named function there is a prose reply and a "no tool call" failure.
      for (final endpoint in [
        'https://llama.example.org/v1/chat/completions',
        'https://lmstudio.example.org:1234/v1/chat/completions',
      ]) {
        final client = await sendTo(endpoint);
        expect(client.body!['tool_choice'], 'required', reason: endpoint);
      }
    });

    test('a look-alike host is not Gemini', () async {
      final client = await sendTo(
        'https://generativelanguage.googleapis.com.example.org/v1/chat/completions',
      );

      expect(client.body!['tool_choice'], 'required');
    });

    test('local addresses keep "required" too', () {
      expect(
        ownServerToolChoice(Uri.parse('http://192.168.1.5:8080/v1')),
        ToolChoiceMode.anyTool,
      );
      expect(
        ownServerToolChoice(Uri.parse('http://localhost:11434/v1')),
        ToolChoiceMode.anyTool,
      );
    });
  });

  group('a bad Gemini key is reported as a key problem', () {
    // #1257: Google answers a mistyped key with a 400, the status read
    // everywhere else as a rejected request — which the text path keeps quiet
    // about and the photo path calls an unreadable picture.
    const gemini =
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions';
    // The shape Google's OpenAI-compatible layer returns, list-wrapped.
    final badKey = jsonEncode([
      {
        'error': {
          'code': 400,
          'message': 'API key not valid. Please pass a valid API key.',
          'status': 'INVALID_ARGUMENT',
          'details': [
            {
              '@type': 'type.googleapis.com/google.rpc.ErrorInfo',
              'reason': 'API_KEY_INVALID',
            },
          ],
        },
      },
    ]);

    Future<MealInterpreterFailure> failureFrom(
      String endpoint,
      String body,
    ) async {
      final api = mealItemsApiFor(
        _ErrorClient(400, body),
        AiSelection(
          provider: AiProvider.ownServer,
          apiKey: 'wrong',
          endpoint: endpoint,
          modelId: 'some-model',
        ),
      );
      try {
        await api.requestItems(
          content: const MealTextContent('toast'),
          system: 'system',
        );
      } on MealInterpreterException catch (e) {
        return e.failure;
      }
      fail('the request did not fail');
    }

    test('on Gemini, API_KEY_INVALID is auth', () async {
      expect(await failureFrom(gemini, badKey), MealInterpreterFailure.auth);
    });

    test('any other Gemini 400 is still a rejected request', () async {
      expect(
        await failureFrom(gemini, '{"error":{"code":400}}'),
        MealInterpreterFailure.rejected,
      );
    });

    test('other servers read the status alone, as before', () async {
      expect(
        await failureFrom(
          'https://llama.example.org/v1/chat/completions',
          badKey,
        ),
        MealInterpreterFailure.rejected,
      );
    });
  });

  test('both clients are held to the one shared schema', () async {
    // The no-macros guarantee is only a guarantee if it survives the switch
    // that chooses between them.
    final anthropic = await send(
      const AiSelection(provider: AiProvider.anthropic, apiKey: 'sk-ant'),
    );
    final openrouter = await send(
      const AiSelection(provider: AiProvider.openrouter, apiKey: 'sk-or'),
    );

    final expected = jsonDecode(jsonEncode(mealItemsToolSchema));
    expect(
      ((anthropic.body!['tools'] as List).single as Map)['input_schema'],
      expected,
    );
    expect(
      (((openrouter.body!['tools'] as List).single as Map)['function']
          as Map)['parameters'],
      expected,
    );
  });

  group('one request never names two languages for "query"', () {
    // The schema travels with every prompt. While it said "in the user's
    // language", a Spanish request also said "in English", and a model that
    // followed the schema searched the English names for "huevos".
    const selections = [
      AiSelection(provider: AiProvider.anthropic, apiKey: 'k'),
      AiSelection(provider: AiProvider.openrouter, apiKey: 'k'),
      AiSelection(provider: AiProvider.openai, apiKey: 'k'),
      AiSelection(
        provider: AiProvider.ownServer,
        endpoint: 'https://llama.example.org/v1/chat/completions',
        modelId: 'some-model',
      ),
    ];

    test('every provider is covered', () {
      expect({for (final s in selections) s.provider}, {...AiProvider.values});
    });

    Future<Map<String, dynamic>> textBody(AiSelection to, String locale) async {
      final client = CapturingClient();
      await ModelMealTextInterpreter(
        mealItemsApiFor(client, to),
      ).interpret('dos huevos', localeCode: locale);
      return client.body!;
    }

    Future<Map<String, dynamic>> photoBody(
      AiSelection to,
      String locale,
    ) async {
      final client = CapturingClient();
      await ModelMealPhotoInterpreter(mealItemsApiFor(client, to)).interpret(
        MealPhoto(bytes: Uint8List.fromList([1]), mediaType: 'image/png'),
        localeCode: locale,
      );
      return client.body!;
    }

    void expectSchemaLeavesTheLanguageToThePrompt(Map<String, dynamic> body) {
      final description = _queryDescription(body);
      expect(description, contains('the language the instructions ask for'));
      expect(description, isNot(contains('user')));
    }

    for (final selection in selections) {
      final provider = selection.provider.name;

      test('$provider: a Spanish app asks for English only', () async {
        for (final body in [
          await textBody(selection, 'es'),
          await photoBody(selection, 'es'),
        ]) {
          expect(_allText(body), contains('Write "query" in English'));
          expectSchemaLeavesTheLanguageToThePrompt(body);
        }
      });

      test('$provider: a German app still asks for the user\'s '
          'language', () async {
        final text = await textBody(selection, 'de');
        final photo = await photoBody(selection, 'de');

        expect(
          _allText(text),
          contains('in the same language the user wrote unless'),
        );
        expect(_allText(photo), contains('in the user\'s app language unless'));
        for (final body in [text, photo]) {
          expect(_allText(body), contains('The user\'s app language is "de".'));
          expect(_allText(body), isNot(contains('Write "query" in English')));
          expectSchemaLeavesTheLanguageToThePrompt(body);
        }
      });
    }
  });

  group('each model is asked for its tool call the way it accepts', () {
    // Haiku 5.5 thinks by default and refuses a forced call while it does;
    // Sonnet 5.5 refuses a forced call outright (400).
    test('Anthropic: Haiku 5.5 forced with thinking off', () async {
      final client = await send(
        const AiSelection(provider: AiProvider.anthropic, apiKey: 'sk-ant'),
      );

      expect(client.body!['model'], 'claude-haiku-5-5');
      expect(client.body!['tool_choice'], {
        'type': 'tool',
        'name': 'log_meal_items',
      });
      expect(client.body!['thinking'], {'type': 'disabled'});
    });

    test('Anthropic built directly asks its default model the way it '
        'accepts', () async {
      // The factory passes the catalogue's mode; a direct construction must
      // not fall back to a forced call with thinking on, which Haiku 5.5
      // refuses.
      final client = CapturingClient();
      final api = AnthropicMealItemsApi(client, () => 'sk-ant');
      await api.requestItems(
        content: const MealTextContent('toast'),
        system: 'system',
      );

      expect(
        api.toolCall,
        AiModelCatalogue.anthropic
            .singleWhere((m) => m.id == AnthropicMealItemsApi.defaultModel)
            .toolCall,
      );
      expect(client.body!['model'], 'claude-haiku-5-5');
      expect(client.body!['thinking'], {'type': 'disabled'});
    });

    test('OpenRouter: Haiku 5.5 forced with reasoning off', () async {
      final client = await send(
        const AiSelection(
          provider: AiProvider.openrouter,
          apiKey: 'sk-or',
          modelId: 'anthropic/claude-haiku-5.5',
        ),
      );

      expect(client.body!['tool_choice'], isA<Map>());
      expect(client.body!['reasoning'], {'enabled': false});
    });

    test('OpenRouter: Sonnet 5.5 not forced, with room to think', () async {
      final client = await send(
        const AiSelection(provider: AiProvider.openrouter, apiKey: 'sk-or'),
      );

      expect(client.body!['model'], 'anthropic/claude-sonnet-5.5');
      expect(client.body!['tool_choice'], isNot(isA<Map>()));
      expect(client.body!.containsKey('reasoning'), isFalse);
    });

    test('OpenAI models are forced, as before', () async {
      for (final model in AiModelCatalogue.openai) {
        expect(model.toolCall, AiToolCall.forced, reason: model.id);
      }
    });
  });
}
