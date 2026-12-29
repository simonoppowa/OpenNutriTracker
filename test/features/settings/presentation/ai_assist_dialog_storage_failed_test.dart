import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/ai_model_list_api.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/ai_assist_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/failing_secure_storage.dart';
import '../../../helpers/test_l10n.dart';

const _ownServer = {
  'AiProviderTag': 'ownServer',
  'AiEndpointTag.ownServer': 'http://192.168.1.5:11434/v1/chat/completions',
  'AiModelTag.ownServer': 'gemma3:4b',
  'AiApiKeyTag.ownServer': 'sk-test',
  'AiAssistEnabledTag': 'true',
  'AiTermsAcceptedTag': 'true',
};

void main() {
  Future<void> open(
    WidgetTester tester,
    FailingSecureStorage backing, {
    AiModelListApi? modelList,
  }) async {
    final storage = AiCredentialStorage(backing);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  AiAssistDialog.show(context, storage, modelList: modelList),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('says the settings could not be read, and Cancel closes', (
    tester,
  ) async {
    final backing = FailingSecureStorage(storedAnthropicKey, failingReads: -1);
    await open(tester, backing);

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text(l10nEn.aiAssistLoadFailedLabel), findsOneWidget);
    expect(find.text(l10nEn.dialogOKLabel), findsNothing);

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AiAssistDialog), findsNothing);
    expect(backing.changes, isEmpty);
    expect(backing.store, storedAnthropicKey);
  });

  testWidgets('the back button closes it too', (tester) async {
    final backing = FailingSecureStorage(storedAnthropicKey, failingReads: -1);
    await open(tester, backing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AiAssistDialog), findsNothing);
    expect(backing.changes, isEmpty);
  });

  testWidgets('one failed read, then opening it again works', (tester) async {
    // The first read is the one Cancel puts back. With only that one lost, a
    // form would let the user switch provider with no way to undo it (#848).
    final backing = FailingSecureStorage(storedAnthropicKey, failingReads: 1);
    await open(tester, backing);
    expect(find.text(l10nEn.aiAssistLoadFailedLabel), findsOneWidget);

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(backing.changes, isEmpty);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.aiAssistLoadFailedLabel), findsNothing);
    expect(find.text(l10nEn.aiAssistProviderLabel), findsOneWidget);
  });

  testWidgets('a provider switch whose reload fails can be cancelled', (
    tester,
  ) async {
    final backing = FailingSecureStorage({
      ...storedAnthropicKey,
      'AiProviderTag': 'anthropic',
    });
    await open(tester, backing);

    backing.failingReads = -1;
    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.aiAssistLoadFailedLabel), findsOneWidget);
    expect(find.text(l10nEn.dialogOKLabel), findsNothing);

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AiAssistDialog), findsNothing);
    expect(backing.store['AiProviderTag'], 'anthropic');
    expect(backing.store['AiApiKeyTag.anthropic'], 'sk-test');
  });

  testWidgets(
    'a switch that can be read replaces the message of the one before '
    'it',
    (tester) async {
      final backing = FailingSecureStorage({
        ...storedAnthropicKey,
        'AiProviderTag': 'anthropic',
      });
      await open(tester, backing);

      // OpenAI is still being read when OpenRouter is chosen, and its read
      // fails before the one for OpenRouter starts.
      final read = backing.gate = Completer<void>();
      await tester.tap(find.text('OpenAI'));
      await tester.pump();
      final write = backing.writeGate = Completer<void>();
      await tester.tap(find.text('OpenRouter'));
      await tester.pump();
      backing.failingReads = 1;
      read.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.aiAssistLoadFailedLabel), findsOneWidget);

      write.complete();
      await tester.pumpAndSettle();
      expect(backing.store['AiProviderTag'], 'openrouter');
      expect(find.text(l10nEn.aiAssistLoadFailedLabel), findsNothing);
      expect(find.text(l10nEn.aiAssistProviderLabel), findsOneWidget);
    },
  );

  testWidgets('Load models asks without the key when it cannot be read', (
    tester,
  ) async {
    final authorizations = <String?>[];
    final backing = FailingSecureStorage(_ownServer);
    await open(
      tester,
      backing,
      modelList: AiModelListApi(
        client: MockClient((request) async {
          authorizations.add(request.headers['authorization']);
          return http.Response(
            jsonEncode({
              'object': 'list',
              'data': [
                {'id': 'gemma3:4b', 'object': 'model'},
              ],
            }),
            200,
          );
        }),
      ),
    );

    backing
      ..failingKey = 'AiApiKeyTag.ownServer'
      ..failingReads = -1;
    final button = find.text(l10nEn.aiAssistLoadModelsLabel);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(authorizations, [null]);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('gemma3:4b'), findsWidgets);
    expect(backing.changes, isEmpty);
  });
}
