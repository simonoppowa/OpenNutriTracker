import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/data/web_dav_connection_storage.dart';
import 'package:opennutritracker/features/settings/data/web_dav_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_file_writer.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';

import '../daily_totals/daily_totals_harness.dart' show MemoryKeystore;
import 'fake_web_dav_server.dart';

/// Against servers on this machine only. A public address is never contacted:
/// the guard refuses it before a connection is made, and names are resolved
/// by a fake lookup.
void main() {
  const name = 'export.zip';
  final before = utf8.encode('the last good file');
  final after = utf8.encode('the new file, which is longer');

  late FakeWebDavServer server;
  late MemoryKeystore keystore;
  late WebDavConnectionStorage storage;
  late String handle;

  setUp(() async {
    server = await FakeWebDavServer.start();
    keystore = MemoryKeystore();
    storage = WebDavConnectionStorage(keystore);
  });
  tearDown(() => server.stop());

  Matcher failsWith(AutoExportError error) => throwsA(
    isA<AutoExportFolderException>().having((e) => e.error, 'error', error),
  );

  WebDavConnection connection({Uri? folder, String? password}) =>
      WebDavConnection(
        folder: folder ?? server.folder,
        user: FakeWebDavServer.user,
        password: password ?? FakeWebDavServer.password,
      );

  WebDavExportFolder newFolder({
    Map<String, String> names = const {},
    Duration timeout = const Duration(seconds: 5),
  }) => WebDavExportFolder(
    storage,
    timeout: timeout,
    guard: PlaintextDestinationGuard(
      lookup: (host) async => names[host] == null
          ? throw const SocketException('no such name')
          : [InternetAddress(names[host]!)],
    ),
  );

  /// Replaces the file the way every export does.
  Future<void> replace({
    WebDavConnection? to,
    WebDavExportFolder? folder,
    Uint8List? bytes,
  }) async {
    handle = await storage.write('a', to ?? connection());
    await AutoExportFileWriter(
      folder ?? newFolder(),
    ).replace(handle, name, bytes ?? after);
  }

  group('replacing the file', () {
    test('the first time, and again', () async {
      await replace(bytes: before);
      expect(server.files, {name: before});
      await replace();
      expect(server.files, {name: after});
    });

    test('leaves every other file alone, and never asks for one', () async {
      server.files['holiday.jpg'] = before;
      await replace(bytes: before);
      await replace();
      expect(server.files, {'holiday.jpg': before, name: after});
      expect(server.log.join(), isNot(contains('holiday')));
      expect(server.log.toSet(), {
        'PROPFIND',
        for (final suffix in ['', '.part', '.old']) 'PROPFIND $name$suffix',
        'PUT $name.part',
        'MOVE $name',
        'MOVE $name.part',
        'DELETE $name.old',
      });
    });

    test('never downloads it', () async {
      await replace(bytes: before);
      await replace();
      expect(server.log.where((l) => l.startsWith('GET')), isEmpty);
    });

    test('a large file arrives whole', () async {
      final large = Uint8List(20 * 1024 * 1024);
      for (var i = 0; i < large.length; i += 997) {
        large[i] = i % 251;
      }
      await replace(bytes: large);
      expect(server.files[name]!.length, large.length);
      expect(base64Encode(server.files[name]!), base64Encode(large));
    });

    test('a server that does not tell the size is taken at its word', () async {
      server.tellsSize = false;
      await replace();
      expect(server.files, {name: after});
    });
  });

  group('the last good file survives', () {
    setUp(() => server.files[name] = before);

    for (final (what, arrange, error) in [
      (
        'an upload the server stored only in part',
        () => server.keepsOnly = 5,
        AutoExportError.writeFailed,
      ),
      (
        'a full server',
        () => server.answers['PUT'] = 507,
        AutoExportError.storageFull,
      ),
      (
        'a file that is too large for the server',
        () => server.maxUpload = 3,
        AutoExportError.fileTooLarge,
      ),
      (
        'a server that answers an upload with a web page',
        () => server.answers['PUT'] = 200,
        AutoExportError.writeFailed,
      ),
      (
        'a server without rename',
        () => server.answers['MOVE'] = 405,
        AutoExportError.unsupportedFolder,
      ),
      (
        'a proxy that hides the address of the server from it',
        () => server.answers['MOVE'] = 502,
        AutoExportError.unsupportedFolder,
      ),
      (
        'a rename that fails for the new file only',
        () => server.answers['MOVE $name.part'] = 423,
        AutoExportError.writeFailed,
      ),
      (
        'a user who may not write',
        () => server.answers['PUT'] = 403,
        AutoExportError.accessLost,
      ),
      (
        'a folder that went missing before the upload',
        () => server.answers['PUT'] = 409,
        AutoExportError.folderMissing,
      ),
      (
        'an overloaded server',
        () => server.answers['PUT'] = 503,
        AutoExportError.serverError,
      ),
    ]) {
      test(what, () async {
        arrange();
        await expectLater(replace(), failsWith(error));
        expect(server.files[name], before);
        // A broken upload stays under its own name until the next export.
        expect({name, '$name.part'}, containsAll(server.files.keys));

        server
          ..answers.clear()
          ..keepsOnly = null
          ..maxUpload = null;
        await replace();
        expect(server.files, {name: after});
      });
    }

    test('a connection cut, or the app killed, after any request', () async {
      // Six requests before the upload, and every one of it until the end.
      for (var left = 0; left < 11; left++) {
        server.files
          ..clear()
          ..[name] = before;
        server.requestsUntilGone = left;
        Object? failure;
        try {
          await replace();
        } catch (e) {
          failure = e;
        }
        final held = server.files.values.map(utf8.decode);
        expect(
          held,
          anyOf(contains(utf8.decode(before)), contains(utf8.decode(after))),
          reason: 'after $left requests',
        );
        if (server.files[name] case final file?) {
          expect(
            utf8.decode(file),
            anyOf('the last good file', contains('new')),
          );
        }
        // The next export cleans up, whatever state it finds.
        server.requestsUntilGone = null;
        await replace();
        expect(server.files, {name: after}, reason: 'after $left: $failure');
      }
    });

    for (final method in ['PUT', 'MOVE', 'DELETE']) {
      test('a lost answer to $method', () async {
        server.losesAnswerTo = method;
        try {
          await replace();
        } on AutoExportFolderException catch (e) {
          expect(e.error, AutoExportError.unreachable);
        }
        expect(
          server.files.values.map(utf8.decode),
          anyOf(contains(utf8.decode(before)), contains(utf8.decode(after))),
        );
        server.losesAnswerTo = null;
        await replace();
        expect(server.files, {name: after});
      });
    }

    test('an upload that hangs', () async {
      server.holds = 'PUT';
      await expectLater(
        replace(folder: newFolder(timeout: const Duration(milliseconds: 300))),
        failsWith(AutoExportError.timeout),
      );
      expect(server.files[name], before);
    });
  });

  group('the login', () {
    test('goes along as Basic, in UTF-8', () async {
      await replace();
      final pair = utf8.encode(
        '${FakeWebDavServer.user}:${FakeWebDavServer.password}',
      );
      expect(server.authorizations.toSet(), {'Basic ${base64Encode(pair)}'});
    });

    test('that is wrong is reported, and nothing is sent', () async {
      await expectLater(
        replace(to: connection(password: 'wrong')),
        failsWith(AutoExportError.loginRefused),
      );
      expect(server.log, ['PROPFIND']);
    });

    test('that is no longer stored is reported without a request', () async {
      handle = await storage.write('a', connection());
      await storage.delete('a');
      await expectLater(
        newFolder().list(handle, {name}),
        failsWith(AutoExportError.loginRefused),
      );
      expect(server.log, isEmpty);
    });

    test('in a keystore that fails is a failure to try again', () async {
      handle = await storage.write('a', connection());
      keystore.broken = true;
      await expectLater(
        newFolder().list(handle, {name}),
        failsWith(AutoExportError.writeFailed),
      );
    });

    test('of a replaced connection is not used for the new one', () async {
      final old = await storage.write('a', connection());
      await storage.write('a', connection(password: 'new'));
      await expectLater(
        newFolder().list(old, {name}),
        failsWith(AutoExportError.loginRefused),
      );
    });

    test('is used to finish an export after it was removed, then not any '
        'more', () async {
      final folder = newFolder();
      handle = await storage.write('a', connection());
      await folder.list(handle, {name});
      await storage.delete('a');
      await folder.create(handle, name, after);
      await folder.release(handle);
      await expectLater(
        folder.list(handle, {name}),
        failsWith(AutoExportError.loginRefused),
      );
    });
  });

  group('no other server gets anything', () {
    test('by a redirect, for any request', () async {
      final other = await FakeWebDavServer.start();
      addTearDown(other.stop);
      server.location = '${other.folder}';
      server.files[name] = before;
      for (final method in ['PROPFIND', 'PUT', 'MOVE', 'DELETE']) {
        for (final status in [301, 302, 303, 307, 308]) {
          server.answers
            ..clear()
            ..[method] = status;
          handle = await storage.write('a', connection());
          final folder = newFolder();
          await expectLater(switch (method) {
            'PROPFIND' => folder.list(handle, {name}),
            'PUT' => folder.create(handle, 'x', after),
            'MOVE' => folder.rename(handle, name, 'y'),
            _ => folder.delete(handle, name),
          }, failsWith(AutoExportError.redirected));
        }
      }
      expect(other.log, isEmpty);
    });

    test('by http to a public address, literal or by name', () async {
      for (final (url, names) in [
        ('http://203.0.113.7/dav/', <String, String>{}),
        ('http://cloud.example/dav/', {'cloud.example': '203.0.113.7'}),
      ]) {
        final folder = newFolder(names: names);
        final to = connection(folder: Uri.parse(url));
        expect(await folder.isAllowed(to.folder), isFalse);
        await expectLater(
          folder.test(to),
          failsWith(AutoExportError.insecureDestination),
        );
      }
      expect(
        await newFolder().isAllowed(Uri.parse('https://cloud.example/')),
        isTrue,
      );
    });

    test('by a self-signed certificate', () async {
      final dir = Directory.systemTemp.createTempSync('web_dav_tls');
      addTearDown(() => dir.deleteSync(recursive: true));
      // Made here rather than checked in: a private key in the repository
      // would look like a leaked one.
      final made = await Process.run('openssl', [
        ...['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2'],
        ...['-subj', '/CN=127.0.0.1'],
        ...['-keyout', '${dir.path}/key.pem', '-out', '${dir.path}/cert.pem'],
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      final tls = await FakeWebDavServer.start(
        SecurityContext()
          ..useCertificateChain('${dir.path}/cert.pem')
          ..usePrivateKey('${dir.path}/key.pem'),
      );
      addTearDown(tls.stop);
      final to = connection(folder: tls.folder.replace(scheme: 'https'));
      await expectLater(
        newFolder().test(to),
        failsWith(AutoExportError.certificate),
      );
      await expectLater(
        replace(to: to),
        failsWith(AutoExportError.certificate),
      );
      expect(tls.log, isEmpty);
    });
  });

  group('the connection test', () {
    test('writes, renames and deletes one small file of its own', () async {
      server.files['holiday.jpg'] = before;
      await newFolder().test(connection());
      expect(server.files.keys, ['holiday.jpg']);
      expect(server.log.join(' '), isNot(contains('holiday')));
      final written = server.log.where((l) => l.startsWith('PUT')).single;
      expect(
        written,
        matches(r'^PUT opennutritracker-test-[0-9a-f]{8}\.txt\.part$'),
      );
    });

    test('works by a name, and behind it', () async {
      await newFolder(
        names: {'nas.lan': '127.0.0.1'},
      ).test(connection(folder: server.folder.replace(host: 'nas.lan')));
      expect(server.hosts.toSet(), {'nas.lan:${server.port}'});
      expect(server.files, isEmpty);
    });

    test('asks without the login first', () async {
      await newFolder().test(connection());
      expect(server.authorizations.first, isNull);
      expect(server.authorizations.skip(1), everyElement(isNotNull));
    });

    test('shows the login to nobody who does not ask for one', () async {
      for (final (status, error) in [
        (200, AutoExportError.notWebDav),
        (302, AutoExportError.redirected),
        (404, AutoExportError.folderMissing),
        (405, AutoExportError.notWebDav),
        (501, AutoExportError.notWebDav),
        (503, AutoExportError.serverError),
      ]) {
        server
          ..location = 'http://127.0.0.1/login'
          ..answers['PROPFIND'] = status;
        await expectLater(
          newFolder().test(connection()),
          failsWith(error),
          reason: '$status',
        );
      }
      expect(server.authorizations.toSet(), {null});
      expect(server.files, isEmpty);
    });

    test('tells another kind of login from a wrong password', () async {
      server.challenge = 'Digest realm="fake", nonce="x"';
      await expectLater(
        newFolder().test(connection()),
        failsWith(AutoExportError.loginNotSupported),
      );
      server.challenge = 'Basic realm="fake"';
      await expectLater(
        newFolder().test(connection(password: 'wrong')),
        failsWith(AutoExportError.loginRefused),
      );
    });

    test('names a missing folder', () async {
      server.folderExists = false;
      await expectLater(
        newFolder().test(connection()),
        failsWith(AutoExportError.folderMissing),
      );
    });

    test('fails without rename or delete, and clears up', () async {
      server.answers['MOVE'] = 501;
      await expectLater(
        newFolder().test(connection()),
        failsWith(AutoExportError.unsupportedFolder),
      );
      expect(server.files, isEmpty);

      server.answers
        ..clear()
        ..['DELETE'] = 403;
      await expectLater(
        newFolder().test(connection()),
        failsWith(AutoExportError.accessLost),
      );
    });

    test('reports a server that is off, and one that hangs', () async {
      server.holds = 'PROPFIND';
      await expectLater(
        newFolder(
          timeout: const Duration(milliseconds: 200),
        ).test(connection()),
        failsWith(AutoExportError.timeout),
      );
      final to = connection();
      await server.stop();
      await expectLater(
        newFolder().test(to),
        failsWith(AutoExportError.unreachable),
      );
      await expectLater(
        newFolder().test(
          connection(folder: Uri.parse('http://nowhere.lan/dav/')),
        ),
        failsWith(AutoExportError.unreachable),
      );
    });
  });

  group('an address', () {
    test('is https unless typed otherwise, and ends with a slash', () {
      for (final (typed, folder) in [
        ('cloud.example/dav', 'https://cloud.example/dav/'),
        (
          ' https://cloud.example:8443/dav/ ',
          'https://cloud.example:8443/dav/',
        ),
        ('nas.lan:5005/x', 'https://nas.lan:5005/x/'),
        ('http://192.168.1.5/dav?a=b#c', 'http://192.168.1.5/dav/'),
        ('https://c.example/a%20b/%C3%A4', 'https://c.example/a%20b/%C3%A4/'),
        ('https://cloud.example', 'https://cloud.example/'),
      ]) {
        expect('${WebDavConnection.parseFolder(typed)}', folder);
      }
    });

    test('is refused when it is none, or carries a login', () {
      for (final typed in [
        '',
        '  ',
        'ftp://cloud.example/',
        'https://',
        'https://anna:secret@cloud.example/',
        'anna@cloud.example/dav',
        'https://cloud.example:99999/',
      ]) {
        expect(WebDavConnection.parseFolder(typed), isNull, reason: typed);
      }
    });
  });

  test('a user name and a password have to fit into the login', () {
    expect(WebDavConnection.isValidUser('anna@example.org'), isTrue);
    for (final user in ['', 'a:b', 'a\nb']) {
      expect(WebDavConnection.isValidUser(user), isFalse);
    }
    expect(WebDavConnection.isValidPassword('a: b ü'), isTrue);
    for (final password in ['', 'a\r\nb']) {
      expect(WebDavConnection.isValidPassword(password), isFalse);
    }
  });

  group('the keystore', () {
    test('keeps one connection per profile', () async {
      final a = await storage.write('a', connection(password: 'pa'));
      final b = await storage.write('b', connection(password: 'pb'));
      expect((await storage.readByHandle(a))!.password, 'pa');
      expect((await storage.readByHandle(b))!.password, 'pb');
      expect(keystore.store, hasLength(2));
      await storage.delete('a');
      expect(await storage.read('a'), isNull);
      expect(await storage.readByHandle(a), isNull);
      expect(await storage.read('b'), isNotNull);
    });

    test('reads anything broken as nothing stored', () async {
      final a = await storage.write('a', connection());
      final key = keystore.store.keys.single;
      for (final broken in ['', 'x', '[]', '{}', '{"folder":3}']) {
        keystore.store[key] = broken;
        expect(await storage.read('a'), isNull, reason: broken);
        expect(await storage.readByHandle(a), isNull, reason: broken);
      }
      expect(await storage.readByHandle('no handle'), isNull);
    });
  });

  test('nothing that could be logged names the address or the login', () async {
    final used = connection();
    handle = await storage.write('a', used);
    final texts = '$used $handle';
    Object? failure;
    await server.stop();
    try {
      await newFolder().list(handle, {name});
    } catch (e) {
      failure = e;
    }
    for (final secret in ['127.0.0.1', 'anna', FakeWebDavServer.password]) {
      expect('$texts $failure', isNot(contains(secret)));
    }
    expect(used.host, '127.0.0.1:${used.folder.port}');
  });
}
