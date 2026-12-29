/// Text prepared for one question: does what the user typed fit a name?
///
/// Every local comparison of typed text with a name goes through here, so
/// that "pates" finds "Pâtes" on every screen by the same rule (#576). The
/// prepared text is only ever compared. It is never shown, stored, sent, or
/// used to tell two foods apart: "Pâté" and "Pâte" are different foods.
library;

/// How typed text fits a name, worst first.
enum SearchFit {
  none,

  /// Only when the accents are left out of the comparison.
  folded,

  /// With every accent as typed.
  exact;

  bool get found => this != none;

  /// The better of the two.
  SearchFit or(SearchFit other) => index >= other.index ? this : other;
}

/// The [items] that fit: those that fit as typed, then those that only fit
/// without accents, each in the order they came in.
List<T> exactFirst<T>(Iterable<T> items, SearchFit Function(T item) fitOf) {
  final exact = <T>[];
  final folded = <T>[];
  for (final item in items) {
    switch (fitOf(item)) {
      case SearchFit.exact:
        exact.add(item);
      case SearchFit.folded:
        folded.add(item);
      case SearchFit.none:
    }
  }
  return exact..addAll(folded);
}

/// A name or a typed text in the three forms it is compared in. The same
/// form of both sides is compared, never one with another.
class SearchText {
  /// Lower-case, with single spaces, and each accented letter as the one
  /// character it has, however it was stored.
  final String written;

  /// [written] without accents: "kase" for "Käse".
  final String folded;

  /// [folded], but with the letters that have a two-letter spelling written
  /// that way: "kaese" for "Käse". Equal to [folded] when there are none.
  final String spelledOut;

  const SearchText._(this.written, this.folded, this.spelledOut);

  factory SearchText(String? text) {
    var written = text?.trim().toLowerCase() ?? '';
    // One look at each letter: a long history is compared on every keystroke,
    // and most names need none of the steps below.
    var plain = true, spaces = false, joins = false;
    var last = 0;
    for (var i = 0; i < written.length; i++) {
      final unit = written.codeUnitAt(i);
      if (unit >= 0x80) plain = false;
      if (_mayBeExtraSpace(last, unit)) spaces = true;
      if (_mayJoin(unit)) joins = true;
      last = unit;
    }
    if (spaces) written = written.replaceAll(_spaces, ' ');
    if (joins) written = _compose(written);
    if (plain) return SearchText._(written, written, written);
    final (folded, spelledOut) = _fold(written);
    return SearchText._(written, folded, spelledOut);
  }

  /// This text, a space and [other], as if they had been one.
  SearchText followedBy(SearchText other) => SearchText._(
    '$written ${other.written}',
    '$folded ${other.folded}',
    '$spelledOut ${other.spelledOut}',
  );

  bool get isEmpty => written.isEmpty;

  /// Whether leaving the accents out changes anything.
  bool get hasAccents => folded != written || spelledOut != written;

  /// How this text holds [query] as one piece. An empty query fits nothing.
  ///
  /// One or two letters stand inside too many words once the accents are gone:
  /// "öl" would find "Cola". So without them "öl" has to be a whole word, and
  /// "ka", typed without an accent, the start of one.
  SearchFit contains(SearchText query) {
    if (query.isEmpty) return SearchFit.none;
    if (written.contains(query.written)) return SearchFit.exact;
    if (query.written.length > 2) {
      return fit(query, (text, query) => text.contains(query));
    }
    return fit(
      query,
      (text, letters) => text
          .split(_separators)
          .any(
            (word) =>
                query.hasAccents ? word == letters : word.startsWith(letters),
          ),
    );
  }

  /// How this text fits [query] by [test], which is asked for each form in
  /// turn.
  SearchFit fit(
    SearchText query,
    bool Function(String text, String query) test,
  ) {
    if (test(written, query.written)) return SearchFit.exact;
    if (!hasAccents && !query.hasAccents) return SearchFit.none;
    return test(folded, query.folded) || test(spelledOut, query.spelledOut)
        ? SearchFit.folded
        : SearchFit.none;
  }
}

final _spaces = RegExp(r'\s+');

