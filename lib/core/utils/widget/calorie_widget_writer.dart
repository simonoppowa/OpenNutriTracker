import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/streak_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_snapshot.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Writes what the home-screen widgets show to where they can read it.
abstract class CalorieWidgetStore {
  /// Bumped by every [clear]. A caller that read its figures before a
  /// clear passes the generation it saw to [write], which then drops them,
  /// so a wiped or switched-away profile cannot be written back.
  int get generation;

  /// Skipped when [generation] is given and a [clear] has run since.
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  });

  /// Writes the streak for the Android streak widget, with its texts in
  /// [s]'s language. Follows [generation] like [write].
  Future<void> writeStreak(StreakWidgetSnapshot streak, S s, {int? generation});

  /// Writes today's water for the Android water widget, with its texts in
  /// [s]'s language. Follows [generation] like [write].
  Future<void> writeWater(WaterWidgetSnapshot water, S s, {int? generation});

  /// Removes the profile's figures and reloads the widget, so it stops
  /// showing a profile whose data was just deleted. The language-only
  /// labels stay, so the placeholder it falls back to is still translated.
  Future<void> clear();

  /// Rewrites the labels in [s]'s language around the figures already
  /// stored, for when the app's language changes without a Home reload.
  Future<void> relabel(S s);
}

/// Shared preferences on both platforms (an App Group on iOS). The iOS
/// extension and the Android provider both read the same keys the app
/// writes (`CalorieWidgetSnapshot.storageKey`).
class HomeWidgetCalorieStore implements CalorieWidgetStore {
  final Future<String> Function() _bundleId;
  String? _appGroupId;
  int _generation = 0;
  Future<void> _last = Future.value();

  HomeWidgetCalorieStore({
    @visibleForTesting Future<String> Function()? bundleId,
  }) : _bundleId = bundleId ?? _platformBundleId;

  static Future<String> _platformBundleId() async =>
      (await PackageInfo.fromPlatform()).packageName;

  @override
  int get generation => _generation;

