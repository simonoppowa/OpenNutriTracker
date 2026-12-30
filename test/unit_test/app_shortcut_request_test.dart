import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/app_shortcut/app_shortcut_request.dart';

QuickAddShortcutRequest _quickAdd(Map<String, Object?> values) =>
    AppShortcutRequest.parse({'action': 'quickAdd', ...values})!
        as QuickAddShortcutRequest;

DescribeMealShortcutRequest _describe(Map<String, Object?> values) =>
    AppShortcutRequest.parse({'action': 'describeMeal', ...values})!
        as DescribeMealShortcutRequest;

/// #1414: what a shortcut hands over is checked before a form shows it.
void main() {
  test('good values arrive as given', () {
    final request = _quickAdd({
      'name': 'Bagel',
      'energyKcal': 350.5,
      'carbs': 48,
      'fat': 9.0,
      'protein': 0,
      'meal': 'lunch',
    });
    expect(request.name, 'Bagel');
    expect(request.energyKcal, 350.5);
    expect(request.carbs, 48);
    expect(request.fat, 9);
    expect(request.protein, 0);
    expect(request.meal, IntakeTypeEntity.lunch);
    expect(request.hasUnusedValues, isFalse);
  });

  test('missing values stay empty and are not reported', () {
    final quickAdd = _quickAdd({});
    expect(quickAdd.name, '');
    expect(quickAdd.energyKcal, isNull);
    expect(quickAdd.meal, isNull);
    expect(quickAdd.hasUnusedValues, isFalse);

    final describe = _describe({'text': '  \n ', 'meal': null});
    expect(describe.text, '');
    expect(describe.meal, isNull);
    expect(describe.hasUnusedValues, isFalse);
  });

  for (final (label, value) in <(String, Object)>[
    ('negative', -1.0),
    ('zero, which the form cannot log', 0),
    ('NaN', double.nan),
    ('infinite', double.infinity),
    ('huge', 1e300),
    ('just over the limit', 20000.01),
    ('text', '350'),
    ('a bool', true),
  ]) {
    test('an energy that is $label is left out and reported', () {
      final request = _quickAdd({
        'name': 'Bagel',
        'energyKcal': value,
        'carbs': 48,
      });
      expect(request.energyKcal, isNull);
      expect(request.unusedValues, {'energyKcal'});
      expect(request.name, 'Bagel');
      expect(request.carbs, 48);
    });
  }

  test('each macro has its own limit', () {
    for (final key in ['carbs', 'fat', 'protein']) {
      expect(_quickAdd({key: 5000}).hasUnusedValues, isFalse, reason: key);
      for (final value in [5001, -0.5, double.nan, '12']) {
        final bad = _quickAdd({key: value});
        expect(bad.unusedValues, {key}, reason: '$key $value');
        expect([bad.carbs, bad.fat, bad.protein], everyElement(isNull));
      }
    }
    expect(_quickAdd({'energyKcal': 20000}).energyKcal, 20000);
  });

  test('an unknown meal is reported, so the suggested one gets checked', () {
    for (final meal in <Object>['brunch', 'Lunch', 'extra:supper', '', 2]) {
      final request = _describe({'text': 'toast', 'meal': meal});
      expect(request.meal, isNull, reason: '$meal');
      expect(request.hasUnusedValues, isTrue, reason: '$meal');
    }
  });

  test('every value that could not be used is named', () {
    final request = _quickAdd({
      'name': 'a' * 201,
      'energyKcal': -1,
      'carbs': 48,
      'fat': double.nan,
      'protein': 1e9,
      'meal': 'brunch',
    });
    expect(request.unusedValues, {
      'name',
      'energyKcal',
      'fat',
      'protein',
      'meal',
    });
    expect(request.name, 'a' * 200);
    expect(request.carbs, 48);
  });

  test('long texts are cut and reported, without splitting a character', () {
    final name = _quickAdd({'name': '🥯' * 5000});
    expect(name.name, '🥯' * 200);
    expect(name.hasUnusedValues, isTrue);

    final text = _describe({'text': 'a' * 1000000});
    expect(text.text.length, 1000);
    expect(text.hasUnusedValues, isTrue);

    expect(_describe({'text': 'a' * 1000}).hasUnusedValues, isFalse);
    // 200 characters of two code units each still fit.
    expect(_quickAdd({'name': '🥯' * 200}).hasUnusedValues, isFalse);
  });

  test('control characters go; line breaks stay only in a description', () {
    expect(
      _quickAdd({'name': ' Egg\n\tand\u0000 toast '}).name,
      'Egg and toast',
    );
    expect(
      _describe({'text': '2 eggs\n1 toast\u0007\twith jam'}).text,
      '2 eggs\n1 toast  with jam',
    );
  });

  test('a text that is not text is left out and reported', () {
    expect(_quickAdd({'name': 12}).name, '');
    expect(_quickAdd({'name': 12}).hasUnusedValues, isTrue);
  });

  test('anything that is not a known request is ignored', () {
    for (final raw in <Object?>[
      null,
      'quickAdd',
      <Object?>[],
      <Object?, Object?>{},
      {'action': 'deleteEverything'},
      {'action': 1},
    ]) {
      expect(AppShortcutRequest.parse(raw), isNull, reason: '$raw');
    }
  });

  // Nothing else ties the two languages together: a renamed key would only
  // leave a field empty on a phone.
  test('the Swift actions send what is read here', () {
    final swift = File('ios/Runner/AppShortcuts.swift').readAsStringSync();
    final dart = [
      File('lib/core/utils/app_shortcut/app_shortcut_channel.dart'),
      File('lib/core/utils/app_shortcut/app_shortcut_request.dart'),
    ].map((file) => file.readAsStringSync()).join();

    final names = [
      'com.opennutritracker/app_shortcuts',
      'takePendingRequests',
      'requestArrived',
      'action',
      'quickAdd',
      'describeMeal',
      'name',
      'energyKcal',
      'carbs',
      'fat',
      'protein',
      'text',
      'meal',
    ];
    for (final name in names) {
      expect(swift, contains('"$name"'), reason: 'Swift: $name');
      expect(dart, contains("'$name'"), reason: 'Dart: $name');
    }

    // The form converts to kJ by itself, so the action must ask for kcal.
    expect(swift, contains('title: "Energy (kcal)"'));
    expect(swift, contains('description: "Always in kcal.'));

    final meals = RegExp(r'case (\w+(?:, \w+)+)').firstMatch(swift)![1]!;
    expect(meals.split(', '), IntakeTypeEntity.values.map((e) => e.key));

    final limits = RegExp(r'inclusiveRange: \((\d+), ([\d_]+)\)')
        .allMatches(swift)
        .map(
          (match) => (
            double.parse(match[1]!),
            double.parse(match[2]!.replaceAll('_', '')),
          ),
        );
    expect(limits, [
      (AppShortcutRequest.minEnergyKcal, AppShortcutRequest.maxEnergyKcal),
      for (var i = 0; i < 3; i++) (0.0, AppShortcutRequest.maxMacroGrams),
    ]);
  });
}
