import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/data/meal_items_api_factory.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';

/// Records the URL a request went to and answers with one empty tool call,
/// enough for the chat-completions client to parse.
class _UrlCapturingClient extends http.BaseClient {
  Uri? url;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    url = request.url;
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'tool_calls',
                'message': {
                  'tool_calls': [
                    {
                      'function': {
                        'name': 'log_meal_items',
                        'arguments': '{"items":[]}',
                      },
                    },
                  ],
                },
              },
            ],
          }),
        ),
      ),
      200,
      request: request,
    );
  }
}

/// In-memory stand-in for the platform keystore.
///
/// [reads] counts round trips, because on a real device each one is a
/// platform channel call and the cost is invisible from the call site — the
/// defect #730 recorded.
class _MemoryStorage implements FlutterSecureStorage {
  final store = <String, String>{};
  final reads = <String>[];
  final readGates = <String, Completer<void>>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    reads.add(key);
    final gate = readGates[key];
    if (gate != null) await gate.future;
    return store[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _MemoryStorage backing;
  late AiCredentialStorage storage;

  setUp(() async {
    backing = _MemoryStorage();
    storage = AiCredentialStorage(backing);
    // A credential is only usable once the user has agreed to what leaving
    // the device means (#836). Tests below are about something else, so the
    // agreement is arranged as already given; the two that are about it say
    // so themselves.
    await storage.setTermsAccepted(true);
  });

  test('starts with nothing stored and the feature off', () async {
    expect(await storage.readApiKey(), isNull);
    expect(await storage.hasApiKey(), isFalse);
    expect(await storage.isEnabled(), isFalse);
  });

  test('saving a key turns the feature on', () async {
    // Requiring a second switch after saving a key is a step that exists
    // only to be forgotten.
    await storage.writeApiKey('sk-test');

    expect(await storage.readApiKey(), 'sk-test');
    expect(await storage.isEnabled(), isTrue);
  });

  test('trims surrounding whitespace from a pasted key', () async {
    await storage.writeApiKey('  sk-test\n');

    expect(await storage.readApiKey(), 'sk-test');
  });

  test('drops invisible characters a pasted key carried (#1253)', () async {
    // Fake key. U+2060 is what the #1253 report has around "AQ...", and a
    // header holding it makes the request fail before it is sent.
    await storage.writeApiKey('\u2060AQ.FAKE-fake_key\u2060\n');

    expect(await storage.readApiKey(), 'AQ.FAKE-fake_key');
  });

  test('a key saved with invisible characters by an older build is read '
      'without them (#1253)', () async {
    await storage.writeApiKey('AQ.FAKE-fake_key');
    // What an older build, which only trimmed, left in the keystore.
    final slot = backing.store.entries
        .singleWhere((e) => e.value == 'AQ.FAKE-fake_key')
        .key;
    backing.store[slot] = '\u2060AQ.FAKE-fake_key\u2060';

    expect(await storage.readApiKey(), 'AQ.FAKE-fake_key');
  });

  test('a key of nothing but invisible characters clears', () async {
    await storage.writeApiKey('sk-test');
    await storage.writeApiKey('\u2060\u200B');

    expect(await storage.hasApiKey(), isFalse);
  });

  test('a blank key clears rather than storing an empty credential', () async {
    // An empty string would be stored happily and then fail later as a
    // puzzling 401.
    await storage.writeApiKey('sk-test');
    await storage.writeApiKey('   ');

    expect(await storage.hasApiKey(), isFalse);
    expect(await storage.isEnabled(), isFalse);
  });

  test('disabling keeps the key so re-enabling is one tap', () async {
    await storage.writeApiKey('sk-test');
    await storage.setEnabled(false);

    expect(await storage.isEnabled(), isFalse);
    expect(await storage.readApiKey(), 'sk-test');

    await storage.setEnabled(true);
    expect(await storage.isEnabled(), isTrue);
  });

  test('clearing forgets the key and the intent together', () async {
    await storage.writeApiKey('sk-test');
    await storage.clear();

    expect(await storage.hasApiKey(), isFalse);
    expect(await storage.isEnabled(), isFalse);
    expect(backing.store, isEmpty);
  });

  test('cannot be enabled with no key stored', () async {
    // Otherwise the app could believe the feature is on while the credential
    // it needs is gone.
    await storage.setEnabled(true);

    expect(await storage.isEnabled(), isFalse);
  });

  test('a cleared key leaves the feature off even if it was on', () async {
    await storage.writeApiKey('sk-test');
    await storage.clear();
    // Directly re-asserting the old intent must not resurrect the feature.
    await storage.setEnabled(true);

    expect(await storage.isEnabled(), isFalse);
  });

  test('the mask never reveals the key or its length', () async {
    await storage.writeApiKey('sk-a-very-long-key-value');

    expect(AiCredentialStorage.maskedPlaceholder, isNot(contains('sk-')));
    expect(
      AiCredentialStorage.maskedPlaceholder.length,
      isNot('sk-a-very-long-key-value'.length),
    );
  });

  group('two providers', () {
    test('defaults to Anthropic with nothing stored', () async {
      expect(await storage.activeProvider(), AiProvider.anthropic);
    });

    test('holds a key per provider rather than one reassigned', () async {
      // Switching provider is the same act setEnabled(false) exists to make
      // cheap. Comparing two providers means switching repeatedly, and
      // re-finding an API key each time taxes exactly that.
      await storage.writeApiKey('sk-ant', provider: AiProvider.anthropic);
      await storage.writeApiKey('sk-or', provider: AiProvider.openrouter);

      expect(
        await storage.readApiKey(provider: AiProvider.anthropic),
        'sk-ant',
      );
      expect(
        await storage.readApiKey(provider: AiProvider.openrouter),
        'sk-or',
      );
    });

    test('reads and writes the active provider by default', () async {
      await storage.setActiveProvider(AiProvider.openrouter);
      await storage.writeApiKey('sk-or');

      expect(await storage.readApiKey(), 'sk-or');
      expect(
        await storage.readApiKey(provider: AiProvider.anthropic),
        isNull,
        reason: 'the other slot must not be written by an unqualified save',
      );
    });

    test('switching back finds the key still there', () async {
      await storage.writeApiKey('sk-ant');
      await storage.setActiveProvider(AiProvider.openrouter);
      await storage.writeApiKey('sk-or');
      await storage.setActiveProvider(AiProvider.anthropic);

      expect(await storage.readApiKey(), 'sk-ant');
      expect(await storage.isEnabled(), isTrue);
    });

    test('selecting a provider with no key goes quietly unavailable', () async {
      // A setting, not a fault: the same state MealPhotoUnavailable already
      // describes, arriving by a new route.
      await storage.writeApiKey('sk-ant');
      await storage.setActiveProvider(AiProvider.openrouter);

      expect(await storage.isEnabled(), isFalse);
      expect(await storage.hasApiKey(), isFalse);
      expect(
        await storage.readApiKey(provider: AiProvider.anthropic),
        'sk-ant',
        reason: 'and the key it is not using is untouched',
      );
    });

    test('cannot be enabled for a provider with no key', () async {
      await storage.writeApiKey('sk-ant');
      await storage.setActiveProvider(AiProvider.openrouter);
      await storage.setEnabled(true);

      expect(await storage.isEnabled(), isFalse);
    });

    test('clearing one provider leaves the other alone', () async {
      await storage.writeApiKey('sk-ant', provider: AiProvider.anthropic);
      await storage.writeApiKey('sk-or', provider: AiProvider.openrouter);

      await storage.clear(provider: AiProvider.openrouter);

      expect(await storage.readApiKey(provider: AiProvider.openrouter), isNull);
      expect(
        await storage.readApiKey(provider: AiProvider.anthropic),
        'sk-ant',
      );
      // Dropping one provider is not the same as being done with the
      // feature, and a credential is still there to back the intent.
      expect(await storage.isEnabled(), isTrue);
    });

    test('clearing one provider does not silently un-pause', () async {
      // An absent flag reads as on, so deleting it is not a neutral act.
      // If clear() forgot the intent whenever any key went away, a paused
      // user who dropped one provider would find the feature running again
      // without having asked for it.
      await storage.writeApiKey('sk-ant', provider: AiProvider.anthropic);
      await storage.writeApiKey('sk-or', provider: AiProvider.openrouter);
      await storage.setEnabled(false);

      await storage.clear(provider: AiProvider.openrouter);

      expect(await storage.isEnabled(), isFalse);
    });

    test('clearing the last key also forgets the intent', () async {
      await storage.writeApiKey('sk-ant', provider: AiProvider.anthropic);
      await storage.writeApiKey('sk-or', provider: AiProvider.openrouter);

      await storage.clear(provider: AiProvider.openrouter);
      await storage.clear(provider: AiProvider.anthropic);

      expect(await storage.isEnabled(), isFalse);
      expect(backing.store, isEmpty);
    });
  });

  group('a key stored before providers existed', () {
    // The single tag every install used before this. Spelled out rather than
    // referenced so the test still fails if the constant is renamed — the
    // point is the bytes on the device, not the identifier in the source.
    const legacyTag = 'AiApiKeyTag';

    test('keeps working untouched, with no migration written', () async {
      backing.store[legacyTag] = 'sk-old';
      backing.store['AiAssistEnabledTag'] = 'true';

      // Snapshotted rather than listed: what this asserts is that reading
      // writes nothing *back*, which is what it always meant. Listing the
      // exact tags held only while the arrangement was two of them.
      final before = Map.of(backing.store);

      expect(await storage.readApiKey(), 'sk-old');
      expect(await storage.isEnabled(), isTrue);
      expect(
        backing.store,
        before,
        reason: 'reading must not write anything back',
      );
    });

    test('is Anthropic\'s, and not visible to the other provider', () async {
      backing.store[legacyTag] = 'sk-old';

      expect(
        await storage.readApiKey(provider: AiProvider.anthropic),
        'sk-old',
      );
      expect(await storage.readApiKey(provider: AiProvider.openrouter), isNull);
    });

    test('is retired the next time an Anthropic key is saved', () async {
      backing.store[legacyTag] = 'sk-old';

      await storage.writeApiKey('sk-new');

      expect(await storage.readApiKey(), 'sk-new');
      expect(backing.store.containsKey(legacyTag), isFalse);
    });

    test('survives saving a key for the other provider', () async {
      // Retiring the legacy tag on any write would destroy an Anthropic
      // credential the user never touched.
      backing.store[legacyTag] = 'sk-old';

      await storage.writeApiKey('sk-or', provider: AiProvider.openrouter);

      expect(
        await storage.readApiKey(provider: AiProvider.anthropic),
        'sk-old',
      );
    });

    test('is deleted by clear, so it cannot resurrect the key', () async {
      // The trap the fallback creates. Suppose the legacy delete failed once
      // on a keystore hiccup — the exact fault resetOnError: false exists
      // for — leaving a stale value behind a newer slot. If clear() does not
      // remove it too, the user presses "remove key" and still has a working
      // key afterwards, which is the worst thing this class can do.
      backing.store[legacyTag] = 'sk-stale';
      backing.store['AiApiKeyTag.anthropic'] = 'sk-current';

      await storage.clear();

      expect(await storage.readApiKey(), isNull);
      expect(await storage.hasApiKey(), isFalse);
      expect(await storage.isEnabled(), isFalse);
    });

    test('clearing the other provider does not delete it', () async {
      backing.store[legacyTag] = 'sk-old';

      await storage.clear(provider: AiProvider.openrouter);

      expect(await storage.readApiKey(), 'sk-old');
    });
  });

  group('clearAll', () {
    /// Every tag this class can ever write, for every provider, seeded
    /// directly rather than through the write path — a store that was only
    /// half-configured would let a forgotten delete pass as a green test.
    void seedEverything() {
      backing.store['AiApiKeyTag'] = 'sk-legacy';
      backing.store['AiProviderTag'] = 'openrouter';
      backing.store['AiAssistEnabledTag'] = 'true';
      for (final provider in AiProvider.values) {
        backing.store['AiApiKeyTag.${provider.name}'] = 'sk-${provider.name}';
        backing.store['AiEndpointTag.${provider.name}'] = 'http://host/v1';
        backing.store['AiModelTag.${provider.name}'] = 'some-model';
        backing.store['AiProbeTag.${provider.name}'] = 'pp';
      }
    }

    test('leaves nothing at all behind', () async {
      // The whole point of the method, and the reason it asserts on the
      // backing store rather than on the getters: a getter that reads null
      // says nothing about a tag still sitting in the keystore. #892 was
      // exactly that — a paid credential surviving a wipe with no sign of it.
      seedEverything();

      await storage.clearAll();

      expect(backing.store, isEmpty);
    });

    test('reaches providers other than the active one', () async {
      // What separates this from clear(), which resolves one target and
      // touches only its slots. A user who tried two providers has two keys.
      backing.store['AiProviderTag'] = 'anthropic';
      backing.store['AiApiKeyTag.anthropic'] = 'sk-ant';
      backing.store['AiApiKeyTag.openrouter'] = 'sk-or';
      backing.store['AiEndpointTag.ownServer'] = 'http://192.168.1.4:11434/v1';

      await storage.clearAll();

      expect(await storage.readApiKey(provider: AiProvider.openrouter), isNull);
      expect(
        await storage.readEndpoint(provider: AiProvider.ownServer),
        isNull,
      );
    });

    test('takes the switch and the agreement with it', () async {
      // clear() keeps both while anything usable survives. Nothing survives a
      // wipe, so neither may: an install that came back on its own would be
      // sending again without being asked, and a recorded yes that outlived
      // every credential it authorised is the state #836 refused.
      backing.store['AiAssistEnabledTag'] = 'true';
      backing.store['AiTermsAcceptedTag'] = 'true';

      await storage.clearAll();

      expect(await storage.isEnabled(), isFalse);
      expect(await storage.hasAcceptedTerms(), isFalse);
      final summary = await storage.readSummary();
      expect(summary.configured, isFalse);
      expect(summary.enabled, isFalse);
    });

    test('keeps the AI features hidden (#1518)', () async {
      // How the app looks, not anything configured or agreed to: someone
      // who hid the features and then wiped their data has not asked to see
      // them again. Everything else still goes.
      seedEverything();
      backing.store['AiAssistHiddenTag'] = 'true';

      await storage.clearAll();

      expect(backing.store, {'AiAssistHiddenTag': 'true'});
      expect(await storage.isHidden(), isTrue);
    });
  });

  group('hiding the AI features (#1518)', () {
    setUp(() => storage.writeApiKey('sk-test'));

    test('starts shown, and nothing is known before the first read', () async {
      expect(storage.hiddenIfKnown, isNull);
      expect(await storage.isHidden(), isFalse);
      expect(storage.hiddenIfKnown, isFalse);
    });

    test('turns the feature off everywhere it could send something', () async {
      expect(await storage.isEnabled(), isTrue);

      await storage.setHidden(true);

      expect(storage.hiddenIfKnown, isTrue);
      expect(await storage.isHidden(), isTrue);
      expect(await storage.isEnabled(), isFalse);
      expect(await storage.readSelection(), isNull);
      expect(await storage.selectionFor(AiProvider.anthropic), isNull);
      expect((await storage.readSummary()).enabled, isFalse);
    });

    test('keeps the key and the switch, so showing them again restores '
        'exactly what was there', () async {
      await storage.setHidden(true);
      expect(await storage.readApiKey(), 'sk-test');
      expect((await storage.readSummary()).configured, isTrue);

      await storage.setHidden(false);

      expect(await storage.isHidden(), isFalse);
      expect(await storage.isEnabled(), isTrue);
      expect(backing.store.containsKey('AiAssistHiddenTag'), isFalse);
    });

    test('a feature paused before hiding stays paused after', () async {
      await storage.setEnabled(false);
      await storage.setHidden(true);
      await storage.setHidden(false);

      expect(await storage.isEnabled(), isFalse);
    });
  });

  group('the provider tag', () {
    test('is stored as a stable name, not an index', () async {
      // Persisted format: an ordinal would silently repoint every install at
      // a different provider the day the enum gains a member.
      await storage.setActiveProvider(AiProvider.openrouter);

      expect(backing.store['AiProviderTag'], 'openrouter');
    });

    test('reads as unknown when it holds something unrecognised', () async {
      // **This is a deliberate reversal of shipped behaviour, not a bug fix.**
      // This test used to assert the opposite — "reads as Anthropic" — with
      // the reasoning "falling back to the default beats refusing to start".
      // #688 rejected exactly that and was never implemented; #753 implements
      // it. A newer build writes a provider name, the user downgrades, and
      // reading that word as Anthropic sends their meals to a company they
      // did not choose.
      backing.store['AiProviderTag'] = 'some-provider-we-dropped';

      expect(await storage.activeProvider(), isNull);
    });

    test('reads as Anthropic when nothing is stored at all', () async {
      // The other half of #688, unchanged: absent still defaults. That is what
      // keeps an install from before providers existed valid without writing
      // to it, and it is not what this reversal touches.
      expect(await storage.activeProvider(), AiProvider.anthropic);
    });
  });

  group('a provider name this build does not know', () {
    // The scenario is a downgrade after picking a provider a later build
    // added. The person most likely to be in it tried a hosted provider
    // first and moved away from it, so the old key is still in its slot —
    // which is what makes the redirect send for real rather than fail.

    setUp(() async {
      await storage.writeApiKey('sk-anthropic', provider: AiProvider.anthropic);
      await storage.setEnabled(true);
      backing.store['AiProviderTag'] = 'a-provider-from-a-later-build';
    });

    test('sends nothing, rather than sending to Anthropic', () async {
      expect(
        await storage.readSelection(),
        isNull,
        reason: 'the one failure #688 said cannot be allowed to be quiet',
      );
    });

    test('reports the feature unavailable rather than configured', () async {
      final summary = await storage.readSummary();

      expect(summary.provider, isNull);
      expect(summary.enabled, isFalse);
      expect(
        summary.configured,
        isFalse,
        reason: 'there is no active provider whose key this could be',
      );
      expect(await storage.isEnabled(), isFalse);
    });

    test(
      'does not hand back the stranded key through the default path',
      () async {
        // `readApiKey()` with no argument resolves the active provider. With
        // that unknown there is no slot to read, and answering with Anthropic's
        // key would be the same defect wearing a different method name.
        expect(await storage.readApiKey(), isNull);
        expect(await storage.readModel(), isNull);
      },
    );

    test(
      'leaves the tag in place, so re-upgrading restores the choice',
      () async {
        await storage.readSelection();
        await storage.readSummary();

        expect(
          backing.store['AiProviderTag'],
          'a-provider-from-a-later-build',
          reason:
              'destroying the selection makes re-upgrading a second surprise',
        );
      },
    );

    test('the key itself survives, and is reachable when named', () async {
      // Nothing is deleted — only refused while the selection is unreadable.
      expect(
        await storage.readApiKey(provider: AiProvider.anthropic),
        'sk-anthropic',
      );
    });
  });

  group('the model slot', () {
    test('is per provider, like the key', () async {
      await storage.writeModel('a/one', provider: AiProvider.anthropic);
      await storage.writeModel('b/two', provider: AiProvider.openrouter);

      expect(await storage.readModel(provider: AiProvider.anthropic), 'a/one');
      expect(await storage.readModel(provider: AiProvider.openrouter), 'b/two');
    });

    test('defaults to the active provider when none is named', () async {
      await storage.setActiveProvider(AiProvider.openrouter);
      await storage.writeModel('b/two');

      expect(await storage.readModel(), 'b/two');
      expect(await storage.readModel(provider: AiProvider.anthropic), isNull);
    });

    test('reads as null when unset or blank', () async {
      // Null is "use the default", which `AiModelCatalogue.resolve` decides.
      // An empty string reaching it would resolve to the default anyway, but
      // only by accident — collapsing it here means the absent case has one
      // representation instead of two.
      expect(await storage.readModel(), isNull);

      backing.store['AiModelTag.anthropic'] = '';
      expect(await storage.readModel(provider: AiProvider.anthropic), isNull);
    });

    test('is stored under a tag of its own, not beside the key', () async {
      await storage.writeModel('a/one', provider: AiProvider.anthropic);

      expect(backing.store['AiModelTag.anthropic'], 'a/one');
      expect(backing.store.containsKey('AiApiKeyTag.anthropic'), isFalse);
    });
  });

  group('readSummary', () {
    // Everything a row shows about the feature, resolved in one pass. The
    // three getters it replaces are each other's dependencies — `isEnabled`
    // opens by calling `hasApiKey`, which resolves `activeProvider` before it
    // can name a slot — so asking them separately resolved the provider three
    // times over. #730.

    test('reports the provider, the key and the flag together', () async {
      await storage.setActiveProvider(AiProvider.openai);
      await storage.writeApiKey('sk-test', provider: AiProvider.openai);
      await storage.setEnabled(true);

      final summary = await storage.readSummary();

      expect(summary.provider, AiProvider.openai);
      expect(summary.configured, isTrue);
      expect(summary.enabled, isTrue);
    });

    test('a key with the flag off reads as paused, not as absent', () async {
      // The distinction the settings row is built on: "Paused — key saved"
      // against "Off — no key saved".
      await storage.writeApiKey('sk-test');
      await storage.setEnabled(false);

      final summary = await storage.readSummary();

      expect(summary.configured, isTrue);
      expect(summary.enabled, isFalse);
    });

    test(
      'enabled is never true without a key for the active provider',
      () async {
        // The invariant `isEnabled` has always enforced, now stated in one
        // place: the flag alone never means "on". Set the flag against a
        // provider that holds a key, then switch to one that does not.
        await storage.writeApiKey('sk-test', provider: AiProvider.anthropic);
        await storage.setEnabled(true);
        await storage.setActiveProvider(AiProvider.openai);

        final summary = await storage.readSummary();

        expect(summary.provider, AiProvider.openai);
        expect(summary.configured, isFalse);
        expect(summary.enabled, isFalse);
      },
    );

    test('resolves the active provider once, not once per value', () async {
      await storage.setActiveProvider(AiProvider.openai);
      await storage.writeApiKey('sk-test', provider: AiProvider.openai);
      backing.reads.clear();

      await storage.readSummary();

      expect(
        backing.reads.where((k) => k == 'AiProviderTag').length,
        1,
        reason: 'the provider decides which slot to read; it is not per value',
      );
      expect(
        // Six since #836: the agreement is one more key, and `enabled` cannot
        // be answered without it. Seven since #1518, for the same reason: a
        // hidden feature is off. Still a fixed budget rather than one that
        // grows per value, which is what this guards.
        backing.reads.length,
        lessThanOrEqualTo(7),
        reason:
            'five distinct keys exist; asking the three getters '
            'separately took 6-8 round trips. The model joined them when it '
            'became part of what "configured" means for a server the user '
            'runs, and `readSelection` stopped reading it a second time in '
            'exchange. Got: ${backing.reads}',
      );
    });

    test('agrees with the getters it replaces', () async {
      // The refactor is only safe if it is not a behaviour change. Checked
      // across the states the row distinguishes rather than on one happy
      // path.
      for (final (provider, key, enabled) in [
        (AiProvider.anthropic, null, true),
        (AiProvider.anthropic, 'sk-a', true),
        (AiProvider.anthropic, 'sk-a', false),
        (AiProvider.openai, 'sk-o', true),
        (AiProvider.openrouter, null, false),
      ]) {
        final fresh = _MemoryStorage();
        final store = AiCredentialStorage(fresh);
        await store.setActiveProvider(provider);
        if (key != null) await store.writeApiKey(key, provider: provider);
        await store.setEnabled(enabled);

        final summary = await store.readSummary();

        expect(summary.provider, await store.activeProvider());
        expect(summary.configured, await store.hasApiKey());
        expect(summary.enabled, await store.isEnabled());
      }
    });
  });

  group('a server the user runs', () {
    test(
      'a selection is never one save\'s address beside another\'s model',
      () async {
        // The read side of the same rule. `writeOwnServerConfiguration` commits
        // the pair as one act; reading the fields one at a time let a save land
        // between them and hand back `(endpoint A, model B)` — a pair the user
        // never configured and no machine was ever asked about.
        //
        // Worse than a wasted round trip, because it is a *request* to that
        // pair: a photo sent to one box asking for another box's model is a
        // `model_not_found`, which is `unsupported`, which #782 reads as
        // grounds to take the camera away from a configuration that works.
        // #813.
        await storage.setActiveProvider(AiProvider.ownServer);
        await storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.5:11434',
          model: 'model-a',
          provider: AiProvider.ownServer,
        );

        // Held after the address has been read and before the model is.
        const modelKey = 'AiModelTag.ownServer';
        final held = Completer<void>();
        backing.readGates[modelKey] = held;

        final reading = storage.selectionFor(AiProvider.ownServer);
        for (var i = 0; i < 50 && !backing.reads.contains(modelKey); i++) {
          await Future<void>.delayed(Duration.zero);
        }

        // Started, not awaited: with the fix the read holds the lock, so this
        // save waits — and awaiting it here would wait on ourselves.
        backing.readGates.remove(modelKey);
        final saved = storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.9:11434',
          model: 'model-b',
          provider: AiProvider.ownServer,
        );
        held.complete();
        final selection = await reading;
        await saved;

        expect(
          [selection?.endpoint, selection?.modelId],
          anyOf(
            equals(['http://192.168.1.5:11434/v1/chat/completions', 'model-a']),
            equals(['http://192.168.1.9:11434/v1/chat/completions', 'model-b']),
          ),
          reason:
              'a torn read is not only a crossed pair: writing an address '
              'clears the model, so the half-read state can also come back as '
              'not configured at all and the feature go quietly unavailable',
        );
      },
    );

    test(
      'two overlapping saves cannot cross their endpoint and model',
      () async {
        // The pair commits as one act or not at all. Taking the lock once per
        // write let two saves interleave — endpoint A, endpoint B, model B,
        // model A — and leave one server paired with another save's model.
        // Worse than a generic interleave: writing an endpoint clears the model
        // when the address changes, so it is the *older* save's model write
        // that repopulates the slot, and the probe identity check then reads
        // that crossed pair as the configuration a verdict belongs to. Raised
        // by Copilot on #800.
        //
        // Reachable by pressing OK twice before the first save has settled,
        // which is the same gesture behind #796.
        await storage.setActiveProvider(AiProvider.ownServer);

        // The interleave has to be *made*, not hoped for: left to the microtask
        // queue these two run one after the other and the defect never shows.
        // The first save is held between its address write and its model read —
        // the exact gap the second save has to slip through.
        const modelKey = 'AiModelTag.ownServer';
        final held = Completer<void>();
        backing.readGates[modelKey] = held;

        final first = storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.5:11434',
          model: 'model-a',
          provider: AiProvider.ownServer,
        );
        for (var i = 0; i < 50 && !backing.reads.contains(modelKey); i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(
          backing.reads,
          contains(modelKey),
          reason: 'the first save must be parked where the second can overtake',
        );

        // Lifted so only the first save is held; the second must be free to run.
        backing.readGates.remove(modelKey);
        final second = storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.9:11434',
          model: 'model-b',
          provider: AiProvider.ownServer,
        );
        for (var i = 0; i < 50; i++) {
          await Future<void>.delayed(Duration.zero);
        }

        held.complete();
        await Future.wait([first, second]);

        final endpoint = await storage.readEndpoint(
          provider: AiProvider.ownServer,
        );
        final model = await storage.readModel(provider: AiProvider.ownServer);

        // Either save may win; neither may be half-applied.
        expect(
          [endpoint, model],
          anyOf(
            equals(['http://192.168.1.5:11434/v1/chat/completions', 'model-a']),
            equals(['http://192.168.1.9:11434/v1/chat/completions', 'model-b']),
          ),
          reason:
              'an address must never be stored beside another save\'s model',
        );
      },
    );

