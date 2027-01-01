import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/ai_model_catalogue.dart';
import 'package:opennutritracker/core/utils/gemini_endpoint.dart';
import 'package:opennutritracker/core/utils/mistral_endpoint.dart';
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';
import 'package:opennutritracker/features/add_meal/data/anthropic_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/openai_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/openai_compatible_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/rate_limit_retry_client.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';

/// Turns a stored selection into the client that will carry it.
///
/// **This is the whole of provider selection.** The interpreters take a
/// [MealItemsApi] and never learn which one they were handed, because the
/// prompt and the schema never depended on the destination — so adding a
/// provider is a case here and a change nowhere else.
///
/// A free function rather than a private helper in `locator.dart` so it can
/// be tested directly. The thing worth asserting is that choosing OpenRouter
/// in settings really produces an OpenRouter request pinned to the vendor
/// the screen named, and that is not observable through the locator.
/// Throws [StateError] where the selection cannot name a model. For the three
/// curated providers that is unreachable — an unknown id falls back to the
/// list's first entry — and for a server the user runs it is prevented one
/// layer up, because the model is part of what "configured" means there
/// (#738) and an unconfigured provider never reaches this function.
/// How long a server the user runs is given to answer.
///
/// Six times the hosted budget, and not a guess. #774 measured a real Ollama
/// on an **M4 Mac mini, 16 GB** — good hardware for this, not a stress case —
/// serving an 8B model: **22–24s from cold, 8–17s warm**. The 20s the hosted
/// clients use failed two of three requests after the model was unloaded, and
/// Ollama unloads after five idle minutes by default, so "the first request
/// of the meal" is the ordinary case rather than an edge one.
///
/// The margin is deliberately generous because the measurement came from the
/// fast end of the range this provider exists to serve. Someone running the
/// same model on an older laptop or a Raspberry Pi is the *point* of "your
/// own server", and a budget tuned to an M4 would quietly exclude them.
///
/// It costs nothing when the server is quick: the timeout is a ceiling on
/// waiting, not a delay. What it does cost is how long the bulk-add screen
/// can sit in its progress state, which is the open half of #774 — the fix
/// there is a progress state that does not read as a hang, not a shorter
/// ceiling.
const ownServerTimeout = Duration(seconds: 120);

/// How long a setup-time probe waits for an endpoint the user just typed.
///
/// **Defined as [ownServerTimeout] rather than as its own number, and that
/// is the point.** A probe that gave up sooner than a real request would
/// certify an endpoint the app then fails against; one that waited longer
/// would pass an endpoint every real request times out on. Either way the
/// verdict describes a request nobody will ever make. #779's probe is also
/// the *first* request a machine ever sees, so its model is cold by
/// definition — exactly the case #774 measured at 22–24s.
const aiEndpointProbeTimeout = ownServerTimeout;

/// How a server the user runs is asked for the tool call.
///
/// **`required` by default, and not by name**: #733 measured that Ollama has
/// no `tool_choice` field at all and llama.cpp — LM Studio's llama.cpp engine
/// included — silently downgrades an object to `"auto"`, so a named function
/// would be a request most of these servers quietly ignore. The prompts never
/// tell the model to call the tool, so a downgraded request answers in prose
/// and fails as "no tool call". `required` is what the app means with one
/// tool defined, and where it is unsupported the reply lands as that same
/// refusal.
///
/// Gemini is the exception: #1257 reports that its OpenAI-compatible layer
/// returns the meal only when the function is named. Matched on the host
/// rather than on the model id: the id is free text, and the host is what
/// decides who answers.
ToolChoiceMode ownServerToolChoice(Uri endpoint) =>
    isGeminiEndpoint(endpoint)
    ? ToolChoiceMode.namedFunction
    : ToolChoiceMode.anyTool;

/// How much a model behind the user's address may generate, or null for the
/// client's own default.
///
/// Several of the models Mistral hosts think first, some of them always, and
/// `max_tokens` covers the thinking: the reasoning example in its own
/// documentation is a 1114-token completion, past the default. A model cut off
/// while it thinks about the photograph never gets to answer. 8192 is what
/// about 70 tokens a second produces inside [ownServerTimeout], and it is a
/// ceiling: a short answer costs the same. Chosen, not measured.
///
/// By host, and not for every server: vLLM refuses a `max_tokens` larger than
/// the context it was started with, and a server at home may be started with
/// less than this. Mistral's models hold far more.
int? ownServerMaxTokens(Uri endpoint) =>
    isMistralEndpoint(endpoint) ? 8192 : null;

