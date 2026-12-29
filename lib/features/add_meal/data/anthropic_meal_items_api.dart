import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/ai_model_catalogue.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// Asks Claude directly, over the Messages API, for a list of food items.
///
/// One of two [MealItemsApi] implementations. This one holds nothing but
/// Anthropic's wire format: the prompts, the counts-only rule and
/// [mealItemsToolSchema] live above the seam, shared with every provider.
class AnthropicMealItemsApi implements MealItemsApi {
  static final _log = Logger('AnthropicMealItemsApi');

  static const _endpoint = 'https://api.anthropic.com/v1/messages';

  /// Pinned rather than tracking "latest": a silent model change would move
  /// behaviour the user never asked to change, and these calls are cheap
  /// enough that the smallest current model is the right default. Haiku 5.5
  /// takes images as well as text, so both paths share it.
  static const defaultModel = 'claude-haiku-5-5';

  /// The API version header Anthropic requires. Pinned for the same reason.
  static const _apiVersion = '2023-06-01';

  /// Small on purpose. This returns a short list of short strings; a large
  /// budget only buys a longer runaway before it is cut off.
  static const _maxTokens = 1024;

  /// Matches the other remote data sources in this repo. Without it a
  /// stalled connection hangs until the OS gives up, which means the user
  /// waits instead of being told, or falling back to the parser.
  static const defaultTimeout = Duration(seconds: 20);

  final http.Client _client;
  final String Function() _apiKey;
  final String model;

  /// Defaults to what [defaultModel] accepts: Haiku 5.5 refuses a forced
  /// call while it thinks.
  final AiToolCall toolCall;

  /// Injectable so the stalled-connection tests do not spend the real twenty
  /// seconds proving it. Raising the production value should not quietly
  /// make the suite slower.
  final Duration timeout;

  AnthropicMealItemsApi(
    this._client,
    this._apiKey, {
    this.model = defaultModel,
    this.timeout = defaultTimeout,
    this.toolCall = AiToolCall.forcedThinkingOff,
  });

