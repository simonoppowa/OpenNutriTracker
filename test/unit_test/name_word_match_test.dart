import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/util/name_word_match.dart';

void main() {
  group('wordsAgree', () {
    test('a word and its ending agree', () {
      expect(wordsAgree('egg', 'eggs'), isTrue);
      expect(wordsAgree('potato', 'potatoes'), isTrue);
      expect(wordsAgree('cheese', 'cheesy'), isTrue);
      expect(wordsAgree('berry', 'berries'), isTrue);
    });

    test('different words do not', () {
      expect(wordsAgree('fan', 'fanta'), isFalse);
      expect(wordsAgree('pasta', 'paste'), isFalse);
      expect(wordsAgree('fried', 'fries'), isFalse);
      expect(wordsAgree('ap', 'apple'), isFalse);
    });
  });
}
