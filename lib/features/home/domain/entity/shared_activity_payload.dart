import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';

class SharedActivityParseException implements Exception {
  final String message;
  SharedActivityParseException(this.message);
}

// Array field order: [code, duration, kcal, name]
//
// `kcal` and `name` are there only for a Custom activity, `name` only for a
// named one. Appended without a version bump: readers take elements by index,
// so older apps ignore them and leave the activity out, as they always did.
class SharedActivityItem {
  /// Above what anyone burns in a day; more is a broken code.
  static const double _maxKcal = 20000;

  static const int _maxNameLength = 100;

  final String code;
  final double duration;

  /// What a Custom activity burned. Null for every other activity, and when
  /// the code carries no usable number, as one from an older app does.
  final double? kcal;

  /// The name a Custom activity was given, if any.
  final String? name;

  const SharedActivityItem({
    required this.code,
    required this.duration,
    this.kcal,
    this.name,
  });

  bool get isCustom => code == PhysicalActivityEntity.customCode;

  /// [value] as kcal that can go into the diary, or null when it is missing,
  /// not a number, negative or too large.
  static double? validKcal(Object? value) =>
      value is num && value >= 0 && value <= _maxKcal ? value.toDouble() : null;

  static String? _validName(Object? value) {
    if (value is! String) return null;
    final name = value
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .characters
        .take(_maxNameLength)
        .toString()
        .trimRight();
    return name.isEmpty ? null : name;
  }

  factory SharedActivityItem.fromUserActivityEntity(
      UserActivityEntity activity) {
    final physicalActivity = activity.physicalActivityEntity;
    return SharedActivityItem(
      code: physicalActivity.code,
      duration: activity.duration,
      kcal: physicalActivity.isCustom
          ? validKcal(activity.effectiveBurnedKcal)
          : null,
      name: _validName(physicalActivity.customName),
    );
  }

  factory SharedActivityItem.fromArray(List<dynamic> a) {
    final code = a[0] as String;
    final isCustom = code == PhysicalActivityEntity.customCode;
    return SharedActivityItem(
      code: code,
      duration: (a[1] as num).toDouble(),
      kcal: isCustom ? validKcal(a.elementAtOrNull(2)) : null,
      name: isCustom ? _validName(a.elementAtOrNull(3)) : null,
    );
  }

  List<dynamic> toArray() => [code, duration, if (isCustom) kcal, ?name];
}

class SharedActivityPayload {
  static const int _currentVersion = 1;

  // Cap the post-decompression payload size to make zip-bomb-style QR
  // codes a clean parse failure rather than an OOM. 64 KiB is well
  // beyond any plausible legitimate share (a hundred activities
  // round-trip in ~2 KiB) and well below anything that could pressure
  // memory on even an entry-level device.
  static const int _kMaxDecompressedBytes = 64 * 1024;

  final int version;
  final List<SharedActivityItem> items;

  int get totalCount => items.length;

  const SharedActivityPayload({required this.version, required this.items});

  factory SharedActivityPayload.fromUserActivityList(
      List<UserActivityEntity> activities) {
    return SharedActivityPayload(
      version: _currentVersion,
      items: activities
          .map(SharedActivityItem.fromUserActivityEntity)
          .toList(),
    );
  }

  factory SharedActivityPayload.fromJsonString(String input) {
    try {
      String jsonString;
      try {
        final decompressed =
            gzip.decode(base64Url.decode(base64Url.normalize(input)));
        if (decompressed.length > _kMaxDecompressedBytes) {
          throw SharedActivityParseException(
              'Payload too large to decode (>$_kMaxDecompressedBytes bytes)');
        }
        jsonString = utf8.decode(decompressed);
      } on SharedActivityParseException {
        // Size violations are real errors, not malformed input — don't
        // fall back to treating the raw input as JSON.
        rethrow;
      } catch (_) {
        jsonString = input;
      }

      final decoded = jsonDecode(jsonString);
      if (decoded is! List) {
        throw SharedActivityParseException('Invalid payload format');
      }

      final version = decoded[0] as int;
      if (version != _currentVersion) {
        throw SharedActivityParseException(
            'Unsupported payload version: $version');
      }

      final rawItems = decoded[1] as List<dynamic>;
      if (rawItems.isEmpty) {
        throw SharedActivityParseException('No activities in the payload');
      }
      return SharedActivityPayload(
        version: version,
        items: rawItems
            .map((e) => SharedActivityItem.fromArray(e as List<dynamic>))
            // A number too large for a double (`1e400`) decodes to infinity.
            .map((item) => item.duration.isFinite
                ? item
                : throw SharedActivityParseException(
                    'Duration is not a finite number'))
            .toList(),
      );
    } on SharedActivityParseException {
      rethrow;
    } catch (e) {
      throw SharedActivityParseException('Failed to parse payload: $e');
    }
  }

  String toJsonString() {
    final json = jsonEncode([
      version,
      items.map((i) => i.toArray()).toList(),
    ]);
    return base64Url.encode(gzip.encode(utf8.encode(json)));
  }
}
