import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/hive_storage_integrity_exception.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/profile_bootstrap.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../helpers/test_l10n.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

/// Cannot store [refused] as the active profile.
class _RefusingStorage extends Fake implements SecureAppStorageProvider {
  _RefusingStorage(this.refused);

  final String refused;
  final stored = <String>[];

  @override
  Future<void> setActiveProfileId(String profileId) async {
    if (profileId == refused) throw PlatformException(code: 'keystore');
    stored.add(profileId);
  }
}

/// A switch to a profile that cannot be opened leaves the app in the one it
/// was in. Runs on the app's own locator and encrypted box files.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late ProfileEntity anna;
  late ProfileEntity ben;
  late List<Object> nothingOpen;

  HiveDBProvider db() => locator<HiveDBProvider>();

  Future<void> switchTo(ProfileEntity profile) =>
      locator<SwitchProfileUsecase>().switchProfile(profile);

  Future<void> logFood(String id) => locator<IntakeDataSource>().addIntake(
    IntakeDBO(
      id: id,
      unit: 'g',
      amount: 100,
      type: IntakeTypeDBO.breakfast,
      dateTime: DateTime(2026, 12, 1, 8),
      meal: MealDBO(
        code: id,
        name: id,
        brands: null,
        thumbnailImageUrl: null,
        mainImageUrl: null,
        url: null,
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        source: MealSourceDBO.custom,
        nutriments: MealNutrimentsDBO(
          energyKcal100: 100,
          carbohydrates100: 1,
          fat100: 1,
          proteins100: 1,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
      ),
    ),
  );

  List<String> foods() => [for (final i in db().intakeBox.values) i.id];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_failed_switch_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    // Supabase reads its stored session at start-up.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/shared_preferences'),
          (call) async => call.method == 'getAll' ? <String, Object>{} : true,
        );
    nothingOpen = [];
    await initLocator(onNoProfileOpen: (error, _) => nothingOpen.add(error));
    anna = locator<GetProfilesUsecase>().getActiveProfile()!;
    ben = await locator<CreateProfileUsecase>().createProfile(name: 'Ben');
    await logFood('of Anna');
    await switchTo(ben);
    await logFood('of Ben');
    await switchTo(anna);
  });

  Future<void> stopApp() async {
    await locator.reset();
    await Supabase.instance.dispose();
    await Hive.close();
  }

  tearDown(() async {
    await stopApp();
    await dir.delete(recursive: true);
  });

  File boxFile(String base, ProfileEntity profile) => File(
    '${dir.path}/'
    '${HiveDBProvider.boxNameFor(base, profile.boxSuffix).toLowerCase()}.hive',
  );

  /// Returns what undoes the damage.
  void Function() damage(String base, ProfileEntity profile) {
    final file = boxFile(base, profile);
    final intact = file.readAsBytesSync();
    file.writeAsBytesSync([...intact, for (var i = 0; i < 40; i++) i + 1]);
    return () => file.writeAsBytesSync(intact);
  }

  Map<String, List<int>> filesOf(ProfileEntity profile) => {
    for (final base in HiveDBProvider.perProfileBoxNames)
      base: boxFile(base, profile).readAsBytesSync(),
  };

  final damaged = throwsA(isA<HiveStorageIntegrityException>());

  Future<void> expectInAnna() async {
    expect(db().activeProfileId, anna.id);
    expect(
      await locator<SecureAppStorageProvider>().getActiveProfileId(),
      anna.id,
    );
    final boxes = [
      db().configBox,
      db().intakeBox,
      db().userActivityBox,
      db().userBox,
      db().trackedDayBox,
      db().weightLogBox,
      db().waistLogBox,
      db().hipLogBox,
      db().bodyFatLogBox,
      db().waterIntakeBox,
      db().fastingBox,
      db().favouriteMealBox,
      db().hiddenRecentBox,
      db().preparedFoodBox,
      db().keptBarcodeBox,
      db().customTrackerBox,
      db().customTrackerEventBox,
    ];
    expect(boxes.map((box) => box.isOpen), everyElement(isTrue));
    expect(boxes.map((box) => box.name), [
      for (final base in HiveDBProvider.perProfileBoxNames)
        HiveDBProvider.boxNameFor(base, anna.boxSuffix).toLowerCase(),
    ]);
    // Nothing of Ben stays open.
    for (final base in HiveDBProvider.perProfileBoxNames) {
      final name = HiveDBProvider.boxNameFor(base, ben.boxSuffix);
      expect(Hive.isBoxOpen(name), isFalse, reason: name);
    }
    expect(nothingOpen, isEmpty);
  }

  // Opened in this order: the first, three in the middle, and the last.
  for (final base in [
    HiveDBProvider.configBoxName,
    HiveDBProvider.trackedDayBoxName,
    HiveDBProvider.favouriteMealBoxName,
    HiveDBProvider.hiddenRecentBoxName,
    HiveDBProvider.preparedFoodBoxName,
  ]) {
    test('a damaged $base leaves the app in the profile it was in', () async {
      final repair = damage(base, ben);
      final before = filesOf(ben);

      await expectLater(switchTo(ben), damaged);
      await expectInAnna();
      expect(foods(), ['of Anna']);

      // Not taken for the profile that is already open.
      await expectLater(switchTo(ben), damaged);
      await expectInAnna();
      expect(filesOf(ben), before);

      await logFood('after the failure');
      expect(foods(), ['of Anna', 'after the failure']);

      repair();
      await switchTo(ben);
      expect(db().activeProfileId, ben.id);
      expect(foods(), ['of Ben']);
      await switchTo(anna);
      expect(foods(), ['of Anna', 'after the failure']);
    });
  }

  test('what follows the diary goes on following the right one', () async {
    var changes = 0;
    locator<IntakeDataSource>().listen(() => changes++);
    damage(HiveDBProvider.favouriteMealBoxName, ben);
    await expectLater(switchTo(ben), damaged);
    await pumpEventQueue();

    changes = 0;
    await logFood('after the failure');
    await pumpEventQueue();
    expect(changes, 1);
  });

  test('the next start opens the same profile', () async {
    damage(HiveDBProvider.favouriteMealBoxName, ben);
    await expectLater(switchTo(ben), damaged);
    await logFood('after the failure');

    await stopApp();
    await initLocator();
    await expectInAnna();
    expect(foods(), ['of Anna', 'after the failure']);
  });

  test('of two quick switches the failing one does not stop or undo the '
      'other', () async {
    final cleo = await locator<CreateProfileUsecase>().createProfile(
      name: 'Cleo',
    );
    damage(HiveDBProvider.trackedDayBoxName, ben);

    final toBen = expectLater(switchTo(ben), damaged);
    await switchTo(cleo);
    await toBen;
    expect(db().activeProfileId, cleo.id);
    expect(foods(), isEmpty);
    await logFood('of Cleo');

    await switchTo(anna);
    final toCleo = switchTo(cleo);
    await expectLater(switchTo(ben), damaged);
    await toCleo;
    expect(db().activeProfileId, cleo.id);
    expect(foods(), ['of Cleo']);
    expect(
      await locator<SecureAppStorageProvider>().getActiveProfileId(),
      cleo.id,
    );
  });

  test('deleting the active profile deletes nothing when the next one is '
      'damaged', () async {
    final repair = damage(HiveDBProvider.weightLogBoxName, ben);
    final before = filesOf(ben);

    await expectLater(
      locator<DeleteProfileUsecase>().deleteProfile(anna),
      damaged,
    );
    await expectInAnna();
    expect(foods(), ['of Anna']);
    expect(filesOf(ben), before);
    expect(locator<GetProfilesUsecase>().getProfiles(), hasLength(2));

    repair();
    await locator<DeleteProfileUsecase>().deleteProfile(anna);
    expect(db().activeProfileId, ben.id);
    expect(foods(), ['of Ben']);
    expect(locator<GetProfilesUsecase>().getProfiles(), hasLength(1));
  });

  testWidgets('after such a deletion, a change on Home reaches the profile '
      'that stayed', (tester) async {
    // Settings reads it when the tabs reload.
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.example.opennutritracker',
      version: '1.2.0',
      buildNumber: '46',
      buildSignature: '',
    );
    await tester.runAsync(() async {
      Future<void> pumpUntil(bool Function() done) async {
        for (var i = 0; i < 400 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(done(), isTrue);
      }

      await locator<UserDataSource>().saveUserData(
        UserDBO(
          birthday: DateTime(1990, 6, 15),
          heightCM: 180,
          weightKG: 80,
          gender: UserGenderDBO.male,
          goal: UserWeightGoalDBO.maintainWeight,
          pal: UserPALDBO.active,
        ),
      );
      final home = locator<HomeBloc>()..add(const LoadItemsEvent());
      await pumpUntil(() => home.state is HomeLoadedState);
      damage(HiveDBProvider.trackedDayBoxName, ben);

      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: ManageProfilesScreen(),
        ),
      );
      await pumpUntil(find.byType(FloatingActionButton).tryEvaluate);
      final reloaded = home.stream.firstWhere((s) => s is HomeLoadedState);
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, l10nEn.profileActiveLabel),
          matching: find.byIcon(Icons.delete_outline),
        ),
      );
      final confirm = find.text(l10nEn.dialogDeleteLabel);
      await pumpUntil(confirm.tryEvaluate);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(confirm);
      await pumpUntil(
        find.text(l10nEn.switchProfileFailedSnackbar).tryEvaluate,
      );
      expect(locator<GetProfilesUsecase>().getProfiles(), hasLength(2));

      await reloaded.timeout(const Duration(seconds: 10));
      await home.deleteIntakeItem(
        IntakeEntity.fromIntakeDBO(db().intakeBox.values.single),
      );
      expect(foods(), isEmpty);
    });
    await expectInAnna();
  });

  test('a new profile that cannot be opened stays in the list for another '
      'try', () async {
    final cleo = await locator<CreateProfileUsecase>().createProfile(
      name: 'Cleo',
    );
    final file = boxFile(HiveDBProvider.fastingBoxName, cleo);
    // A folder in the place of the box file: it cannot be created.
    Directory(file.path).createSync();
    await expectLater(switchTo(cleo), throwsA(anything));
    await expectInAnna();

    Directory(file.path).deleteSync();
    await switchTo(cleo);
    expect(db().activeProfileId, cleo.id);
  });

  test('when the previous profile does not open either, nothing is written '
      'until a profile is open again', () async {
    final repairBen = damage(HiveDBProvider.trackedDayBoxName, ben);
    final repairAnna = damage(HiveDBProvider.favouriteMealBoxName, anna);
    final before = [filesOf(anna), filesOf(ben)];

    await expectLater(switchTo(ben), damaged);
    expect(nothingOpen, [isA<HiveStorageIntegrityException>()]);
    expect(db().activeProfileId, isEmpty);
    expect(locator<GetProfilesUsecase>().getActiveProfile(), isNull);
    // Its diary did open, but it is not half of a profile that may be used.
    await expectLater(logFood('nowhere'), throwsStateError);
    expect(() => db().configBox, throwsStateError);

    await expectLater(switchTo(ben), damaged);
    expect(nothingOpen, hasLength(2));
    // What Retry on the recovery screen runs.
    Future<void> retry() =>
        bootstrapActiveProfile(db(), locator<SecureAppStorageProvider>());
    await expectLater(retry(), damaged);
    await expectLater(logFood('nowhere'), throwsStateError);
    expect([filesOf(anna), filesOf(ben)], before);

    repairAnna();
    nothingOpen.clear();
    await retry();
    await expectInAnna();
    expect(foods(), ['of Anna']);
    repairBen();
    await switchTo(ben);
    expect(foods(), ['of Ben']);
  });

  test('an error after the boxes were opened goes back too', () async {
    final storage = _RefusingStorage(ben.id);
    final usecase = SwitchProfileUsecase(
      db(),
      storage,
      locator<ConfigDataSource>(),
    );

    await expectLater(
      usecase.switchProfile(ben),
      throwsA(isA<PlatformException>()),
    );
    await expectInAnna();
    // The failed write may have got through, so it is written over.
    expect(storage.stored, [anna.id]);
    expect(foods(), ['of Anna']);
  });
}
