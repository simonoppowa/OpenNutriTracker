import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';

/// Mistral's hosted API reached through "your own server". #1723.
///
/// Answers the way Mistral's published OpenAPI document says it does: an
/// unknown field is refused (`additionalProperties: false` on every object of
/// the request), and `max_tokens` is "the maximum number of tokens to generate
/// in the completion", which a model that thinks spends before it answers.
///
/// Built from the documentation, not recorded from the service. The status
/// for an image sent to a text-only model is the one part Mistral does not
/// document; 400 is assumed.
class _FakeMistral extends http.BaseClient {
  /// Tokens the model thinks for before it answers, per leg.
  final int textThinking;
  final int photoThinking;
  final bool readsImages;

  /// Answers every request with this instead, when set.
  final int? refuseWith;

  final urls = <Uri>[];
  final bodies = <Map<String, dynamic>>[];

  _FakeMistral({
    this.textThinking = 0,
    this.photoThinking = 0,
    this.readsImages = true,
    this.refuseWith,
  });

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body =
        jsonDecode((request as http.Request).body) as Map<String, dynamic>;
    urls.add(request.url);
    bodies.add(body);

    final (status, reply) = _answer(body);
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(reply))),
      status,
      request: request,
    );
  }

  (int, Object) _answer(Map<String, dynamic> body) {
    if (refuseWith case final status?) return (status, {'detail': []});
    if (_unknownFields(body) case final unknown when unknown.isNotEmpty) {
      return (422, {'detail': 'extra fields not permitted: $unknown'});
    }

    final isPhoto = (body['messages'] as List).last['content'] is List;
    if (isPhoto && !readsImages) return (400, {'message': 'no image input'});

    final thinking = isPhoto ? photoThinking : textThinking;
    if (thinking >= (body['max_tokens'] as int)) {
      return (200, _reply('length', toolCalls: null));
    }
    return (
      200,
      _reply(
        'tool_calls',
        toolCalls: [
          {
            'id': 'call_1',
            'type': 'function',
            'index': 0,
            'function': {
              'name': mealItemsToolName,
              'arguments': '{"items":[{"query":"bread"}]}',
            },
          },
        ],
      ),
    );
  }

  static Map<String, dynamic> _reply(
    String finishReason, {
    required List<Object>? toolCalls,
  }) => {
    'choices': [
      {
        'index': 0,
        'finish_reason': finishReason,
        'message': {
          'role': 'assistant',
          'content': [
            {
              'type': 'thinking',
              'thinking': [
                {'type': 'text', 'text': 'A loaf on a board.'},
              ],
            },
          ],
          'tool_calls': toolCalls,
        },
      },
    ],
  };

  /// Every field Mistral's `ChatCompletionRequest` has, and not only the ones
  /// this app sends: a field added later must not fail here while the service
  /// takes it.
  static const _requestFields = {
    'model',
    'temperature',
    'top_p',
    'max_tokens',
    'stream',
    'stop',
    'random_seed',
    'metadata',
    'messages',
    'response_format',
    'tools',
    'tool_choice',
    'presence_penalty',
    'frequency_penalty',
    'min_tokens',
    'repetition_penalty',
    'top_k',
    'logprobs',
    'top_logprobs',
    'prompt_logprobs',
    'top_prompt_logprobs',
    'n',
    'prediction',
    'parallel_tool_calls',
    'reasoning_effort',
    'prompt_mode',
    'guardrails',
    'prompt_cache_key',
    'service_tier',
    'watermarking',
    'safe_prompt',
  };

  /// The fields in [body] that Mistral's schema does not have.
  static List<String> _unknownFields(Map<String, dynamic> body) {
    List<String> extra(Object? object, Set<String> known) => [
      for (final key in (object as Map).keys)
        if (!known.contains(key)) '$key',
    ];
    return [
      ...extra(body, _requestFields),
      for (final message in body['messages'] as List) ...[
        ...extra(message, {'role', 'content'}),
        if (message['content'] case final List chunks)
          for (final chunk in chunks) ...[
            ...extra(chunk, {'type', 'text', 'image_url'}),
            if (chunk['image_url'] case final Map image)
              ...extra(image, {'url', 'detail'}),
          ],
      ],
      for (final tool in body['tools'] as List) ...[
        ...extra(tool, {'type', 'function'}),
        ...extra(tool['function'], {
          'name',
          'description',
          'parameters',
          'strict',
        }),
      ],
    ];
  }
}

/// The address exactly as #1723 typed it, through the same resolution a save
/// puts it through.
AiSelection _selection({
  String typed = 'https://api.mistral.ai/v1/chat/completions',
  String model = 'deepseek-v4-1-flash-1214',
}) => AiSelection(
  provider: AiProvider.ownServer,
  apiKey: 'test-key',
  endpoint: AiCredentialStorage.resolveEndpoint(typed).toString(),
  modelId: model,
);

Future<AiEndpointProbe> _probe(http.Client client, [AiSelection? selection]) =>
    AiEndpointProber(
      client,
      sampleImage: (format) async => MealPhoto(
        bytes: Uint8List.fromList([1, 2, 3]),
        mediaType: format.mediaType,
      ),
    ).probe(selection ?? _selection());

