import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_activity_payload.dart';

UserActivityEntity _testActivity({
  required String code,
  required double duration,
}) {
  return UserActivityEntity(
    'ua-$code',
    duration,
    duration * 5,
    DateTime(2026, 4, 27),
    PhysicalActivityEntity(
      code,
      'Activity $code',
      '',
      5.0,
      const <String>[],
      PhysicalActivityTypeEntity.conditioningExercise,
    ),
  );
}

UserActivityEntity _custom(PhysicalActivityEntity activity, double kcal) =>
    UserActivityEntity(
      'ua-custom',
      0,
      kcal,
      DateTime(2026, 4, 27),
      activity,
      userKcal: kcal,
    );

/// How every release up to this change reads a code: version 1 only, and the
/// first two elements of each item.
List<(String, double)> _readByOlderApp(String code) {
  final decoded =
      jsonDecode(
            utf8.decode(
              gzip.decode(base64Url.decode(base64Url.normalize(code))),
            ),
          )
          as List;
  expect(decoded[0], 1);
  return [
    for (final item in decoded[1] as List)
      ((item as List)[0] as String, (item[1] as num).toDouble()),
  ];
}

SharedActivityItem _customWith(String fields) =>
    SharedActivityPayload.fromJsonString('[1,[["99999",0.0$fields]]]')
        .items
        .single;

void main() {
  group('SharedActivityPayload', () {
    test('round-trips items', () {
      final source = SharedActivityPayload.fromUserActivityList([
        _testActivity(code: '01010', duration: 30),
        _testActivity(code: '02020', duration: 45),
      ]);
      final encoded = source.toJsonString();
      final decoded = SharedActivityPayload.fromJsonString(encoded);

      expect(decoded.items, hasLength(2));
      expect(decoded.items.first.code, '01010');
      expect(decoded.items.first.duration, 30);
      expect(decoded.items.last.code, '02020');
      expect(decoded.items.last.duration, 45);
    });

    test('garbage input throws SharedActivityParseException', () {
      expect(
        () => SharedActivityPayload.fromJsonString('not-anything'),
        throwsA(isA<SharedActivityParseException>()),
      );
    });

    test('a duration that overflows to infinity is refused', () {
      expect(
        () => SharedActivityPayload.fromJsonString('[1,[["01010",1e400]]]'),
        throwsA(isA<SharedActivityParseException>()),
      );
    });

    test('oversized decompressed payload throws SharedActivityParseException',
        () {
      // 1 MiB of repeated bytes compresses to ~1 KiB but expands well
      // past the 64 KiB cap on decode. A malicious QR could in
      // principle ship something like this.
      final blob = List<int>.filled(1024 * 1024, 0x43);
      final compressed = gzip.encode(blob);
      final raw = base64Url.encode(compressed);
      expect(
        () => SharedActivityPayload.fromJsonString(raw),
        throwsA(
          isA<SharedActivityParseException>().having(
            (e) => e.message,
            'message',
            contains('too large'),
          ),
        ),
      );
    });

    test('a Custom activity keeps its name and kcal', () {
      final decoded = SharedActivityPayload.fromJsonString(
        SharedActivityPayload.fromUserActivityList([
          _custom(PhysicalActivityEntity.customNamed('Abendfahrt 🚴'), 239.01),
          _custom(PhysicalActivityEntity.custom, 80),
          _testActivity(code: '01010', duration: 30),
        ]).toJsonString(),
      );

      expect(
        [for (final item in decoded.items) (item.code, item.kcal, item.name)],
        [
          ('99999', 239.01, 'Abendfahrt 🚴'),
          ('99999', 80.0, null),
          ('01010', null, null),
        ],
      );
    });

    test('an older app still reads the code', () {
      final code = SharedActivityPayload.fromUserActivityList([
        _testActivity(code: '01010', duration: 30),
        _custom(PhysicalActivityEntity.customNamed('Evening ride'), 250),
      ]).toJsonString();

      expect(_readByOlderApp(code), [('01010', 30.0), ('99999', 0.0)]);
    });

    test('a code of an older app is read, without kcal for Custom', () {
      final items = SharedActivityPayload.fromJsonString(
        '[1,[["01010",30.0],["99999",0.0]]]',
      ).items;

      expect(items.first.duration, 30);
      expect(items.last.isCustom, isTrue);
      expect(items.last.kcal, isNull);
      expect(items.last.name, isNull);
    });

    for (final kcal in ['null', '-1', '"250"', 'true', '1e999', '20001']) {
      test('kcal $kcal are not usable, the name still is', () {
        final item = _customWith(',$kcal,"Ride"');
        expect(item.kcal, isNull);
        expect(item.name, 'Ride');
      });
    }

    test('0 and 20000 kcal are usable', () {
      expect(_customWith(',0').kcal, 0);
      expect(_customWith(',20000').kcal, 20000);
    });

    test('an unusable name leaves the activity unnamed', () {
      for (final name in ['""', '"  "', '5', 'null', '["a"]']) {
        final item = _customWith(',250,$name');
        expect(item.kcal, 250, reason: name);
        expect(item.name, isNull, reason: name);
      }
    });

    test('a name is kept on one line and cut after 100 characters', () {
      expect(_customWith(r',250," Evening\n  ride "').name, 'Evening ride');
      expect(_customWith(',250,"${'🚴🏽' * 5000}"').name, '🚴🏽' * 100);
    });

    test('a workout with a broken kcal value can still be shared', () {
      final code = SharedActivityPayload.fromUserActivityList([
        _custom(PhysicalActivityEntity.custom, double.infinity),
      ]).toJsonString();

      expect(SharedActivityPayload.fromJsonString(code).items.single.kcal, null);
    });

    test('a code without activities throws SharedActivityParseException', () {
      expect(
        () => SharedActivityPayload.fromJsonString('[1,[]]'),
        throwsA(isA<SharedActivityParseException>()),
      );
    });
  });
}
