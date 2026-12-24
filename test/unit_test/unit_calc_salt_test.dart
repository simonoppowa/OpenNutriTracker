import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';

/// Salt on an EU label is sodium × 2.5 (Regulation 1169/2011, Annex I, #846).
/// Sodium is stored in mg, labels print salt in g.
void main() {
  test('sodium in mg gives salt in g', () {
    expect(UnitCalc.sodiumMgToSaltG(400), closeTo(1, 1e-12));
    expect(UnitCalc.sodiumMgToSaltG(480), closeTo(1.2, 1e-12));
    expect(UnitCalc.sodiumMgToSaltG(0), 0);
  });

  test('salt in g gives sodium in mg', () {
    expect(UnitCalc.saltGToSodiumMg(1), closeTo(400, 1e-9));
    expect(UnitCalc.saltGToSodiumMg(0.01), closeTo(4, 1e-9));
    expect(UnitCalc.saltGToSodiumMg(0), 0);
  });

  test('every salt amount a label can print survives the round trip', () {
    for (var centigrams = 0; centigrams <= 10000; centigrams++) {
      final salt = centigrams / 100;
      expect(
        UnitCalc.sodiumMgToSaltG(UnitCalc.saltGToSodiumMg(salt)),
        closeTo(salt, 1e-9),
      );
    }
  });
}
