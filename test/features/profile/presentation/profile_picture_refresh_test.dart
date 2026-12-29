import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/profile/presentation/screens/profile_editor_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/profile_avatar.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/profile_switcher_header.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../../../helpers/test_l10n.dart';

const _red = Color(0xFFFF0000);
const _green = Color(0xFF00FF00);
const _blue = Color(0xFF0000FF);

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

/// The stored profiles, with 'a' active.
class _Profiles implements GetProfilesUsecase, UpdateProfileUsecase {
  _Profiles(List<ProfileEntity> profiles)
    : _byId = {for (final p in profiles) p.id: p};

  final Map<String, ProfileEntity> _byId;

  @override
  String get activeProfileId => 'a';

  @override
  ProfileEntity? getActiveProfile() => _byId['a'];

  @override
  List<ProfileEntity> getProfiles() => _byId.values.toList();

  @override
  Future<void> updateProfile(ProfileEntity profile) async =>
      _byId[profile.id] = profile;
}

ProfileEntity _profile(String id, String name, {bool picture = true}) =>
    ProfileEntity(
      id: id,
      name: name,
      createdAt: DateTime(2026),
      boxSuffix: '',
      imagePath: picture ? 'profile_images/$id.webp' : null,
    );

Future<List<int>> _png(Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint()..color = color);
  final image = await recorder.endRecording().toImage(20, 20);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  late Directory documents;
  final screen = GlobalKey();

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('ont_profile_picture_');
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
    imageCache.clear();
    imageCache.clearLiveImages();
  });

  tearDown(() async {
    await GetIt.instance.reset();
    if (await documents.exists()) await documents.delete(recursive: true);
  });

  File photo(String id) => File('${documents.path}/profile_images/$id.webp');

  Future<void> writePhoto(String id, Color color) async => (photo(
    id,
  )..createSync(recursive: true)).writeAsBytesSync(await _png(color));

  /// The You tab's header, with Manage profiles one tap away.
  Future<void> pumpApp(WidgetTester tester, List<ProfileEntity> stored) async {
    final profiles = _Profiles(stored);
    GetIt.instance
      ..registerSingleton<GetProfilesUsecase>(profiles)
      ..registerSingleton<UpdateProfileUsecase>(profiles);
    await tester.pumpWidget(
      RepaintBoundary(
        key: screen,
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ProfileSwitcherHeader(),
            ),
          ),
          routes: {
            NavigationOptions.manageProfilesRoute: (_) =>
                const ManageProfilesScreen(),
          },
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder avatarOf(String id) => find.byWidgetPredicate(
    (widget) => widget is ProfileAvatar && widget.profile.id == id,
  );

  /// What is painted in the upper part of the avatar, clear of the letter.
  Future<Color> colorAt(WidgetTester tester, Finder avatar) async {
    final size = tester.getSize(avatar);
    final at =
        tester.getTopLeft(avatar) + Offset(size.width / 2, size.height / 8);
    final boundary =
        screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = (await image.toByteData())!;
    final offset = (at.dy.round() * image.width + at.dx.round()) * 4;
    image.dispose();
    return Color.fromARGB(
      bytes.getUint8(offset + 3),
      bytes.getUint8(offset),
      bytes.getUint8(offset + 1),
      bytes.getUint8(offset + 2),
    );
  }

  Future<void> expectPicture(
    WidgetTester tester,
    Finder avatar,
    Color color, {
    String? reason,
  }) async {
    final waited = Stopwatch()..start();
    while (await colorAt(tester, avatar) != color &&
        waited.elapsed < const Duration(seconds: 5)) {
      await settle(tester);
    }
    expect(await colorAt(tester, avatar), color, reason: reason);
  }

  Future<void> expectLetter(
    WidgetTester tester,
    Finder avatar,
    String letter,
  ) async {
    await settle(tester);
    expect(await colorAt(tester, avatar), isNot(anyOf(_red, _green, _blue)));
    expect(
      find.descendant(of: avatar, matching: find.text(letter)),
      findsOneWidget,
    );
  }

  Future<void> openSwitcher(WidgetTester tester) async {
    await tester.tap(find.byType(ProfileSwitcherHeader));
    await settle(tester);
  }

  Future<void> openManage(WidgetTester tester) async {
    await openSwitcher(tester);
    await tester.tap(find.text(l10nEn.manageProfilesLabel));
    await settle(tester);
  }

  Future<UserImagePickerTile> openEditor(
    WidgetTester tester, {
    int row = 0,
  }) async {
    await tester.tap(find.byIcon(Icons.edit_outlined).at(row));
    await settle(tester);
    return tester.widget(find.byType(UserImagePickerTile));
  }

  Future<void> pick(
    WidgetTester tester,
    UserImagePickerTile tile,
    Color color,
  ) async {
    final picked = File('${documents.path}/picked.png');
    picked.writeAsBytesSync(await _png(color));
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (_) async => picked.path);
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    tile.onPickFromGallery();
    await expectPicture(
      tester,
      find.byType(ClipOval),
      color,
      reason: 'the editor',
    );
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.buttonSaveLabel));
    // Save files the picture first, which takes longer on a busy machine.
    final editor = find.byType(ProfileEditorScreen);
    for (var i = 0; i < 50 && editor.evaluate().isNotEmpty; i++) {
      await settle(tester);
    }
    expect(editor, findsNothing);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.pageBack();
    await settle(tester);
  }

  testWidgets('a replaced picture shows everywhere, for its profile only', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await writePhoto('a', _red);
      await writePhoto('b', _blue);
      await pumpApp(tester, [_profile('a', 'Ann'), _profile('b', 'Bob')]);
      await expectPicture(tester, avatarOf('a'), _red);

      await openManage(tester);
      await expectPicture(tester, avatarOf('a'), _red);
      await expectPicture(tester, avatarOf('b'), _blue);

      await pick(tester, await openEditor(tester), _green);
      await save(tester);
      await expectPicture(
        tester,
        avatarOf('a'),
        _green,
        reason: 'Manage profiles',
      );
      await expectPicture(tester, avatarOf('b'), _blue);

      await back(tester);
      await expectPicture(tester, avatarOf('a'), _green, reason: 'You tab');

      await openSwitcher(tester);
      await expectPicture(
        tester,
        avatarOf('a').last,
        _green,
        reason: 'switcher',
      );
      await expectPicture(tester, avatarOf('b'), _blue);
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('a removed picture gives way to the letter until a new one', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await writePhoto('a', _red);
      await pumpApp(tester, [_profile('a', 'Ann')]);
      await openManage(tester);
      await expectPicture(tester, avatarOf('a'), _red);

      (await openEditor(tester)).onRemove();
      await settle(tester);
      await save(tester);
      await expectLetter(tester, avatarOf('a'), 'A');
      await back(tester);
      await expectLetter(tester, avatarOf('a'), 'A');

      await openManage(tester);
      await pick(tester, await openEditor(tester), _green);
      await save(tester);
      await expectPicture(tester, avatarOf('a'), _green);
      await back(tester);
      await expectPicture(tester, avatarOf('a'), _green, reason: 'You tab');
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('a first picture and a new name show on the You tab too', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await pumpApp(tester, [_profile('a', 'Ann', picture: false)]);
      await expectLetter(tester, avatarOf('a'), 'A');
      await openManage(tester);
      await pick(tester, await openEditor(tester), _green);
      await tester.enterText(find.byType(TextField), 'Zoe');
      await save(tester);
      await expectPicture(tester, avatarOf('a'), _green);
      await back(tester);
      await expectPicture(tester, avatarOf('a'), _green, reason: 'You tab');
      expect(find.text('Zoe'), findsOneWidget);
    });
  });

  testWidgets('leaving the editor without a change keeps the picture', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await writePhoto('a', _red);
      await pumpApp(tester, [_profile('a', 'Ann')]);
      await openManage(tester);
      await openEditor(tester);
      await back(tester);
      await expectPicture(tester, avatarOf('a'), _red);
      await back(tester);
      await expectPicture(tester, avatarOf('a'), _red);
    });
  });

  testWidgets('a missing or damaged picture shows the letter', (tester) async {
    await tester.runAsync(() async {
      photo('b')
        ..createSync(recursive: true)
        ..writeAsStringSync('not a picture');
      await pumpApp(tester, [_profile('a', 'Ann'), _profile('b', 'Bob')]);
      await expectLetter(tester, avatarOf('a'), 'A');
      await openManage(tester);
      await expectLetter(tester, avatarOf('a'), 'A');
      await expectLetter(tester, avatarOf('b'), 'B');
    });
    expect(tester.takeException(), isNull);
  });
}
