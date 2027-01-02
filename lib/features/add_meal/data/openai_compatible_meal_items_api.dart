import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/ai_model_catalogue.dart';
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_tool.dart';

/// Asks a model for food items through OpenRouter, which brokers the request
/// on to whichever provider actually serves it.
///
/// The sibling of [AnthropicMealItemsApi] rather than a branch inside it.
/// The two share a schema, a tool name and a set of prompts, and agree on
/// nothing else: tools are wrapped in a `function` object, images are a data
/// URI instead of a base64 source block, the parts of a message go in the
/// opposite order, tool arguments come back as a JSON *string*, and a failed
/// generation arrives as HTTP 200. Every one of those is a place a shared
/// class would need a provider check, and a class that is a chain of provider
/// checks is two classes with extra steps.
/// How hard the request insists on a tool call, which is the one thing the
/// OpenAI-compatible runtimes genuinely disagree about.
///
/// Measured in #733: only vLLM honours a named function. llama.cpp parses
/// `tool_choice` as a *string* and silently downgrades an object to `"auto"`
/// — no error, the forcing simply discarded. **Ollama has no such field at
/// all.** With one tool defined, `"required"` says what the app means
/// wherever it exists.
///
/// An explicit mode rather than an `if`, because this is a behavioural fork
/// and not a formatting one: it changes what the model is asked to do, and a
/// shared class is exactly where that would otherwise grow into a chain of
/// provider checks.
enum ToolChoiceMode {
  /// `{"type": "function", "function": {"name": ...}}`.
  namedFunction,

  /// `"required"` — any tool, and there is only one.
  anyTool,

  /// Omitted. The model may answer in prose, which surfaces as the existing
  /// *no tool call* failure rather than as a wrong number.
  unforced,
}

/// The facts that are true only when OpenRouter is in the path.
///
/// Grouped rather than passed as three parameters because they are one
/// thing: the routing block, the metadata header and the pin check all exist
/// to constrain and then verify a **broker**. Pointed at a machine in the
/// user's house there is no broker, and a request asserting
/// `data_collection: "deny"` to their own server is a claim the app cannot
/// mean.
class OpenRouterBroker {
  /// Providers this request may be served by, or null to let OpenRouter
  /// route freely.
  ///
  /// When set, fallbacks are switched off, so the provider named in the app
  /// is the provider that served the request — guaranteed rather than
  /// likely. That matters because a model slug does not name its provider: a
  /// probe of `anthropic/claude-haiku-4.5` with no pin was served by Amazon
  /// Bedrock on all three attempts.
  final List<String>? providers;

  const OpenRouterBroker({this.providers});
}

/// Asks a model for food items over the OpenAI-compatible wire format.
///
/// One class for OpenRouter **and** for a server the user runs, because #733
/// measured that everything below the wire format is byte-identical across
/// OpenRouter, Ollama, LM Studio, llama.cpp and vLLM: the tool wrapper, the
/// data-URI image, arguments-as-a-string, and every guarantee enforced in
/// Dart afterwards. Only *policy* differs, and policy is what a parameter is
/// for.
///
/// That is the opposite of the split from [AnthropicMealItemsApi], which
/// exists because those two agree on nothing about shape.
class OpenAiCompatibleMealItemsApi with MealToolCalls {
  static final _log = Logger('OpenAiCompatibleMealItemsApi');

  static final openRouterEndpoint = Uri.parse(
    'https://openrouter.ai/api/v1/chat/completions',
  );

  static const _maxTokens = 1024;

  static const defaultTimeout = Duration(seconds: 20);

  final http.Client _client;

  /// Null when the destination wants no credential, which is the normal state
  /// for a locally-run server. No `authorization` header is sent then — the
  /// runtimes ignore a stray one, but sending a bearer token to a machine
  /// that never asked for one is not something to do by accident.
  final String Function()? _apiKey;

  /// Where the request goes. A field rather than a constant, which is the
  /// whole of what makes a user-supplied server reachable.
  final Uri endpoint;

  /// Null when nothing is brokering the request.
  final OpenRouterBroker? broker;

  final ToolChoiceMode toolChoice;

