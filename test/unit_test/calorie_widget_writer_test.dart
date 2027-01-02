import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/utils/app_locale.dart';
import 'package:opennutritracker/core/utils/locale_provider.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/core/utils/widget/streak_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_snapshot.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart'
    show NutrientPanelKeys;
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('home_widget');
  late Map<String, Object?> stored;
  late List<String> calls;
  late Set<String> groups;
  late List<MapEntry<String, Object?>> saves;
  late List<Map<Object?, Object?>> updates;
  String? failOn;
  String? failUpdateOf;

  setUp(() {
    stored = {};
    saves = [];
    failOn = null;
    failUpdateOf = null;
    updates = [];
    calls = [];
    groups = {};
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.opennutritracker.ont.opennutritracker',
      version: '2.4.0',
      buildNumber: '66',
      buildSignature: '',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'updateWidget') {
            final update = (call.arguments as Map<Object?, Object?>?) ?? {};
            updates.add(update);
            if (failUpdateOf != null && update['ios'] == failUpdateOf) {
              throw PlatformException(code: 'no-such-widget');
            }
          }
          final args = call.arguments as Map<Object?, Object?>?;
          groups.addAll(
            [args?['appGroupId'], args?['groupId']].whereType<String>(),
          );
          switch (call.method) {
            case 'saveWidgetData':
              final id = args!['id'] as String;
              final data = args['data'];
              if (id == failOn) {
                throw PlatformException(code: 'write-failed');
              }
              saves.add(MapEntry(id, data));
              if (data == null) {
                stored.remove(id);
              } else {
                stored[id] = data;
              }
              return true;
            case 'getWidgetData':
              return stored[args!['id']];
            default:
              return true;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  final snapshot = CalorieWidgetSnapshot.fromHome(
    consumedKcal: 180,
    goalKcal: 2000,
    offsetMinutes: 0,
    now: DateTime(2026, 9, 23, 13, 0),
  );
  final german = CalorieWidgetLabels.of(lookupS(const Locale('de')), snapshot);

  const snapshotKey = CalorieWidgetSnapshot.storageKey;
  const labelsKey = CalorieWidgetLabels.storageKey;

  test('a snapshot is one stored value, with the labels for its figures', () async {
    final store = HomeWidgetCalorieStore();

    await store.write(snapshot, german);

    expect(stored, {
      labelsKey: german.encodeLanguage(),
      snapshotKey: snapshot.encode(german),
    });
    expect(
      saves.where((save) => save.key == snapshotKey),
      hasLength(1),
      reason: 'one platform call, so the extension never reads half of it',
    );
    expect(jsonDecode(stored[snapshotKey]! as String), {
      'hasData': true,
      'day': '2026-09-23',
      'offsetMinutes': 0,
      'consumed': 180,
      'goal': 2000,
      'labels': german.figureJson(),
    });
  });

  test('a snapshot with macros keeps the ring keys and adds the rows', () async {
    // Older readers (the iOS extension today) decode only the keys they
    // know, so the macros travel as an addition, never a reshape.
    final store = HomeWidgetCalorieStore();
    final withMacros = CalorieWidgetSnapshot.fromHome(
      consumedKcal: 180,
      goalKcal: 2000,
      offsetMinutes: 0,
      now: DateTime(2026, 9, 23, 13, 0),
      macros: const CalorieWidgetMacros(
        proteinIntakeG: 9,
        proteinGoalG: 75,
        carbsIntakeG: 20,
        carbsGoalG: 300,
        fatsIntakeG: 4,
        fatsGoalG: 67,
      ),
    );

    await store.write(withMacros, german);

    expect(jsonDecode(stored[snapshotKey]! as String), {
      'hasData': true,
      'day': '2026-09-23',
      'offsetMinutes': 0,
      'consumed': 180,
      'goal': 2000,
      'macros': {
        'protein': {'g': 9, 'goalG': 75},
        'carbs': {'g': 20, 'goalG': 300},
        'fat': {'g': 4, 'goalG': 67},
      },
      'labels': german.figureJson(),
    });

    // A language change rewrites only the labels around the figures; the
    // macro rows survive untouched.
    await store.relabel(lookupS(const Locale('en')));
    expect(jsonDecode(stored[snapshotKey]! as String)['macros'], {
      'protein': {'g': 9, 'goalG': 75},
      'carbs': {'g': 20, 'goalG': 300},
      'fat': {'g': 4, 'goalG': 67},
    });
  });

  test('a write tells the Android provider to re-read as well', () async {
    final store = HomeWidgetCalorieStore();

    await store.write(snapshot, german);
    updates.clear();

    await store.clear();

    // A placed Android widget drops the figures the same moment the
    // extension does.
    // The qualified name is identical for both flavours, so a develop
    // install reaches its own provider without the suffix problem.
    expect(
      updates.first['qualifiedAndroidName'],
      CalorieWidgetSnapshot.androidWidgetQualifiedName,
    );
    expect(updates.first['ios'], CalorieWidgetSnapshot.iosWidgetKind);
  });

  void onPlatform(TargetPlatform platform) {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
  }

  final allKinds = [
    CalorieWidgetSnapshot.iosWidgetKind,
    CalorieWidgetSnapshot.nutritionRowIosWidgetKind,
    CalorieWidgetSnapshot.macrosSmallIosWidgetKind,
    CalorieWidgetSnapshot.waterSmallIosWidgetKind,
  ];

  test('a write reloads every iOS widget kind, existing ones first', () async {
    onPlatform(TargetPlatform.iOS);
    final store = HomeWidgetCalorieStore();

    await store.write(snapshot, german);

    expect(updates.map((args) => args['ios']), allKinds);
    expect(allKinds, [
      'CalorieProgressWidget',
      'NutritionRowWidget',
      'MacrosSmallWidget',
      'WaterSmallWidget',
    ]);
  });

  test('a clear and a relabel reload every iOS widget kind too', () async {
    onPlatform(TargetPlatform.iOS);
    final store = HomeWidgetCalorieStore();
    await store.write(snapshot, german);

    updates.clear();
    await store.clear();
    expect(updates.map((args) => args['ios']), allKinds);

    updates.clear();
    await store.relabel(lookupS(const Locale('en')));
    expect(updates.map((args) => args['ios']), allKinds);
  });

  test('on Android a write reloads the calorie widget once', () async {
    onPlatform(TargetPlatform.android);
    final store = HomeWidgetCalorieStore();

    await store.write(snapshot, german);

    expect(updates, hasLength(1));
    expect(
      updates.single['qualifiedAndroidName'],
      CalorieWidgetSnapshot.androidWidgetQualifiedName,
    );
  });

  test('only the ring widget names the Android provider', () async {
    onPlatform(TargetPlatform.iOS);
    final store = HomeWidgetCalorieStore();

    await store.write(snapshot, german);

    expect(updates.map((args) => args['qualifiedAndroidName']).toList(), [
      CalorieWidgetSnapshot.androidWidgetQualifiedName,
      null,
      null,
      null,
    ]);
  });

  test('a reload that fails does not stop the other one', () async {
    onPlatform(TargetPlatform.iOS);
    // The extension may not carry one of the kinds, for example an older
    // build still on a device.
    final store = HomeWidgetCalorieStore();
    failUpdateOf = CalorieWidgetSnapshot.iosWidgetKind;

    await store.write(snapshot, german);

    expect(updates, hasLength(allKinds.length));
    expect(stored[snapshotKey], snapshot.encode(german));
  });

  test('each small widget kind can fail alone, losing nothing', () async {
    onPlatform(TargetPlatform.iOS);
    for (final kind in allKinds.skip(1)) {
      updates.clear();
      failUpdateOf = kind;
      final store = HomeWidgetCalorieStore();

      await store.write(snapshot, german);

      expect(updates, hasLength(allKinds.length), reason: kind);
      expect(stored[snapshotKey], snapshot.encode(german), reason: kind);
    }
  });

  test('a failing second reload is swallowed like the first', () async {
    onPlatform(TargetPlatform.iOS);
    final store = HomeWidgetCalorieStore();
    failUpdateOf = CalorieWidgetSnapshot.nutritionRowIosWidgetKind;

    await store.write(snapshot, german);

    expect(stored[snapshotKey], snapshot.encode(german));
  });

  test('a snapshot with water keeps it, and relabel rebuilds the row '
      'sentence from the stored figures', () async {
    final store = HomeWidgetCalorieStore();
    final full = CalorieWidgetSnapshot.fromHome(
      consumedKcal: 180,
      goalKcal: 2000,
      offsetMinutes: 0,
      now: DateTime(2026, 9, 23, 13, 0),
      macros: const CalorieWidgetMacros(
        proteinIntakeG: 9,
        proteinGoalG: 75,
        carbsIntakeG: 20,
        carbsGoalG: 300,
        fatsIntakeG: 4,
        fatsGoalG: 67,
      ),
      water: const CalorieWidgetWater(intakeMl: 750, goalMl: 1900),
    );
    final english = CalorieWidgetLabels.of(lookupS(const Locale('en')), full);

    await store.write(full, english);
    var decoded = jsonDecode(stored[snapshotKey]! as String);
    expect(decoded['water'], {'ml': 750, 'goalMl': 1900});
    expect(
      decoded['labels']['rowAccessibility'],
      contains('Water 750 of 1900'),
    );

    await store.relabel(lookupS(const Locale('de')));

    decoded = jsonDecode(stored[snapshotKey]! as String);
    expect(decoded['water'], {'ml': 750, 'goalMl': 1900});
    expect(
      decoded['labels'],
      CalorieWidgetLabels.of(lookupS(const Locale('de')), full).figureJson(),
    );
  });

  test('nutrients are kept by a relabel, and their sentences are '
      'rewritten in the new language', () async {
    final store = HomeWidgetCalorieStore();
    final withNutrients = CalorieWidgetSnapshot.fromHome(
      consumedKcal: 180,
      goalKcal: 2000,
      offsetMinutes: 0,
      now: DateTime(2026, 9, 23, 13, 0),
      macros: const CalorieWidgetMacros(
        proteinIntakeG: 9,
        proteinGoalG: 75,
        carbsIntakeG: 20,
        carbsGoalG: 300,
        fatsIntakeG: 4,
        fatsGoalG: 67,
      ),
      water: const CalorieWidgetWater(intakeMl: 750, goalMl: 1900),
      nutrients: const [
        CalorieWidgetNutrient(id: 'fiber', consumed: 12.5, goal: 30, unit: 'g'),
        CalorieWidgetNutrient(id: 'sodium', consumed: 800, unit: 'mg'),
      ],
    );
    final english = CalorieWidgetLabels.of(
      lookupS(const Locale('en')),
      withNutrients,
    );

    await store.write(withNutrients, english);
    var decoded = jsonDecode(stored[snapshotKey]! as String);
    expect(decoded['nutrients'], [
      {'id': 'fiber', 'consumed': 12.5, 'goal': 30.0, 'unit': 'g'},
      {'id': 'sodium', 'consumed': 800.0, 'unit': 'mg'},
    ]);
    expect(decoded['labels']['nutrients']['fiber'], {
      'value': '12.5',
      'goal': 'of 30',
      'accessibility': 'fiber: 12.5 g of 30 g',
    });

    await store.relabel(lookupS(const Locale('de')));

    final germanLabels = CalorieWidgetLabels.of(
      lookupS(const Locale('de')),
      withNutrients,
    );
    decoded = jsonDecode(stored[snapshotKey]! as String);
    expect(decoded['nutrients'], hasLength(2));
    expect(decoded['labels'], germanLabels.figureJson());
    expect(stored[labelsKey], germanLabels.encodeLanguage());
    expect(jsonDecode(stored[labelsKey]! as String)['nutrients'][4], {
      'id': 'fiber',
      'name': lookupS(const Locale('de')).fiberLabel,
    });
  });

  test('a write carries the names for the picker, one value', () async {
    final store = HomeWidgetCalorieStore();

    await store.write(snapshot, german);

    final names = jsonDecode(stored[labelsKey]! as String)['nutrients'];
    expect(names, hasLength(4 + NutrientPanelKeys.all.length));
    expect(names.first, {'id': 'calories', 'name': german.title});
  });

  test('relabel on an older snapshot adds no row sentence', () async {
    // Written by an app that knew neither macros nor water.
    final store = HomeWidgetCalorieStore();
    await store.write(snapshot, german);

    await store.relabel(lookupS(const Locale('en')));

    final labels = jsonDecode(stored[snapshotKey]! as String)['labels'];
    expect(labels.containsKey('rowAccessibility'), isFalse);
  });

  test('clear removes the figures and keeps the translated labels', () async {
    final store = HomeWidgetCalorieStore();
    await store.write(snapshot, german);

    await store.clear();

    // The placeholder a wipe leads to stays in German rather than falling
    // back to the extension's English until onboarding writes again.
    expect(stored, {labelsKey: german.encodeLanguage()});
  });

  test('a write that fails leaves the previous snapshot whole', () async {
    // Yesterday's snapshot must not be read with today's day id and half
    // of today's figures.
    final store = HomeWidgetCalorieStore();
    await store.write(snapshot, german);
    final today = CalorieWidgetSnapshot.fromHome(
      consumedKcal: 640,
      goalKcal: 2100,
      offsetMinutes: 0,
      now: DateTime(2026, 9, 24, 9, 0),
    );
    failOn = snapshotKey;

    await expectLater(
      store.write(today, german),
      throwsA(isA<PlatformException>()),
    );

    expect(stored[snapshotKey], snapshot.encode(german));
  });

  test('a write read before a clear is dropped, a fresh one is not', () async {
    // Home read the outgoing profile's totals, then a profile switch or
    // delete-all cleared the widget before Home published them.
    final store = HomeWidgetCalorieStore();
    final readAt = store.generation;
    await store.clear();

    await store.write(snapshot, german, generation: readAt);
    expect(stored.keys, isNot(contains(snapshotKey)));

    await store.write(snapshot, german, generation: store.generation);
    expect(stored[snapshotKey], snapshot.encode(german));
  });

  test('a write and a clear issued together leave no figures', () async {
    // They run one at a time, so the clear cannot land between the write's
    // two values.
    final store = HomeWidgetCalorieStore();
    await Future.wait([
      store.write(snapshot, german, generation: store.generation),
      store.clear(),
    ]);

    expect(stored.keys, isNot(contains(snapshotKey)));
  });

  test('clear reloads the iOS widget so it drops the old figures', () async {
    final store = HomeWidgetCalorieStore();
    await store.write(snapshot, german);
    calls.clear();

    await store.clear();

    expect(stored.keys, [labelsKey]);
    expect(calls.first, 'setAppGroupId');
    expect(calls.last, 'updateWidget');
  });

  group('the App Group follows the flavour', () {
    test('the App Store bundle id gets the production group', () {
      expect(
        CalorieWidgetSnapshot.appGroupIdFor(
          'com.opennutritracker.ont.opennutritracker',
        ),
        'group.com.opennutritracker.ont.opennutritracker',
      );
    });

    test('the develop bundle id gets a group of its own', () {
      expect(
        CalorieWidgetSnapshot.appGroupIdFor(
          'com.opennutritracker.ont.opennutritracker.develop',
        ),
        'group.com.opennutritracker.ont.opennutritracker.develop',
      );
    });

    test('a develop install never touches the production group', () async {
      // `just dev_seed` next to the App Store build: its demo figures and
      // its wipe must stay in the develop group.
      final store = HomeWidgetCalorieStore(
        bundleId: () async =>
            'com.opennutritracker.ont.opennutritracker.develop',
      );

      await store.write(snapshot, german);
      await store.clear();
      await store.relabel(lookupS(const Locale('de')));

      expect(groups, {CalorieWidgetSnapshot.developAppGroupId});
    });

    test('by default the group comes from the running bundle id', () async {
      final store = HomeWidgetCalorieStore();

      await store.write(snapshot, german);

      expect(groups, {CalorieWidgetSnapshot.appGroupId});
    });
  });

  group('a language change', () {
    tearDown(AppLocale.reset);

    final english = CalorieWidgetLabels.of(
      lookupS(const Locale('en')),
      snapshot,
    );

    test('relabel translates the labels around the stored figures', () async {
      final store = HomeWidgetCalorieStore();
      await store.write(snapshot, english);
      calls.clear();

      await store.relabel(lookupS(const Locale('de')));

      expect(stored, {
        labelsKey: german.encodeLanguage(),
        snapshotKey: snapshot.encode(german),
        StreakWidgetSnapshot.labelsStorageKey:
            StreakWidgetSnapshot.encodeLabels(lookupS(const Locale('de'))),
        WaterWidgetSnapshot.labelsStorageKey: WaterWidgetSnapshot.encodeLabels(
          lookupS(const Locale('de')),
        ),
      });
      expect(calls.last, 'updateWidget');
    });

    test('no hidden figure is stored, in a number or in a sentence, and '
        'the rest is (#1312)', () async {
      final store = HomeWidgetCalorieStore();
      final hidden = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 777,
        goalKcal: 2222,
        offsetMinutes: 0,
        shown: const ShownNutrients.ofSwitch(false),
        macros: const CalorieWidgetMacros(
          proteinIntakeG: 91,
          proteinGoalG: 75,
          carbsIntakeG: 333,
          carbsGoalG: 444,
          fatsIntakeG: 555,
          fatsGoalG: 66,
        ),
        water: const CalorieWidgetWater(intakeMl: 750, goalMl: 1900),
        nutrients: const [
          CalorieWidgetNutrient(id: 'fiber', consumed: 12, goal: 30, unit: 'g'),
        ],
      );
      final en = lookupS(const Locale('en'));
      final de = lookupS(const Locale('de'));

      void expectStored(S s) {
        final all = stored.values.join();
        for (final figure in ['777', '2222', '333', '444', '555', '66']) {
          expect(all, isNot(contains(figure)), reason: '$figure in $all');
        }
        final json = jsonDecode(stored[snapshotKey]! as String) as Map;
        final labels = json['labels'] as Map;
        expect((labels['nutrients'] as Map).keys, ['fiber', 'protein']);
        final protein = labels['nutrients']['protein']['accessibility'];
        expect(protein, contains('91'));
        expect(labels['macrosAccessibility'], protein);
        expect(labels['waterAccessibility'], contains('750'));
        expect(
          labels['rowAccessibility'],
          '$protein ${labels['waterAccessibility']}',
        );
        final language = jsonDecode(stored[labelsKey]! as String) as Map;
        expect(language['openApp'], s.calorieWidgetHiddenHint);
        expect(language['openAppHint'], s.calorieWidgetOpenAppHint);
      }

      await store.write(hidden, CalorieWidgetLabels.of(en, hidden));
      expectStored(en);

      await store.relabel(de);
      expectStored(de);
    });

    test('one hidden macro is in no number, sentence or list, and the rest is '
        '(#1312)', () async {
      final store = HomeWidgetCalorieStore();
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 777,
        goalKcal: 2222,
        offsetMinutes: 0,
        shown: const ShownNutrients(carbs: false),
        macros: const CalorieWidgetMacros(
          proteinIntakeG: 91,
          proteinGoalG: 75,
          carbsIntakeG: 333,
          carbsGoalG: 222,
          fatsIntakeG: 55,
          fatsGoalG: 66,
        ),
        water: const CalorieWidgetWater(intakeMl: 750, goalMl: 1900),
      );
      final en = lookupS(const Locale('en'));
      final de = lookupS(const Locale('de'));

      void expectStored(S s) {
        final json = jsonDecode(stored[snapshotKey]! as String) as Map;
        final labels = json['labels'] as Map;
        expect(jsonEncode(json), isNot(contains('333')));
        expect(jsonEncode(json), isNot(contains(s.carbsLabel)));
        expect((labels['nutrients'] as Map).keys, ['protein', 'fat']);
        final row = labels['rowAccessibility'] as String;
        for (final figure in ['777', '91', '55', '750']) {
          expect(row, contains(figure));
        }
        expect(labels['macrosAccessibility'], contains('55'));
        final language = jsonDecode(stored[labelsKey]! as String) as Map;
        expect(language['hidden'], ['carbs']);
        // The calories are there, so nothing says that they are hidden.
        expect(language['title'], s.trendsCaloriesLabel);
        expect(language['openApp'], s.calorieWidgetOpenAppHint);
      }

      await store.write(snapshot, CalorieWidgetLabels.of(en, snapshot));
      expectStored(en);
      await store.relabel(de);
      expectStored(de);
    });

    test('with calories alone the row sentence still says the water (#1312)',
        () {
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 777,
        goalKcal: 2222,
        offsetMinutes: 0,
        shown: const ShownNutrients(carbs: false, fat: false, protein: false),
        macros: const CalorieWidgetMacros(
          proteinIntakeG: 91,
          proteinGoalG: 75,
          carbsIntakeG: 333,
          carbsGoalG: 444,
          fatsIntakeG: 555,
          fatsGoalG: 66,
        ),
        water: const CalorieWidgetWater(intakeMl: 750, goalMl: 1900),
      );
      final labels = CalorieWidgetLabels.of(
        lookupS(const Locale('en')),
        snapshot,
      );

      expect(labels.rowAccessibility, allOf(contains('777'), contains('750')));
      expect(labels.macrosAccessibility, isEmpty);
      expect(labels.nutrientFigures, isEmpty);
    });

    test('a language change after the update keeps hidden what the older app '
        'had hidden (#1312)', () async {
      final store = HomeWidgetCalorieStore();
      stored[labelsKey] = jsonEncode({'title': 'x', 'figuresHidden': true});

      await store.relabel(lookupS(const Locale('de')));

      final language = jsonDecode(stored[labelsKey]! as String) as Map;
      expect(language['hidden'], ['calories', 'carbs', 'fat']);
      expect(
        language['openApp'],
        lookupS(const Locale('de')).calorieWidgetHiddenHint,
      );
    });

    test('relabel keeps hidden figures and the neutral title (#1312)', () async {
      final store = HomeWidgetCalorieStore();
      final hidden = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 777,
        goalKcal: 2222,
        offsetMinutes: 0,
        shown: const ShownNutrients.ofSwitch(false),
      );
      final en = lookupS(const Locale('en'));
      final de = lookupS(const Locale('de'));
      await store.write(hidden, CalorieWidgetLabels.of(en, hidden));

      await store.relabel(de);

      final all = stored.values.join();
      expect(all, isNot(contains('777')));
      expect(all, isNot(contains('2222')));
      expect(jsonDecode(stored[labelsKey]! as String)['title'], de.appTitle);

      // A profile switch or reset wipes the figures, not the setting.
      await store.clear();
      await store.relabel(en);
      final labels = jsonDecode(stored[labelsKey]! as String) as Map;
      expect(labels['title'], en.appTitle);
      expect(labels['openApp'], en.calorieWidgetHiddenHint);

      // Shown again, the next write brings the usual labels back.
      final shown = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 777,
        goalKcal: 2222,
        offsetMinutes: 0,
      );
      await store.write(shown, CalorieWidgetLabels.of(en, shown));
      await store.relabel(de);
      final after = jsonDecode(stored[labelsKey]! as String) as Map;
      expect(after['title'], de.trendsCaloriesLabel);
      expect(after['openApp'], de.calorieWidgetOpenAppHint);
    });

    test('relabel after a wipe writes no figure labels', () async {
      final store = HomeWidgetCalorieStore();
      await store.write(snapshot, english);
      await store.clear();

      await store.relabel(lookupS(const Locale('de')));

      expect(stored, {
        labelsKey: german.encodeLanguage(),
        StreakWidgetSnapshot.labelsStorageKey:
            StreakWidgetSnapshot.encodeLabels(lookupS(const Locale('de'))),
        WaterWidgetSnapshot.labelsStorageKey: WaterWidgetSnapshot.encodeLabels(
          lookupS(const Locale('de')),
        ),
      });
    });

    test('the language picker relabels the widget', () async {
      final store = _RecordingStore();
      final provider = LocaleProvider(
        locale: const Locale('en'),
        calorieWidgetStore: store,
      );
      expect(store.relabelled, isEmpty, reason: 'start-up leaves it to Home');

      provider.updateLocale(const Locale('de'));
      await pumpEventQueue();

      expect(store.relabelled.single.trendsCaloriesLabel, german.title);
    });

    test('a device language change relabels it under System default', () async {
      final store = _RecordingStore();
      final provider = LocaleProvider(calorieWidgetStore: store);

      provider.systemLocalesChanged();
      await pumpEventQueue();
      expect(store.relabelled, hasLength(1));

      provider.updateLocale(const Locale('de'));
      await pumpEventQueue();
      provider.systemLocalesChanged();
      await pumpEventQueue();
      expect(
        store.relabelled,
        hasLength(2),
        reason: 'a chosen language does not follow the device',
      );
    });

    test('a launch into onboarding relabels the widget itself', () async {
      // Home never runs on this launch, so nothing else would bring the
      // labels a wipe kept into a language changed while the app was shut.
      final store = _RecordingStore();
      LocaleProvider(
        locale: const Locale('de'),
        calorieWidgetStore: store,
        relabelCalorieWidget: true,
      );
      await pumpEventQueue();

      expect(store.relabelled.single.trendsCaloriesLabel, german.title);
    });

    test('a widget that cannot be relabelled does not block it', () async {
      final provider = LocaleProvider(
        locale: const Locale('en'),
        calorieWidgetStore: _RecordingStore(fails: true),
      );

      provider.updateLocale(const Locale('de'));
      await pumpEventQueue();

      expect(provider.locale, const Locale('de'));
      expect(AppLocale.localeName, 'de');
    });
  });
}

class _RecordingStore implements CalorieWidgetStore {
  final bool fails;
  final relabelled = <S>[];

  _RecordingStore({this.fails = false});

  @override
  int get generation => 0;

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) async {}

  @override
  Future<void> writeStreak(
    StreakWidgetSnapshot streak,
    S s, {
    int? generation,
  }) async {}

  @override
  Future<void> writeWater(
    WaterWidgetSnapshot water,
    S s, {
    int? generation,
  }) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<void> relabel(S s) async {
    relabelled.add(s);
    if (fails) throw MissingPluginException('home_widget');
  }
}
