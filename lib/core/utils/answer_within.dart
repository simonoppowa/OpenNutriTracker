import 'dart:async';

/// What [call] answers, or what [onSilence] does if there is no answer
/// [within] that time. [call] itself goes on.
///
/// Unlike [Future.timeout] this waits in several turns, each started when
/// the one before it ends. An app suspended during a call wakes to an
/// overdue timer and to the answer at once; the turns left give the answer
/// time to come in.
Future<T> answerWithin<T>(
  Duration within,
  Future<T> call, {
  required FutureOr<T> Function() onSilence,
}) {
  const turns = 6;
  final answer = Completer<T>();
  var turn = 0;
  late Timer timer;
  void wait() => timer = Timer(within ~/ turns, () {
    if (++turn < turns) return wait();
    answer.complete(Future.sync(onSilence));
  });
  wait();
  call.then(
    (value) {
      timer.cancel();
      if (!answer.isCompleted) answer.complete(value);
    },
    onError: (Object error, StackTrace stackTrace) {
      timer.cancel();
      if (!answer.isCompleted) answer.completeError(error, stackTrace);
    },
  );
  return answer.future;
}
