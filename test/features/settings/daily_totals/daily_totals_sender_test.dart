import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_sender.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/domain/entity/daily_totals_status_entity.dart';

import 'daily_totals_harness.dart';

/// Against servers on this machine only. A public address is never contacted:
/// the guard refuses it before a connection is made, and names are resolved
/// by a fake lookup.
void main() {
  late FakeReceiver receiver;

  setUp(() async => receiver = await FakeReceiver.start());
  tearDown(() => receiver.stop());

  Matcher failsWith(DailyTotalsError error) => throwsA(
    isA<DailyTotalsException>().having((e) => e.error, 'error', error),
  );

  Future<void> send(
    Uri url, {
    String? secret,
    Map<String, String> names = const {},
    Duration timeout = const Duration(seconds: 5),
  }) => DailyTotalsSender(
    timeout: timeout,
    guard: PlaintextDestinationGuard(
      lookup: (host) async => names[host] == null
          ? throw const SocketException('no such name')
          : [InternetAddress(names[host]!)],
    ),
  ).send(DailyTotalsTarget(url: url, secret: secret), '{"date":"x"}');

  test('posts the JSON, with the secret as a bearer token', () async {
    await send(receiver.url, secret: 's3cret');

    final request = receiver.requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/totals');
    expect(request.headers.contentType?.mimeType, 'application/json');
    expect(request.headers.value('authorization'), 'Bearer s3cret');
    expect(receiver.bodies.single, {'date': 'x'});
  });

  test('sends no authorization header without a secret', () async {
    await send(receiver.url);
    expect(receiver.requests.single.headers.value('authorization'), isNull);
  });

  test('does not follow a redirect to another server', () async {
    final other = await FakeReceiver.start();
    addTearDown(other.stop);
    receiver.location = '${other.url}';
    for (final status in [301, 302, 303, 307, 308]) {
      receiver.status = status;
      await expectLater(
        send(receiver.url, secret: 's3cret'),
        failsWith(DailyTotalsError.redirected),
      );
    }
    expect(other.requests, isEmpty);
  });

  test('tells the errors of a server apart', () async {
    for (final (status, error) in [
      (400, DailyTotalsError.rejected),
      (401, DailyTotalsError.unauthorized),
      (403, DailyTotalsError.unauthorized),
      (404, DailyTotalsError.rejected),
      (408, DailyTotalsError.serverError),
      (429, DailyTotalsError.serverError),
      (500, DailyTotalsError.serverError),
      (503, DailyTotalsError.serverError),
    ]) {
      receiver.status = status;
      await expectLater(send(receiver.url), failsWith(error));
    }
  });

  test('gives up on a server that does not answer', () async {
    receiver.gate = Completer();
    addTearDown(() => receiver.gate!.complete());
    await expectLater(
      send(receiver.url, timeout: const Duration(milliseconds: 200)),
      failsWith(DailyTotalsError.timeout),
    );
  });

  test('reports a closed port and an unknown name as unreachable', () async {
    final url = receiver.url;
    await receiver.stop();
    await expectLater(send(url), failsWith(DailyTotalsError.unreachable));
    await expectLater(
      send(Uri.parse('http://nowhere.lan/x')),
      failsWith(DailyTotalsError.unreachable),
    );
  });

  test('refuses http to a public address, literal or by name', () async {
    for (final (url, names) in [
      ('http://203.0.113.7/x', <String, String>{}),
      ('http://dash.example/x', {'dash.example': '203.0.113.7'}),
    ]) {
      await expectLater(
        send(Uri.parse(url), secret: 's3cret', names: names),
        failsWith(DailyTotalsError.insecureDestination),
      );
    }
  });

  test('sends http to a name that resolves to a private address', () async {
    await send(
      Uri.parse('http://pi.lan:${receiver.port}/totals'),
      names: {'pi.lan': '127.0.0.1'},
    );
    expect(
      receiver.requests.single.headers.value('host'),
      'pi.lan:${receiver.port}',
    );
  });

  test('refuses a self-signed certificate', () async {
    final dir = Directory.systemTemp.createTempSync('daily_totals_tls');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Made here rather than checked in: a private key in the repository
    // would look like a leaked one.
    final made = await Process.run('openssl', [
      ...['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2'],
      ...['-subj', '/CN=127.0.0.1'],
      ...['-keyout', '${dir.path}/key.pem', '-out', '${dir.path}/cert.pem'],
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    final tls = await FakeReceiver.start(
      SecurityContext()
        ..useCertificateChain('${dir.path}/cert.pem')
        ..usePrivateKey('${dir.path}/key.pem'),
    );
    addTearDown(tls.stop);

    await expectLater(
      send(Uri.parse('https://127.0.0.1:${tls.port}/x'), secret: 's3cret'),
      failsWith(DailyTotalsError.certificate),
    );
    expect(tls.requests, isEmpty);
  });

  test('reports https to a plain http port as a certificate problem', () async {
    await expectLater(
      send(Uri.parse('https://127.0.0.1:${receiver.port}/x')),
      failsWith(DailyTotalsError.certificate),
    );
    expect(receiver.requests, isEmpty);
  });

  test('cancel drops the request that is under way', () async {
    receiver.gate = Completer();
    addTearDown(() => receiver.gate!.complete());
    final sender = DailyTotalsSender();
    final sending = expectLater(
      sender.send(DailyTotalsTarget(url: receiver.url), '{}'),
      failsWith(DailyTotalsError.unreachable),
    );
    while (receiver.requests.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    sender.cancel();
    await sending;
  });

  test('neither the target nor a failure names the address', () {
    final target = DailyTotalsTarget(
      url: Uri.parse('https://home.example/hook/abc'),
      secret: 's3cret',
    );
    const failure = DailyTotalsException(DailyTotalsError.unreachable);
    expect('$target $failure', isNot(contains('home.example')));
    expect('$target $failure', isNot(contains('s3cret')));
  });
}
