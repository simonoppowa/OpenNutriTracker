import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/kept_barcodes/util/look_up_pacer.dart';

void main() {
  test('stays below the 15 product reads a minute Open Food Facts allows', () {
    expect(LookUpPacer().perMinute, lessThan(15));
  });

  test('a full minute waits until its oldest request is a minute old', () {
    var now = DateTime(2026, 12, 25, 12);
    final pacer = LookUpPacer(perMinute: 2, now: () => now);

    expect(pacer.delay, Duration.zero);
    pacer.record();
    now = now.add(const Duration(seconds: 20));
    expect(pacer.delay, Duration.zero);
    pacer.record();
    expect(pacer.delay, const Duration(seconds: 40));

    now = now.add(const Duration(seconds: 40));
    expect(pacer.delay, Duration.zero);
    pacer.record();
    expect(pacer.delay, const Duration(seconds: 20));
  });

  test('a clock set back does not block the list for hours', () {
    var now = DateTime(2026, 12, 25, 12);
    final pacer = LookUpPacer(perMinute: 1, now: () => now)..record();
    now = now.subtract(const Duration(hours: 3));

    expect(pacer.delay, Duration.zero);
  });
}
