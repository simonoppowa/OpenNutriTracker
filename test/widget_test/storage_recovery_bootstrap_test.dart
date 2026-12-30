import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/main.dart' as app;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

/// Runs the app's own bootstrap against damaged boxes, so what `main.dart`
/// hands to the recovery screen is covered too.
void main() {
  final key = List<int>.generate(32, (i) => i);
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ont_recovery_bootstrap_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({
      'HiveEncryptionTag': base64UrlEncode(key),
    });
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<File> writeBox(String name) async {
    final box = await Hive.openBox<String>(
      name,
      encryptionCipher: HiveAesCipher(key),
      path: dir.path,
    );
    for (var i = 0; i < 5; i++) {
      await box.put('k$i', 'value $i');
    }
    await box.close();
    return File('${dir.path}/${name.toLowerCase()}.hive');
  }

  Future<void> bootstrap(WidgetTester tester) async {
    await tester.runAsync(app.main);
    await tester.pumpAndSettle();
  }

  testWidgets('lists the damaged boxes, and after a repair and a restart does '
      'not claim that nothing changed', (tester) async {
    await tester.runAsync(() async {
      // Bootstrap opens ProfileBox first and AppConfigBox after it.
      final profiles = await writeBox(HiveDBProvider.profileBoxName);
      final bytes = await profiles.readAsBytes();
      await profiles.writeAsBytes(bytes.sublist(0, bytes.length - 7));
      final settings = await writeBox(HiveDBProvider.appConfigBoxName);
      await settings.writeAsBytes(List.filled(await settings.length(), 0));
    });

    await bootstrap(tester);

    expect(find.text('Error code: hive_box_damaged_at_end'), findsOneWidget);
    expect(
      find.textContaining('Your data files have not been changed.'),
      findsOneWidget,
    );
    // A copy of the files can be saved before anything is repaired (#1628).
    expect(find.text('Save a copy of the data files'), findsOneWidget);
    // The repair and the retry after it do real file work, so what starts
    // them has to run outside the test's fake clock too.
    await tester.runAsync(() async {
      Future<void> pumpUntil(Finder finder) async {
        for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(finder, findsOneWidget);
      }

      await tester.tap(find.text('Repair and keep the readable data'));
      await pumpUntil(find.textContaining('Profiles: keeps 4 entries'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Copy and repair'));
      await pumpUntil(find.text('Error code: hive_wrong_key_or_corrupted'));
    });

    // A restart: the screen remembers nothing but what is on disk.
    await tester.pumpWidget(const SizedBox());
    await bootstrap(tester);

    expect(
      find.text('Error code: hive_wrong_key_or_corrupted'),
      findsOneWidget,
    );
    expect(find.textContaining('have not been changed'), findsNothing);
    final backup = dir.listSync().whereType<Directory>().single;
    expect(find.textContaining(backup.path.split('/').last), findsOneWidget);
  });
}
