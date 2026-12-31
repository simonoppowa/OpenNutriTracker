import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/ai_assist_summary.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/gemini_endpoint.dart';
import 'package:opennutritracker/features/add_meal/data/meal_items_api_factory.dart';
import 'package:opennutritracker/features/add_meal/data/openai_compatible_meal_items_api.dart';
import 'package:opennutritracker/generated/l10n.dart';

void main() {
  group('the paragraph that names where a user\'s data goes', () {
    test('every provider gets its own, and no two are the same', () {
      final s = lookupS(const Locale('en'));
      final byProvider = {
        for (final provider in AiProvider.values)
          provider: aiDisclosureFor(
            s,
            provider: provider,
            typedEndpoint: 'https://box.local:11434',
          ),
      };

      for (final entry in byProvider.entries) {
        expect(
          entry.value,
          isNotEmpty,
          reason: '${entry.key.name} has no paragraph, so enabling it would '
              'say nothing about where the data goes',
        );
      }
      // The collapse this test exists to prevent: an edit that hands two
      // providers the same sentence, naming the wrong company for one of them.
      expect(
        byProvider.values.toSet(),
        hasLength(AiProvider.values.length),
        reason: 'two providers share a paragraph, so one of them names a '
            'destination that is not where the data is going',
      );
    });

    test('every destination is told that photos go there too', () {
      final s = lookupS(const Locale('en'));
      for (final provider in AiProvider.values) {
        expect(
          aiDisclosureFor(
            s,
            provider: provider,
            typedEndpoint: 'https://box.local:11434',
          ),
          contains('photo'),
          // The own-server paragraphs named only the typed text, while the
          // camera is offered for that provider too once its photo probe
          // passes. An agreement that lists what leaves the device has to
          // list the photo, whichever destination is chosen.
          reason: '${provider.name} does not mention the photo it sends',
        );
      }
    });

    test('each hosted provider gets the paragraph written for it', () {
      final s = lookupS(const Locale('en'));
      expect(
        aiDisclosureFor(s, provider: AiProvider.anthropic),
        s.aiAssistDisclosureAnthropic,
      );
      expect(
        aiDisclosureFor(s, provider: AiProvider.openrouter),
        s.aiAssistDisclosureOpenRouter,
      );
      expect(
        aiDisclosureFor(s, provider: AiProvider.openai),
        s.aiAssistDisclosureOpenAI,
      );
    });

    test('a server the user runs is named by the address as typed', () {
      final s = lookupS(const Locale('en'));
      final secure = aiDisclosureFor(
        s,
        provider: AiProvider.ownServer,
        typedEndpoint: 'https://box.local:11434',
      );
      final plaintext = aiDisclosureFor(
        s,
        provider: AiProvider.ownServer,
        typedEndpoint: 'http://box.local:11434',
      );

      // #736: an address the user can check on sight, rather than "the server
      // you configured", which they cannot.
      expect(secure, contains('box.local:11434'));
      expect(plaintext, contains('box.local:11434'));
      // Whether the connection is encrypted is read off the scheme, and the
      // two cases must not read alike.
      expect(secure, isNot(equals(plaintext)));
    });

    test('it says nothing while there is no address to name', () {
      final s = lookupS(const Locale('en'));
      for (final typed in ['', '   ', 'ht']) {
        expect(
          aiDisclosureFor(
            s,
            provider: AiProvider.ownServer,
            typedEndpoint: typed,
          ),
          isEmpty,
          reason: 'a sentence naming nothing is worse than no sentence',
        );
      }
    });

    test('a credential pasted into the address never reaches the paragraph',
        () {
      final s = lookupS(const Locale('en'));
      final rendered = aiDisclosureFor(
        s,
        provider: AiProvider.ownServer,
        typedEndpoint: 'http://someone:hunter2@box.local:11434',
      );

      expect(
        rendered,
        isNot(contains('hunter2')),
        reason: 'the paragraph would be rendering the password on screen',
      );
      expect(rendered, contains('box.local:11434'));
    });
  });

  group('an address the app cannot attribute to anyone', () {
    // "Your own server" takes any address, and a company's hosted API is one
    // of them. The paragraph used to say "a server you run. No third party
    // receives it" for `https://api.mistral.ai`, on the screen that asks for
    // consent. Nothing in the app can tell who runs an address, so the
    // paragraph may not say.
    const addresses = {
      'https://api.mistral.ai/v1': 'api.mistral.ai',
      'https://llm.example.com/v1': 'llm.example.com',
      // Private does not mean the user's: a proxy at home can forward to a
      // company, and an office network has servers too.
      'https://192.168.1.5:8443': '192.168.1.5:8443',
      'http://192.168.1.5:11434': '192.168.1.5:11434',
      // Refused before anything is sent, but the paragraph follows the field
      // as it is typed, so it is on screen for this one too.
      'http://api.mistral.ai/v1': 'api.mistral.ai',
    };

    String disclosure(Locale locale, String typed) => aiDisclosureFor(
      lookupS(locale),
      provider: AiProvider.ownServer,
      typedEndpoint: typed,
    );

    for (final MapEntry(key: typed, value: host) in addresses.entries) {
      test('$typed is named, and nobody is ruled out as the recipient', () {
        final rendered = disclosure(const Locale('en'), typed);

        expect(rendered, contains('is sent to $host.'));
        expect(rendered, contains('photo'));
        expect(rendered.toLowerCase(), isNot(contains('no third party')));
        expect(rendered, isNot(contains('a server you run')));
        expect(rendered, contains('Whoever runs that server receives it'));
      });
    }

    test('the connection is described by its scheme', () {
      const en = Locale('en');
      const encrypted = 'The connection to it is encrypted.';
      const plaintext = 'the connection is not encrypted';
      for (final typed in addresses.keys) {
        final secure = typed.startsWith('https');
        final rendered = disclosure(en, typed);
        expect(rendered.contains(encrypted), secure, reason: typed);
        expect(rendered.contains(plaintext), !secure, reason: typed);
      }
    });

    test('a translated app does not keep the old claim either', () {
      // The old sentences were translated. Rewording them in place would
      // have left the other languages with the claim until Weblate caught
      // up; new keys show the English text until then. The phrases are the
      // old translations', checked in the languages quoted here only.
      const oldClaims = {
        'de': ['Niemand Drittes', 'den du selbst betreibst'],
        'es': ['Ningún tercero', 'un servidor que tú gestionas'],
      };
      for (final MapEntry(key: code, value: phrases) in oldClaims.entries) {
        for (final typed in addresses.keys) {
          final rendered = disclosure(Locale(code), typed);
          expect(rendered, isNotEmpty);
          for (final phrase in phrases) {
            expect(rendered, isNot(contains(phrase)), reason: '$code $typed');
          }
        }
      }
    });

    test('a half-typed address shows nothing', () {
      for (final typed in ['', '  ', 'h', 'https', 'https:', 'https://']) {
        expect(disclosure(const Locale('en'), typed), isEmpty, reason: typed);
      }
    });
  });

  group('Google\'s Gemini API reached as "your own server"', () {
    // #1257: the address is Google's hosted service, not a machine the user
    // runs, so "a server you run" and "No third party receives it" would be
    // false on the screen that asks for consent.
    const gemini =
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions';

    test('names Google, not a server the user runs', () {
      final s = lookupS(const Locale('en'));
      final rendered = aiDisclosureFor(
        s,
        provider: AiProvider.ownServer,
        typedEndpoint: gemini,
      );

      expect(
        rendered,
        s.aiAssistDisclosureOwnServerGemini(
          'generativelanguage.googleapis.com',
        ),
      );
      expect(rendered, contains('Google'));
      expect(rendered, contains('photo'));
      expect(rendered, isNot(contains('No third party')));
      expect(rendered, isNot(contains('a server you run.')));
    });

    test('however the host is capitalised or the address is typed', () {
      final s = lookupS(const Locale('en'));
      final expected = s.aiAssistDisclosureOwnServerGemini(
        'generativelanguage.googleapis.com',
      );
      for (final typed in [
        'https://GenerativeLanguage.GoogleApis.com/v1beta/openai/',
        '  https://generativelanguage.googleapis.com/v1beta/openai/  ',
        'https://generativelanguage.googleapis.com:443/v1beta/openai/',
      ]) {
        expect(
          aiDisclosureFor(
            s,
            provider: AiProvider.ownServer,
            typedEndpoint: typed,
          ),
          expected,
          reason: typed,
        );
      }
    });

    test('other hosts keep the own-server paragraph', () {
      final s = lookupS(const Locale('en'));
      for (final (typed, host) in [
        ('https://box.local:11434/v1', 'box.local:11434'),
        ('http://192.168.1.5:8080/v1', '192.168.1.5:8080'),
        (
          'https://generativelanguage.googleapis.com.example.org/v1',
          'generativelanguage.googleapis.com.example.org',
        ),
      ]) {
        final rendered = aiDisclosureFor(
          s,
          provider: AiProvider.ownServer,
          typedEndpoint: typed,
        );
        expect(rendered, contains('is sent to $host.'), reason: typed);
        expect(rendered, isNot(contains('Gemini')), reason: typed);
      }
    });

    test('the paragraph and the request agree on who is Google', () {
      // One check decides both, so a look-alike cannot get the Gemini
      // request shape while being described as the user's own machine, or
      // the reverse.
      expect(isGeminiEndpoint(Uri.parse(gemini)), isTrue);
      expect(
        ownServerToolChoice(Uri.parse(gemini)),
        ToolChoiceMode.namedFunction,
      );
      expect(
        isGeminiEndpoint(Uri.parse('https://googleapis.com/v1')),
        isFalse,
      );
    });

    test('the absolute form, with its root dot, is Google too', () {
      // DNS reaches Google either way, so the paragraph, the request shape
      // and the route completion all have to treat it as Google.
      const absolute =
          'https://generativelanguage.googleapis.com./v1beta/openai/';
      final s = lookupS(const Locale('en'));

      expect(isGeminiEndpoint(Uri.parse(absolute)), isTrue);
      expect(
        aiDisclosureFor(
          s,
          provider: AiProvider.ownServer,
          typedEndpoint: absolute,
        ),
        contains('Google'),
      );
      expect(
        AiCredentialStorage.resolveEndpoint(absolute).toString(),
        'https://generativelanguage.googleapis.com./v1beta/openai/chat/completions',
      );
      expect(
        isGeminiEndpoint(
          Uri.parse('https://generativelanguage.googleapis.com../v1'),
        ),
        isFalse,
        reason: 'one root dot, not any number of them',
      );
    });
  });
}
