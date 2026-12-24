import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/supported_language.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/util/query_script.dart';

void main() {
  group('QueryScript.of', () {
    const cases = {
      '鸡蛋': QueryScript.han,
      '可乐 zero': QueryScript.han,
      '𠮷野家': QueryScript.han,
      'гречка': QueryScript.cyrillic,
      'їжа': QueryScript.cyrillic,
      'сыр Philadelphia': QueryScript.cyrillic,
      'rice': QueryScript.latin,
      'Käse': QueryScript.latin,
      'süt %3.5': QueryScript.latin,
      'şeker': QueryScript.latin,
      '100': QueryScript.other,
      '': QueryScript.other,
      '  ': QueryScript.other,
      '🍎': QueryScript.other,
      'ψωμί': QueryScript.other,
      'خبز': QueryScript.other,
    };
    for (final MapEntry(key: query, value: script) in cases.entries) {
      test('"$query" is ${script.name}', () {
        expect(QueryScript.of(query), script);
      });
    }
  });

  test('every language with translated names belongs to one script', () {
    // A language added to translationLocaleOf and not here would be
    // searched for its own readers and for nobody else.
    for (final language in SupportedLanguage.values) {
      final locale = SPConst.translationLocaleOf(language);
      if (locale == null) continue;
      final scripts = QueryScript.values.where(
        (script) => SPConst.translationLocalesOf(script).contains(locale),
      );
      expect(scripts, hasLength(1), reason: locale);
    }
  });
}