  /// OpenRouter's `reasoning.enabled: false`, for a model that thinks by
  /// default and refuses a forced call while it does.
  final bool reasoningOff;

  /// What a status code means here. A parameter because the same number does
  /// not mean the same thing to every destination — #695 — and a local
  /// runtime's 404 is "that model is not pulled", not "that model was
  /// retired".
  ///
  /// The last word and not the first: [failureFromBody], and on a 403
  /// [_forbiddenBecause], are asked before it.
  final MealInterpreterFailure Function(int statusCode) failureFor;

  /// What an error body says that its status does not, or null for a
  /// destination that has nothing of its own to look for.
  ///
  /// Null unless a destination needs it. Google answers a bad Gemini key
  /// with a **400**, the status [failureFor] reads as a rejected request, and
  /// only the body's `API_KEY_INVALID` tells the two apart (#1257).
  final MealInterpreterFailure? Function(String body)? failureFromBody;

  /// No default. Which model is fit for this is a curation question with an
  /// answer that will change, and a constant here would quietly become that
  /// answer.
  final String model;

  final Duration timeout;

  /// What running out of [timeout] means here.
  ///
  /// A parameter for the same reason [failureFor] is one: the fact is
  /// identical everywhere — the client stopped waiting — and what the user
  /// should do about it is not. Missing a 20s budget at a hosted API is a
  /// blip, and [MealInterpreterFailure.transient] correctly says "try
  /// again". Missing a 120s budget at a machine in the user's house is not,
  /// and #774 measured what the wrong answer costs: two of three requests to
  /// a real Ollama failed on a cold model load, and every one of them told
  /// the user to go and check a connection that was working.
  ///
  /// Defaults to [MealInterpreterFailure.transient] so the hosted three keep
  /// the behaviour that was deliberate for them.
  final MealInterpreterFailure timeoutFailure;

  /// The most the model may generate, or null for the default.
  ///
  /// A parameter because no one number fits every destination: thinking counts
  /// against it, and vLLM refuses one larger than the context it was started
  /// with.
  final int? maxTokens;

  OpenAiCompatibleMealItemsApi(
    this._client,
    this._apiKey, {
    required this.model,
    required this.endpoint,
    this.broker,
    this.toolChoice = ToolChoiceMode.namedFunction,
    this.failureFor = openRouterFailureFor,
    this.failureFromBody,
    this.timeout = defaultTimeout,
    this.timeoutFailure = MealInterpreterFailure.transient,
    this.reasoningOff = false,
    this.maxTokens,
  });

  /// The OpenRouter configuration, named so call sites read as intent rather
  /// than as five arguments.
  factory OpenAiCompatibleMealItemsApi.openRouter(
    http.Client client,
    String Function() apiKey, {
    required String model,
    List<String>? providers,
    Duration timeout = defaultTimeout,
    AiToolCall toolCall = AiToolCall.forced,
  }) => OpenAiCompatibleMealItemsApi(
    client,
    apiKey,
    model: model,
    endpoint: openRouterEndpoint,
    broker: OpenRouterBroker(providers: providers),
    timeout: timeout,
    toolChoice: toolCall == AiToolCall.auto
        ? ToolChoiceMode.unforced
        : ToolChoiceMode.namedFunction,
    reasoningOff: toolCall == AiToolCall.forcedThinkingOff,
  );

