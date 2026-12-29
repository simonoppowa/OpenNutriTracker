import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/user_image_edit.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

const _slug = 'profile_images/p1.webp';

/// What the editors do with it is covered in
/// editor_picture_until_saved_test.dart; these are the cases they can't reach.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documents;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('ont_image_edit_');
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
  });

  tearDown(() => documents.delete(recursive: true));

  File file(String path) => File('${documents.path}/$path');

  /// The path of a new file that holds [content].
  String write(String path, String content) =>
      (file(path)
            ..createSync(recursive: true)
            ..writeAsStringSync(content))
          .path;

  Set<String> pictures() => {
    for (final entry in Directory(
      '${documents.path}/profile_images',
    ).listSync())
      'profile_images/${entry.uri.pathSegments.last}',
  };

  UserImageEdit edit({String? stored = _slug}) =>
      UserImageEdit(kind: UserImageKind.profile, ownerId: 'p1', stored: stored);

  group('the photo credit of the old picture', () {
    setUp(() async {
      write(_slug, 'old');
      await UserImageStorage.writeCredit(_slug, name: 'Ann', profileUrl: 'u');
    });

    test('stays when the new picture is not saved', () async {
      final image = edit();
      await image.pick(write('new.jpg', 'new'));
      expect(await UserImageStorage.readCredit(image.shown!), isNull);
      await image.close();

      expect(await UserImageStorage.readCredit(_slug), isNotNull);
    });

    for (final replace in [true, false]) {
      test(
        'goes when the picture is ${replace ? 'replaced' : 'removed'}',
        () async {
          final image = edit();
          if (replace) {
            await image.pick(write('new.jpg', 'new'));
          } else {
            image.remove();
          }
          await image.save((_) async {});

          expect(await UserImageStorage.readCredit(_slug), isNull);
          expect(pictures(), replace ? {_slug} : isEmpty);
        },
      );
    }
  });

  test('closing while a picture is imported leaves nothing behind', () async {
    write(_slug, 'old');
    final image = edit();
    final picking = image.pick(write('new.jpg', 'new'));
    await image.close();
    await picking;

    expect(pictures(), {_slug});
  });

  test('a save waits for a picture that is still imported', () async {
    write(_slug, 'old');
    final image = edit();
    final picking = image.pick(write('new.jpg', 'new'));
    String? stored;
    await image.save((path) async => stored = path);
    await picking;
    await image.close();

    expect(stored, _slug);
    expect(pictures(), {_slug});
    expect(file(_slug).readAsStringSync(), isNot('old'));
  });

  test('a save goes on when the picture being imported fails', () async {
    write(_slug, 'old');
    final image = edit();
    final picking = expectLater(
      image.pick('${documents.path}/missing.jpg'),
      throwsA(anything),
    );
    String? stored;
    await image.save((path) async => stored = path);
    await picking;

    expect(stored, _slug);
    expect(file(_slug).readAsStringSync(), 'old');
  });

  test('a picture that cannot be read changes nothing', () async {
    write(_slug, 'old');
    final image = edit();
    await expectLater(
      image.pick('${documents.path}/gone.jpg'),
      throwsA(isA<FileSystemException>()),
    );

    expect(image.shown, _slug);
    await image.close();
    expect(pictures(), {_slug});
  });

  test('a file that cannot be replaced does not fail the save', () async {
    final image = edit(stored: null);
    await image.pick(write('new.jpg', 'new'));
    // A folder in the way makes the move fail.
    write('$_slug/in-the-way', '');
    final saved = <String?>[];
    await image.save((path) async => saved.add(path));

    expect(saved, [_slug]);
  });

  test('an old file that is already gone does not fail the save', () async {
    final image = edit()..remove();
    await image.save((_) async {});

    expect(image.shown, isNull);
  });

  test('a picture under another name is kept: diary entries use it', () async {
    write('profile_images/before.webp', 'old');
    final image = edit(stored: 'profile_images/before.webp');
    await image.pick(write('new.jpg', 'new'));
    await image.save((_) async {});

    expect(pictures(), {'profile_images/before.webp', _slug});
  });

  test('an editor that stays open can go on after a save', () async {
    final image = edit(stored: null);
    await image.pick(write('one.jpg', 'one'));
    await image.save((_) async {});
    expect(image.shown, _slug);

    await image.pick(write('two.jpg', 'two'));
    expect(file(_slug).readAsStringSync(), 'one');
    await image.close();
    expect(pictures(), {_slug});
    expect(file(_slug).readAsStringSync(), 'one');
  });
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}
