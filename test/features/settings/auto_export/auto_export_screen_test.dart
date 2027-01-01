import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/data/web_dav_connection_storage.dart';
import 'package:opennutritracker/features/settings/data/web_dav_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';
import 'package:opennutritracker/features/settings/domain/server_export_service.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/auto_export_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/auto_export_server_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_hive_db_provider.dart';
import '../daily_totals/daily_totals_harness.dart' show MemoryKeystore;
import 'fake_auto_export_folder.dart';

/// Only what the page reads and calls; the work behind it is covered by
/// auto_export_service_test.dart.
class _FakeService extends AutoExportService {
  _FakeService(FakeHiveDBProvider db)
    : super(
        db,
        ConfigDataSource(db),
        ProfileRepository(ProfileDataSource(db)),
        FakeAutoExportFolder(),
        () => throw UnimplementedError(),
      );

  AutoExportSettingsEntity current = const AutoExportSettingsEntity();
  int picks = 0;
  int exports = 0;

  @override
  AutoExportSettingsEntity get settings => current;

  void show(AutoExportSettingsEntity settings) {
    current = settings;
    notifyListeners();
  }

  @override
  Future<void> chooseFolder() async => picks++;

  @override
  Future<void> exportNow() async => exports++;

  @override
  Future<void> turnOff() async => show(const AutoExportSettingsEntity());
}

class _FakeServer extends ServerExportService {
  _FakeServer(FakeHiveDBProvider db, WebDavConnectionStorage storage)
    : super(
        db,
        ConfigDataSource(db),
        ProfileRepository(ProfileDataSource(db)),
        WebDavExportFolder(storage),
        storage,
        () => throw UnimplementedError(),
      );

  AutoExportSettingsEntity current = const AutoExportSettingsEntity();
  WebDavConnection? saved;
  Object? failure;
  bool allowed = true;
  int exports = 0;
  final connected = <WebDavConnection>[];

  @override
  AutoExportSettingsEntity get settings => current;

  void show(AutoExportSettingsEntity settings) {
    current = settings;
    notifyListeners();
  }

  @override
  Future<WebDavConnection?> readConnection() async => saved;

  @override
  Future<bool> isAllowed(Uri url) async => allowed;

  @override
  Future<void> connect(WebDavConnection connection) async {
    connected.add(connection);
    if (failure case final error?) throw error;
  }

  @override
  Future<void> exportNow() async => exports++;

  @override
  Future<void> turnOff() async {
    show(const AutoExportSettingsEntity());
    if (failure case final error?) throw error;
  }
}