  /// Runs [operation] after every earlier one, so a write's keys never
  /// interleave with a clear's and the generation check sees every clear
  /// queued before it.
  Future<void> _serially(Future<void> Function() operation) {
    final next = _last.then((_) {}, onError: (_) {}).then((_) => operation());
    _last = next;
    return next;
  }

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) => _serially(() async {
    if (generation != null && generation != _generation) return;
    await _save({
      CalorieWidgetLabels.storageKey: labels.encodeLanguage(),
      CalorieWidgetSnapshot.storageKey: snapshot.encode(labels),
    });
  });

  /// A null value makes the plugin remove the key, which the extension
  /// reads as "no data yet" and answers with its placeholder.
  @override
  Future<void> clear() {
    _generation++;
    return _serially(() async {
      try {
        await _save({CalorieWidgetSnapshot.storageKey: null});
      } finally {
        try {
          await _saveStreak({StreakWidgetSnapshot.storageKey: null});
        } finally {
          await _saveWater({WaterWidgetSnapshot.storageKey: null});
        }
      }
    });
  }

  @override
  Future<void> writeStreak(
    StreakWidgetSnapshot streak,
    S s, {
    int? generation,
  }) => _serially(() async {
    if (generation != null && generation != _generation) return;
    await _saveStreak({
      StreakWidgetSnapshot.labelsStorageKey: StreakWidgetSnapshot.encodeLabels(
        s,
        hidden: streak.hidden,
      ),
      StreakWidgetSnapshot.storageKey: streak.hidden ? null : streak.encode(s),
    });
  });

  @override
  Future<void> writeWater(WaterWidgetSnapshot water, S s, {int? generation}) =>
      _serially(() async {
        if (generation != null && generation != _generation) return;
        await _saveWater({
          WaterWidgetSnapshot.labelsStorageKey:
              WaterWidgetSnapshot.encodeLabels(s),
          WaterWidgetSnapshot.storageKey: water.encode(s),
        });
      });

  /// Without a stored snapshot (before the first Home load, or after a
  /// wipe) only the language-only labels are written; the figure labels
  /// would describe numbers the widget does not have.
  @override
  Future<void> relabel(S s) => _serially(() async {
    try {
      await _relabel(s);
    } finally {
      try {
        await _relabelStreak(s);
      } finally {
        await _relabelWater(s);
      }
    }
  });

  Future<void> _relabel(S s) async {
    final group = await _enterAppGroup();
    final stored = await _readJson(CalorieWidgetSnapshot.storageKey, group);
    final language = await _readJson(CalorieWidgetLabels.storageKey, group);
    final labels = CalorieWidgetLabels.forFigures(
      s,
      consumedKcal: (stored?['consumed'] as int?) ?? 0,
      goalKcal: (stored?['goal'] as int?) ?? 0,
      shown: CalorieWidgetLabels.shownFromJson(language),
      macros: CalorieWidgetMacros.fromJson(stored?['macros']),
      water: CalorieWidgetWater.fromJson(stored?['water']),
      nutrients: CalorieWidgetNutrient.listFromJson(stored?['nutrients']),
    );
    await _save({
      CalorieWidgetLabels.storageKey: labels.encodeLanguage(),
      if (stored != null)
        CalorieWidgetSnapshot.storageKey: jsonEncode({
          ...stored,
          'labels': labels.figureJson(),
        }),
    });
  }

  /// The App Group of this build's flavour, from its bundle id. Kept once
  /// found, since the bundle id cannot change while the app runs.
  Future<String> _enterAppGroup() async {
    final group = _appGroupId ??= CalorieWidgetSnapshot.appGroupIdFor(
      await _bundleId(),
    );
    await HomeWidget.setAppGroupId(group);
    return group;
  }

  Future<Map<String, Object?>?> _readJson(String key, String group) async {
    final value = await HomeWidget.getWidgetData<String>(
      key,
      appGroupId: group,
    );
    if (value == null) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<String, Object?> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _save(Map<String, String?> values) async {
    final group = await _enterAppGroup();
    for (final entry in values.entries) {
      await HomeWidget.saveWidgetData<String>(
        entry.key,
        entry.value,
        appGroupId: group,
      );
    }
    await _reload(
      iOSName: CalorieWidgetSnapshot.iosWidgetKind,
      qualifiedAndroidName: CalorieWidgetSnapshot.androidWidgetQualifiedName,
    );
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    for (final kind in [
      CalorieWidgetSnapshot.nutritionRowIosWidgetKind,
      CalorieWidgetSnapshot.macrosSmallIosWidgetKind,
      CalorieWidgetSnapshot.waterSmallIosWidgetKind,
    ]) {
      await _reload(iOSName: kind);
    }
  }

  /// Each widget is reloaded on its own, so one that cannot be reached
  /// does not stop the next.
  Future<void> _reload({String? iOSName, String? qualifiedAndroidName}) async {
    try {
      await HomeWidget.updateWidget(
        iOSName: iOSName,
        qualifiedAndroidName: qualifiedAndroidName,
      );
    } on MissingPluginException {
      // Tests and platforms without the plugin skip the reload.
    } on PlatformException {
      // The iOS extension is absent until its target is embedded; the
      // Android provider until its manifest entry ships.
    }
  }

  Future<void> _relabelStreak(S s) async {
    if (!_hasStreakWidget) return;
    final stored = StreakWidgetSnapshot.decode(
      await HomeWidget.getWidgetData<String>(StreakWidgetSnapshot.storageKey),
    );
    final labels = await HomeWidget.getWidgetData<String>(
      StreakWidgetSnapshot.labelsStorageKey,
    );
    await _saveStreak({
      StreakWidgetSnapshot.labelsStorageKey: StreakWidgetSnapshot.encodeLabels(
        s,
        hidden: StreakWidgetSnapshot.labelsAreHidden(labels),
      ),
      if (stored != null) StreakWidgetSnapshot.storageKey: stored.encode(s),
    });
  }

  /// Only Android has a widget that reads the streak, so nothing is stored
  /// elsewhere. Android has no App Group either.
  static bool get _hasStreakWidget =>
      defaultTargetPlatform == TargetPlatform.android;

  Future<void> _saveStreak(Map<String, String?> values) async {
    if (!_hasStreakWidget) return;
    for (final entry in values.entries) {
      await HomeWidget.saveWidgetData<String>(entry.key, entry.value);
    }
    try {
      await HomeWidget.updateWidget(
        qualifiedAndroidName: StreakWidgetSnapshot.androidWidgetQualifiedName,
      );
    } on MissingPluginException {
      // Tests and platforms without the plugin skip the reload.
    }
  }

  Future<void> _relabelWater(S s) async {
    if (!_hasWaterWidget) return;
    final stored = WaterWidgetSnapshot.decode(
      await HomeWidget.getWidgetData<String>(WaterWidgetSnapshot.storageKey),
    );
    await _saveWater({
      WaterWidgetSnapshot.labelsStorageKey: WaterWidgetSnapshot.encodeLabels(s),
      if (stored != null) WaterWidgetSnapshot.storageKey: stored.encode(s),
    });
  }

  /// Only Android has a widget that reads the water, so nothing is stored
  /// elsewhere. Android has no App Group either.
  static bool get _hasWaterWidget =>
      defaultTargetPlatform == TargetPlatform.android;

  Future<void> _saveWater(Map<String, String?> values) async {
    if (!_hasWaterWidget) return;
    for (final entry in values.entries) {
      await HomeWidget.saveWidgetData<String>(entry.key, entry.value);
    }
    try {
      await HomeWidget.updateWidget(
        qualifiedAndroidName: WaterWidgetSnapshot.androidWidgetQualifiedName,
      );
    } on MissingPluginException {
      // Tests and platforms without the plugin skip the reload.
    }
  }
}
