/// What a caller can usefully do about a failed interpretation.
///
/// Provider-neutral on purpose. The same HTTP status means different things
/// to different providers — 404 is a capability refusal on a broker that
/// could not find an endpoint, and merely a wrong URL somewhere else — so
/// the mapping from status to meaning belongs in each client, where the
/// evidence for it lives. Callers switch on the meaning and never see the
/// number.
enum MealInterpreterFailure {
  /// A retry might survive this: no network, a rate limit, a 5xx, a reply
  /// that did not parse. The default, because anything unrecognised is
  /// better offered as retryable than declared permanent.
  transient,

  /// The provider rejected the credential itself. Shown differently from a
  /// transient failure: telling someone to "try again later" when their key
  /// is wrong is the puzzle [AiCredentialStorage] already goes out of its
  /// way to avoid.
  auth,

  /// The provider rejected the request rather than failing to serve it. On
  /// the photo path that means the image.
  rejected,

  /// The provider refused to serve this request, and nothing it said makes
  /// what was sent the reason.
  ///
  /// A region where the model is not offered, a key without the permission, a
  /// workspace rule (#1710). Told apart from [rejected] because another photo
  /// changes nothing, from [auth] because the key may be fine, and from
  /// [unsupported] because it says nothing about what the model can do.
  forbidden,

  /// Nothing on the other end can serve this kind of request at all — the
  /// chosen model takes no images, or no provider of it honours a forced
  /// tool call. Points the user at their settings, not at their network.
  unsupported,

  /// The account cannot pay: no credit, or a spend cap reached.
  ///
  /// Its own meaning because both of the alternatives are actively wrong.
  /// [transient] tells someone to retry, which is a loop with no exit —
  /// OpenRouter states that retrying "billing, spend, or quota errors won't
  /// restore API access". [auth] sends them to check a key that works, which
  /// is exactly the misdirection this vocabulary exists to prevent.
  ///
  /// Both shipped providers answer **402** for it and **429** for an
  /// ordinary rate limit. The exceptions need the body: OpenAI reports an
  /// empty balance as a 429, and OpenRouter a spent budget as a 403.
  billing,

  /// The destination did not answer inside the budget the client allowed.
  ///
  /// Told apart from [transient] because they are different facts about
  /// different things. A transient failure is the *connection* — dropped,
  /// rate limited, refused — and checking the network is sensible advice for
  /// it. This one is the *server*: the connection worked, the request
  /// arrived, and the answer was still not finished when the client stopped
  /// waiting. Advice about a network fixes nothing.
  ///
  /// **Which destinations use it is a per-client policy, not a property of
  /// timing out** — see `OpenAiCompatibleMealItemsApi.timeoutFailure`. A
  /// hosted API that misses a 20s budget really has had a blip and really
  /// should be retried, so those clients keep reporting [transient]. A
  /// machine in the user's house that misses a 120s budget has told them
  /// something durable about that machine (#774).
  timeout,

  /// The model ran into the cap on the length of its reply before it had
  /// finished calling the tool.
  ///
  /// Says as little about what the model can do as [timeout] — one that thinks
  /// first can spend the whole cap thinking (#1723) — and is told apart from it
  /// because the advice differs. The server was awake and answered in time, so
  /// neither a retry nor a look at the network helps. What helps is a model
  /// that needs less room before it answers.
  cutOff,

  /// The request was **not sent**: it was plaintext, and the address it
  /// resolved to is not private.
  ///
  /// The only member that describes something the app did rather than
  /// something a provider answered, and it has to be told apart from
  /// [transient] for the usual reason: nothing is wrong with the network,
  /// and checking it will not help. The fix is in settings — `https://`, or
  /// an address on the user's own network.
  ///
  /// It exists because #746 and #748 measured that **neither platform blocks
  /// cleartext for this app's stack**: `dart:io` is BSD sockets rather than
  /// NSURLSession, so ATS and Android's cleartext policy never see these
  /// requests. Nothing outside the app enforces this, which makes this
  /// refusal the whole of the enforcement rather than a second line of it.
  insecureDestination,
}

/// What is known about a [MealInterpreterFailure.transient] failure.
///
/// Meals need no more than "try again" for all of these. Describing an
/// activity tells them apart, because there the user asked for the model and
/// waits for its answer (#1757).
enum MealTransientCause {
  /// Nothing came back: no connection, or no answer in time.
  noAnswer,

  /// HTTP 429. The clients report an empty balance, which one provider also
  /// sends as 429, as [MealInterpreterFailure.billing].
  rateLimited,

  /// An answer came and could not be used: a server error, or a reply that
  /// is not what was asked for.
  unusableAnswer,
}

/// Raised when an interpreter cannot produce a result. Carries no response
/// body: provider payloads can echo the submitted text, and this ends up in
/// logs.
///
/// Shared by the text and photo interpreters. The two differ in what the
/// caller does about it — a failed text read falls back to the deterministic
/// parser, a failed photo read has nothing to fall back to and must be shown
/// — but the failures themselves are the same handful of things: no network,
/// a rejected key, a rate limit, a malformed reply.
class MealInterpreterException implements Exception {
  final String reason;

  /// What the caller should do about it, decided by the client that threw.
  ///
  /// Defaults to [MealInterpreterFailure.transient] so a failure with no
  /// status behind it — a socket error, a reply that did not parse — stays
  /// retryable without every throw site having to say so.
  final MealInterpreterFailure failure;

  /// The provider's HTTP status, when there was one. **Diagnostic only.**
  ///
  /// No caller decides anything from this: a raw number is what a reader of a
  /// log wants, and what a caller must not have, because interpreting it
  /// correctly needs to know which provider answered. [transientCause] reads
  /// the one code that means the same to all of them.
  final int? statusCode;

  /// False when the provider sent nothing back at all.
  final bool hasAnswer;

  const MealInterpreterException(
    this.reason, {
    this.failure = MealInterpreterFailure.transient,
    this.statusCode,
    this.hasAnswer = true,
  });

  /// More about a transient [failure]; meaningless for the others.
  MealTransientCause get transientCause => !hasAnswer
      ? MealTransientCause.noAnswer
      : statusCode == 429
      ? MealTransientCause.rateLimited
      : MealTransientCause.unusableAnswer;

  @override
  String toString() =>
      'MealInterpreterException($reason, ${failure.name}'
      '${statusCode == null ? '' : ', status: $statusCode'})';
}