void main() {
  late _FakeService service;
  late _FakeServer server;

  setUp(() {
    final db = FakeHiveDBProvider();
    service = _FakeService(db);
    server = _FakeServer(db, WebDavConnectionStorage(MemoryKeystore()));
  });

  Future<S> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: child,
        routes: {
          NavigationOptions.autoExportServerRoute: (_) =>
              AutoExportServerScreen(service: server),
        },
      ),
    );
    await tester.pumpAndSettle();
    return S.of(tester.element(find.byWidget(child)));
  }

  final on = AutoExportSettingsEntity(
    folder: 'content://x',
    folderName: 'Sync',
    fileName: 'opennutritracker-export-0a1b2c3d.zip',
    lastSuccess: DateTime(2026, 12, 24, 18, 30),
  );

  testWidgets('warns before the picker, and Cancel asks for nothing', (
    tester,
  ) async {
    final s = await pump(
      tester,
      AutoExportScreen(service: service, server: server),
    );
    expect(find.text(s.autoExportWarningBody), findsOneWidget);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(s.autoExportWarningBody), findsNWidgets(2));
    await tester.tap(find.text(s.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(service.picks, 0);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.autoExportChooseFolderAction));
    await tester.pumpAndSettle();
    expect(service.picks, 1);
  });

  testWidgets('shows the folder, the file, the last success and the error', (
    tester,
  ) async {
    service.current = on;
    final s = await pump(
      tester,
      AutoExportScreen(service: service, server: server),
    );
    expect(find.textContaining('Sync\nopennutritracker'), findsOneWidget);
    expect(find.textContaining('Dec 24, 2026'), findsOneWidget);
    expect(find.text(s.autoExportFailedLabel), findsNothing);

    service.show(on.failed(AutoExportError.storageFull));
    await tester.pumpAndSettle();
    expect(find.text(s.autoExportErrorStorageFull), findsOneWidget);
    expect(find.textContaining('Dec 24, 2026'), findsOneWidget);

    await tester.tap(find.text(s.autoExportNowLabel));
    expect(service.exports, 1);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.text(s.autoExportFolderLabel), findsNothing);
  });

  testWidgets('has a text for every error, and scrolls at a large font', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    service.current = on;
    await pump(tester, AutoExportScreen(service: service, server: server));
    for (final error in AutoExportError.values) {
      service.show(on.failed(error));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the Settings row tells off, last success and failure apart', (
    tester,
  ) async {
    final s = await pump(
      tester,
      Scaffold(
        body: AutoExportTile(
          service: service,
          server: server,
          palette: AppPalette.light,
        ),
      ),
    );
    expect(find.text(s.autoExportOffLabel), findsOneWidget);
    service.show(on);
    await tester.pumpAndSettle();
    expect(find.textContaining('Dec 24, 2026'), findsOneWidget);
    service.show(on.failed(AutoExportError.accessLost));
    await tester.pumpAndSettle();
    expect(find.text(s.autoExportFailedLabel), findsOneWidget);
  });

  group('the server', () {
    final onServer = AutoExportSettingsEntity(
      folder: 'a:1',
      folderName: 'cloud.example',
      fileName: 'opennutritracker-export-9f8e7d6c.zip',
      lastSuccess: DateTime(2026, 12, 25, 9),
    );
    final connection = WebDavConnection(
      folder: Uri.parse('https://cloud.example/dav/Backup/'),
      user: 'anna',
      password: 'saved-pass',
    );

    Finder field(String identifier) => find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.identifier == identifier,
      ),
      matching: find.byType(TextField),
    );

    Future<void> enter(
      WidgetTester tester, {
      String address = 'https://cloud.example/dav/Backup',
      String user = 'anna',
      String password = 'typed-pass',
    }) async {
      await tester.enterText(field('auto-export-server-address'), address);
      await tester.enterText(field('auto-export-server-user'), user);
      await tester.enterText(field('auto-export-server-password'), password);
    }

    Future<void> tapSubmit(WidgetTester tester) async {
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
    }

    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining(text),
    );

    testWidgets('is on or off by itself, with its own status', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      server.current = onServer.failed(AutoExportError.fileTooLarge);
      final s = await pump(
        tester,
        AutoExportScreen(service: service, server: server),
      );
      final switches = tester.widgetList<Switch>(find.byType(Switch));
      expect(switches.map((w) => w.value), [false, true]);
      expect(find.textContaining('cloud.example\n'), findsOneWidget);
      expect(find.text(s.autoExportServerErrorTooLarge), findsOneWidget);
      await tester.tap(find.text(s.autoExportNowLabel));
      expect((server.exports, service.exports), (1, 0));

      server.failure = StateError('keystore');
      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      expect(server.current.isEnabled, isFalse);
      expect(find.text(s.autoExportServerTurnOffFailed), findsOneWidget);
    });

    testWidgets('is the only one where no folder can be picked', (
      tester,
    ) async {
      final s = await pump(
        tester,
        AutoExportScreen(service: null, server: server),
      );
      expect(find.byType(Switch), findsOneWidget);
      expect(find.text(s.autoExportToFolderLabel), findsNothing);
      await tester.ensureVisible(find.byType(Switch));
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.byType(AutoExportServerScreen), findsOneWidget);
    });

    testWidgets('asks before the test, and Cancel sends nothing', (
      tester,
    ) async {
      final s = await pump(tester, AutoExportServerScreen(service: server));
      await enter(tester);
      await tapSubmit(tester);
      expect(inDialog('cloud.example'), findsOneWidget);
      expect(inDialog(s.autoExportServerConfirmBody), findsOneWidget);
      expect(inDialog(s.autoExportServerPlaintextNote), findsNothing);
      await tester.tap(find.text(s.dialogCancelLabel));
      await tester.pumpAndSettle();
      expect(server.connected, isEmpty);

      await enter(tester, address: 'http://192.168.1.5/dav');
      await tapSubmit(tester);
      expect(inDialog(s.autoExportServerPlaintextNote), findsOneWidget);
      await tester.tap(inDialog(s.autoExportServerTestAction).last);
      await tester.pumpAndSettle();
      expect('${server.connected.single.folder}', 'http://192.168.1.5/dav/');
      expect(server.connected.single.password, 'typed-pass');
    });

    testWidgets('checks the fields, and a public http address', (tester) async {
      final s = await pump(tester, AutoExportServerScreen(service: server));
      await tapSubmit(tester);
      expect(find.text(s.aiAssistEndpointInvalidLabel), findsOneWidget);
      expect(find.text(s.autoExportServerUserInvalidLabel), findsOneWidget);
      expect(find.text(s.autoExportServerPasswordInvalidLabel), findsOneWidget);

      await enter(tester, address: 'https://anna:x@cloud.example/');
      await tapSubmit(tester);
      expect(find.text(s.autoExportServerAddressLoginLabel), findsOneWidget);

      server.allowed = false;
      await enter(tester, address: 'http://cloud.example/');
      await tapSubmit(tester);
      expect(find.text(s.aiAssistEndpointPublicPlaintextLabel), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(server.connected, isEmpty);
    });

    testWidgets('a failed test says why, and keeps what was typed', (
      tester,
    ) async {
      server.failure = const AutoExportFolderException(
        AutoExportError.loginRefused,
      );
      final s = await pump(tester, AutoExportServerScreen(service: server));
      await enter(tester);
      await tapSubmit(tester);
      await tester.tap(inDialog(s.autoExportServerTestAction).last);
      await tester.pumpAndSettle();
      expect(find.text(s.autoExportServerErrorLogin), findsOneWidget);
      expect(find.text('anna'), findsOneWidget);
    });

    testWidgets('keeps a saved password for the same server and user only', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      server
        ..current = onServer
        ..saved = connection;
      final s = await pump(tester, AutoExportServerScreen(service: server));
      expect(find.text('https://cloud.example/dav/Backup/'), findsOneWidget);
      expect(find.textContaining('saved-pass'), findsNothing);

      for (final (address, user) in [
        ('https://other.example/dav/', 'anna'),
        ('http://cloud.example/dav/', 'anna'),
        ('https://cloud.example/dav/', 'bert'),
      ]) {
        await enter(tester, address: address, user: user, password: '');
        await tapSubmit(tester);
        expect(
          find.text(s.autoExportServerPasswordInvalidLabel),
          findsOneWidget,
          reason: '$address $user',
        );
      }

      await enter(tester, address: 'https://cloud.example/x/', password: '');
      await tapSubmit(tester);
      await tester.tap(inDialog(s.autoExportServerTestAction).last);
      await tester.pumpAndSettle();
      expect(server.connected.single.password, 'saved-pass');
    });

    testWidgets('fits a small screen with a large font', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pump(tester, AutoExportServerScreen(service: server));
      expect(tester.takeException(), isNull);
      server.current = onServer;
      await pump(tester, AutoExportScreen(service: service, server: server));
      for (final error in AutoExportError.values) {
        server.show(onServer.failed(error));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('a failure of it shows on the Settings row', (tester) async {
      service.current = on;
      server.current = onServer;
      final s = await pump(
        tester,
        Scaffold(
          body: AutoExportTile(
            service: service,
            server: server,
            palette: AppPalette.light,
          ),
        ),
      );
      expect(find.textContaining('Dec 24, 2026'), findsOneWidget);
      server.show(onServer.failed(AutoExportError.unreachable));
      await tester.pumpAndSettle();
      expect(find.text(s.autoExportFailedLabel), findsOneWidget);
    });
  });
}
