import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/search_text.dart';

/// What a letter is folded to when typed text is compared with a name (#576).
void main() {
  SearchFit fit(String name, String query) =>
      SearchText(name).contains(SearchText(query));

  /// Typed as [query], [name] is found, but only without its accents, and
  /// the other way round.
  void folds(String name, String query) {
    expect(fit(name, query), SearchFit.folded, reason: '$query → $name');
    expect(fit(query, name), SearchFit.folded, reason: '$name → $query');
    expect(fit(name, name), SearchFit.exact, reason: name);
  }

  void differ(String a, String b) {
    expect(fit(a, b), SearchFit.none, reason: '$b → $a');
    expect(fit(b, a), SearchFit.none, reason: '$a → $b');
  }

  group('Latin letters', () {
    test('French, Spanish, Portuguese and Italian', () {
      folds('Pâtes', 'pates');
      folds('Crème brûlée', 'creme brulee');
      folds('Maïs', 'mais');
      folds('Façon', 'facon');
      folds('Piña', 'pina');
      folds('Pingüino', 'pinguino');
      folds('Pão', 'pao');
      folds('Caffè', 'caffe');
    });

    test('ligatures are two letters', () {
      folds('Œufs', 'oeufs');
      folds('Cæsar', 'caesar');
      folds('Soße', 'sosse');
      expect(fit('SOẞE', 'soße'), SearchFit.exact);
      differ('Soße', 'sose');
    });

    test('German umlauts are the plain letter or the letter and an e', () {
      folds('Käse', 'kase');
      folds('Käse', 'kaese');
      folds('Öl', 'ol');
      folds('Öl', 'oel');
      folds('Müsli', 'musli');
      folds('Müsli', 'muesli');
      differ('Kase', 'kaese');
    });

    test('Scandinavian å and ø also have two spellings, đ, ð and þ one', () {
      folds('Blåbær', 'blabaer');
      folds('Blåbær', 'blaabaer');
      folds('Smør', 'smor');
      folds('Smør', 'smoer');
      folds('Đuveč', 'duvec');
      folds('Skyr með', 'skyr med');
      folds('Þorskur', 'thorskur');
    });

    test('Turkish has four letters i that are one', () {
      folds('Ispanaklı', 'ispanakli');
      folds('Şiş kebabı', 'sis kebabi');
      folds('Yoğurt', 'yogurt');
      // Lower-casing İ leaves an i and a dot of its own, I leaves i.
      expect(fit('İncir', 'incir'), SearchFit.exact);
      expect(fit('IZGARA', 'ızgara'), SearchFit.folded);
      expect(fit('İNCİR', 'ıncır'), SearchFit.folded);
    });

    test('Czech, Slovak, Polish, Hungarian, Romanian and Vietnamese', () {
      folds('Příliš žluťoučký kůň', 'prilis zlutoucky kun');
      folds('Ďatelina ľan mäso vôl', 'datelina lan maso vol');
      folds('Zażółć gęślą jaźń', 'zazolc gesla jazn');
      folds('Gyümölcsös sütő fűszer', 'gyumolcsos suto fuszer');
      folds('Brânză țărănească', 'branza taraneasca');
      folds('Brânz\u0103 \u0163\u0103r\u0103neasc\u0103', 'branza taraneasca');
      folds('Phở bò, bánh mì, nước mắm', 'pho bo, banh mi, nuoc mam');
    });
  });

  test('the two ways to store an accent are the same letter', () {
    for (final (composed, decomposed) in [
      ('pâtes', 'pa\u0302tes'),
      ('käse', 'ka\u0308se'),
      ('kůň', 'ku\u030an\u030c'),
      ('phở', 'pho\u031b\u0309'),
      ('йогурт', 'и\u0306огурт'),
      ('ёж', 'е\u0308ж'),
      ('їжа', 'і\u0308жа'),
      ('γάλα', 'γα\u0301λα'),
      ('أرز', 'ا\u0654رز'),
      ('ごはん', 'こ\u3099はん'),
      ('パン', 'ハ\u309aン'),
      ('김치', '\u1100\u1175\u11b7\u110e\u1175'),
      ('가', '\u1100\u1161'),
    ]) {
      expect(fit(composed, decomposed), SearchFit.exact, reason: composed);
      expect(fit(decomposed, composed), SearchFit.exact, reason: composed);
      expect(
        SearchText(decomposed).folded,
        SearchText(composed).folded,
        reason: composed,
      );
    }
    // A letter is not the start of the same letter with an accent.
    expect(fit('cafe\u0301', 'cafe'), SearchFit.folded);
    expect(fit('и\u0306огурт', 'и'), SearchFit.none);
    // Marks in an order or on a letter that has no single character.
    expect(fit('pho\u0309\u031b', 'pho'), SearchFit.folded);
    expect(fit('x\u0301y', 'xy'), SearchFit.folded);
  });

  group('other scripts', () {
    test('Cyrillic: ё is е, and й, ї, ў and ґ stay letters of their own', () {
      folds('Мёд', 'мед');
      differ('Йогурт', 'иогурт');
      differ('Їжа', 'іжа');
      differ('Воўк', 'воук');
      differ('Ґрунт', 'грунт');
      // A stress mark is left alone, as before.
      expect(SearchText('за\u0301мок').folded, 'за\u0301мок');
    });

    test('Greek: the accent and the final sigma do not matter', () {
      folds('Γάλα', 'γαλα');
      folds('Παϊδάκια', 'παιδακια');
      folds('Κρέας', 'κρεασ');
    });

    test('Arabic, Hebrew, Thai and Hindi keep every mark', () {
      for (final text in [
        'أُرْز',
        'آيس',
        'בָּשָׂר',
        'ข้าวผัด',
        'हिन्दी',
        'क़ीमा',
      ]) {
        expect(SearchText(text).folded, text);
        expect(SearchText(text).spelledOut, text);
      }
      differ('أرز', 'ارز');
    });

    test('Chinese, Japanese and Korean keep every mark', () {
      differ('ごはん', 'こはん');
      differ('パン', 'ハン');
      differ('김치', '기치');
      expect(SearchText('番茄炒鸡蛋').folded, '番茄炒鸡蛋');
      expect(fit('番茄炒鸡蛋', '鸡蛋'), SearchFit.exact);
    });
  });

  test('one or two letters do not match inside a word without accents', () {
    // Folded, "öl" stands in all of these.
    for (final name in ['Cola', 'Vollmilch', 'Schokolade', 'Oliven']) {
      expect(fit(name, 'öl'), SearchFit.none, reason: name);
    }
    expect(fit('Vitamin A', 'ä'), SearchFit.folded);
    expect(fit('Rapsöl', 'öl'), SearchFit.exact);
    expect(fit('Bio-Ol (Raps)', 'öl'), SearchFit.folded);
    // Typed without the accent, it can be the start of a longer word.
    expect(fit('Alter Käse', 'ka'), SearchFit.folded);
    expect(fit('Lakritz-Käse', 'ka'), SearchFit.folded);
    expect(fit('Rotkäppchen', 'ka'), SearchFit.none);
    expect(fit('Cola', 'ol'), SearchFit.exact);
  });

  test('case, spaces and nothing at all', () {
    expect(fit('  Crème \u00a0 FRAÎCHE ', 'crème fraîche'), SearchFit.exact);
    expect(SearchText(null).isEmpty, isTrue);
    expect(SearchText(' \n ').isEmpty, isTrue);
    // A mark with nothing to sit on, and an emoji.
    expect(SearchText('\u0301a').written, '\u0301a');
    expect(SearchText('🥐é').folded, '🥐e');
    // Nothing typed fits nothing, or every list would match it.
    expect(fit('Pâtes', ''), SearchFit.none);
    expect(fit('', ''), SearchFit.none);
  });

  test('a list keeps its order within the exact and the folded matches', () {
    final query = SearchText('creme');
    expect(
      exactFirst([
        'Crème 1',
        'Creme 2',
        'Riz',
        'Crème 3',
        'Creme 4',
      ], (name) => SearchText(name).contains(query)),
      ['Creme 2', 'Creme 4', 'Crème 1', 'Crème 3'],
    );
  });
}
