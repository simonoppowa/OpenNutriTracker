import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/data/web_dav_connection_storage.dart';
import 'package:opennutritracker/features/settings/data/web_dav_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';
import 'package:opennutritracker/features/settings/domain/goal_settings_backup.dart';
import 'package:opennutritracker/features/settings/domain/server_export_service.dart';

import '../../../helpers/hive_test_setup.dart';
import '../daily_totals/daily_totals_harness.dart' show MemoryKeystore;
import 'auto_export_harness.dart';
import 'fake_auto_export_folder.dart';
import 'fake_web_dav_server.dart';

class _FakeSecureStorage extends Fake implements SecureAppStorageProvider {
  @override
  Future<void> setActiveProfileId(String profileId) async {}
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// The real service, client and storage against a server on this machine.
/// What both targets share is covered by auto_export_service_test.dart.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(registerHiveAdaptersOnce);

  late AutoExportTestDb db;
  late AutoExportHarness folderHarness;
  late FakeWebDavServer server;
  late MemoryKeystore keystore;
  late WebDavConnectionStorage storage;
  late ServerExportService service;

  Future<Archive> assemble() async {
    final content = utf8.encode(
      jsonEncode({
        'profile': db.activeProfileId,
        'weights': db.weightLogBox.values.map((w) => w.weightKg).toList(),
      }),
    );
    return Archive()
      ..addFile(ArchiveFile('weight_log.json', content.length, content));
  }

  ServerExportService newService({
    Duration quietPeriod = const Duration(hours: 1),
  }) => ServerExportService(
    db,
    ConfigDataSource(db),
    ProfileRepository(ProfileDataSource(db)),
    WebDavExportFolder(storage, timeout: const Duration(seconds: 5)),
    storage,
    assemble,
    quietPeriod: quietPeriod,
  );

  setUp(() async {
    // The test binding answers every request with a 400 otherwise.
    HttpOverrides.global = null;
    db = await AutoExportTestDb.open(secondProfile: true);
    folderHarness = AutoExportHarness(
      db,
      FakeAutoExportFolder()..nextPick = 'sync',
    );
    server = await FakeWebDavServer.start();
    keystore = MemoryKeystore();
    storage = WebDavConnectionStorage(keystore);
    service = newService()..start();
  });
  tearDown(() async {
    service.dispose();
    folderHarness.service.dispose();
    await server.stop();
    await Hive.close();
  });

  WebDavConnection connection([String password = FakeWebDavServer.password]) =>
      WebDavConnection(
        folder: server.folder,
        user: FakeWebDavServer.user,
        password: password,
      );

  AutoExportSettingsEntity stored() =>
      AutoExportTarget.server.read(ConfigDataSource(db).getConfigNow());

  Future<void> settled() async {
    await pumpEventQueue();
    await _until(() => !service.isExporting);
  }

  Future<void> connect() async {
    await service.connect(connection());
    await _until(() => stored().lastSuccess != null && !service.isExporting);
  }

