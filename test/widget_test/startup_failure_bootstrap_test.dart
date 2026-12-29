// The fakes for the keystore and the preferences come from packages that the
// app only uses through the plugins that bring them.
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/main.dart' as app;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;
  Object? error;

  @override
  Future<String?> getApplicationDocumentsPath() async {
    if (error case final error?) throw error;
    return documentsPath;
  }

  @override
  Future<String?> getTemporaryPath() async => documentsPath;

  @override
  Future<String?> getApplicationSupportPath() async => documentsPath;
}

/// Fails the way the Android plugin does when the keystore throws.
class _FakeKeystore extends TestFlutterSecureStoragePlatform {
  _FakeKeystore(super.data);

  bool broken = false;

  void _check(String method) {
    if (broken) {
      throw PlatformException(code: 'Exception encountered', message: method);
    }
  }

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async {
    _check('containsKey');
    return super.containsKey(key: key, options: options);
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    _check('read');
    return super.read(key: key, options: options);
  }

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    _check('write');
    return super.write(key: key, value: value, options: options);
  }
}

/// Supabase reads its session from here, which is after the first
/// registrations in the locator.
class _FakePreferences extends InMemorySharedPreferencesStore {
  _FakePreferences() : super.empty();

  bool broken = false;

  @override
  Future<Map<String, Object>> getAll() async {
    if (broken) throw PlatformException(code: 'channel-error');
    return super.getAll();
  }

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    if (broken) throw PlatformException(code: 'channel-error');
    return super.getAllWithParameters(parameters);
  }
}

class _FakeStore extends InAppPurchasePlatform {
  int listeners = 0;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream {
    listeners++;
    return const Stream.empty();
  }

  @override
  Future<bool> isAvailable() async => false;
}

class _UnknownRecord {}

class _UnknownRecordAdapter extends TypeAdapter<_UnknownRecord> {
  @override
  final typeId = 180;

  @override
  _UnknownRecord read(BinaryReader reader) => _UnknownRecord();

  @override
  void write(BinaryWriter writer, _UnknownRecord obj) {}
}

/// In an isolate of its own, whose Hive is not the one the app uses.
Future<void> _writeUnknownRecord(String path, String name, List<int> key) =>
    Isolate.run(() async {
      Hive
        ..init(path)
        ..registerAdapter(_UnknownRecordAdapter());
      final box = await Hive.openBox<_UnknownRecord>(
        name,
        encryptionCipher: HiveAesCipher(key),
      );
      await box.put('k', _UnknownRecord());
      await box.close();
    });

