import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_activity/util/activity_matcher.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// Runs against the shipped list and translations, since how well plain
/// text matches is a property of those names.
Future<List<NamedActivity>> namedActivities(
  WidgetTester tester,
  String language,
) async {
  late List<NamedActivity> result;
  final dbos = PhysicalActivityDataSource().getPhysicalActivityList();
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(),
      child: MaterialApp(
        locale: Locale(language),
        supportedLocales: S.supportedLocales,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) {
            result = [
              for (final dbo in dbos)
                () {
                  final a = PhysicalActivityEntity.fromPhysicalActivityDBO(dbo);
                  return NamedActivity(
                    activity: a,
                    name: a.getName(context),
                    description: a.getDescription(context),
                  );
                }(),
            ];
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  await tester.pump();
  return result;
}

void main() {
  void check(
    String language,
    Map<String, (ActivityMatchKind, List<String>)> cases,
  ) {
    testWidgets('shipped names, $language', (tester) async {
      final activities = await namedActivities(tester, language);
      cases.forEach((query, expected) {
        final match = matchActivity(query, activities);
        expect(match.kind, expected.$1, reason: query);
        final codes = match.activities.map((a) => a.code);
        expect(codes, containsAll(expected.$2), reason: query);
        expect(match.activity?.code, switch (match.kind) {
          ActivityMatchKind.exact ||
          ActivityMatchKind.likely => expected.$2.single,
          _ => isNull,
        }, reason: query);
      });
    });
  }

  const exact = ActivityMatchKind.exact;
  const likely = ActivityMatchKind.likely;
  const ambiguous = ActivityMatchKind.ambiguous;
  const none = ActivityMatchKind.none;

  check('en', {
    'running': (exact, ['12150']),
    'Yoga': (exact, ['02160']),
    'tennis': (exact, ['15675']),
    'run': (likely, ['12150']),
    'easy run': (likely, ['12150']),
    'then yoga': (likely, ['02160']),
    'swim': (likely, ['18350']),
    'run on treadmill': (likely, ['12180']),
    'walk the dog': (likely, ['17165']),
    'mountain bicycling': (likely, ['01009']),
    // The existing search finds one; it is offered, not chosen.
    'karate': (none, ['15430']),
    'dance': (none, ['15750']),
    'skate': (none, ['15580']),
    // Several fit.
    'yoga and pilates': (ambiguous, ['02160', '02165']),
    'dog walk': (ambiguous, ['17160', '17165']),
    'skating': (ambiguous, ['15590', '19030']),
    'football': (ambiguous, ['15230', '15235']),
    'cycling': (ambiguous, ['01015', '01070']),
    // Nothing does.
    'quidditch': (none, []),
    'wall sit': (none, []),
    'go': (none, []),
    '': (none, []),
    '!!!': (none, []),
  });

  check('de', {
    'laufen': (exact, ['12150']),
    'lockeres Laufen': (likely, ['12150']),
    'Schwimmen': (exact, ['18350']),
    // Not translated yet, so the English name is what the app shows.
    'dann Yoga': (likely, ['02160']),
    // Two rows carry the same German name.
    'Boxen': (ambiguous, ['15100', '15110']),
    'Tauchen': (ambiguous, ['18090', '18200']),
    // An English name the German list does not show.
    'swimming': (none, []),
  });

  check('zh', {
    '跑步': (exact, ['12150']),
    '轻松跑步': (likely, ['12150']),
    '然后 瑜伽': (likely, ['02160']),
  });

  testWidgets('very long input', (tester) async {
    final activities = await namedActivities(tester, 'en');
    final match = matchActivity('${'lorem ' * 5000}run', activities);
    expect(match.activity?.code, '12150');
  });

  test('no activities', () {
    expect(matchActivity('run', const []).kind, none);
  });
}