/// What a Gemini error body says that its status does not.
///
/// Google answers a mistyped key with **HTTP 400** and `API_KEY_INVALID` in
/// the body's `details`. Read by status alone that is a rejected request,
/// which the text path keeps quiet about and the photo path calls an
/// unreadable picture, so the one fix that works — replacing the key — was
/// never suggested. Matched as a substring because the OpenAI-compatible
/// layer sometimes wraps the error object in a list. Anything else is left
/// to the status.
MealInterpreterFailure? geminiFailureFromBody(String body) =>
    body.contains('API_KEY_INVALID') ? MealInterpreterFailure.auth : null;

/// Turns a stored selection into the client that will carry it.
///
/// [timeout] overrides the per-provider default. It exists for the probe,
/// which is not an ordinary request: it runs once at setup, against an
/// address nobody has spoken to yet, and giving up on it early is how a
/// perfectly good server gets recorded as unfit.
///
/// [stillWanted] is asked before a rate-limited request is sent again, and
/// false keeps it from being sent. See [RateLimitRetryClient].
MealItemsApi mealItemsApiFor(
  http.Client client,
  AiSelection selection, {
  Duration? timeout,
  Future<bool> Function()? stillWanted,
}) {
  final budget =
      timeout ??
      switch (selection.provider) {
        AiProvider.anthropic => AnthropicMealItemsApi.defaultTimeout,
        AiProvider.openrouter => OpenAiCompatibleMealItemsApi.defaultTimeout,
        AiProvider.openai => OpenAiMealItemsApi.defaultTimeout,
        AiProvider.ownServer => ownServerTimeout,
      };
  // Inside each client's timeout, so a retried 429 never makes a read take
  // longer than it could before — see [RateLimitRetryClient].
  client = RateLimitRetryClient(
    // The only provider whose address the user supplies, so the only one
    // where plaintext is possible at all — the other three are compiled-in
    // `https://`. Wrapping here rather than at the call site means any
    // future caller of this factory is covered without knowing to ask.
    //
    // Inside the retry, so the guard's name lookup counts against the budget
    // and a second attempt is checked like the first.
    selection.provider == AiProvider.ownServer
        ? GuardedPlaintextClient(client)
        : client,
    budget: budget,
    stillWanted: stillWanted,
  );
  final model = AiModelCatalogue.resolve(selection.provider, selection.modelId);
  final modelId = model?.id ?? selection.modelId;
  if (modelId == null) {
    throw StateError('no model for ${selection.provider.name}');
  }
  // The hosted three cannot be reached without one; only the fourth may have
  // none, and it must not send an empty bearer.
  String key() => selection.apiKey ?? '';

  return switch (selection.provider) {
    AiProvider.anthropic => AnthropicMealItemsApi(
      client,
      key,
      model: modelId,
      timeout: budget,
      toolCall: model?.toolCall ?? AiToolCall.forced,
    ),
    AiProvider.openrouter => OpenAiCompatibleMealItemsApi.openRouter(
      client,
      key,
      model: modelId,
      // Pinned with fallbacks off, so the vendor named in settings is the
      // vendor that served the request rather than the one the slug happens
      // to mention. Unpinned, `anthropic/claude-haiku-4.5` was answered by
      // Amazon Bedrock on every attempt of a three-run probe.
      providers: model?.providers,
      timeout: budget,
      toolCall: model?.toolCall ?? AiToolCall.forced,
    ),
    // No pin and no metadata header: reached directly, so there is no broker
    // to constrain and nobody in between to name.
    AiProvider.openai => OpenAiMealItemsApi(
      client,
      key,
      model: modelId,
      timeout: budget,
    ),
    // The user's own address and no broker. How hard to insist on the tool
    // call depends on what answers there — see [ownServerToolChoice].
    AiProvider.ownServer => OpenAiCompatibleMealItemsApi(
      client,
      selection.apiKey == null ? null : key,
      model: modelId,
      endpoint: Uri.parse(selection.endpoint!),
      toolChoice: ownServerToolChoice(Uri.parse(selection.endpoint!)),
      maxTokens: ownServerMaxTokens(Uri.parse(selection.endpoint!)),
      failureFromBody: isGeminiEndpoint(Uri.parse(selection.endpoint!))
          ? geminiFailureFromBody
          : null,
      // The two halves of #774, and they only make sense together. The
      // longer budget is what stops a cold model load being reported as a
      // failure at all; the classification is what stops the failures that
      // remain — a machine that genuinely cannot serve this model in two
      // minutes — from being described as a network problem.
      timeout: budget,
      timeoutFailure: MealInterpreterFailure.timeout,
    ),
  };
}