  /// Sends one forced tool call and returns the validated items.
  @override
  Future<MealTextParseResult> requestItems({
    required MealContent content,
    required String system,
  }) async {
    final body = jsonEncode({
      'model': model,
      'max_tokens': _maxTokens,
      'system': system,
      'tools': [
        {
          'name': mealItemsToolName,
          'description': mealItemsToolDescription,
          'input_schema': mealItemsToolSchema,
        },
      ],
      // Forcing the tool is what makes the reply parseable. Without it the
      // model may answer in prose and every caller needs a fallback parser.
      // Thinking off where a forced call needs it, and `auto` where a
      // forced call is refused; `between_tools` is the thinking setting
      // Sonnet 5.5 accepts with `auto`.
      ...switch (toolCall) {
        AiToolCall.forced => {
          'tool_choice': {'type': 'tool', 'name': mealItemsToolName},
        },
        AiToolCall.forcedThinkingOff => {
          'tool_choice': {'type': 'tool', 'name': mealItemsToolName},
          'thinking': {'type': 'disabled'},
        },
        AiToolCall.auto => {
          'tool_choice': {'type': 'auto'},
          'thinking': {'type': 'between_tools'},
        },
      },
      'messages': [
        {'role': 'user', 'content': _contentJson(content)},
      ],
    });

    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(_endpoint),
            headers: {
              'content-type': 'application/json',
              'x-api-key': _apiKey(),
              'anthropic-version': _apiVersion,
            },
            body: body,
          )
          .timeout(timeout);
    } catch (e) {
      // Deliberately not logging `e`: a socket error can carry the request
      // URL and, on some platforms, part of the payload — which for the
      // photo path is the photograph.
      throw const MealInterpreterException('request failed');
    }

    if (response.statusCode != 200) {
      _log.warning('Interpreter call failed with ${response.statusCode}');
      throw MealInterpreterException(
        'provider returned ${response.statusCode}',
        failure: _failureFor(response.statusCode),
        statusCode: response.statusCode,
      );
    }

    return validateParsedMealItems(
      _itemsFrom(response.body),
      // Only the typed path corroborates: a photograph states no units at
      // all, and its own counts-only filter already drops them.
      statedIn: content is MealTextContent ? content.text : null,
    );
  }

  /// What Anthropic's status codes mean here.
  ///
  /// Lives in this client rather than on [MealInterpreterException] because
  /// the same number does not mean the same thing to every provider, and a
  /// shared reading of it would have to be right for all of them at once.
  ///
  /// **400 was measured, not assumed.** Running a corpus of real photographs
  /// found that JPEGs carrying Adobe APP14 markers were refused with a 400
  /// on every attempt, while the same picture re-encoded went through.
  /// Retrying one of those never succeeds, so it must not be offered to the
  /// user as retryable.
  ///
  /// 404 is kept as a capability refusal so this move changes no behaviour,
  /// but it is not reachable on this path: the direct client's model is
  /// pinned and takes images. A broker can be pointed at a model that does
  /// not, which is where that case actually comes from.
  static MealInterpreterFailure _failureFor(int statusCode) =>
      switch (statusCode) {
        // 403 is `permission_error` here — "your API key does not have
        // permission" — so it genuinely belongs with 401. That is *not* true
        // of every provider, which is why this switch is per client.
        401 || 403 => MealInterpreterFailure.auth,
        400 || 422 => MealInterpreterFailure.rejected,
        // `billing_error`. Distinct from the 429 below, which is
        // `rate_limit_error` — going too fast, not unable to pay.
        402 => MealInterpreterFailure.billing,
        404 => MealInterpreterFailure.unsupported,
        _ => MealInterpreterFailure.transient,
      };

  /// Anthropic's message content. **Image before text**, which is what
  /// Anthropic's own vision guidance recommends — and the opposite of what
  /// OpenRouter recommends, which is why this rendering is per-client rather
  /// than on [MealContent].
  Object _contentJson(MealContent content) => switch (content) {
    MealTextContent(:final text) => text,
    MealPhotoContent(:final mediaType, :final base64Data) => [
      {
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': mediaType,
          'data': base64Data,
        },
      },
      {'type': 'text', 'text': mealPhotoContentPrompt},
    ],
  };

  /// Raises for a reply that stopped before the model was done, whatever it
  /// holds.
  ///
  /// **Cut off, even a tool call that reads well is not used.** `input` is an
  /// object whether or not the model finished it, so a list that lost its last
  /// foods looks like a whole one. The other two clients get the arguments as
  /// text, where half of it does not parse. Without a call it says nothing
  /// about the model: one that thinks first can spend [_maxTokens] thinking.
  /// Anthropic lists `model_context_window_exceeded` beside `max_tokens`, and
  /// has both treated as truncated.
  ///
  /// **A refusal is about this request**, so it is no `unsupported`: another
  /// photo may well be read. It can follow a complete tool call, which
  /// Anthropic says not to run.
  /// https://platform.claude.com/docs/en/build-with-claude/handling-stop-reasons
  static void _throwIfStoppedEarly(Object? stopReason) {
    switch (stopReason) {
      case 'max_tokens' || 'model_context_window_exceeded':
        throw const MealInterpreterException(
          'reply cut off',
          failure: MealInterpreterFailure.cutOff,
        );
      case 'refusal':
        throw const MealInterpreterException(
          'request refused by the model',
          failure: MealInterpreterFailure.rejected,
        );
    }
  }

  /// Pulls the tool input out of the reply. Every shape that is not the one
  /// expected raises rather than guessing, so a changed API surfaces as a
  /// handled failure instead of silent nonsense.
  List<ParsedMealItem> _itemsFrom(String responseBody) {
    final Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(responseBody) as Map<String, dynamic>;
    } catch (_) {
      throw const MealInterpreterException('malformed response');
    }

    final content = decoded['content'];
    if (content is! List) {
      throw const MealInterpreterException('response has no content');
    }

    _throwIfStoppedEarly(decoded['stop_reason']);

    for (final block in content) {
      if (block is! Map) continue;
      if (block['type'] != 'tool_use') continue;
      if (block['name'] != mealItemsToolName) continue;

      // Checked rather than cast: a provider returning something other than
      // an object here would otherwise throw a TypeError straight past the
      // exception surface the callers rely on.
      final input = block['input'];
      return mealItemsFromJson(input is Map ? input['items'] : null);
    }

    throw MealInterpreterException(
      'response has no tool call',
      // Not the default `transient`, which would send the user to check a
      // connection that just delivered a 200. A model that will not call the
      // tool will not call it next time either, and `unsupported` already
      // names exactly this: "no provider of it honours a forced tool call".
      // Ollama has no `tool_choice` field at all (#733), so on the most
      // popular local runtime this is the expected failure rather than a
      // rare one, and #779's probe has to be able to tell it from a blip.
      failure: MealInterpreterFailure.unsupported,
    );
  }
}