/// Anything that is not part of a word. Combining marks are, so a letter
/// stored as "a" plus an umlaut dots mark does not end its word.
final _separators = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Whether [_spaces] may have something to do here. Yes too often is fine.
bool _mayBeExtraSpace(int last, int unit) =>
    unit <= 0x20 && (unit < 0x20 || last == 0x20) ||
    unit == 0xa0 ||
    unit == 0x1680 ||
    unit >= 0x2000 && unit <= 0x3000 ||
    unit == 0xfeff;

/// Unicode's combining marks, each with the lower-case letters it changes
/// and what they become, as pairs: "aà" is a and à.
///
/// Dart has no Unicode normalization. This is its data for the scripts the
/// app's food names use, Latin, Greek, Cyrillic, Arabic and Japanese. Korean
/// is composed by rule in [_compose].
const _marked = {
  0x0300: 'aàeèiìoòuùüǜnǹēḕōṑwẁâầăằêềôồơờưừyỳеѐиѝ',
  0x0301:
      'aáeéiíoóuúyýcćlĺnńrŕsśzźüǘgǵåǻæǽøǿçḉēḗïḯkḱmḿõṍōṓpṕũṹwẃâấăắêế'
      'ôốơớưứϊΐαάεέηήιίϋΰοόυύωώгѓкќ',
  0x0302: 'aâeêiîoôuûcĉgĝhĥjĵsŝwŵyŷzẑạậẹệọộ',
  0x0303: 'aãnñoõiĩuũvṽâẫăẵeẽêễôỗơỡưữyỹ',
  0x0304: 'aāeēiīoōuūüǖäǟȧǡæǣǫǭöȫõȭȯȱyȳgḡḷḹṛṝиӣуӯ',
  0x0306: 'aăeĕgğiĭoŏuŭȩḝạặийуўжӂаӑеӗ',
  0x0307: 'cċeėgġzżaȧoȯbḃdḋfḟhḣmṁnṅpṗrṙsṡśṥšṧṣṩtṫwẇxẋyẏ',
  0x0308: 'aäeëiïoöuüyÿhḧõṏūṻwẅxẍtẗιϊυϋеёіїаӓәӛжӝзӟиӥоӧөӫэӭуӱчӵыӹ',
  0x0309: 'aảâẩăẳeẻêểiỉoỏôổơởuủưửyỷ',
  0x030a: 'aåuůwẘyẙ',
  0x030b: 'oőuűуӳ',
  0x030c: 'cčdďeělľnňrřsštťzžaǎiǐoǒuǔüǚgǧkǩjǰhȟ',
  0x030f: 'aȁeȅiȉoȍrȑuȕѵѷ',
  0x0311: 'aȃeȇiȋoȏrȓuȗ',
  0x031b: 'oơuư',
  0x0323: 'bḅdḍhḥkḳlḷmṃnṇrṛsṣtṭvṿwẉzẓaạeẹiịoọơợuụưựyỵ',
  0x0324: 'uṳ',
  0x0325: 'aḁ',
  0x0326: 'sștț',
  0x0327: 'cçgģkķlļnņrŗsştţeȩdḑhḩ',
  0x0328: 'aąeęiįuųoǫ',
  0x032d: 'dḓeḙlḽnṋtṱuṷ',
  0x032e: 'hḫ',
  0x0330: 'eḛiḭuṵ',
  0x0331: 'bḇdḏkḵlḻnṉrṟtṯzẕhẖ',
  0x0653: 'اآ',
  0x0654: 'اأوؤيئەۀہۂےۓ',
  0x0655: 'اإ',
  0x3099:
      'かがきぎくぐけげこごさざしじすずせぜそぞただちぢつづてでとどはばひびふぶへべほぼうゔゝゞカガキギクグケゲコゴサザシジスズ'
      'セゼソゾタダチヂツヅテデトドハバヒビフブヘベホボウヴワヷヰヸヱヹヲヺヽヾ',
  0x309a: 'はぱひぴふぷへぺほぽハパヒピフプヘペホポ',
};

/// The letter and the mark, as [_pairKey], to the one character for both.
final _composed = {
  for (final MapEntry(key: mark, value: pairs) in _marked.entries)
    for (var i = 0; i < pairs.length; i += 2)
      _pairKey(pairs.codeUnitAt(i), mark): pairs.codeUnitAt(i + 1),
  // Dart lower-cases the Turkish İ to an i and a dot of its own.
  _pairKey(0x69, 0x307): 0x69,
};

int _pairKey(int letter, int mark) => letter << 16 | mark;