void main() {
  group('the address', () {
    test('the full route, the base and the host reach the same two routes', () {
      for (final typed in [
        'https://api.mistral.ai/v1/chat/completions',
        'https://api.mistral.ai/v1/chat/completions/',
        'https://api.mistral.ai/v1',
        'https://api.mistral.ai',
      ]) {
        expect(
          AiCredentialStorage.resolveEndpoint(typed).toString(),
          'https://api.mistral.ai/v1/chat/completions',
          reason: typed,
        );
        expect(
          AiCredentialStorage.resolveModelsEndpoint(typed).toString(),
          'https://api.mistral.ai/v1/models',
          reason: typed,
        );
      }
    });
  });

  group('the request', () {
    test('both legs carry only what Mistral documents', () async {
      final mistral = _FakeMistral();

      await _probe(mistral);

      expect(mistral.urls.map((u) => '$u').toSet(), {
        'https://api.mistral.ai/v1/chat/completions',
      });
      expect(mistral.bodies, hasLength(2));
      for (final body in mistral.bodies) {
        expect(_FakeMistral._unknownFields(body), isEmpty);
        // One of `auto`, `none`, `any`, `required`.
        expect(body['tool_choice'], 'required');
      }
      // `image_url` is documented as a string or an object with a `url`.
      expect((mistral.bodies.last['messages'] as List).last['content'][1], {
        'type': 'image_url',
        'image_url': {'url': 'data:image/jpeg;base64,AQID'},
      });
    });

    test('the fake refuses what Mistral does not document, and only that', () {
      Map<String, dynamic> bodyWith(String field) => {
        'model': 'm',
        'messages': <Object>[],
        'tools': <Object>[],
        field: 'x',
      };

      expect(
        _FakeMistral._unknownFields(bodyWith('reasoning_effort')),
        isEmpty,
      );
      expect(_FakeMistral._unknownFields(bodyWith('provider')), ['provider']);
    });

    test('leaves room for a model that thinks first', () async {
      final mistral = _FakeMistral();

      await _probe(mistral);

      expect(mistral.bodies.map((b) => b['max_tokens']), [8192, 8192]);
    });

    test('and on the regional addresses too', () async {
      for (final typed in [
        'https://api.eu.mistral.ai/v1/chat/completions',
        'https://api.us.mistral.ai',
        'https://API.EU.MISTRAL.AI./v1',
      ]) {
        final mistral = _FakeMistral(photoThinking: 1114);

        final result = await _probe(mistral, _selection(typed: typed));

        expect(mistral.bodies.map((b) => b['max_tokens']), [
          8192,
          8192,
        ], reason: typed);
        expect(result.photo, AiCapability.passed, reason: typed);
      }
    });

    test('every other server keeps the budget it had', () async {
      // vLLM refuses a `max_tokens` larger than the context it was started
      // with, so a larger number everywhere would break servers that work
      // today.
      for (final typed in [
        'http://192.168.1.5:11434',
        'https://ollama.example.org/v1',
        'https://generativelanguage.googleapis.com/v1beta/openai',
        'https://api.mistral.ai.example.org/v1',
        'https://mistral.ai.example.org/v1',
        'https://api.eu.mistral.ai.example.org/v1',
        'https://api.eu-mistral.ai/v1',
        'https://api.fr.mistral.ai/v1',
        'https://eu.api.mistral.ai/v1',
        'https://evil-api.us.mistral.ai/v1',
        'https://mistral.ai/v1',
      ]) {
        final client = _FakeMistral();
        await _probe(client, _selection(typed: typed));
        expect(client.bodies.map((b) => b['max_tokens']), [
          1024,
          1024,
        ], reason: typed);
      }
    });
  });

  group('the verdict', () {
    test('a model that answers straight away passes both', () async {
      final result = await _probe(_FakeMistral());

      expect(result.text, AiCapability.passed);
      expect(result.photo, AiCapability.passed);
    });

    test(
      'a model that thinks past 1024 tokens over the photo passes',
      () async {
        // The report: text passes, photos do not, on a model that takes images.
        // 1114 is the completion size of the reasoning example in Mistral's own
        // documentation.
        final result = await _probe(
          _FakeMistral(textThinking: 400, photoThinking: 1114),
        );

        expect(result.text, AiCapability.passed);
        expect(result.photo, AiCapability.passed);
      },
    );

    test(
      'a model still thinking at the limit is not one that cannot see',
      () async {
        final result = await _probe(_FakeMistral(photoThinking: 1 << 20));

        expect(result.text, AiCapability.passed);
        expect(result.photo, AiCapability.cutOff);
        expect(result.checked, isTrue);
      },
    );

    test('nor is one still thinking about the typed meal', () async {
      // The text leg goes first, and being cut off there must neither read as
      // a refusal nor keep the photo from being asked about.
      final mistral = _FakeMistral(textThinking: 1 << 20);

      final result = await _probe(mistral);

      expect(result.text, AiCapability.cutOff);
      expect(result.photo, AiCapability.passed);
      expect(mistral.bodies, hasLength(2));
      expect(result.checked, isTrue);
    });

    test('a text-only model keeps text and loses photos', () async {
      final result = await _probe(
        _FakeMistral(readsImages: false),
        _selection(model: 'zai-glm-5-3'),
      );

      expect(result.text, AiCapability.passed);
      expect(result.photo, AiCapability.failed);
    });

    test('a request refused for its shape fails both legs', () async {
      // Told apart from a text-only model by the text row failing as well.
      final result = await _probe(_FakeMistral(refuseWith: 422));

      expect(result.text, AiCapability.failed);
      expect(result.photo, AiCapability.failed);
    });

    test('a rejected key says nothing about the model', () async {
      final result = await _probe(_FakeMistral(refuseWith: 401));

      expect(result.text, AiCapability.unknown);
      expect(result.photo, AiCapability.unknown);
    });
  });
}
