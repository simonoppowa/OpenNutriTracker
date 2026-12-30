import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/read_activity_text_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';

/// The reads as the app wires them, against settings that change while a
/// rate-limited request waits to be repeated.
///
/// The repeat carries the address, the key and the photo of the first
/// request. Once any of those settings is another one, it would go to a
/// server the user has moved off, or with a key they have replaced.
void main() {
  const own = AiProvider.ownServer;

  /// Names a cause, so that a test can tell this answer was the one used.
  final outOfCredit = jsonEncode({
    'error': {'code': 'insufficient_quota'},
  });
  final toast = jsonEncode({
    'choices': [
      {
        'finish_reason': 'tool_calls',
        'message': {
          'tool_calls': [
            {
              'function': {
                'name': 'log_meal_items',
                'arguments': '{"items":[{"query":"toast"}]}',
              },
            },
          ],
        },
      },
    ],
  });

  late AiCredentialStorage storage;
  late List<http.Request> sent;

  /// What the user does while the first request is out.
  late Future<void> Function() meanwhile;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'AiTermsAcceptedTag': 'true'});
    storage = AiCredentialStorage(const FlutterSecureStorage());
    sent = [];
    meanwhile = () async {};
    locator.registerSingleton<AiCredentialStorage>(storage);
    locator.registerSingleton<http.Client>(
      MockClient((request) async {
        sent.add(request);
        if (sent.length > 1) {
          return http.Response(
            request.body.contains('log_activities')
                ? toast
                      .replaceAll('log_meal_items', 'log_activities')
                      .replaceAll('query', 'text')
                : toast,
            200,
          );
        }
        await meanwhile();
        return http.Response(outOfCredit, 429, headers: {'retry-after': '0'});
      }),
    );
    registerMealReaders();
  });

  tearDown(() => locator.reset());

  Future<void> useOwnServer(String address) =>
      storage.writeOwnServerConfiguration(
        endpoint: address,
        model: 'gemma3:4b',
        provider: own,
      );

  Future<void> startOnOwnServer() async {
    await storage.setActiveProvider(own);
    await useOwnServer('http://192.168.1.5:11434');
    await storage.writeApiKey('first-key', provider: own);
  }

  Future<void> startOnOpenAi() async {
    await storage.setActiveProvider(AiProvider.openai);
    await storage.writeApiKey('first-key', provider: AiProvider.openai);
  }

  Future<MealPhotoReadResult> readPhoto() =>
      locator<ReadMealPhotoUseCase>().read(
        MealPhoto(
          bytes: Uint8List.fromList([1, 2, 3]),
          mediaType: 'image/jpeg',
        ),
      );

  /// Each read, and whether the model's rows came back.
  final reads = <String, Future<bool> Function()>{
    'photo': () async => await readPhoto() is MealPhotoRead,
    'typed': () async =>
        (await locator<ReadMealTextUseCase>().read('toast')).usedModel,
    'described activities': () async {
      final useCase = locator<ReadActivityTextUseCase>();
      await useCase.agree((await useCase.destination())!);
      return (await useCase.read('toast', const [])).failure == null;
    },
  };

  for (final MapEntry(key: name, value: read) in reads.entries) {
    group('a $name read that met a rate limit', () {
      test('is sent again when nothing changed', () async {
        await startOnOwnServer();

        expect(await read(), isTrue);

        expect(sent, hasLength(2));
        expect(sent[1].url, sent[0].url);
        expect(sent[1].body, sent[0].body);
        expect(
          sent[1].headers['authorization'],
          sent[0].headers['authorization'],
        );
      });

      test('is not sent again to an address that was replaced', () async {
        await startOnOwnServer();
        meanwhile = () => useOwnServer('http://192.168.1.9:11434');

        expect(await read(), isFalse);

        expect(sent.map((request) => request.url.host), ['192.168.1.5']);
      });

      test('is not sent again with a key that was replaced', () async {
        await startOnOpenAi();
        meanwhile = () =>
            storage.writeApiKey('second-key', provider: AiProvider.openai);

        expect(await read(), isFalse);

        expect(sent, hasLength(1));
      });

      test('is not sent again to a provider that was switched away from, '
          'though its key is still saved', () async {
        await startOnOpenAi();
        await storage.writeApiKey('other', provider: AiProvider.anthropic);
        meanwhile = () => storage.setActiveProvider(AiProvider.anthropic);

        expect(await read(), isFalse);

        expect(sent, hasLength(1));
      });

      test('is not sent again once the AI features are paused', () async {
        await startOnOpenAi();
        meanwhile = () => storage.setEnabled(false);

        expect(await read(), isFalse);

        expect(sent, hasLength(1));
      });
    });
  }

  test('the first answer is the one reported when the key changed', () async {
    await startOnOpenAi();
    meanwhile = () =>
        storage.writeApiKey('second-key', provider: AiProvider.openai);

    expect(
      await readPhoto(),
      isA<MealPhotoFailed>().having(
        (failed) => failed.failure,
        'failure',
        MealPhotoFailure.billing,
      ),
    );
  });
}
