import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_other_finished_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _Provider extends FakeHiveDBProvider {
  _Provider(Box<ProfileDBO> profiles) : super(profileBox: profiles);

  /// The profile whose boxes cannot be opened.
  String? damagedSuffix;

  @override
  Future<Box<E>> openScopedBox<E>(String baseName, String boxSuffix) {
    if (boxSuffix == damagedSuffix) throw HiveError('Wrong checksum');
    return Hive.openBox<E>(HiveDBProvider.boxNameFor(baseName, boxSuffix));
  }
}

void main() {
  late Directory dir;
  late Box<ProfileDBO> profiles;
  late _Provider provider;
  late GetOtherFinishedProfileUsecase usecase;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_other_finished_');
    Hive.init(dir.path);
    registerHiveAdaptersOnce();
    profiles = await Hive.openBox<ProfileDBO>('ProfileBox');
    provider = _Provider(profiles);
    usecase = GetOtherFinishedProfileUsecase(
      ProfileRepository(ProfileDataSource(provider)),
      provider,
    );
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  /// Boxes list their entries by key, so the ids give the order.
  Future<void> add(String id, {required bool finished}) async {
    await profiles.put(
      id,
      ProfileDBO(
        id: id,
        name: id,
        createdAt: DateTime(2026),
        boxSuffix: 'box$id',
      ),
    );
    if (!finished) return;
    final box = await Hive.openBox<UserDBO>('UserBox_box$id');
    await box.put(
      'UserKey',
      UserDBO.fromUserEntity(
        UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      ),
    );
    await box.close();
  }

  Future<String?> found() async =>
      (await usecase.getOtherFinishedProfile())?.id;

  test('is the first finished one that is not active', () async {
    await add('a', finished: false);
    await add('b', finished: true);
    await add('c', finished: true);
    await add('d', finished: true);
    provider.activeProfileId = 'b';

    expect(await found(), 'c');
    expect(Hive.isBoxOpen('UserBox_boxc'), isFalse);
  });

  test('is null when only the active profile is finished', () async {
    await add('a', finished: true);
    await add('b', finished: false);
    provider.activeProfileId = 'a';

    expect(await found(), isNull);
  });

  test('passes over one that cannot be read', () async {
    await add('a', finished: true);
    await add('b', finished: true);
    await add('c', finished: false);
    provider
      ..activeProfileId = 'c'
      ..damagedSuffix = 'boxa';

    expect(await found(), 'b');
  });

  test('an added profile stays new on disk until it is saved again', () async {
    final repository = ProfileRepository(ProfileDataSource(provider));
    final added = await CreateProfileUsecase(
      repository,
    ).createProfile(name: 'Added');

    // Opened again, so that it is read back from the file.
    await profiles.close();
    profiles = await Hive.openBox<ProfileDBO>('ProfileBox');

    expect(
      ProfileEntity.fromProfileDBO(profiles.get(added.id)!).neverUsed,
      isTrue,
    );
  });

  test('a profile stored before the update does not count as new', () async {
    // The adapter of 2.7.0: five fields, no `neverUsed`.
    final registry = Hive as TypeRegistry;
    registry.registerAdapter(_OldProfileAdapter(), override: true);
    addTearDown(
      () => registry.registerAdapter(ProfileDBOAdapter(), override: true),
    );
    await add('old', finished: false);
    await profiles.close();
    registry.registerAdapter(ProfileDBOAdapter(), override: true);
    profiles = await Hive.openBox<ProfileDBO>('ProfileBox');

    final old = ProfileEntity.fromProfileDBO(profiles.get('old')!);
    expect(old.name, 'old');
    expect(old.neverUsed, isFalse);
  });
}

class _OldProfileAdapter extends ProfileDBOAdapter {
  @override
  void write(BinaryWriter writer, ProfileDBO obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.imagePath)
      ..writeByte(3)
      ..write(obj.createdAt)
      ..writeByte(4)
      ..write(obj.boxSuffix);
  }
}