    // The provider whose credential is an address. Everything here exists
    // because "has a key" stopped being the test of usability. #755.

    setUp(() => storage.setActiveProvider(AiProvider.ownServer));

    test('an endpoint and a model round-trip and make it usable', () async {
      await storage.writeEndpoint('http://192.168.1.5:11434');
      await storage.writeModel('gemma3:4b');

      expect(
        await storage.readEndpoint(),
        'http://192.168.1.5:11434/v1/chat/completions',
        reason: 'stored as it will be requested, not as it was typed',
      );

      final summary = await storage.readSummary();
      expect(summary.provider, AiProvider.ownServer);
      expect(
        summary.configured,
        isTrue,
        reason:
            'an address and a model are what make this one usable, '
            'not a key',
      );
      expect(summary.enabled, isTrue);
    });

    test('an address with no model is not configured', () async {
      // #738 said the model is part of what "configured" means here, and
      // nothing enforced it: the address alone flipped the flag, and then the
      // request builder had no model to name and threw — into a catch-all
      // that reports "the parser answered". The row said On and every meal
      // silently took the offline path.
      await storage.writeEndpoint('http://192.168.1.5:11434');

      final summary = await storage.readSummary();
      expect(summary.configured, isFalse);
      expect(summary.enabled, isFalse);
      expect(await storage.readSelection(), isNull);
    });

