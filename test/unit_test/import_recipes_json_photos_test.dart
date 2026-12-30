import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/recipe_photo_downloader.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/test_images.dart';

// #1140: the photos of a recipe import, from the picked file to the files on
// disk. The client and the address lookup are fakes; the storage is the real
// one in a temporary directory.

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

class _FakeRecipeRepository extends Fake implements RecipeRepository {
  final List<RecipeEntity> saved = [];
  String? failOn;

  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {
    if (recipe.name == failOn) throw StateError('box is full');
    saved.add(recipe);
  }
}

base class _StubPlatformFile extends PlatformFile {
  _StubPlatformFile(String path) : uri = Uri.file(path);

  @override
  final Uri uri;

  @override
  String get name => uri.pathSegments.last;

  // The import reads the file by its path and nothing else.
  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => null;

  @override
  Future<int> length() => throw UnimplementedError();

  @override
  Future<Uint8List> readAsBytes() => throw UnimplementedError();

  @override
  Stream<Uint8List> readAsByteStream() => throw UnimplementedError();
}

Map<String, Object?> _recipe(String name, [Object? imageUrl]) => {
  'name': name,
  'imageUrl': ?imageUrl,
  'ingredients': [
    {'name': 'Rice', 'amount': 100, 'unit': 'g', 'kcalPer100': 130},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory documents;
  late _FakeRecipeRepository repo;
  late List<Uri> requests;
  late List<List<String>> asked;
  final photo = pngBytes();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ont_1140_');
    documents = await Directory('${root.path}/documents').create();
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
    repo = _FakeRecipeRepository();
    requests = [];
    asked = [];
  });
  tearDown(() => root.delete(recursive: true));

  Future<ImportRecipesJsonResult?> run(
    Object? json, {
    bool? answer = true,
    bool ask = true,
    bool opened = false,
    FutureOr<http.Response> Function(Uri url)? serve,
    Duration timeout = const Duration(seconds: 5),
    Duration budget = const Duration(minutes: 2),
  }) async {
    final file = File('${root.path}/recipes.json')
      ..writeAsStringSync(jsonEncode(json));
    final usecase = ImportRecipesJsonUsecase(
      SaveRecipeUseCase(repo, ComputeRecipeNutritionUseCase()),
      pickFile: () async => _StubPlatformFile(file.path),
      photoBudget: budget,
      photoDownloader: RecipePhotoDownloader(
        newClient: () => MockClient((request) async {
          requests.add(request.url);
          return serve?.call(request.url) ?? http.Response.bytes(photo, 200);
        }),
        lookup: (host) async => [
          InternetAddress(host == 'router.example' ? '192.168.1.1' : '8.8.8.8'),
        ],
        timeout: timeout,
      ),
    );
    Future<bool?> askAboutPhotos(List<String> hosts) async {
      // Nothing has been contacted or saved while the user decides.
      expect(requests, isEmpty);
      expect(repo.saved, isEmpty);
      asked.add(hosts);
      return answer;
    }

    return opened
        ? usecase.importFromFile(
            file.path,
            askAboutPhotos: ask ? askAboutPhotos : null,
          )
        : usecase.importFromPickedFile(
            askAboutPhotos: ask ? askAboutPhotos : null,
          );
  }

  List<String> storedFiles() => [
    for (final entity in documents.listSync(recursive: true))
      if (entity is File) entity.path.substring(documents.path.length + 1),
  ];

  List<(String, RecipePhotoProblem)> missing(ImportRecipesJsonResult? r) => [
    for (final m in r!.missingPhotos) (m.recipeName, m.problem),
  ];

  test('stores the photo like one picked in the app', () async {
    final result = await run(_recipe('Biriyani', 'https://a.example/b.png'));

    expect(result!.imported, 1);
    expect(result.errorMessages, isEmpty);
    expect(result.missingPhotos, isEmpty);
    expect(asked, [
      ['a.example'],
    ]);
    expect(requests, [Uri.parse('https://a.example/b.png')]);
    final saved = repo.saved.single;
    expect(saved.imagePath, 'recipe_images/${saved.id}.webp');
    expect(storedFiles(), [saved.imagePath]);
    expect(
      File('${documents.path}/${saved.imagePath}').readAsBytesSync(),
      photo,
    );
  });

  test('a file without photos asks nothing and contacts nobody', () async {
    final result = await run([_recipe('Plain'), _recipe('Blank', '')]);

    expect(result!.imported, 2);
    expect(result.missingPhotos, isEmpty);
    expect(asked, isEmpty);
    expect(requests, isEmpty);
    expect(repo.saved.map((r) => r.imagePath), [null, null]);
    expect(storedFiles(), isEmpty);
  });

  test('names each server once', () async {
    await run([
      _recipe('1', 'https://a.example/1.png'),
      _recipe('2', 'https://b.example/2.png'),
      _recipe('3', 'https://a.example/3.png'),
      _recipe('4', 'http://plain.example/4.png'),
    ]);
    expect(asked, [
      ['a.example', 'b.example'],
    ]);
  });

  test('cancelling saves no recipe and leaves no file', () async {
    final result = await run(
      _recipe('Biriyani', 'https://a.example/b.png'),
      answer: null,
    );
    expect(result, isNull);
    expect(repo.saved, isEmpty);
    expect(requests, isEmpty);
    expect(storedFiles(), isEmpty);
  });

  test('a file opened from another app is asked about as well', () async {
    final json = _recipe('Biriyani', 'https://a.example/b.png');

    expect(await run(json, opened: true, answer: null), isNull);
    expect(requests, isEmpty);
    expect(repo.saved, isEmpty);

    await run(json, opened: true);
    expect(asked, [
      ['a.example'],
      ['a.example'],
    ]);
    expect(repo.saved.single.imagePath, isNotNull);
  });

  test('declining imports the recipes and contacts nobody', () async {
    final result = await run(
      _recipe('Biriyani', 'https://a.example/b.png'),
      answer: false,
    );
    expect(result!.imported, 1);
    // The user's own choice is not reported back as a problem.
    expect(result.missingPhotos, isEmpty);
    expect(repo.saved.single.imagePath, isNull);
    expect(requests, isEmpty);
  });

  test('without a way to ask, no photo is downloaded', () async {
    final result = await run(
      _recipe('Biriyani', 'https://a.example/b.png'),
      ask: false,
    );
    expect(result!.imported, 1);
    expect(requests, isEmpty);
  });

  test('unusable links are reported and never asked about', () async {
    final result = await run([
      _recipe('Plain http', 'http://a.example/b.png'),
      _recipe('Not a link', 'biriyani.png'),
      _recipe('Not text', 12),
    ]);
    expect(result!.imported, 3);
    expect(result.skippedRecipes, 0);
    expect(missing(result), [
      ('Plain http', RecipePhotoProblem.invalidUrl),
      ('Not a link', RecipePhotoProblem.invalidUrl),
      ('Not text', RecipePhotoProblem.invalidUrl),
    ]);
    expect(asked, isEmpty);
    expect(requests, isEmpty);
    expect(repo.saved.map((r) => r.imagePath), everyElement(isNull));
  });

  test('one failed photo costs neither its recipe nor the others', () async {
    final result = await run(
      [
        _recipe('Good', 'https://a.example/good.png'),
        _recipe('Page', 'https://a.example/page'),
        _recipe('Router', 'https://router.example/admin'),
        _recipe('Hop', 'https://a.example/hop'),
        _recipe('Gone', 'https://a.example/gone.png'),
        _recipe('Slow', 'https://a.example/slow.png'),
        _recipe('Also good', 'https://a.example/good2.png'),
      ],
      timeout: const Duration(milliseconds: 300),
      serve: (url) => switch (url.path) {
        '/page' => http.Response('<html></html>', 200),
        '/hop' => http.Response(
          '',
          302,
          headers: {'location': 'https://router.example/'},
        ),
        '/gone.png' => http.Response('', 404),
        '/slow.png' => Completer<http.Response>().future,
        _ => http.Response.bytes(photo, 200),
      },
    );

    expect(result!.imported, 7);
    expect(result.skippedRecipes, 0);
    expect(missing(result), [
      ('Page', RecipePhotoProblem.notAnImage),
      ('Router', RecipePhotoProblem.privateAddress),
      ('Hop', RecipePhotoProblem.privateAddress),
      ('Gone', RecipePhotoProblem.failed),
      ('Slow', RecipePhotoProblem.timedOut),
    ]);
    expect(requests.map((u) => u.host), everyElement('a.example'));
    final withPhoto = repo.saved.where((r) => r.imagePath != null).toList();
    expect(withPhoto.map((r) => r.name), ['Good', 'Also good']);
    expect(storedFiles(), unorderedEquals(withPhoto.map((r) => r.imagePath)));
  });

  test('a file of slow links stops at the budget for all photos', () async {
    final result = await run(
      [for (var i = 0; i < 20; i++) _recipe('$i', 'https://a.example/$i.png')],
      timeout: const Duration(milliseconds: 60),
      budget: const Duration(milliseconds: 100),
      serve: (_) => Completer<http.Response>().future,
    );
    expect(result!.imported, 20);
    expect(result.missingPhotos, hasLength(20));
    expect(requests.length, lessThan(5));
  });

  test('a photo that cannot be stored leaves the recipe without one', () async {
    // A file where the images directory should be.
    File('${documents.path}/recipe_images').writeAsStringSync('in the way');

    final result = await run(_recipe('Biriyani', 'https://a.example/b.png'));

    expect(result!.imported, 1);
    expect(missing(result), [('Biriyani', RecipePhotoProblem.failed)]);
    expect(repo.saved.single.imagePath, isNull);
  });

  test('a recipe that cannot be saved leaves no photo behind', () async {
    repo.failOn = 'Broken';
    await expectLater(
      run([
        _recipe('Fine', 'https://a.example/1.png'),
        _recipe('Broken', 'https://a.example/2.png'),
      ]),
      throwsA(
        isA<ExportImportFailure>().having(
          (failure) => failure.reason,
          'reason',
          ExportImportFailureReason.importIncomplete,
        ),
      ),
    );
    expect(storedFiles(), [repo.saved.single.imagePath]);
  });

  test('no temporary copy of a photo is left behind', () async {
    Set<String> temporary() => {
      for (final entity in Directory.systemTemp.listSync())
        if (entity.path.contains('recipe_photo_')) entity.path,
    };
    final before = temporary();
    await run(_recipe('Biriyani', 'https://a.example/b.png'));
    expect(temporary().difference(before), isEmpty);
  });
}
