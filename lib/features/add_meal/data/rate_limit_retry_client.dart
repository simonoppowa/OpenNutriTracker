import 'package:http/http.dart' as http;

/// Asks once more after a 429, a moment later, so a provider's brief rate
/// limit does not reach the user as a failed read.
///
/// Every client `mealItemsApiFor` builds sends through one. Runs through
/// OpenRouter got occasional 429s from the OpenAI and Anthropic endpoints
/// with a single request in flight, and they cleared on the next try. On the
/// typed path that 429 quietly cost the user the model's rows; on the photo
/// path it cost them the read.
///
/// **One retry, and only a short wait.** The client's own timeout wraps the
/// whole send, so it covers both attempts and a read never takes longer than
/// it did before. A `retry-after` longer than [maxWait] is passed on at once,
/// as is a second 429, and the client classifies it exactly as it always did
/// — an OpenAI 429 naming `insufficient_quota` is still a billing failure.
///
/// **Nothing is sent once nobody is waiting for it.** That timeout stops the
/// client listening and does not stop this one, so the retry checks [_budget]
/// itself: a photo must not go out again after the user was told the read
/// failed. Nor after they turned the AI features off, which promises that
/// nothing is sent (#1518), or moved to another provider, address or key,
/// which this request does not carry. Each time the first 429 is the answer.
///
/// **The copy comes from memory.** A photo is sent a second time from the
/// request that already holds it, and is never stored for that.
class RateLimitRetryClient extends http.BaseClient {
  /// The wait when the provider names none.
  static const defaultWait = Duration(seconds: 2);

  /// The longest wait worth taking inside a 20 s read.
  static const maxWait = Duration(seconds: 5);

  final http.Client _inner;

  /// The timeout of the client that sends through this one.
  final Duration _budget;

  /// Asked after the wait; false keeps the retry from being sent.
  final Future<bool> Function()? _stillWanted;

  final Future<void> Function(Duration) _sleep;

  RateLimitRetryClient(
    this._inner, {
    required Duration budget,
    Future<bool> Function()? stillWanted,
    Future<void> Function(Duration)? sleep,
  }) : _budget = budget,
       _stillWanted = stillWanted,
       _sleep = sleep ?? Future<void>.delayed;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Only a plain request can be sent a second time: its body is in memory.
    if (request is! http.Request) return _inner.send(request);
    final elapsed = Stopwatch()..start();
    final first = await _inner.send(request);
    if (first.statusCode != 429) return first;
    final wait = _waitFor(first.headers['retry-after']);
    if (wait == null || elapsed.elapsed + wait >= _budget) return first;

    // Read rather than drained, so it can still be the answer below.
    final body = await first.stream.toBytes();
    await _sleep(wait);
    final wanted = await _stillWanted?.call() ?? true;
    if (!wanted || elapsed.elapsed >= _budget) return _reread(first, body);
    return _inner.send(_copy(request));
  }

  /// [response] again, after its stream has been read into [body].
  static http.StreamedResponse _reread(
    http.StreamedResponse response,
    List<int> body,
  ) => http.StreamedResponse(
    http.ByteStream.fromBytes(body),
    response.statusCode,
    contentLength: body.length,
    request: response.request,
    headers: response.headers,
    isRedirect: response.isRedirect,
    persistentConnection: response.persistentConnection,
    reasonPhrase: response.reasonPhrase,
  );

  /// A request can be sent only once, so the second attempt is a copy.
  static http.Request _copy(http.Request request) =>
      http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection
        ..bodyBytes = request.bodyBytes;

  /// [defaultWait] without a `retry-after`, its seconds when within
  /// [maxWait], or null for a longer one — and for an HTTP date, which in
  /// practice means a longer one. Compared before it becomes a [Duration]: a
  /// large enough number overflows into a negative wait, and `NaN` or
  /// `Infinity`, which [double.tryParse] accepts, cannot be rounded.
  static Duration? _waitFor(String? retryAfter) {
    if (retryAfter == null) return defaultWait;
    final seconds = double.tryParse(retryAfter.trim());
    if (seconds == null) return null;
    if (!(seconds >= 0 && seconds <= maxWait.inSeconds)) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }
}
