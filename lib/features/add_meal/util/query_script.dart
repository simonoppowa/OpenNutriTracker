/// The script a search term is written in, as far as it narrows which food
/// names can match it (#1712).
///
/// A script is not a language: Cyrillic is Russian or Ukrainian, Latin is
/// nearly everything else. `SPConst.translationLocalesOf` lists the
/// languages each one stands for.
enum QueryScript {
  han,
  cyrillic,
  latin,

  /// No letters, or a script none of the backend's translations use.
  other;

  /// The script of [query]. One Han or Cyrillic letter decides it, because
  /// people mix Latin into both ("可乐 zero", "сыр Philadelphia") and the
  /// backend needs every word to match, which no Latin name would.
  static QueryScript of(String query) {
    if (_han.hasMatch(query)) return han;
    if (_cyrillic.hasMatch(query)) return cyrillic;
    if (_latin.hasMatch(query)) return latin;
    return other;
  }

  static final _han = RegExp(r'\p{Script=Han}', unicode: true);
  static final _cyrillic = RegExp(r'\p{Script=Cyrillic}', unicode: true);
  static final _latin = RegExp(r'\p{Script=Latin}', unicode: true);
}
