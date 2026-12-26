import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _NoUserRepository extends Fake implements UserRepository {}

class _NoActivityRepository extends Fake implements UserActivityRepository {}

/// Writes the record of an install that has no field 61 yet: fewer fields in
/// the file, not a null in the new one.
class _AdapterBeforeShowBmiCard extends TypeAdapter<ConfigDBO> {
  @override
  final int typeId = ConfigDBOAdapter().typeId;

  @override
  ConfigDBO read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, ConfigDBO obj) => writer
    ..writeByte(5)
    ..writeByte(0)
    ..write(obj.hasAcceptedDisclaimer)
    ..writeByte(1)
    ..write(obj.hasAcceptedPolicy)
    ..writeByte(2)
    ..write(obj.hasAcceptedSendAnonymousData)
    ..writeByte(3)
    ..write(obj.selectedAppTheme)
    ..writeByte(15)
    ..write(obj.showMicronutrients);
}

/// The "Show BMI" switch (#1753) as it is stored: field 61 of [ConfigDBO].
void main() {
  late Box<ConfigDBO> appBox;
  late Box<ConfigDBO> firstProfileBox;
  late Box<ConfigDBO> secondProfileBox;

  setUp(() async {
    Hive.init('.');
    registerHiveAdaptersOnce();
    final tag = DateTime.now().microsecondsSinceEpoch;
    appBox = await Hive.openBox<ConfigDBO>('bmi_card_app_$tag');
    firstProfileBox = await Hive.openBox<ConfigDBO>('bmi_card_p1_$tag');
    secondProfileBox = await Hive.openBox<ConfigDBO>('bmi_card_p2_$tag');
  });

  tearDown(() async {
    await appBox.deleteFromDisk();
    await firstProfileBox.deleteFromDisk();
    await secondProfileBox.deleteFromDisk();
  });

  ConfigDataSource sourceFor(Box<ConfigDBO> profileBox) => ConfigDataSource(
    FakeHiveDBProvider(appConfigBox: appBox, configBox: profileBox),
  );

  Future<bool> shownFor(Box<ConfigDBO> profileBox) async =>
      ConfigEntity.fromConfigDBO(
        await sourceFor(profileBox).getConfig(),
      ).showBmiCard;

  test('a config stored before the field existed shows the card', () async {
    addTearDown(() => Hive.registerAdapter(ConfigDBOAdapter(), override: true));
    Hive.registerAdapter(_AdapterBeforeShowBmiCard(), override: true);
    await appBox.put('ConfigKey', ConfigDBO.empty()..showMicronutrients = true);
    await appBox.close();
    Hive.registerAdapter(ConfigDBOAdapter(), override: true);
    appBox = await Hive.openBox<ConfigDBO>(appBox.name);

    final stored = appBox.get('ConfigKey')!;
    expect(stored.showMicronutrients, isTrue, reason: 'read from the old file');
    expect(stored.showBmiCard, isNull);
    expect(await shownFor(firstProfileBox), isTrue);
  });

  test('an install with no stored config shows the card', () async {
    expect(await shownFor(firstProfileBox), isTrue);
  });

  test(
    'hiding it is read back from disk, and so is showing it again',
    () async {
      await sourceFor(firstProfileBox).setConfigShowBmiCard(false);
      await appBox.close();
      appBox = await Hive.openBox<ConfigDBO>(appBox.name);
      expect(await shownFor(firstProfileBox), isFalse);

      await sourceFor(firstProfileBox).setConfigShowBmiCard(true);
      expect(await shownFor(firstProfileBox), isTrue);
    },
  );

  test('hiding it covers every profile, also one with no config yet', () async {
    await secondProfileBox.put(
      'ConfigKey',
      ConfigDBO.empty()..showBmiCard = true,
    );

    await sourceFor(firstProfileBox).setConfigShowBmiCard(false);
    expect(await shownFor(secondProfileBox), isFalse);

    // What resetting a profile leaves behind: its own box, empty.
    await secondProfileBox.clear();
    expect(await shownFor(secondProfileBox), isFalse);
  });

  test('hiding it leaves the calorie goal and the other goals alone', () async {
    final source = sourceFor(firstProfileBox);
    await source.setConfigKcalAdjustment(120);
    final usecase = GetKcalGoalUsecase(
      _NoUserRepository(),
      ConfigRepository(source),
      _NoActivityRepository(),
    );
    Future<double> goal() => usecase.getKcalGoal(
      userEntity: UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      totalKcalActivitiesParam: 0,
    );
    final before = await goal();
    final jsonBefore = (await source.getConfig()).toJson();

    await source.setConfigShowBmiCard(false);

    expect(await goal(), before);
    expect((await source.getConfig()).toJson(), {
      ...jsonBefore,
      'showBmiCard': false,
    });
  });
}
