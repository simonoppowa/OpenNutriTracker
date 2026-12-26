/// Spaces out the requests of the "look up later" list.
///
/// Open Food Facts allows 15 product reads a minute and per user
/// (https://openfoodfacts.github.io/openfoodfacts-server/api/). A scan is
/// one at a time and never gets there; a list can. [perMinute] stays below
/// the limit so that scans and retries still fit beside the list.
class LookUpPacer {
  final int perMinute;
  final Duration window;
  final DateTime Function() _now;
  final List<DateTime> _requests = [];

  /// [window] is a minute everywhere but in tests.
  LookUpPacer({
    this.perMinute = 10,
    this.window = const Duration(minutes: 1),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// How long the next request has to wait. Zero when it may go now.
  Duration get delay {
    final now = _now();
    // A clock set back would otherwise keep old entries for hours.
    _requests.removeWhere(
      (at) => at.isAfter(now) || now.difference(at) >= window,
    );
    if (_requests.length < perMinute) return Duration.zero;
    return window - now.difference(_requests.first);
  }

  /// Counts [requests] made now.
  void record([int requests = 1]) {
    final now = _now();
    _requests.addAll(Iterable.generate(requests, (_) => now));
  }
}