/// Runs the app's own bootstrap into every way a start can fail other than
/// damaged data: each has to end on a screen that says so and can retry.
void main() {
  final key = List<int>.generate(32, (i) => i);
  late Directory dir;
  late _FakePathProvider paths;
  late _FakeKeystore keystore;
  late Map<String, String> secrets;
  late _FakePreferences preferences;
  late _FakeStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ont_startup_failure_');
    PathProviderPlatform.instance = paths = _FakePathProvider(dir.path);
    secrets = {'HiveEncryptionTag': base64UrlEncode(key)};
    FlutterSecureStoragePlatform.instance = keystore = _FakeKeystore(secrets);
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = preferences = _FakePreferences();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    InAppPurchasePlatform.instance = store = _FakeStore();
  });

  tearDown(() async {
    final backend = locator.isRegistered<SupabaseClient>();
    await locator.reset();
    if (backend) await Supabase.instance.dispose();
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  // A platform without a store plugin, which would replace [_FakeStore].
  void testStart(String description, WidgetTesterCallback body) => testWidgets(
    description,
    body,
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  File boxFile(String name) => File('${dir.path}/${name.toLowerCase()}.hive');

  /// Every box file and its bytes.
  Map<String, String> boxes() => {
    for (final file in dir.listSync().whereType<File>())
      if (file.path.endsWith('.hive'))
        file.path.split('/').last: base64Encode(file.readAsBytesSync()),
  };

  Future<void> writeRecipes(WidgetTester tester) => tester.runAsync(() async {
    final box = await Hive.openBox<String>(
      HiveDBProvider.recipeBoxName,
      encryptionCipher: HiveAesCipher(key),
      path: dir.path,
    );
    await box.put('k', 'v');
    await box.delete('k');
    await box.close();
  });

  Future<void> bootstrap(WidgetTester tester) async {
    // Supabase listens here for sign-in links.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.app_links/events'),
      (_) async => null,
    );
    await tester.runAsync(app.main);
    await tester.pump();
  }

  /// Retry does real file work, so it runs outside the test's fake clock.
  Future<void> retry(WidgetTester tester) => tester.runAsync(() async {
    await tester.tap(find.text('Retry'));
    await tester.pump();
    for (var i = 0; i < 400; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
      if (find.byType(app.OpenNutriTrackerApp).evaluate().isNotEmpty) return;
      final button = find.byType(FilledButton).evaluate().singleOrNull;
      if ((button?.widget as FilledButton?)?.onPressed != null) return;
    }
    fail('Retry did not finish');
  });

  void expectFailure(String code) {
    expect(find.text('Error code: $code'), findsOneWidget);
    // Not the words for damaged data, and not its repair.
    expect(find.text('The app could not start'), findsOneWidget);
    expect(find.textContaining('could not be opened safely'), findsNothing);
    expect(find.textContaining('have not been changed'), findsNothing);
    expect(find.textContaining(RegExp('damaged|repair')), findsNothing);
    expect(Sentry.isEnabled, isFalse);
  }

  void expectStarted() {
    expect(find.byType(app.OpenNutriTrackerApp), findsOneWidget);
    expect(find.textContaining('Error code'), findsNothing);
  }

  testStart('a keystore error mints no key, and Retry starts the app once '
      'the keystore works', (tester) async {
    await writeRecipes(tester);
    final before = boxes();
    keystore.broken = true;

    await bootstrap(tester);
    expectFailure('startup_secure_storage_failed');

    await retry(tester);
    expectFailure('startup_secure_storage_failed');
    expect(secrets, {'HiveEncryptionTag': base64UrlEncode(key)});
    expect(boxes(), before);

    keystore.broken = false;
    await retry(tester);
    expectStarted();
    expect(secrets['HiveEncryptionTag'], base64UrlEncode(key));
  });

  testStart('a box file that may not be read', (tester) async {
    await writeRecipes(tester);
    final file = boxFile(HiveDBProvider.recipeBoxName);
    final before = file.readAsBytesSync();
    Process.runSync('chmod', ['000', file.path]);

    await bootstrap(tester);
    expectFailure('startup_file_access_denied');
    await retry(tester);
    expectFailure('startup_file_access_denied');

    Process.runSync('chmod', ['600', file.path]);
    expect(file.readAsBytesSync(), before);
    await retry(tester);
    expectStarted();
  });

  testStart('a full disk', (tester) async {
    final s = await S.delegate.load(const Locale('en'));
    paths.error = const FileSystemException(
      'writeFrom failed',
      '/data/app/profilebox.lock',
      OSError('No space left on device', 28),
    );

    await bootstrap(tester);
    expectFailure('startup_disk_full');
    expect(find.textContaining(s.startupFailedDiskFull), findsOneWidget);

    paths.error = null;
    await retry(tester);
    expectStarted();
  });

  testStart('a record type this version does not know stays on disk', (
    tester,
  ) async {
    final s = await S.delegate.load(const Locale('en'));
    await tester.runAsync(
      () => _writeUnknownRecord(dir.path, HiveDBProvider.recipeBoxName, key),
    );
    final file = boxFile(HiveDBProvider.recipeBoxName);
    final before = file.readAsBytesSync();

    await bootstrap(tester);
    expectFailure('startup_unknown_record_type');
    expect(find.textContaining(s.startupFailedUnknownData), findsOneWidget);

    await retry(tester);
    expectFailure('startup_unknown_record_type');
    expect(file.readAsBytesSync(), before);
  });

  testStart('a box in use by another process stays closed until that '
      'process is gone', (tester) async {
    late Process other;
    await tester.runAsync(() async {
      final script = File('${dir.path}/hold.dart')
        ..writeAsStringSync('''
import 'dart:io';
void main(List<String> args) {
  File(args.single).openSync(mode: FileMode.write).lockSync();
  print('locked');
  stdin.readLineSync();
}
''');
      final box = HiveDBProvider.profileBoxName.toLowerCase();
      other = await Process.start(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk/bin/dart',
        [script.path, '${dir.path}/$box.lock'],
      );
      await other.stdout.first;
    });
    addTearDown(() => other.kill());

    await bootstrap(tester);
    expectFailure('startup_database_in_use');
    // Hive deletes the lock file of a box it failed to lock, so the second
    // try would get in beside the other process.
    await retry(tester);
    expectFailure('startup_database_in_use');
    expect(boxes(), isEmpty);

    await tester.runAsync(() {
      other.kill();
      return other.exitCode;
    });
    await retry(tester);
    expectStarted();
  });

  testStart('Retry after the locator was filled halfway', (tester) async {
    preferences.broken = true;

    // Supabase reads them once more without waiting for the answer, and that
    // error ends up in the zone.
    final stray = <Object>[];
    await runZonedGuarded(
      () => bootstrap(tester),
      (error, _) => stray.add(error),
    );
    expect(stray, everyElement(isA<PlatformException>()));
    expectFailure('startup_platform_error');
    expect(locator.isRegistered<HiveDBProvider>(), isTrue);

    await retry(tester);
    expectStarted();
  });

  testStart('a profile switch that leaves no profile open ends on the same '
      'screen, and Retry opens the previous profile and repairs its days', (
    tester,
  ) async {
    await bootstrap(tester);
    expectStarted();
    final database = locator<HiveDBProvider>();
    final previousId = database.activeProfileId;
    late File file;
    await tester.runAsync(() async {
      // What a repair of the food log leaves behind: a day total without its
      // entries.
      await database.trackedDayBox.put(
        '2026-01-05',
        TrackedDayDBO(
          day: DateTime(2026, 1, 5),
          calorieGoal: 2000,
          caloriesTracked: 500,
        ),
      );
      final next = await locator<CreateProfileUsecase>().createProfile(
        name: 'Next',
      );
      // Neither the next profile nor, once closed, the previous one can be
      // read any more.
      boxFile(
        HiveDBProvider.boxNameFor(HiveDBProvider.intakeBoxName, next.boxSuffix),
      ).createSync();
      for (final profile in ['', next.boxSuffix]) {
        file = boxFile(
          HiveDBProvider.boxNameFor(HiveDBProvider.intakeBoxName, profile),
        );
        Process.runSync('chmod', ['000', file.path]);
      }
      file = boxFile(HiveDBProvider.intakeBoxName);
      Future<void> pumpUntil(Finder finder) async {
        for (var i = 0; i < 400 && finder.evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      }

      await pumpUntil(find.byType(Navigator));
      await locator<ProfileSwitchCoordinator>().switchTo(
        tester.element(find.byType(Navigator)),
        next,
      );
      await pumpUntil(find.textContaining('Error code'));
    });
    expectFailure('startup_file_access_denied');
    expect(find.byType(app.OpenNutriTrackerApp), findsNothing);
    await retry(tester);
    expectFailure('startup_file_access_denied');

    Process.runSync('chmod', ['600', file.path]);
    await retry(tester);
    expectStarted();
    expect(locator<HiveDBProvider>(), same(database));
    expect(database.activeProfileId, previousId);
    expect(database.intakeBox.isOpen, isTrue);
    expect(database.trackedDayBox.get('2026-01-05')!.caloriesTracked, 0);
    expect(store.listeners, 1);
  });

  testStart('an error after the locator is ready keeps what it holds', (
    tester,
  ) async {
    const channel = MethodChannel('com.opennutritracker/locale');
    Object? answer = 1;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => answer,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    await bootstrap(tester);
    expectFailure('startup_failed');
    final database = locator<HiveDBProvider>();

    await retry(tester);
    expectFailure('startup_failed');

    answer = null;
    await retry(tester);
    expectStarted();
    // The first try already started services that listen for good, such as
    // the tip jar, so a second set must not appear next to them.
    expect(locator<HiveDBProvider>(), same(database));
    expect(store.listeners, 1);
  });
}