  @override
  Future<Object?> callTool({
    required MealTool tool,
    required MealContent content,
    required String system,
  }) async {
    final body = jsonEncode({
      'model': model,
      // An unforced model may think first, which the budget has to hold;
      // one that must not think is told so.
      'max_tokens':
          maxTokens ??
          (toolChoice == ToolChoiceMode.unforced && broker != null
              ? 4 * _maxTokens
              : _maxTokens),
      if (reasoningOff) 'reasoning': {'enabled': false},
      // No top-level `system` field here: the OpenAI-compatible shape wants
      // it as the first message.
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': _contentJson(content)},
      ],
      'tools': [
        {
          'type': 'function',
          'function': {
            'name': tool.name,
            'description': tool.description,
            'parameters': tool.schema,
            // **No `strict: true`.** It looks like free rigour and is not.
            //
            // OpenAI's strict mode requires every key in `properties` to
            // also appear in `required`, and refuses the whole request
            // otherwise: "'required' is required to be supplied and to be an
            // array including every key in properties. Missing 'quantity'."
            // Measured — every call to every `openai/*` model failed with a
            // 400, text included.
            //
            // That constraint is *not* the reason to skip it, though this
            // comment used to say so. A nullable union satisfies strict
            // while keeping the field optional — OpenAI sanctions exactly
            // that: "it is possible to emulate an optional parameter by
            // using a union type with `null`" — and `_mealItemFrom` already
            // maps an explicit null to null, so absent and null already
            // produce the identical item. The option exists; it was
            // rejected for a reason that did not hold.
            //
            // The real reason is that strict buys this design nothing.
            // Enforcement is in Dart: `_mealItemFrom` reads three keys and
            // drops the rest, so a model emitting a calorie field loses it
            // regardless. And what strict would add — constraining the unit
            // enum, forbidding a missing `query` — `validateParsedMealItems`
            // already handles *better*, dropping an unrecognised unit and
            // keeping the food rather than refusing the whole reply.
            //
            // Settled in #683, which generalised it: the app never relies on
            // provider-side constrained decoding. See `mealItemsToolSchema`.
            //
            // A direct OpenAI client would have to send `strict: false`
            // explicitly — on the Responses API, omitting it normalises the
            // schema into strict mode rather than leaving it alone.
          },
        },
      ],
      if (toolChoice == ToolChoiceMode.namedFunction)
        'tool_choice': {
          'type': 'function',
          'function': {'name': tool.name},
        }
      else if (toolChoice == ToolChoiceMode.anyTool)
        'tool_choice': 'required',
      if (broker != null) 'provider': {
        // Without this, OpenRouter documents that a provider which does not
        // support a parameter still receives the request and ignores it —
        // and `tool_choice` is not in the set it steers by. A dropped
        // `tool_choice` means a prose answer this client cannot read, which
        // would surface as "malformed response" rather than as the
        // capability problem it is. With it, an unfit provider is refused up
        // front with a 404 the user can be told about.
        // Not for a model asked not to think: OpenRouter's filter refuses a
        // forced `tool_choice` to Haiku 5.5 on every endpoint (404, measured
        // 2026-10-28), though Anthropic serves it with thinking off. The pin
        // below still names who serves it.
        if (!reasoningOff) 'require_parameters': true,
        // Routing default is `allow`, meaning providers that store input
        // non-transiently and may train on it are eligible. The app cannot
        // promise a destination's behaviour it never asked for.
        //
        // Enforced here as a policy field rather than by reading the slug:
        // free *usage* triggers the training clauses, not the `:free`
        // suffix, so slug inspection would be a check that looks like one
        // and is not.
        'data_collection': 'deny',
        if (broker?.providers case final only?) ...{
          'only': only,
          'allow_fallbacks': false,
        },
      },
    });

    final http.Response response;
    try {
      response = await _client
          .post(
            endpoint,
            headers: {
              'content-type': 'application/json',
              if (_apiKey?.call() case final key? when key.isNotEmpty)
                'authorization': 'Bearer $key',
              // Opts the reply into `openrouter_metadata`, which names the
              // provider that actually served the request. Without it the
              // response says nothing about who received the payload, and a
              // project that invites you to verify its destination list
              // cannot be structurally unable to name one. Meaningless to a
              // server the user runs, so it is not sent there.
              if (broker != null) 'x-openrouter-metadata': 'enabled',
              // Deliberately no HTTP-Referer or X-Title. Those are
              // OpenRouter's app-attribution headers and they put the app on
              // a public leaderboard, which is not something to opt a user
              // into as a side effect of them saving a key.
            },
            body: body,
          )
          .timeout(timeout);
    } on InsecureDestinationException {
      // Ahead of the catch-all, which would report this as `transient` and
      // send the user to check a connection the app deliberately never
      // opened. The host is not logged: it is the address of a machine in
      // somebody's house, and this exception is raised on requests that may
      // carry a photograph of their dinner.
      _log.warning('Refused a plaintext request to a public address');
      throw const MealInterpreterException(
        'plaintext to a public address',
        failure: MealInterpreterFailure.insecureDestination,
      );
    } on TimeoutException {
      // Ahead of the catch-all below, which is the whole point: until #774
      // this arrived here as an ordinary socket failure and was reported as
      // `transient` along with everything else, so a model that was merely
      // still loading was indistinguishable from a network that had dropped.
      _log.info('Interpreter call exceeded ${timeout.inSeconds}s');
      throw MealInterpreterException(
        'request timed out',
        failure: timeoutFailure,
        hasAnswer: false,
      );
    } catch (e) {
      // Not logging `e`, for the same reason as the Anthropic client: a
      // socket error can carry part of the payload, and on the photo path
      // that payload is the photograph.
      throw const MealInterpreterException(
        'request failed',
        hasAnswer: false,
      );
    }

