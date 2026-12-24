import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/public_destination_guard.dart';
import 'package:opennutritracker/core/utils/recipe_photo_downloader.dart';

// #1140: a link in an imported file must not make the device connect into its
// own network.

/// Sends every connection to a listener on this machine and keeps the address
/// that was asked for, so public addresses can be used without a network.
base class _LoopbackConnections extends IOOverrides {
  _LoopbackConnections(this._port, {this.unreachable = const {}});

  final int _port;
  final Set<String> unreachable;
  final asked = <Object?>[];

  @override
  Future<Socket> socketConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    asked.add(host);
    if (host is InternetAddress && unreachable.contains(host.address)) {
      throw const SocketException('No route to host');
    }
    return super.socketConnect(InternetAddress.loopbackIPv4, _port);
  }

  /// How `HttpClient` connects when nothing replaces its connection code.
  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) {
    asked.add('unchecked: $host');
    throw const SocketException('Connected past the address check');
  }
}

void main() {
  group('isPublicDestination', () {
    for (final address in [
      '8.8.8.8',
      '172.15.0.1',
      '172.32.0.1',
      '100.63.0.1',
      '100.128.0.1',
      '192.0.1.1',
      '198.20.0.1',
      '223.255.255.255',
      '2606:4700::1111',
      '2001:4860:4860::8888',
      // IPv4 addresses written as IPv6: mapped, and DNS64.
      '::ffff:8.8.8.8',
      '64:ff9b::808:808',
    ]) {
      test('allows $address', () {
        expect(isPublicDestination(InternetAddress(address)), isTrue);
      });
    }

    for (final address in [
      '0.0.0.0',
      '10.0.0.1',
      '100.64.0.1', // carrier-grade NAT, also Tailscale
      '127.0.0.1',
      '169.254.169.254', // cloud metadata
      '172.16.0.1',
      '172.31.255.255',
      '192.0.0.1',
      '192.0.2.1',
      '192.168.1.1',
      '198.18.0.1',
      '198.51.100.1',
      '203.0.113.1',
      '224.0.0.251', // mDNS
      '255.255.255.255',
      '::',
      '::1',
      '::ffff:127.0.0.1',
      '::ffff:192.168.1.1',
      '64:ff9b::a00:1', // 10.0.0.1 through DNS64
      '64:ff9b::7f00:1',
      '::7f00:1',
      'fc00::1',
      'fd12:3456::1',
      'fe80::1',
      'fec0::1',
      'ff02::1',
      '2001::1', // Teredo
      '2001:db8::1',
      '2002:c0a8:101::1', // 6to4 around 192.168.1.1
      '3fff::1',
    ]) {
      test('refuses $address', () {
        expect(isPublicDestination(InternetAddress(address)), isFalse);
      });
    }
  });

  group('resolvePublicAddresses', () {
    Future<List<InternetAddress>> resolve(String host, List<String> answers) =>
        resolvePublicAddresses(
          host,
          lookup: (_) async => [for (final a in answers) InternetAddress(a)],
        );

    test('returns every address of a public host', () async {
      final result = await resolve('a.example', ['8.8.8.8', '2606:4700::1111']);
      expect(result.map((a) => a.address), ['8.8.8.8', '2606:4700::1111']);
    });

    test('refuses a host with one private address among public ones', () {
      expect(
        resolve('a.example', ['8.8.8.8', '192.168.1.1']),
        throwsA(isA<PrivateDestinationException>()),
      );
    });

    test('judges a literal address without a lookup', () {
      expect(
        resolvePublicAddresses(
          '192.168.1.1',
          lookup: (_) => fail('must not look up'),
        ),
        throwsA(isA<PrivateDestinationException>()),
      );
    });

    test('a host without addresses is unreachable, not private', () {
      expect(resolve('a.example', []), throwsA(isA<SocketException>()));
    });
  });

  group('publicHttpsClient', () {
    // A listener on this machine stands in for a service on the user's
    // network. No test here leaves the machine.
    late ServerSocket server;
    late int connections;

    setUp(() async {
      connections = 0;
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((socket) {
        connections++;
        socket.destroy();
      });
    });
    tearDown(() => server.close());

    test('never opens a connection to a private address', () async {
      final client = publicHttpsClient(
        lookup: (_) async => [InternetAddress.loopbackIPv4],
      );
      addTearDown(client.close);

      await expectLater(
        client.get(Uri.parse('https://photos.example:${server.port}/a.jpg')),
        throwsA(isA<PrivateDestinationException>()),
      );
      await expectLater(
        client.get(Uri.parse('https://127.0.0.1:${server.port}/a.jpg')),
        throwsA(isA<PrivateDestinationException>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(connections, 0);
    });

    // The rebinding case: the check on the name passed, and the lookup for
    // the connection answers differently.
    test('checks the answer it connects with, not an earlier one', () async {
      var lookups = 0;
      Future<List<InternetAddress>> rebinding(String _) async => [
        lookups++ == 0
            ? InternetAddress('8.8.8.8')
            : InternetAddress.loopbackIPv4,
      ];
      await resolvePublicAddresses('photos.example', lookup: rebinding);
      final client = publicHttpsClient(lookup: rebinding);
      addTearDown(client.close);

      await expectLater(
        client.get(Uri.parse('https://photos.example:${server.port}/a.jpg')),
        throwsA(isA<PrivateDestinationException>()),
      );
      expect(lookups, 2);
      expect(connections, 0);
    });

    test('refuses plain http', () async {
      final client = publicHttpsClient(lookup: (_) => fail('must not look up'));
      addTearDown(client.close);

      await expectLater(
        client.get(Uri.parse('http://photos.example:${server.port}/a.jpg')),
        throwsA(isA<ArgumentError>()),
      );
      expect(connections, 0);
    });
  });

  // Up to the point where the server would show its certificate: that takes a
  // private key, which does not belong in the repository.
  group('a connection to a public address', () {
    late ServerSocket server;
    late Completer<String> hello;

    setUp(() async {
      hello = Completer();
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((socket) {
        socket.listen((bytes) {
          if (!hello.isCompleted) hello.complete(String.fromCharCodes(bytes));
          socket.destroy();
        }, onError: (_) {});
      });
    });
    tearDown(() => server.close());

    test('goes to the checked address and asks for the name', () async {
      final connections = _LoopbackConnections(server.port);
      var lookups = 0;
      await IOOverrides.runWithIOOverrides(() async {
        final client = publicHttpsClient(
          lookup: (_) async {
            lookups++;
            return [InternetAddress('8.8.8.8')];
          },
        );
        addTearDown(client.close);
        await expectLater(
          client.get(Uri.parse('https://photos.example/a.jpg')),
          throwsA(isA<Exception>()),
        );
      }, connections);

      expect(connections.asked, [InternetAddress('8.8.8.8')]);
      expect(lookups, 1);
      // The first message of a TLS handshake: record type 22, and the server
      // name the certificate has to match, in the clear.
      final sent = await hello.future;
      expect(sent.codeUnitAt(0), 22);
      expect(sent, contains('photos.example'));
    });

    test('tries the next address when one cannot be reached', () async {
      final connections = _LoopbackConnections(
        server.port,
        unreachable: {'2606:4700::1111'},
      );
      await IOOverrides.runWithIOOverrides(() async {
        final client = publicHttpsClient(
          lookup: (_) async => [
            InternetAddress('2606:4700::1111'),
            InternetAddress('8.8.8.8'),
          ],
        );
        addTearDown(client.close);
        await expectLater(
          client.get(Uri.parse('https://photos.example/a.jpg')),
          throwsA(isA<Exception>()),
        );
      }, connections);

      expect(connections.asked, [
        InternetAddress('2606:4700::1111'),
        InternetAddress('8.8.8.8'),
      ]);
      expect(await hello.future, contains('photos.example'));
    });

    // A photo that ran out of time closes its client. A slow lookup that
    // answers after that must not lead to a request any more.
    test(
      'is not opened when the client was closed during the lookup',
      () async {
        final connections = _LoopbackConnections(server.port);
        final lookedUp = Completer<List<InternetAddress>>();
        final asked = Completer<void>();
        await IOOverrides.runWithIOOverrides(() async {
          final client = publicHttpsClient(
            lookup: (_) {
              asked.complete();
              return lookedUp.future;
            },
          );
          final response = expectLater(
            client.get(Uri.parse('https://photos.example/a.jpg')),
            throwsA(isA<Exception>()),
          );
          await asked.future;
          await Future<void>.delayed(Duration.zero);
          client.close();
          lookedUp.complete([InternetAddress('8.8.8.8')]);
          await response;
        }, connections);

        expect(connections.asked, isEmpty);
      },
    );

    // Every other test of the downloader replaces the client.
    test('is what RecipePhotoDownloader makes by default', () async {
      final connections = _LoopbackConnections(server.port);
      await IOOverrides.runWithIOOverrides(
        () => expectLater(
          RecipePhotoDownloader().download(Uri.parse('https://8.8.8.8/a.jpg')),
          throwsA(isA<RecipePhotoException>()),
        ),
        connections,
      );
      expect(connections.asked, [InternetAddress('8.8.8.8')]);
    });
  });
}