/// Letters that are more than a plain letter with a mark, and the one
/// exception among Cyrillic letters: ё is commonly written е, while й, ї and
/// ў are letters of their own.
const _letters = {
  'ß': 'ss',
  'æ': 'ae',
  'œ': 'oe',
  'ø': 'o',
  'đ': 'd',
  'ð': 'd',
  'þ': 'th',
  'ł': 'l',
  'ħ': 'h',
  'ı': 'i',
  'ς': 'σ',
  'ё': 'е',
};

/// Letters that people without the key type in two ways: "kase" and "kaese",
/// "smor" and "smoer", "blabaer" and "blaabaer". [_letters] and [_marked]
/// have the first.
const _spelledOut = {
  0xe4: 'ae',
  0xf6: 'oe',
  0xfc: 'ue',
  0xf8: 'oe',
  0xe5: 'aa',
};

/// Each accented Latin or Greek letter, and each of [_letters], to what is
/// left without the accent. Letters of other scripts are not in it: there a
/// mark makes another letter.
final Map<int, String> _folded = () {
  final folded = {
    for (final MapEntry(key: letter, value: plain) in _letters.entries)
      letter.codeUnitAt(0): plain,
  };
  final base = {
    for (final pairs in _marked.values)
      for (var i = 0; i < pairs.length; i += 2)
        pairs.codeUnitAt(i + 1): pairs.codeUnitAt(i),
  };
  for (final letter in base.keys) {
    // ấ is â with an acute, and â is a with a circumflex.
    var plain = letter;
    while (base[plain] != null && !folded.containsKey(plain)) {
      plain = base[plain]!;
    }
    if (_isLatin(plain) || _isGreek(plain)) {
      folded[letter] = folded[plain] ?? String.fromCharCode(plain);
    }
  }
  return folded;
}();

bool _isLatin(int unit) => unit >= 0x61 && unit < 0x250;
bool _isGreek(int unit) => unit >= 0x370 && unit < 0x400;
bool _isLatinMark(int unit) => unit >= 0x300 && unit < 0x370;

/// [text] with [_folded] in place of each letter it has and without the marks
/// that are left on a Latin letter, and the same with [_spelledOut] first.
(String, String) _fold(String text) {
  final folded = StringBuffer();
  StringBuffer? spelledOut;
  var onLatin = false;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (onLatin && _isLatinMark(unit)) continue;
    onLatin = _isLatin(unit) || unit >= 0x1e00 && unit < 0x1f00;
    final plain = unit < 0x80 ? null : _folded[unit];
    if (plain == null) {
      folded.writeCharCode(unit);
      spelledOut?.writeCharCode(unit);
      continue;
    }
    final spelled = _spelledOut[unit];
    if (spelled != null) spelledOut ??= StringBuffer(folded.toString());
    folded.write(plain);
    spelledOut?.write(spelled ?? plain);
  }
  final result = folded.toString();
  return (result, spelledOut?.toString() ?? result);
}

/// Whether [unit] can join the letter before it into one character: the keys
/// of [_marked], and the Korean vowels and final consonants.
bool _mayJoin(int unit) =>
    _isLatinMark(unit) ||
    unit >= 0x653 && unit <= 0x655 ||
    unit == 0x3099 ||
    unit == 0x309a ||
    unit >= 0x1161 && unit <= 0x11c2;

/// [text] with each letter and its mark as the one character for both, where
/// there is one: what Unicode calls composed.
String _compose(String text) {
  final out = <int>[];
  for (final unit in text.codeUnits) {
    final joined = out.isEmpty ? null : _join(out.last, unit);
    joined == null ? out.add(unit) : out.last = joined;
  }
  return String.fromCharCodes(out);
}

int? _join(int last, int unit) {
  // Korean: a leading consonant and a vowel, then that and a final one.
  if (last >= 0x1100 && last <= 0x1112 && unit >= 0x1161 && unit <= 0x1175) {
    return 0xac00 + ((last - 0x1100) * 21 + unit - 0x1161) * 28;
  }
  if (last >= 0xac00 &&
      last <= 0xd7a3 &&
      (last - 0xac00) % 28 == 0 &&
      unit >= 0x11a8 &&
      unit <= 0x11c2) {
    return last + unit - 0x11a7;
  }
  return _composed[_pairKey(last, unit)];
}