    if (response.statusCode != 200) {
      _log.warning('Interpreter call failed with ${response.statusCode}');
      final body = _errorBodyOf(response);
      throw MealInterpreterException(
        'provider returned ${response.statusCode}',
        failure:
            failureFromBody?.call(body) ??
            (response.statusCode == 403 ? _failureFromForbidden(body) : null) ??
            failureFor(response.statusCode),
        statusCode: response.statusCode,
      );
    }

    final Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw const MealInterpreterException('malformed response');
    }

    _warnIfThePinDidNotHold(decoded);

    return _itemsFrom(decoded, tool);
  }

  /// Checks that the provider named in the app is the one that answered.
  ///
  /// Settings states the serving vendor as a guarantee rather than a guess,
  /// and `only` + `allow_fallbacks: false` is what earns that word. This is
  /// the only way to find out at runtime whether it held — otherwise the app
  /// makes a claim about where a photograph went and never once checks it.
  ///
  /// Logged, never thrown. The reply is a valid answer to the user's
  /// question, and costing them their meal entry over a routing discrepancy
  /// would be a worse outcome than the discrepancy. The metadata is also
  /// absent on cache hits and on failures that never reached the router, so
  /// absence is not a finding.
  void _warnIfThePinDidNotHold(Map<String, dynamic> decoded) {
    final pinned = broker?.providers;
    if (pinned == null) return;

    final metadata = decoded['openrouter_metadata'];
    final endpoints = metadata is Map ? metadata['endpoints'] : null;
    final available = endpoints is Map ? endpoints['available'] : null;
    if (available is! List) return;

    for (final endpoint in available) {
      if (endpoint is! Map || endpoint['selected'] != true) continue;
      final servedBy = endpoint['provider'];
      if (servedBy is! String) continue;

      // Case-insensitive because the metadata names a provider in display
      // form ("Anthropic") while the pin is a slug ("anthropic"). That is a
      // heuristic and it can mismatch for a vendor whose display name is not
      // its slug — acceptable when the only consequence is a log line.
      final held = pinned.any(
        (provider) => provider.toLowerCase() == servedBy.toLowerCase(),
      );
      if (!held) _log.warning('Pinned to $pinned but served by $servedBy');
      return;
    }
  }

  /// OpenRouter's message content. **Text before image**, which its own image
  /// documentation recommends — and the opposite of what the Anthropic client
  /// sends, which is the clearest single reason these are two classes.
  Object _contentJson(MealContent content) => switch (content) {
    MealTextContent(:final text) => text,
    MealPhotoContent(:final mediaType, :final base64Data, :final note) => [
      {'type': 'text', 'text': mealPhotoContentText(note)},
      {
        'type': 'image_url',
        'image_url': {'url': 'data:$mediaType;base64,$base64Data'},
      },
    ],
  };

  /// Pulls the tool arguments out of the reply.
  ///
  /// Two shapes here that the Anthropic client does not have to think about.
  /// A generation that failed part-way through arrives as **HTTP 200** with
  /// `finish_reason: "error"` and the real status inside the choice, so the
  /// status line alone cannot be trusted. And `arguments` is a JSON string
  /// rather than an object, so it is decoded a second time.
  Object? _itemsFrom(Map<String, dynamic> decoded, MealTool tool) {
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      // OpenRouter's documented form for a provider that fails after the 200
      // was sent: an error object, and no choices at all.
      final error = decoded['error'];
      if (error is Map) throw _failedGeneration(error);
      throw const MealInterpreterException('response has no choices');
    }

    final choice = choices.first;
    if (choice is! Map) {
      throw const MealInterpreterException('response has no choices');
    }

    _throwIfFailedGeneration(choice);

    final message = choice['message'];
    final toolCalls = message is Map ? message['tool_calls'] : null;
    if (toolCalls is! List) {
      throw _noToolCall(choice);
    }

    for (final call in toolCalls) {
      if (call is! Map) continue;
      final function = call['function'];
      if (function is! Map) continue;
      if (function['name'] != tool.name) continue;

      try {
        final items = _argumentsFrom(function['arguments']);
        // The caller reads the list, but only this class sees that the reply
        // was cut short, so a list it could not use has to fail here.
        if (_hitTheCap(choice)) tool.check?.call(items);
        return items;
      } on MealInterpreterException {
        // Half a tool call. Left as `transient`, it would send the user to
        // check a connection that is fine, and the next try ends here too.
        if (!_hitTheCap(choice)) rethrow;
        throw const MealInterpreterException(
          'reply cut off inside the tool call',
          failure: MealInterpreterFailure.cutOff,
        );
      }
    }

    throw _noToolCall(choice);
  }

  /// Whether the reply stopped because it reached a cap on its length.
  /// `model_length` is listed beside `length` in Mistral's reference and reads
  /// as the same thing for the context window.
  static bool _hitTheCap(Map<dynamic, dynamic> choice) =>
      const {'length', 'model_length'}.contains(choice['finish_reason']);

  /// What a reply without the tool call says, which depends on whether the
  /// model had finished.
  ///
  /// **Cut off at the token budget, it says nothing about the model.** One
  /// that thinks first spends [maxTokens] before it answers, and reading that
  /// as a refusal can report a model that takes photographs as text only
  /// (#1723).
  ///
  /// **Finished, it is a refusal.** Not the default `transient`, which would
  /// send the user to check a connection that just delivered a 200. A model
  /// that will not call the tool will not call it next time either, and
  /// `unsupported` already names exactly this: "no provider of it honours a
  /// forced tool call". Ollama has no `tool_choice` field at all (#733), so on
  /// the most popular local runtime this is the expected failure rather than a
  /// rare one, and #779's probe has to be able to tell it from a blip.
  ///
  /// **Stopped by a content filter, it is this request that was refused**, as
  /// OpenRouter's 403 for flagged input is: another photo may well be read.
  MealInterpreterException _noToolCall(Map<dynamic, dynamic> choice) {
    if (_hitTheCap(choice)) {
      return const MealInterpreterException(
        'reply cut off before the tool call',
        failure: MealInterpreterFailure.cutOff,
      );
    }
    if (choice['finish_reason'] == 'content_filter') {
      return const MealInterpreterException(
        'reply stopped by a content filter',
        failure: MealInterpreterFailure.rejected,
      );
    }
    return const MealInterpreterException(
      'response has no tool call',
      failure: MealInterpreterFailure.unsupported,
    );
  }

  /// A 200 that is not a success.
  ///
  /// The embedded code is carried out as the exception's status so the whole
  /// taxonomy — auth, rejected request, capability refusal, transient — works
  /// the same for a failure that arrived this way as for one that arrived on
  /// the status line. A caller should not have to know which envelope its
  /// provider used to report a rate limit.
  void _throwIfFailedGeneration(Map<dynamic, dynamic> choice) {
    if (choice['finish_reason'] == 'error') {
      throw _failedGeneration(choice['error']);
    }
  }

  MealInterpreterException _failedGeneration(Object? error) {
    final code = error is Map ? error['code'] : null;
    // A number or nothing: the field is from outside, and text in it could
    // quote the request.
    _log.warning(
      'Interpreter generation failed with ${code is int ? code : 'no status'}',
    );
    return MealInterpreterException(
      'generation failed',
      failure: code is int
          ? (code == 403 ? _forbiddenBecause(error) : null) ?? failureFor(code)
          : MealInterpreterFailure.transient,
      statusCode: code is int ? code : null,
    );
  }

  /// What OpenRouter's status codes mean here.
  ///
  /// Lives in this client rather than on [MealInterpreterException] because
  /// the same number does not mean the same thing to every provider, and a
  /// shared reading of it would have to be right for all of them at once.
  ///
  /// **404 was probed, not assumed.** With `provider.require_parameters`
  /// set, OpenRouter answered 404 for both "No endpoints found that support
  /// image input" and "No endpoints found that can handle the requested
  /// parameters". Neither improves on a retry and neither is anything to do
  /// with the connection, so both must be told apart from a transient
  /// failure — otherwise the user is sent to check their network forever
  /// over a choice they made in settings.
  ///
  /// 400 is a rejected request for the same measured reason as on the direct
  /// client: a corpus of real photographs found JPEGs carrying Adobe APP14
  /// markers refused with a 400 every time, while the same picture re-encoded
  /// went through.
  static MealInterpreterFailure openRouterFailureFor(int statusCode) =>
      switch (statusCode) {
        401 => MealInterpreterFailure.auth,
        400 || 422 => MealInterpreterFailure.rejected,
        // **403 is not auth here**, unlike on the Anthropic client, where it
        // is `permission_error`. OpenRouter sends it for flagged input, a
        // spent budget, a missing permission, a workspace rule and, users
        // report, a region block (#1710). [_forbiddenBecause] picks out the
        // first two by the body. This is the answer for the rest, so it may
        // claim nothing about the photo or the key.
        403 => MealInterpreterFailure.forbidden,
        // `payment_required`: "Your account or API key has insufficient
        // credits." Separate from the 429 below, `rate_limit_exceeded`,
        // which clears on its own where this one does not.
        402 => MealInterpreterFailure.billing,
        404 => MealInterpreterFailure.unsupported,
        _ => MealInterpreterFailure.transient,
      };

  /// The longest error body worth reading. OpenRouter's are a few hundred
  /// bytes.
  static const _maxErrorBytes = 64 * 1024;

  /// The text of an error body, or nothing for one that cannot be read, which
  /// leaves the status to speak for itself. `Response.body` throws on bytes
  /// that do not match the charset the server claimed.
  static String _errorBodyOf(http.Response response) {
    if (response.bodyBytes.length > _maxErrorBytes) return '';
    try {
      return response.body;
    } catch (_) {
      return '';
    }
  }

  /// [_forbiddenBecause] for a whole body, or null for one that does not parse.
  static MealInterpreterFailure? _failureFromForbidden(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map ? _forbiddenBecause(decoded['error']) : null;
    } catch (_) {
      return null;
    }
  }

  /// Why OpenRouter refused with a 403, where its error object says so.
  ///
  /// Only documented fields decide, and never `message`, which is prose that
  /// can quote the input. A region block has no documented form, so it is not
  /// recognised: it is among what is left when this returns null.
  /// https://openrouter.ai/docs/api/reference/errors-and-debugging
  static MealInterpreterFailure? _forbiddenBecause(Object? error) {
    final metadata = error is Map ? error['metadata'] : null;
    if (metadata is! Map) return null;

    return switch (metadata) {
      {
        'limit_source':
            'openrouter_guardrail_budget' ||
            'openrouter_workspace_budget' ||
            'openrouter_key_limit',
      } =>
        MealInterpreterFailure.billing,
      {'error_type': 'content_policy_violation' || 'refusal'} ||
      // The moderation shape, and the one a guardrail's content check sends.
      {'reasons': List()} ||
      {'flagged_input': String()} ||
      {'patterns': List()} => MealInterpreterFailure.rejected,
      _ => null,
    };
  }

  /// `arguments` is documented as a string of JSON. An object is accepted too
  /// rather than failing a reply that is otherwise exactly right — some
  /// providers send one, and the schema is enforced either way.
  Object? _argumentsFrom(Object? arguments) {
    final Object? decoded;
    if (arguments is String) {
      try {
        decoded = jsonDecode(arguments);
      } catch (_) {
        throw const MealInterpreterException(
          'tool call has malformed arguments',
        );
      }
    } else {
      decoded = arguments;
    }

    return decoded is Map ? decoded['items'] : null;
  }
}