  Future<void> leaveApp() async {
    for (final state in [
      AppLifecycleState.resumed,
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await settled();
  }

  Map<String, dynamic> exported([String? name]) {
    final archive = ZipDecoder().decodeBytes(
      name == null ? server.files.values.single : server.files[name]!,
    );
    return jsonDecode(utf8.decode(archive.files.single.readBytes()!))
        as Map<String, dynamic>;
  }

  Matcher failsWith(AutoExportError error) => throwsA(
    isA<AutoExportFolderException>().having((e) => e.error, 'error', error),
  );

  test('is off by default, and contacts nobody', () async {
    await db.logWeight(70);
    await leaveApp();
    expect(stored().isEnabled, isFalse);
    expect(server.log, isEmpty);
  });

  test('a working connection exports at once, and after a change', () async {
    await db.logWeight(70);
    await connect();
    expect(exported()['weights'], [70.0]);
    expect(
      server.files.keys.single,
      matches(r'^opennutritracker-export-[0-9a-f]{8}\.zip$'),
    );

    await db.logWeight(71);
    await pumpEventQueue();
    await leaveApp();
    expect(exported()['weights'], [70.0, 71.0]);
    expect(stored().lastError, isNull);
  });

  test('a failed test changes and stores nothing', () async {
    await expectLater(
      service.connect(connection('wrong')),
      failsWith(AutoExportError.loginRefused),
    );
    expect(stored(), const AutoExportSettingsEntity());
    expect(keystore.store, isEmpty);

    await connect();
    final working = stored();
    await expectLater(
      service.connect(connection('wrong')),
      failsWith(AutoExportError.loginRefused),
    );
    expect(stored(), working);
    expect((await service.readConnection())!.password, connection().password);
  });

  test('a keystore that fails leaves it off', () async {
    keystore.broken = true;
    await expectLater(service.connect(connection()), throwsException);
    expect(stored().isEnabled, isFalse);
    expect(server.files, isEmpty);
  });

  test('the config holds neither the address path nor the login', () async {
    await connect();
    final config = ConfigDataSource(db).getConfigNow();
    final text = jsonEncode(config.toJson());
    expect(text, isNot(contains('anna')));
    expect(text, isNot(contains(FakeWebDavServer.password)));
    expect(text, isNot(contains('remote.php')));
    final backup = jsonEncode(GoalSettingsBackup.fromConfigDBO(config));
    expect(backup, isNot(contains('127.0.0.1')));
    expect(backup, isNot(contains(config.autoExportServer!)));
  });

  test('a failure logs neither the address nor the login', () async {
    final lines = <String>[];
    Logger.root.level = Level.ALL;
    final sub = Logger.root.onRecord.listen(
      (r) => lines.add('${r.message} ${r.error} ${r.stackTrace}'),
    );
    addTearDown(sub.cancel);
    await connect();
    await server.stop();
    await service.exportNow();
    expect(stored().lastError, AutoExportError.unreachable);
    expect(lines, isNotEmpty);
    for (final secret in ['127.0.0.1', 'anna', FakeWebDavServer.password]) {
      expect(lines.join('\n'), isNot(contains(secret)));
    }
  });

  group('a login the server stopped accepting', () {
    test('is not tried again by itself, only when asked', () async {
      await connect();
      final file = server.files.values.single;
      server.accepted = 'revoked';
      await db.logWeight(71);
      await pumpEventQueue();
      await leaveApp();
      expect(stored().lastError, AutoExportError.loginRefused);
      expect(server.files.values.single, file);

      server.log.clear();
      await db.logWeight(72);
      await pumpEventQueue();
      await leaveApp();
      expect(server.log, isEmpty);

      await service.exportNow();
      expect(server.log, ['PROPFIND']);

      server.accepted = FakeWebDavServer.password;
      await service.exportNow();
      expect(stored().lastError, isNull);
      expect(exported()['weights'], [71.0, 72.0]);
    });

    test('works again with a new one, into the same file', () async {
      await connect();
      final name = server.files.keys.single;
      server.accepted = 'new';
      await service.exportNow();
      expect(stored().lastError, AutoExportError.loginRefused);

      await service.connect(connection('new'));
      await _until(() => stored().lastSuccess != null && !service.isExporting);
      expect(stored().lastError, isNull);
      expect(server.files.keys, [name]);
      expect(keystore.store, hasLength(1));
    });
  });

  test('an unreachable server is tried again on the next occasion', () async {
    await connect();
    server.requestsUntilGone = 0;
    await db.logWeight(71);
    await pumpEventQueue();
    await leaveApp();
    expect(stored().lastError, AutoExportError.unreachable);
    expect(stored().pending, isTrue);

    server.requestsUntilGone = null;
    await leaveApp();
    expect(stored().lastError, isNull);
    expect(exported()['weights'], [71.0]);
  });

  test('killed halfway, the next start repairs and finishes it', () async {
    await connect();
    final name = server.files.keys.single;
    await db.logWeight(71);
    await pumpEventQueue();
    // Four questions, the upload and its check, and the old file moved aside.
    server.requestsUntilGone = 7;
    await leaveApp();
    service.dispose();
    expect(server.files.keys, unorderedEquals(['$name.old', '$name.part']));

    server.requestsUntilGone = null;
    service = newService(quietPeriod: Duration.zero)..start();
    await _until(() => stored().lastError == null && !stored().pending);
    expect(server.files.keys, [name]);
    expect(exported()['weights'], [71.0]);
  });

  group('turning it off', () {
    test('removes the login, keeps the file, and stops', () async {
      await connect();
      await service.turnOff();
      expect(keystore.store, isEmpty);
      expect(stored().isEnabled, isFalse);
      expect(server.files, hasLength(1));

      server.log.clear();
      await db.logWeight(71);
      await leaveApp();
      expect(server.log, isEmpty);
    });

    test(
      'with a keystore that fails is off all the same, and says so',
      () async {
        await connect();
        keystore.broken = true;
        await expectLater(service.turnOff(), throwsException);
        expect(stored().isEnabled, isFalse);
        // A reset goes on; the use case removes the login by itself and reports.
        await service.forgetActiveProfile();
      },
    );

    test('during an upload lets that finish', () async {
      await connect();
      final name = server.files.keys.single;
      await db.logWeight(71);
      await pumpEventQueue();
      server.holds = 'PUT';
      final export = service.exportNow();
      await _until(() => server.log.last.startsWith('PUT'));
      await service.turnOff();
      expect(keystore.store, isEmpty);
      server.release();
      await export;
      expect(server.files.keys, [name]);
      expect(exported()['weights'], [71.0]);
      expect(stored().lastSuccess, isNull);
    });

    test('during a test wins', () async {
      server.holds = 'PUT';
      final connecting = service.connect(connection());
      await _until(() => server.log.any((l) => l.startsWith('PUT')));
      await service.turnOff();
      server.release();
      await connecting;
      await settled();
      expect(stored().isEnabled, isFalse);
      expect(keystore.store, isEmpty);
      expect(server.files, isEmpty);
    });
  });

  group('with a second profile', () {
    late SwitchProfileUsecase switcher;
    setUp(
      () => switcher = SwitchProfileUsecase(
        db,
        _FakeSecureStorage(),
        ConfigDataSource(db),
        beforeSwitch: () => service.beforeProfileSwitch(),
      ),
    );

    test('a switch sends the waiting change first, and nothing of the '
        'other one', () async {
      await connect();
      await db.logWeight(71);
      await pumpEventQueue();
      await switcher.switchProfile(testProfile('b'));
      expect(exported(), {
        'profile': 'a',
        'weights': [71.0],
      });
      expect(service.settings, const AutoExportSettingsEntity());
      await db.logWeight(99);
      await leaveApp();
      expect(exported()['profile'], 'a');
    });

    test('a switch does not wait for a server that failed before', () async {
      await connect();
      server.requestsUntilGone = 0;
      await service.exportNow();
      server.log.clear();
      await switcher.switchProfile(testProfile('b'));
      expect(server.log, isEmpty);
    });

    test('a switch during the test turns it on for nobody', () async {
      server.holds = 'PUT';
      final connecting = service.connect(connection());
      await _until(() => server.log.any((l) => l.startsWith('PUT')));
      await switcher.switchProfile(testProfile('b'));
      server.release();
      await connecting;
      expect(stored().isEnabled, isFalse);
      db.activeProfileId = 'a';
      expect(stored().isEnabled, isFalse);
      expect(keystore.store, isEmpty);
    });

    test('each has its own login and file', () async {
      await connect();
      await switcher.switchProfile(testProfile('b'));
      await connect();
      expect(keystore.store, hasLength(2));
      expect(server.files, hasLength(2));
      expect(
        server.files.keys.map((name) => exported(name)['profile']),
        unorderedEquals(['a', 'b']),
      );
      await service.turnOff();
      expect(keystore.store.keys.single, endsWith('.a'));
    });

    for (final active in [true, false]) {
      test('deleting ${active ? 'the active' : 'the other'} one removes its '
          'login, and leaves the file', () async {
        await connect();
        if (!active) await switcher.switchProfile(testProfile('b'));
        final delete = DeleteProfileUsecase(
          ProfileRepository(ProfileDataSource(db)),
          db,
          switcher,
          stopAutoExport: service.forgetProfile,
          forgetExportServer: (profile) => storage.delete(profile.id),
        );
        await delete.deleteProfile(testProfile('a'));
        expect(db.deleted, ['a']);
        expect(keystore.store, isEmpty);
        expect(server.files, hasLength(1));
      });
    }
  });

  group('next to the folder export', () {
    setUp(() => folderHarness.service.start());

    test('each has its own setting, and one failing leaves the other '
        'alone', () async {
      await folderHarness.service.chooseFolder();
      expect(stored().isEnabled, isFalse);
      await connect();

      server.requestsUntilGone = 0;
      await db.logWeight(71);
      await pumpEventQueue();
      await leaveApp();
      await _until(() => !folderHarness.service.isExporting);
      expect(stored().lastError, AutoExportError.unreachable);
      expect(folderHarness.service.settings.lastError, isNull);
      expect(folderHarness.exported('sync')!['weights'], [71.0]);

      await service.turnOff();
      expect(folderHarness.service.settings.isEnabled, isTrue);
    });

    test('the state one stores is no change for the other', () async {
      await folderHarness.service.chooseFolder();
      await connect();
      await pumpEventQueue();
      expect(stored().pending, isFalse);
      expect(folderHarness.service.settings.pending, isFalse);
      await service.exportNow();
      await folderHarness.service.exportNow();
      await pumpEventQueue();
      expect(stored().pending, isFalse);
      expect(folderHarness.service.settings.pending, isFalse);
    });
  });
}
