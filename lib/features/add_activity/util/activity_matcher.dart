import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';

/// The add-activity search: [query] anywhere in the name or description.
bool activityMatchesSearch(String query, String name, String description) {
  final formattedQuery = query.toLowerCase();
  return name.toLowerCase().contains(formattedQuery) ||
      description.toLowerCase().contains(formattedQuery);
}

/// An activity with the texts the app shows for it in the user's language.
class NamedActivity {
  final PhysicalActivityEntity activity;
  final String name;
  final String description;

  const NamedActivity({
    required this.activity,
    required this.name,
    required this.description,
  });
}

enum ActivityMatchKind {
  /// The typed text is the activity's name.
  exact,

  /// One activity fits best, but the text was not its name.
  likely,

  /// Several fit equally well; none is chosen.
  ambiguous,
  none,
}

class ActivityMatch {
  final ActivityMatchKind kind;

  /// The match alone for [ActivityMatchKind.exact] and
  /// [ActivityMatchKind.likely], the choices for
  /// [ActivityMatchKind.ambiguous], else empty.
  final List<PhysicalActivityEntity> activities;

  const ActivityMatch(this.kind, [this.activities = const []]);

  PhysicalActivityEntity? get activity =>
      kind == ActivityMatchKind.exact || kind == ActivityMatchKind.likely
      ? activities.single
      : null;
}

final _wordBreak = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
final _unspaced = RegExp(
  r'^[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]+$',
  unicode: true,
);

List<String> _words(String text) => text
    .toLowerCase()
    .split(_wordBreak)
    .where((word) => word.isNotEmpty)
    .toList();

/// A name word is typed whole, cut short ("run" for "running"), or, in a
/// script without spaces, somewhere inside the typed run of characters.
///
/// The cut is limited: an ending is short, and a longer remainder is another
/// word, as in "wall" and "wallyball".
bool _isTypedAs(String nameWord, String typed) =>
    nameWord == typed ||
    (typed.length >= 3 &&
        nameWord.startsWith(typed) &&
        nameWord.length - typed.length <= 4) ||
    (_unspaced.hasMatch(nameWord) && typed.contains(nameWord));

/// Finds the activity [query] names, without word lists and without
/// guessing between equals.
///
/// 1. The whole name.
/// 2. Every word of the name appears in the query, whatever else does:
///    "then easy run" is "running". Two activities that each account for
///    different words ("yoga and pilates") are ambiguous, and so is a name
///    that is only partly there but accounts for more of the query.
/// 3. The add-activity search, when exactly one activity comes up. That is
///    how "karate" finds martial arts, through the description.
ActivityMatch matchActivity(String query, List<NamedActivity> activities) {
  final typed = _words(query);
  if (typed.isEmpty) return const ActivityMatch(ActivityMatchKind.none);

  final full = <(PhysicalActivityEntity, Set<String>)>[];
  final partial = <(PhysicalActivityEntity, Set<String>)>[];
  final exact = <PhysicalActivityEntity>[];
  for (final candidate in activities) {
    final nameWords = _words(candidate.name);
    if (nameWords.join(' ') == typed.join(' ')) exact.add(candidate.activity);

    final used = <String>{};
    var isFull = nameWords.isNotEmpty;
    for (final nameWord in nameWords) {
      final hits = typed.where((word) => _isTypedAs(nameWord, word));
      if (hits.isEmpty) isFull = false;
      used.addAll(hits);
    }
    if (used.isEmpty) continue;
    (isFull ? full : partial).add((candidate.activity, used));
  }

  if (exact.isNotEmpty) return _result(exact, ActivityMatchKind.exact);

  if (full.isNotEmpty) {
    bool accountsForMore(Set<String> a, Set<String> b) =>
        a.length > b.length && a.containsAll(b);
    final all = [...full, ...partial];
    final best = full.where(
      (c) => !full.any((other) => accountsForMore(other.$2, c.$2)),
    );
    return _result(
      {
        for (final c in best) ...[
          c.$1,
          for (final other in all)
            if (accountsForMore(other.$2, c.$2)) other.$1,
        ],
      }.toList(),
      ActivityMatchKind.likely,
    );
  }

  final text = query.trim();
  final searched = text.length < 3 && !_unspaced.hasMatch(text)
      ? const <PhysicalActivityEntity>[]
      : [
          for (final candidate in activities)
            if (activityMatchesSearch(
              text,
              candidate.name,
              candidate.description,
            ))
              candidate.activity,
        ];
  if (searched.isNotEmpty) return _result(searched, ActivityMatchKind.likely);

  // Only parts of names. Offered, never chosen.
  return partial.isEmpty
      ? const ActivityMatch(ActivityMatchKind.none)
      : ActivityMatch(ActivityMatchKind.ambiguous, [
          for (final c in partial) c.$1,
        ]);
}

ActivityMatch _result(
  List<PhysicalActivityEntity> found,
  ActivityMatchKind single,
) => ActivityMatch(
  found.length == 1 ? single : ActivityMatchKind.ambiguous,
  found,
);
