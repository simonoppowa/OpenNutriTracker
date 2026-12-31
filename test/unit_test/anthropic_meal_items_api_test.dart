import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/features/add_meal/data/anthropic_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// How the direct Anthropic client reads `stop_reason`. The request it sends
/// and the items it reads are tested through the two interpreters.
///
/// Shapes and values from Anthropic's page on stop reasons:
/// https://platform.claude.com/docs/en/build-with-claude/handling-stop-reasons
void main() {
  String reply(String? stopReason, List<Map<String, Object?>> content) =>
      jsonEncode({
        'id': 'msg_1',
        'type': 'message',
        'role': 'assistant',
        'content': content,
        'stop_reason': stopReason,
        'stop_sequence': null,
      });

  Map<String, Object?> text(String text) => {'type': 'text', 'text': text};

  Map<String, Object?> call(Object? input) => {
    'type': 'tool_use',
    'id': 'toolu_1',
    'name': mealItemsToolName,
    'input': input,
  };

  const whole = {
    'items': [
      {'query': 'egg', 'quantity': 2},
    ],
  };

  Future<MealTextParseResult> send(String body) =>
      AnthropicMealItemsApi(
        MockClient((_) async => http.Response(body, 200)),
        () => 'test-key',
      ).requestItems(
        content: const MealTextContent('2 eggs and toast'),
        system: 'rules',
      );

  Matcher failsAs(MealInterpreterFailure failure) => throwsA(
    isA<MealInterpreterException>().having(
      (e) => e.failure,
      'failure',
      failure,
    ),
  );

  const lengthLimits = ['max_tokens', 'model_context_window_exceeded'];

  test('out of tokens before the tool call is cut off', () async {
    // `unsupported` told the user that the model can't read photos.
    for (final reason in lengthLimits) {
      for (final content in [
        <Map<String, Object?>>[],
        [text('Let me look')],
      ]) {
        await expectLater(
          send(reply(reason, content)),
          failsAs(MealInterpreterFailure.cutOff),
          reason: '$reason, $content',
        );
      }
    }
  });

  test('out of tokens inside the tool call is cut off', () async {
    // The input arrives as an object whether or not it was finished, so a
    // short list looks like a whole one: here the toast is missing, and
    // nothing on screen would say so.
    for (final reason in lengthLimits) {
      for (final input in [
        null,
        <String, Object?>{},
        {'items': <Object?>[]},
        whole,
      ]) {
        await expectLater(
          send(reply(reason, [call(input)])),
          failsAs(MealInterpreterFailure.cutOff),
          reason: '$reason, $input',
        );
      }
    }
  });

  test('a complete reply is used', () async {
    // `end_turn` and a missing reason too: only a documented early stop may
    // cost the user a reading.
    for (final reason in ['tool_use', 'end_turn', null]) {
      final result = await send(reply(reason, [call(whole)]));

      expect(result.items.single.query, 'egg', reason: '$reason');
    }
  });

  test('a refusal is about this request, not the model', () async {
    for (final content in [
      <Map<String, Object?>>[],
      [call(whole)],
    ]) {
      await expectLater(
        send(reply('refusal', content)),
        failsAs(MealInterpreterFailure.rejected),
        reason: '$content',
      );
    }
  });

  test('a finished reply in prose is still a refusal of the tool', () async {
    await expectLater(
      send(reply('end_turn', [text('You ate two eggs.')])),
      failsAs(MealInterpreterFailure.unsupported),
    );
  });
}