    test('an address that cannot be requested is refused outright', () async {
      // `192.168.1.5:11434` is the form Ollama's own documentation shows and
      // is not a URL. Stored, it reached `Uri.parse` inside the request
      // builder as a FormatException and was swallowed the same way.
      await storage.writeEndpoint('192.168.1.5:11434');

      expect(await storage.readEndpoint(), isNull);
      expect(
        await storage.isEnabled(),
        isFalse,
        reason:
            'writing an address is what turns the feature on, so a '
            'refused one must not',
      );
    });

    group('written as one configuration', () {
      test('stores both and reports the change', () async {
        final changed = await storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.5:11434',
          model: 'gemma3:4b',
        );

        expect(changed, isTrue);
        expect(
          await storage.readEndpoint(),
          'http://192.168.1.5:11434/v1/chat/completions',
        );
        expect(await storage.readModel(), 'gemma3:4b');
        expect((await storage.readSummary()).configured, isTrue);
      });

      test('changing the address keeps the model that came with it', () async {
        // The invariant this method exists to own. A changed address forgets
        // the stored model on purpose (#738), so the two writes have an order
        // — model last — and getting it backwards silently drops the model
        // the user just typed. It used to be a comment beside a button.
        await storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.5:11434',
          model: 'gemma3:4b',
        );

        final changed = await storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.9:11434',
          model: 'qwen3:8b',
        );

        expect(changed, isTrue);
        expect(
          await storage.readEndpoint(),
          'http://192.168.1.9:11434/v1/chat/completions',
        );
        expect(await storage.readModel(), 'qwen3:8b');
      });

      test('refuses a pair rather than storing half of it', () async {
        expect(
          await storage.writeOwnServerConfiguration(
            endpoint: 'http://192.168.1.5:11434',
            model: '  ',
          ),
          isFalse,
        );
        expect(
          await storage.writeOwnServerConfiguration(
            endpoint: '192.168.1.5:11434',
            model: 'gemma3:4b',
          ),
          isFalse,
        );

        expect(await storage.readEndpoint(), isNull);
        expect(await storage.readModel(), isNull);
        expect(
          await storage.isEnabled(),
          isFalse,
          reason: 'a refused pair must not have turned anything on',
        );
      });

      test('re-saving an untouched configuration resumes nothing', () async {
        // The settings dialog offers OK beside the pause switch, and
        // supplying an address is how a user asks for the feature — so
        // confirming a dialog they only paused in would undo the pause.
        await storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.5:11434',
          model: 'gemma3:4b',
        );
        await storage.setEnabled(false);

        final changed = await storage.writeOwnServerConfiguration(
          // The base form, as it would be typed; the store holds the resolved
          // one, so a raw-text comparison would call this a change.
          endpoint: 'http://192.168.1.5:11434',
          model: 'gemma3:4b',
        );

        expect(changed, isFalse);
        expect(await storage.isEnabled(), isFalse);
      });
    });

    test('an address stored before it was checked stays refused', () async {
      // Not hypothetical: the earlier commits on this branch stored whatever
      // was typed, so an install that saved `192.168.1.5:11434` already holds
      // it. Nothing rewrites the keystore on upgrade, so the read side has to
      // refuse it independently — otherwise that install is exactly where it
      // started, reported on and throwing a FormatException one layer below
      // anything the user can see.
      backing.store['AiEndpointTag.ownServer'] = '192.168.1.5:11434';
      backing.store['AiModelTag.ownServer'] = 'gemma3:4b';
      backing.store['AiAssistEnabledTag'] = 'true';

      final summary = await storage.readSummary();
      expect(summary.configured, isFalse);
      expect(summary.enabled, isFalse);
      expect(await storage.readSelection(), isNull);
    });

    test('a base address is completed to the chat route', () async {
      // Ollama, llama.cpp, vLLM and LM Studio all answer at
      // /v1/chat/completions and 404 at the root, and the field's hint is a
      // base address. Completing it is the OpenAI-compatible contract rather
      // than a guess about the server.
      for (final (typed, expected) in [
        (
          'http://192.168.1.5:11434',
          'http://192.168.1.5:11434/v1/chat/completions',
        ),
        (
          'http://192.168.1.5:11434/',
          'http://192.168.1.5:11434/v1/chat/completions',
        ),
        (
          'http://192.168.1.5:11434/v1',
          'http://192.168.1.5:11434/v1/chat/completions',
        ),
        (
          'http://192.168.1.5:11434/v1/',
          'http://192.168.1.5:11434/v1/chat/completions',
        ),
        // Already a route: left exactly as typed.
        (
          'https://ollama.example.com/v1/chat/completions',
          'https://ollama.example.com/v1/chat/completions',
        ),
        // Something else entirely is the user's business, not ours.
        (
          'https://ollama.example.com/proxy/chat',
          'https://ollama.example.com/proxy/chat',
        ),
        // Google's documented OpenAI-compatible base, with and without the
        // trailing slash its docs print (#1257).
        (
          'https://generativelanguage.googleapis.com/v1beta/openai/',
          'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
        ),
        (
          'https://generativelanguage.googleapis.com/v1beta/openai',
          'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
        ),
        (
          'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
          'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
        ),
        // Only on Google's host: anywhere else `/openai` is a path the user
        // chose, and is kept as typed like any other.
        (
          'https://proxy.example.com/openai',
          'https://proxy.example.com/openai',
        ),
      ]) {
        expect(
          AiCredentialStorage.resolveEndpoint(typed).toString(),
          expected,
          reason: typed,
        );
      }
    });

    test('the Gemini base as typed is where the meal is POSTed', () async {
      // From the field to the wire: the address Google's docs give, saved the
      // way the dialog saves it, read back as the selection the factory
      // builds the client from, and the URL that request actually goes to.
      await storage.setActiveProvider(AiProvider.ownServer);
      // Agreed over the paragraph naming Google, as the dialog asks for.
      await storage.setTermsAccepted(
        true,
        endpoint: 'https://generativelanguage.googleapis.com/v1beta/openai/',
      );
      await storage.writeOwnServerConfiguration(
        endpoint: 'https://generativelanguage.googleapis.com/v1beta/openai/',
        model: 'gemini-3.1-pro',
        provider: AiProvider.ownServer,
      );
      final selection = await storage.readSelection();

      final client = _UrlCapturingClient();
      await mealItemsApiFor(client, selection!).requestItems(
        content: const MealTextContent('toast'),
        system: 'system',
      );

      expect(
        client.url.toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
      );
      expect(
        AiCredentialStorage.resolveModelsEndpoint(selection.endpoint!)
            .toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/models',
      );
    });

    test('a Gemini base stored before the fix is requested at the chat '
        'route, without saving again', () async {
      // Installs that saved Google's base before #1257 hold `/v1beta/openai`
      // verbatim. Set up as a working configuration, then put the old form
      // back in the slot the way the old resolver left it. The agreement is
      // the one given over the Google paragraph, which such an install is
      // asked for before anything is sent (see the consent tests).
      await storage.setActiveProvider(AiProvider.ownServer);
      await storage.setTermsAccepted(
        true,
        endpoint: 'https://generativelanguage.googleapis.com/v1beta/openai/',
      );
      await storage.writeOwnServerConfiguration(
        endpoint: 'https://generativelanguage.googleapis.com/v1beta/openai/',
        model: 'gemini-3.1-pro',
        provider: AiProvider.ownServer,
      );
      const slot = 'AiEndpointTag.ownServer';
      backing.store[slot] =
          'https://generativelanguage.googleapis.com/v1beta/openai';

      final selection = await storage.readSelection();
      final client = _UrlCapturingClient();
      await mealItemsApiFor(client, selection!).requestItems(
        content: const MealTextContent('toast'),
        system: 'system',
      );

      expect(
        client.url.toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
      );
      expect(
        AiCredentialStorage.resolveModelsEndpoint(selection.endpoint!)
            .toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/models',
      );
      expect(
        AiCredentialStorage.resolveModelsEndpoint(backing.store[slot]!)
            .toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/models',
        reason: 'the old stored form derives the same model-list route',
      );

      // Saving the same base again stores the completed form, and is not
      // read as a new address that forgets the model.
      await storage.writeEndpoint(
        'https://generativelanguage.googleapis.com/v1beta/openai/',
        provider: AiProvider.ownServer,
      );
      expect(
        backing.store[slot],
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
      );
      expect(
        await storage.readModel(provider: AiProvider.ownServer),
        'gemini-3.1-pro',
      );
    });

    test('a stored address on any other host is read as it was stored', () {
      // The read-side completion is Gemini-only, like the rule it mirrors.
      // Stored by hand so nothing at write time can have touched it.
      backing.store['AiEndpointTag.ownServer'] =
          'https://proxy.example.com/openai';
      return expectLater(
        storage.readEndpoint(provider: AiProvider.ownServer),
        completion('https://proxy.example.com/openai'),
      );
    });

    group('a key belongs to the server it was saved for (#1257)', () {
      Future<void> configure(String endpoint) async {
        await storage.setActiveProvider(AiProvider.ownServer);
        await storage.writeOwnServerConfiguration(
          endpoint: endpoint,
          model: 'some-model',
          provider: AiProvider.ownServer,
        );
      }

      test('moving to another host forgets it', () async {
        // Kept, every meal would carry a Google key as a bearer to whatever
        // answers at the new address.
        await configure(
          'https://generativelanguage.googleapis.com/v1beta/openai/',
        );
        await storage.writeApiKey('google-key', provider: AiProvider.ownServer);

        await configure('https://other.example.org/v1');

        expect(
          await storage.readApiKey(provider: AiProvider.ownServer),
          isNull,
        );
      });

      test('another port on the same host is another server', () async {
        await configure('http://192.168.1.5:11434');
        await storage.writeApiKey('key', provider: AiProvider.ownServer);

        await configure('http://192.168.1.5:8080');

        expect(
          await storage.readApiKey(provider: AiProvider.ownServer),
          isNull,
        );
      });

      test('a changed route on the same server keeps it', () async {
        await configure('http://192.168.1.5:11434');
        await storage.writeApiKey('key', provider: AiProvider.ownServer);

        await configure('http://192.168.1.5:11434/proxy/v1');

        expect(await storage.readApiKey(provider: AiProvider.ownServer), 'key');
      });

      test('a key saved with the new address is the one kept', () async {
        // The dialog's order: the address first, then the key typed with it.
        await configure('https://old.example.org/v1');
        await storage.writeApiKey('old', provider: AiProvider.ownServer);

        await configure('https://new.example.org/v1');
        await storage.writeApiKey('new', provider: AiProvider.ownServer);

        expect(await storage.readApiKey(provider: AiProvider.ownServer), 'new');
      });

      test('the absolute form of the same host keeps it', () async {
        // `example.org.` is `example.org` written absolutely; DNS reaches the
        // same machine, so the key is still that machine's.
        const gemini =
            'https://generativelanguage.googleapis.com/v1beta/openai/';
        const absolute =
            'https://generativelanguage.googleapis.com./v1beta/openai/';
        await configure(gemini);
        await storage.writeApiKey('google-key', provider: AiProvider.ownServer);

        expect(
          await storage.apiKeyForServer(
            absolute,
            provider: AiProvider.ownServer,
          ),
          'google-key',
        );
        await configure(absolute);
        expect(
          await storage.readApiKey(provider: AiProvider.ownServer),
          'google-key',
        );
      });

      test('is handed out only for its own server', () async {
        await configure('https://a.example.org/v1');
        await storage.writeApiKey('a-key', provider: AiProvider.ownServer);

        expect(
          await storage.apiKeyForServer(
            'https://a.example.org/v1',
            provider: AiProvider.ownServer,
          ),
          'a-key',
        );
        expect(
          await storage.apiKeyForServer(
            'https://b.example.org/v1',
            provider: AiProvider.ownServer,
          ),
          isNull,
        );
      });

      test('a save landing mid-read cannot pair one server with the next '
          'server\'s key', () async {
        // Read as two calls, the address of A and then — after a save of B
        // and B's key — B's key, which the model-list request then carried
        // to A. One read under the configuration lock cannot be split.
        await configure('https://a.example.org/v1');
        await storage.writeApiKey('a-key', provider: AiProvider.ownServer);

        // Held after the address has been read and before the key is: the
        // window a save has to land in to cross the pair.
        const keySlot = 'AiApiKeyTag.ownServer';
        final held = Completer<void>();
        backing.readGates[keySlot] = held;
        backing.reads.clear();
        final reading = storage.apiKeyForServer(
          'https://a.example.org/v1',
          provider: AiProvider.ownServer,
        );
        for (var i = 0; i < 50 && !backing.reads.contains(keySlot); i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(backing.reads, contains('AiEndpointTag.ownServer'));
        backing.readGates.remove(keySlot);

        // The dialog's save of another server, started while A is read.
        final saved = () async {
          await storage.writeOwnServerConfiguration(
            endpoint: 'https://b.example.org/v1',
            model: 'some-model',
            provider: AiProvider.ownServer,
          );
          await storage.writeApiKey('b-key', provider: AiProvider.ownServer);
        }();
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        held.complete();

        expect(await reading, 'a-key');
        await saved;
        expect(
          await storage.apiKeyForServer(
            'https://a.example.org/v1',
            provider: AiProvider.ownServer,
          ),
          isNull,
          reason: 'B is on file now, and A gets nothing of it',
        );
      });
    });

    group('a Gemini verdict recorded before #1257', () {
      // Before #1257 the check asked Gemini with `tool_choice: "required"`
      // and, from Google's documented base, at the base itself. A `failed`
      // from then hides the camera on the strength of a request this build
      // no longer sends.
      const probeSlot = 'AiProbeTag.ownServer';
      const gemini = 'https://generativelanguage.googleapis.com/v1beta/openai';

      Future<void> configure(String endpoint) async {
        await storage.setActiveProvider(AiProvider.ownServer);
        await storage.writeOwnServerConfiguration(
          endpoint: endpoint,
          model: 'some-model',
          provider: AiProvider.ownServer,
        );
      }

      test('keeps its passes and forgets its failures', () async {
        await configure(gemini);
        // What the old build wrote: text passed, photo failed, checked.
        backing.store[probeSlot] = 'pfc';

        final probe = await storage.readProbe(provider: AiProvider.ownServer);

        expect(probe.text, AiCapability.passed);
        expect(probe.photo, AiCapability.unknown);
        expect(probe.checked, isTrue);
      });

      test('a failure this build records still counts', () async {
        await configure(gemini);
        backing.store[probeSlot] = 'pfc';

        await storage.writeProbe(
          const AiEndpointProbe(
            text: AiCapability.passed,
            photo: AiCapability.failed,
            checked: true,
          ),
          provider: AiProvider.ownServer,
        );

        expect(backing.store[probeSlot], 'pfcg');
        final probe = await storage.readProbe(provider: AiProvider.ownServer);
        expect(probe.photo, AiCapability.failed);
      });

      test('an old failure is not carried into a new record', () async {
        // A new check whose photo leg learned nothing must not merge the old
        // failure back in under the new mark.
        await configure(gemini);
        backing.store[probeSlot] = 'pfc';

        await storage.writeProbe(
          const AiEndpointProbe(
            text: AiCapability.passed,
            photo: AiCapability.unknown,
            checked: true,
          ),
          provider: AiProvider.ownServer,
        );

        final probe = await storage.readProbe(provider: AiProvider.ownServer);
        expect(probe.photo, AiCapability.unknown);
      });

      test('every other server keeps its verdict exactly', () async {
        await configure('http://192.168.1.5:11434');
        backing.store[probeSlot] = 'pfc';

        final probe = await storage.readProbe(provider: AiProvider.ownServer);

        expect(probe.photo, AiCapability.failed);
        await storage.writeProbe(
          const AiEndpointProbe(
            text: AiCapability.passed,
            photo: AiCapability.unknown,
            checked: true,
          ),
          provider: AiProvider.ownServer,
        );
        expect(backing.store[probeSlot], 'pfc', reason: 'no mark, no change');
      });
    });

    group('a Mistral verdict recorded before #1723', () {
      // Before #1723 the reply was capped at 1024 tokens, thinking included,
      // and a model cut off while thinking was recorded as `failed`.
      const probeSlot = 'AiProbeTag.ownServer';
      const mistral = 'https://api.mistral.ai/v1/chat/completions';

      Future<void> configure(String endpoint) async {
        await storage.setActiveProvider(AiProvider.ownServer);
        await storage.writeOwnServerConfiguration(
          endpoint: endpoint,
          model: 'some-model',
          provider: AiProvider.ownServer,
        );
      }

      Future<AiEndpointProbe> record(AiCapability photo) async {
        await storage.writeProbe(
          AiEndpointProbe(
            text: AiCapability.passed,
            photo: photo,
            checked: true,
          ),
          provider: AiProvider.ownServer,
        );
        return storage.readProbe(provider: AiProvider.ownServer);
      }

      test('keeps its passes and forgets its failures', () async {
        for (final endpoint in [
          mistral,
          'https://api.eu.mistral.ai/v1',
          'https://api.us.mistral.ai',
        ]) {
          await configure(endpoint);
          backing.store[probeSlot] = 'pfc';
          var probe = await storage.readProbe(provider: AiProvider.ownServer);
          expect(probe.text, AiCapability.passed, reason: endpoint);
          expect(probe.photo, AiCapability.unknown, reason: endpoint);
          expect(probe.checked, isTrue, reason: endpoint);

          backing.store[probeSlot] = 'ppc';
          probe = await storage.readProbe(provider: AiProvider.ownServer);
          expect(probe.photo, AiCapability.passed, reason: endpoint);
        }
      });

      test('an inconclusive check does not bring the failure back', () async {
        for (final photo in [AiCapability.unknown, AiCapability.cutOff]) {
          await configure(mistral);
          backing.store[probeSlot] = 'pfc';

          expect((await record(photo)).photo, photo);
        }
      });

      test('a model that cannot read photos still ends as failed', () async {
        await configure(mistral);
        backing.store[probeSlot] = 'pfc';

        expect((await record(AiCapability.failed)).photo, AiCapability.failed);
        expect(backing.store[probeSlot], 'pfcm');

        // And stays so: this failure was recorded after the fix.
        for (final later in [AiCapability.unknown, AiCapability.cutOff]) {
          expect((await record(later)).photo, AiCapability.failed);
        }
        expect((await record(AiCapability.passed)).photo, AiCapability.passed);
      });

      test('a look-alike host keeps its verdict exactly', () async {
        await configure('https://api.mistral.ai.example.org/v1');
        backing.store[probeSlot] = 'pfc';

        final probe = await storage.readProbe(provider: AiProvider.ownServer);
        expect(probe.photo, AiCapability.failed);
        await record(AiCapability.unknown);
        expect(backing.store[probeSlot], 'pfc', reason: 'no mark, no change');
      });
    });

    group('a reply cut off at its length limit (#1723)', () {
      const probeSlot = 'AiProbeTag.ownServer';

      Future<AiCapability> photoAfter(
        String stored,
        AiEndpointProbe now,
      ) async {
        await storage.setActiveProvider(AiProvider.ownServer);
        await storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.5:11434',
          model: 'some-model',
          provider: AiProvider.ownServer,
        );
        backing.store[probeSlot] = stored;
        await storage.writeProbe(now, provider: AiProvider.ownServer);
        return (await storage.readProbe(provider: AiProvider.ownServer)).photo;
      }

      AiEndpointProbe check(AiCapability photo) => AiEndpointProbe(
        text: AiCapability.passed,
        photo: photo,
        checked: true,
      );

      test('never costs a pass', () async {
        expect(
          await photoAfter('ppc', check(AiCapability.cutOff)),
          AiCapability.passed,
        );
      });

      test('replaces a failure that may have been one itself', () async {
        expect(
          await photoAfter('pfc', check(AiCapability.cutOff)),
          AiCapability.cutOff,
        );
      });

      test('gives way to whatever the next check finds', () async {
        for (final next in [
          AiCapability.passed,
          AiCapability.failed,
          AiCapability.unknown,
        ]) {
          expect(await photoAfter('plc', check(next)), next);
        }
      });

      test('is left alone by a write that did not check', () async {
        expect(
          await photoAfter('plc', AiEndpointProbe.unknown),
          AiCapability.cutOff,
        );
      });
    });

    test('the destination is named without the credential in it', () async {
      // `Uri.authority` is `userInfo@host:port`, so a server behind basic
      // auth put the password into the disclosure paragraph and onto the
      // settings row — in an app that masks the API key so that a stored
      // credential is not readable off a screen someone else can see.
      const withPassword = 'http://ollama:hunter2@192.168.1.5:11434';

      expect(
        AiCredentialStorage.displayHost(withPassword),
        '192.168.1.5:11434',
      );
      expect(
        AiCredentialStorage.displayHost(withPassword),
        isNot(contains('hunter2')),
      );
      expect(
        Uri.parse(withPassword).authority,
        contains('hunter2'),
        reason: 'the trap this exists to avoid, stated so it stays visible',
      );
    });

    test('the destination is host and port, without the route', () async {
      for (final (endpoint, expected) in [
        ('http://192.168.1.5:11434', '192.168.1.5:11434'),
        ('http://192.168.1.5:11434/v1/chat/completions', '192.168.1.5:11434'),
        // No port typed is no port shown, rather than the scheme's default.
        (
          'https://ollama.example.com/v1/chat/completions',
          'ollama.example.com',
        ),
        // `Uri` canonicalizes an explicitly typed scheme-default port, so it
        // is omitted as redundant while non-default ports above remain.
        ('http://example-server.home.arpa:80', 'example-server.home.arpa'),
        ('https://example-server.home.arpa:443', 'example-server.home.arpa'),
      ]) {
        expect(
          AiCredentialStorage.displayHost(endpoint),
          expected,
          reason: endpoint,
        );
      }
    });

    test('an IPv6 destination is bracketed once it carries a port', () async {
      // `Uri.host` strips the brackets, so the old concatenation produced
      // `2001:db8::1:11434` — which a reader cannot split into an address and
      // a port, and cannot type back into a browser or a curl. The one string
      // whose entire job is to name the destination truthfully at the moment
      // the user decides whether to send a photograph.
      //
      // Seen in a measured dual-stack setup rather than only in theory: #758
      // used `example-server.home.arpa` resolving to a ULA
      // `fd00:1234:5678:…`
      // beside a private v4, and the plaintext guard accepts whichever
      // private answer it finds.
      for (final (endpoint, expected) in [
        ('http://[2001:db8::1]:11434', '[2001:db8::1]:11434'),
        (
          'http://[fd00:1234:5678::22]:11434/v1/chat/completions',
          '[fd00:1234:5678::22]:11434',
        ),
        ('http://[::1]:11434', '[::1]:11434'),
        // No port, nothing to separate: the brackets are there to keep the
        // address away from the port colon, and a bare literal reads better
        // in a sentence.
        ('http://[2001:db8::1]', '2001:db8::1'),
        // An explicitly typed default is canonicalized away, for v6 too.
        ('https://[2001:db8::1]:443', '2001:db8::1'),
        // v4 and a hostname are untouched by the bracketing rule.
        ('http://192.168.1.5:11434', '192.168.1.5:11434'),
        ('http://192.168.1.5', '192.168.1.5'),
        ('https://ollama.example.com:8443/v1', 'ollama.example.com:8443'),
        (
          'https://ollama.example.com/v1/chat/completions',
          'ollama.example.com',
        ),
      ]) {
        expect(
          AiCredentialStorage.displayHost(endpoint),
          expected,
          reason: endpoint,
        );
      }
    });

    test('a bracketed IPv6 destination still hides the credential', () async {
      // `Uri.authority` brackets correctly and was the short way to fix the
      // above. It also carries `userInfo`, which is the whole reason this
      // function does not use it — so the two rules are checked together
      // rather than each on an address the other never sees.
      const withPassword = 'http://ollama:hunter2@[fd00:1234:5678::22]:11434';

      expect(
        AiCredentialStorage.displayHost(withPassword),
        '[fd00:1234:5678::22]:11434',
      );
      expect(
        AiCredentialStorage.displayHost(withPassword),
        isNot(contains('hunter2')),
      );
    });

    test('text that is not yet an address names nothing', () async {
      // Echoing the field back is how a half-pasted credential reaches the
      // screen; a caller with nothing to name shows nothing.
      for (final typed in ['', 'htt', '192.168.1.5:11434', 'ollama:hunter2@']) {
        expect(AiCredentialStorage.displayHost(typed), isNull, reason: typed);
      }
    });

    test('an address without a usable scheme and host is rejected', () async {
      // The scheme is never guessed: the disclosure derives its encryption
      // clause from it, so choosing plaintext on the user's behalf would put
      // a sentence on screen they never agreed to. #736.
      for (final typed in [
        '192.168.1.5:11434',
        'ollama.local:11434',
        'my server',
        'http://',
        'ftp://192.168.1.5',
        '',
      ]) {
        expect(
          AiCredentialStorage.resolveEndpoint(typed),
          isNull,
          reason: typed,
        );
      }
    });

    test('no key is needed, and none is invented', () async {
      await storage.writeEndpoint('http://192.168.1.5:11434');
      await storage.writeModel('gemma3:4b');

      final selection = await storage.readSelection();

      expect(selection!.apiKey, isNull);
      expect(
        selection.endpoint,
        'http://192.168.1.5:11434/v1/chat/completions',
      );
      expect(selection.modelId, 'gemma3:4b');
    });

    test('pausing it is not a one-way door', () async {
      // `setEnabled` guarded on `hasApiKey`, which #755 replaced everywhere
      // else and missed here — so the switch turned this provider off and
      // then refused to turn it back on, for want of a key it never needs.
      await storage.writeEndpoint('http://192.168.1.5:11434');
      await storage.writeModel('gemma3:4b');

      await storage.setEnabled(false);
      expect(await storage.isEnabled(), isFalse);

      await storage.setEnabled(true);
      expect(await storage.isEnabled(), isTrue);
    });

    test('a key alone still cannot enable it', () async {
      // The guard is generalised, not removed: what it asks is now "is this
      // provider usable", and for this one a key is not the answer.
      await storage.writeApiKey('sk-local');
      await storage.setEnabled(true);

      expect(await storage.isEnabled(), isFalse);
    });

    test('an optional key is carried when the user supplied one', () async {
      // vLLM and llama.cpp both take an optional `--api-key`.
      await storage.writeEndpoint('http://192.168.1.5:8000');
      await storage.writeModel('gemma3:4b');
      await storage.writeApiKey('sk-local');

      expect((await storage.readSelection())!.apiKey, 'sk-local');
    });

    test('a key alone never makes it usable', () async {
      // The mirror of the invariant for the hosted three: the thing that
      // makes this provider work is the address, so a key without one is not
      // a configured provider.
      await storage.writeApiKey('sk-local');

      final summary = await storage.readSummary();
      expect(summary.configured, isFalse);
      expect(summary.enabled, isFalse);
      expect(await storage.readSelection(), isNull);
    });

    test('the flag alone never means on', () async {
      await storage.setEnabled(true);

      expect(await storage.isEnabled(), isFalse);
      expect(await storage.readSelection(), isNull);
    });

    test('changing the address forgets the model', () async {
      // A model id is a statement about a server. `gemma3:4b` means something
      // only relative to the machine answering, and there is no curated list
      // to fall back to when it names nothing there. #738.
      await storage.writeEndpoint('http://192.168.1.5:11434');
      await storage.writeModel('gemma3:4b');

      await storage.writeEndpoint('http://192.168.1.9:11434');

      expect(await storage.readModel(), isNull);
    });

    test('rewriting the same address keeps the model', () async {
      // Only a *change* invalidates the claim. Re-saving the same address is
      // not a change, and dropping the model there would be a papercut every
      // time the user re-opened settings.
      await storage.writeEndpoint('http://192.168.1.5:11434');
      await storage.writeModel('gemma3:4b');

      await storage.writeEndpoint('http://192.168.1.5:11434');

      expect(await storage.readModel(), 'gemma3:4b');
    });

    test(
      'clearing forgets the address, the model and the key together',
      () async {
        await storage.writeEndpoint('http://192.168.1.5:11434');
        await storage.writeModel('gemma3:4b');
        await storage.writeApiKey('sk-local');

        await storage.clear();

        expect(await storage.readEndpoint(), isNull);
        expect(await storage.readModel(), isNull);
        expect(
          await storage.readApiKey(),
          isNull,
          reason: 'a key that outlives its endpoint means nothing',
        );
        expect(await storage.readSummary().then((s) => s.configured), isFalse);
      },
    );

    test('the address is reported so a row can name the destination', () async {
      // #736: this destination has no brand, so the only honest name is the
      // address itself — reported as it will be requested, which is what the
      // row and the disclosure are for.
      await storage.writeEndpoint('http://192.168.1.5:11434');

      expect(
        (await storage.readSummary()).endpoint,
        'http://192.168.1.5:11434/v1/chat/completions',
      );
    });

    test('the hosted providers are untouched by any of this', () async {
      // The generalisation must not have loosened the rule for the three that
      // still need a key.
      for (final provider in [
        AiProvider.anthropic,
        AiProvider.openrouter,
        AiProvider.openai,
      ]) {
        final fresh = AiCredentialStorage(_MemoryStorage());
        await fresh.setActiveProvider(provider);
        await fresh.writeEndpoint('http://192.168.1.5:11434');

        expect(
          (await fresh.readSummary()).configured,
          isFalse,
          reason: '${provider.name} is not usable without a key',
        );
      }
    });
  });

  group('readSelection', () {
    test('is null while the feature is off, key or no key', () async {
      await storage.writeApiKey('sk-test');
      await storage.setEnabled(false);

      expect(await storage.readSelection(), isNull);
    });

    test('is null when the active provider has no key', () async {
      expect(await storage.readSelection(), isNull);
    });

    test('carries the active provider, its key and its model', () async {
      await storage.setActiveProvider(AiProvider.openrouter);
      await storage.writeApiKey('sk-or', provider: AiProvider.openrouter);
      await storage.writeModel('b/two', provider: AiProvider.openrouter);

      final selection = await storage.readSelection();

      expect(selection!.provider, AiProvider.openrouter);
      expect(selection.apiKey, 'sk-or');
      expect(selection.modelId, 'b/two');
    });

    test(
      'hands over the active provider\'s key when both are stored',
      () async {
        // The reason this is read as a unit rather than field by field. A key
        // is scoped to the account that issued it: sending the Anthropic one
        // to OpenRouter would hand a working credential to a company the user
        // never gave it to, and it would come back as a puzzling 401 rather
        // than as anything that says what happened.
        //
        // Both slots are filled on purpose. With only one key stored the
        // wrong-key bug is unreachable — `isEnabled` is itself scoped to the
        // active provider, so it returns false and `readSelection` gives up
        // before it ever reads a key. A test written that way passes against
        // an implementation that always reads Anthropic's slot.
        await storage.writeApiKey(
          'sk-anthropic',
          provider: AiProvider.anthropic,
        );
        await storage.writeApiKey('sk-or', provider: AiProvider.openrouter);
        await storage.setActiveProvider(AiProvider.openrouter);

        final selection = await storage.readSelection();

        expect(selection!.apiKey, 'sk-or');
        expect(selection.provider, AiProvider.openrouter);
      },
    );

    test('is null when only the other provider has a key', () async {
      // Via `isEnabled`, which asks `hasApiKey()` for the *active* provider.
      // Worth pinning because it is not obvious from the name: the feature
      // reads as off — not merely unconfigured — the moment the user selects
      // a provider they have no credential for.
      await storage.writeApiKey('sk-anthropic', provider: AiProvider.anthropic);
      await storage.setActiveProvider(AiProvider.openrouter);

      expect(await storage.isEnabled(), isFalse);
      expect(await storage.readSelection(), isNull);
    });

    test('leaves the model null when the provider has none stored', () async {
      // Not an error: the catalogue turns null into that provider's default,
      // so a user who never opened the model list still gets a request.
      await storage.writeApiKey('sk-test');

      final selection = await storage.readSelection();

      expect(selection!.modelId, isNull);
      expect(selection.provider, AiProvider.anthropic);
    });
  });

  group('selectionFor', () {
    test('answers about the provider named, not the one selected', () async {
      // For work that outlives the moment it started. The setup check runs
      // for about a minute against a dialog whose provider selector stays
      // live, and it is a check of the configuration it was started for —
      // asking about the *active* provider let a switch in the meantime
      // cancel it silently. #780.
      await storage.writeOwnServerConfiguration(
        endpoint: 'http://192.168.1.5:11434',
        model: 'gemma3:4b',
        provider: AiProvider.ownServer,
      );
      await storage.setActiveProvider(AiProvider.anthropic);

      final selection = await storage.selectionFor(AiProvider.ownServer);

      expect(selection!.provider, AiProvider.ownServer);
      expect(
        selection.endpoint,
        'http://192.168.1.5:11434/v1/chat/completions',
      );
      expect(selection.modelId, 'gemma3:4b');
      // The active one is genuinely unusable, so this is the discriminating
      // pair rather than two ways of asking the same thing.
      expect(await storage.readSelection(), isNull);
    });

    test('is still silenced by pause, like every other request', () async {
      // Pause is not per provider, and naming one must not be a way around
      // it: pause means nothing is sent, and a check is a request like any
      // other.
      await storage.writeOwnServerConfiguration(
        endpoint: 'http://192.168.1.5:11434',
        model: 'gemma3:4b',
        provider: AiProvider.ownServer,
      );
      await storage.setEnabled(false);

      expect(await storage.selectionFor(AiProvider.ownServer), isNull);
    });

    test('is null for a provider with nothing configured', () async {
      expect(await storage.selectionFor(AiProvider.openrouter), isNull);
    });
  });

  group('what the probe found (#779)', () {
    const own = AiProvider.ownServer;
    const passed = AiEndpointProbe(
      text: AiCapability.passed,
      photo: AiCapability.passed,
    );

    Future<void> configure({
      String endpoint = 'http://192.168.1.5:11434',
      String model = 'gemma3:4b',
    }) async {
      await storage.setActiveProvider(own);
      await storage.writeEndpoint(endpoint, provider: own);
      await storage.writeModel(model, provider: own);
    }

    test('nothing has been established before anything is asked', () async {
      await configure();

      final probe = await storage.readProbe(provider: own);

      expect(probe.text, AiCapability.unknown);
      expect(probe.photo, AiCapability.unknown);
    });

    test('a verdict survives a round trip', () async {
      await configure();
      await storage.writeProbe(
        const AiEndpointProbe(
          text: AiCapability.passed,
          photo: AiCapability.failed,
        ),
        provider: own,
      );

      final probe = await storage.readProbe(provider: own);

      expect(probe.text, AiCapability.passed);
      expect(probe.photo, AiCapability.failed);
    });

    test('an inconclusive retry does not revoke what is known', () async {
      // Copilot caught this on #784: `writeProbe` wrote whatever it was
      // handed, so a retry against a sleeping server replaced "photos work
      // here" with "we could not tell" — revoking a pass that was still
      // perfectly true, because nothing about the endpoint or the model had
      // changed and the only thing that learned anything was the network.
      await configure();
      await storage.writeProbe(passed, provider: own);

      await storage.writeProbe(AiEndpointProbe.unknown, provider: own);

      final probe = await storage.readProbe(provider: own);
      expect(probe.text, AiCapability.passed);
      expect(probe.photo, AiCapability.passed);
    });

    test('but a conclusive one does, in both directions', () async {
      // The half that has to keep working: a use-time capability refusal
      // retracts a stale pass (#782). Only `unknown` is inert.
      await configure();
      await storage.writeProbe(passed, provider: own);

      await storage.writeProbe(
        const AiEndpointProbe(
          text: AiCapability.unknown,
          photo: AiCapability.failed,
        ),
        provider: own,
      );

      final probe = await storage.readProbe(provider: own);
      expect(probe.photo, AiCapability.failed, reason: 'retracted');
      expect(probe.text, AiCapability.passed, reason: 'untouched');
    });

    test(
      'a configuration move cannot land inside a conditional write',
      () async {
        // The endpoint/model comparison and probe write must be indivisible.
        // Holding the probe read opens the exact old check-then-write window:
        // without serialization, the endpoint change clears the slot and the
        // stale write recreates it afterwards.
        await configure();
        backing.readGates['AiProbeTag.ownServer'] = Completer<void>();

        final staleWrite = storage.writeProbeIfConfigurationMatches(
          const AiEndpointProbe(
            text: AiCapability.unknown,
            photo: AiCapability.failed,
          ),
          provider: own,
          endpoint: 'http://192.168.1.5:11434/v1/chat/completions',
          modelId: 'gemma3:4b',
        );
        await pumpEventQueue();
        expect(backing.reads.last, 'AiProbeTag.ownServer');

        final move = storage.writeEndpoint(
          'http://192.168.1.9:11434',
          provider: own,
        );
        backing.readGates.remove('AiProbeTag.ownServer')!.complete();
        await Future.wait([staleWrite, move]);

        expect(
          (await storage.readProbe(provider: own)).photo,
          AiCapability.unknown,
        );
      },
    );

    test(
      'nothing conclusive and nothing asked leaves no record at all',
      () async {
        // "Stored as absence" is now literally true rather than a `"---"` that
        // merely reads like absence. Narrower than it used to be: a *check*
        // that established nothing is a record — see the #850 test below.
        await configure();

        await storage.writeProbe(AiEndpointProbe.unknown, provider: own);

        expect(
          backing.store.keys.where((k) => k.startsWith('AiProbeTag')),
          isEmpty,
        );
      },
    );

    test('a verdict outlives the process that learned it (#854)', () async {
      // "Remember the answer" is half of what #784 built, and the existing
      // round-trip test writes and reads through **one** storage object — so
      // it pins the encoder, not persistence. A probe costs up to four
      // minutes; if its result did not survive a restart the user would pay
      // that again every launch, and nothing in the suite would have noticed.
      //
      // A second `AiCredentialStorage` over the same backing store is what a
      // relaunch actually is: the keystore persists, the object does not.
      await configure();
      await storage.writeProbe(
        const AiEndpointProbe(
          text: AiCapability.passed,
          photo: AiCapability.failed,
          checked: true,
        ),
        provider: own,
      );

      final afterRestart = AiCredentialStorage(backing);
      final probe = await afterRestart.readProbe(provider: own);

      expect(probe.text, AiCapability.passed);
      expect(probe.photo, AiCapability.failed);
      expect(probe.checked, isTrue);
    });

    test('and so does a check that learned nothing (#854)', () async {
      // The #850 state specifically. This is the one a naive encoding drops,
      // because "nothing conclusive" and "never asked" look identical unless
      // the record keeps them apart — and it is also the state a user is
      // most likely to be in when they put the phone down and come back.
      await configure();
      await storage.writeProbe(AiEndpointProbe.nothingLearned, provider: own);

      final probe = await AiCredentialStorage(backing).readProbe(provider: own);

      expect(probe.text, AiCapability.unknown);
      expect(probe.photo, AiCapability.unknown);
      expect(probe.checked, isTrue);
    });

    test(
      'a check that established nothing is still remembered (#850)',
      () async {
        // The measured bug: both legs of a probe ran to their timeout, both
        // verdicts stayed `unknown` — correctly — and the record was deleted,
        // so four minutes of waiting read back identical to never having
        // asked. The verdicts are still `unknown`; what survives is that
        // somebody asked.
        await configure();

        await storage.writeProbe(AiEndpointProbe.nothingLearned, provider: own);

        final probe = await storage.readProbe(provider: own);
        expect(probe.text, AiCapability.unknown, reason: 'still no verdict');
        expect(probe.photo, AiCapability.unknown, reason: 'still no verdict');
        expect(probe.checked, isTrue, reason: 'but the check did happen');
      },
    );

    test('a run cannot be un-run by a later inconclusive write', () async {
      await configure();
      await storage.writeProbe(AiEndpointProbe.nothingLearned, provider: own);

      await storage.writeProbe(AiEndpointProbe.unknown, provider: own);

      expect((await storage.readProbe(provider: own)).checked, isTrue);
    });

    test('a use-time retraction does not claim a check ran', () async {
      // `_retractPhotoPass` learns something real about the model without a
      // setup check having happened. Reporting "we checked and got nothing"
      // for the *text* row on the strength of a failed photograph would be
      // the same lie #850 is about, pointing the other way.
      await configure();

      await storage.writeProbe(
        const AiEndpointProbe(
          text: AiCapability.unknown,
          photo: AiCapability.failed,
        ),
        provider: own,
      );

      final probe = await storage.readProbe(provider: own);
      expect(probe.photo, AiCapability.failed);
      expect(probe.checked, isFalse);
    });

    test('a record an older build wrote counts as a check', () async {
      // Two characters is the pre-#850 form, and those builds only wrote at
      // all once something conclusive existed — so the record existing is
      // the run. Reading it as unchecked would demote a real check on
      // upgrade.
      final legacy = AiEndpointProbe.decode('pf');

      expect(legacy.text, AiCapability.passed);
      expect(legacy.photo, AiCapability.failed);
      expect(legacy.checked, isTrue);
    });

    test(
      'changing the address discards the check along with the verdicts',
      () async {
        await configure();
        await storage.writeProbe(AiEndpointProbe.nothingLearned, provider: own);

        await storage.writeEndpoint('http://192.168.1.9:11434', provider: own);

        expect((await storage.readProbe(provider: own)).checked, isFalse);
      },
    );

    test('changing the address discards it', () async {
      // A pass was a fact about a machine. This is a different machine, and
      // "photos work here" has never been asked of it.
      await configure();
      await storage.writeProbe(passed, provider: own);

      await storage.writeEndpoint('http://192.168.1.9:11434', provider: own);

      expect(
        (await storage.readProbe(provider: own)).photo,
        AiCapability.unknown,
      );
    });

    test('re-saving the same address keeps it', () async {
      // Otherwise every visit to settings costs the user their camera and a
      // two-minute re-probe to get it back.
      await configure();
      await storage.writeProbe(passed, provider: own);

      await storage.writeEndpoint('http://192.168.1.5:11434', provider: own);

      expect(
        (await storage.readProbe(provider: own)).photo,
        AiCapability.passed,
      );
    });

    test('changing the model discards it too', () async {
      // The half that keeps this a fact about `(endpoint, model)` rather
      // than about an address. Without it, pulling a text-only model under
      // the same tag leaves a camera that passed once and now fails on
      // every photograph — #688's resurrection trap under another key.
      await configure();
      await storage.writeProbe(passed, provider: own);

      await storage.writeModel('llama3.2:1b', provider: own);

      expect(
        (await storage.readProbe(provider: own)).photo,
        AiCapability.unknown,
      );
    });

    test('re-saving the same model keeps it', () async {
      await configure();
      await storage.writeProbe(passed, provider: own);

      await storage.writeModel('gemma3:4b', provider: own);

      expect(
        (await storage.readProbe(provider: own)).photo,
        AiCapability.passed,
      );
    });

    test('clearing the provider takes it with everything else', () async {
      await configure();
      await storage.writeProbe(passed, provider: own);

      await storage.clear(provider: own);

      expect(
        (await storage.readProbe(provider: own)).photo,
        AiCapability.unknown,
      );
    });

    test('a value this build cannot read means "not established"', () async {
      // A keystore entry an older or newer build wrote is not worth failing
      // a settings screen over, and the safe reading of "I cannot parse
      // this" is "I do not know what this endpoint can do".
      for (final corrupt in ['', 'x', 'ppp', '{"text":true}', 'zz']) {
        expect(
          AiEndpointProbe.decode(corrupt).photo,
          AiCapability.unknown,
          reason: 'decoding "$corrupt"',
        );
      }
      expect(AiEndpointProbe.decode(null).text, AiCapability.unknown);
    });

    test('every verdict encodes to something the decoder reads back', () {
      for (final text in AiCapability.values) {
        for (final photo in AiCapability.values) {
          for (final checked in [false, true]) {
            final probe = AiEndpointProbe(
              text: text,
              photo: photo,
              checked: checked,
            );
            final round = AiEndpointProbe.decode(probe.encode());
            expect(round.text, text, reason: probe.encode());
            expect(round.photo, photo, reason: probe.encode());
            expect(round.checked, checked, reason: probe.encode());
          }
        }
      }
    });
  });

  group('the agreement goes with the last credential', () {
    test('a credential without an agreement is not usable', () async {
      // Not reachable through the dialog, which asks before it writes. The
      // invariant is asserted here anyway, because "the UI never does that"
      // is a weaker promise than the one #836 makes, and this is the layer
      // that owns the state.
      await storage.setTermsAccepted(false);
      await storage.writeApiKey('sk-test', provider: AiProvider.anthropic);

      expect(
        await storage.isEnabled(),
        isFalse,
        reason: 'a stored credential is usable with no agreement recorded',
      );

      await storage.setTermsAccepted(true);
      expect(await storage.isEnabled(), isTrue);
    });

    group('Google\'s Gemini API asks again (#1257)', () {
      const gemini = 'https://generativelanguage.googleapis.com/v1beta/openai';

      /// An install from before #1257: Google's base saved verbatim, and an
      /// agreement given while that address was described as a server the
      /// user runs, with no third party receiving anything.
      Future<void> preMigration() async {
        await storage.setActiveProvider(AiProvider.ownServer);
        backing.store['AiEndpointTag.ownServer'] = gemini;
        backing.store['AiModelTag.ownServer'] = 'gemini-3.1-pro';
        backing.store['AiApiKeyTag.ownServer'] = 'google-key';
        backing.store['AiAssistEnabledTag'] = 'true';
        backing.store['AiTermsAcceptedTag'] = 'true';
      }

      test('an agreement from before sends nothing to Google', () async {
        await preMigration();

        expect(await storage.readSelection(), isNull);
        expect(await storage.isEnabled(), isFalse);
        expect(
          await storage.hasAcceptedTerms(
            provider: AiProvider.ownServer,
            endpoint: gemini,
          ),
          isFalse,
          reason: 'the dialog must show the paragraph naming Google again',
        );
        expect(
          await storage.hasAcceptedTerms(),
          isTrue,
          reason: 'nothing the user agreed to is deleted',
        );
      });

      test('agreeing over the Google paragraph turns it back on', () async {
        await preMigration();

        await storage.setTermsAccepted(true, endpoint: gemini);

        final selection = await storage.readSelection();
        expect(selection?.endpoint, '$gemini/chat/completions');
        expect(selection?.apiKey, 'google-key');
      });

      test('every other destination keeps the agreement it has', () async {
        await storage.setActiveProvider(AiProvider.ownServer);
        await storage.writeOwnServerConfiguration(
          endpoint: 'http://192.168.1.5:11434',
          model: 'gemma3:4b',
          provider: AiProvider.ownServer,
        );
        await storage.setTermsAccepted(true);

        expect(await storage.readSelection(), isNotNull);
        expect(
          await storage.hasAcceptedTerms(
            provider: AiProvider.ownServer,
            endpoint: 'http://192.168.1.5:11434',
          ),
          isTrue,
        );
      });

      test('withdrawing the agreement withdraws Google\'s too', () async {
        await preMigration();
        await storage.setTermsAccepted(true, endpoint: gemini);

        await storage.setTermsAccepted(false);
        await storage.setTermsAccepted(true);

        expect(await storage.readSelection(), isNull);
      });
    });

    test('removing the only credential withdraws it', () async {
      await storage.writeApiKey('sk-test', provider: AiProvider.anthropic);
      await storage.setTermsAccepted(true);

      await storage.clear(provider: AiProvider.anthropic);

      expect(
        await storage.hasAcceptedTerms(),
        isFalse,
        reason:
            'a recorded yes outlived every credential it authorised, and '
            'the next key would be stored without anyone being asked',
      );
    });

    test('removing one of two leaves it standing', () async {
      await storage.writeApiKey('sk-ant', provider: AiProvider.anthropic);
      await storage.writeApiKey('sk-oai', provider: AiProvider.openai);
      await storage.setTermsAccepted(true);

      await storage.clear(provider: AiProvider.openai);

      // Dropping one provider is not being done with the feature, and asking
      // again while a working credential is still on file would be asking
      // about a decision the user has not revisited.
      expect(await storage.hasAcceptedTerms(), isTrue);
    });

    test('a server the user runs counts as a credential', () async {
      // The one that is not a key. #755 generalised "has a key" to "is
      // usable" everywhere else; clear() was still asking the narrow
      // question, so removing the hosted key switched the feature off and —
      // once the agreement joined that block — would have withdrawn it too,
      // while a fully configured server was still there to use.
      await storage.writeOwnServerConfiguration(
        endpoint: 'http://192.168.1.5:11434',
        model: 'qwen3:8b',
        provider: AiProvider.ownServer,
      );
      await storage.writeApiKey('sk-oai', provider: AiProvider.openai);
      await storage.setTermsAccepted(true);

      await storage.clear(provider: AiProvider.openai);

      expect(
        await storage.hasAcceptedTerms(),
        isTrue,
        reason: 'the agreement was withdrawn while a usable provider remained',
      );
      expect(
        await storage.readEndpoint(provider: AiProvider.ownServer),
        isNotNull,
        reason: 'and that provider is still configured',
      );
    });

    test('removing the last one withdraws it even without a key', () async {
      await storage.writeOwnServerConfiguration(
        endpoint: 'http://192.168.1.5:11434',
        model: 'qwen3:8b',
        provider: AiProvider.ownServer,
      );
      await storage.setTermsAccepted(true);

      await storage.clear(provider: AiProvider.ownServer);

      expect(await storage.hasAcceptedTerms(), isFalse);
    });
  });
}
