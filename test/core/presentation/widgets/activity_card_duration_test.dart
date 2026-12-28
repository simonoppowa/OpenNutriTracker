import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// A Custom activity is logged by its energy and stored with 0 minutes, which
/// the card showed as "0 min".
void main() {
  // The app's own font: with the test font's square letters "30 min" wraps.
  setUpAll(() async {
    final bytes = File('fonts/Nunito.ttf').readAsBytesSync();
    await (FontLoader(
      'Nunito',
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });

  Future<void> pumpCard(
    WidgetTester tester,
    double duration, {
    double scale = 1,
  }) => tester.pumpWidget(
    ChangeNotifierProvider<EnergyUnitProvider>(
      create: (_) => EnergyUnitProvider(),
      child: MaterialApp(
        theme: buildAppTheme(AppPalette.light),
        localizationsDelegates: const [
          S.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 393,
                child: ActivityCard(
                  activityEntity: UserActivityEntity(
                    'test',
                    duration,
                    250,
                    DateTime(2026, 12, 28),
                    PhysicalActivityEntity.customNamed('Gardening'),
                    userKcal: 250,
                  ),
                  onItemLongPressed: (_, _) {},
                  firstListElement: false,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  final minutes = find.textContaining('min');

  testWidgets('shows no duration when there is none', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCard(tester, 0);

    expect(minutes, findsNothing);
    expect(find.text('Gardening'), findsOneWidget);
    expect(find.textContaining('250'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('min')), findsNothing);
    semantics.dispose();
  });

  testWidgets('does not round a duration below a minute to 0', (tester) async {
    for (final duration in [1 / 60, 0.5, 0.99]) {
      await pumpCard(tester, duration);
      expect(find.text('<1 min'), findsOneWidget, reason: '$duration');
    }
  });

  testWidgets('shows whole minutes from one minute on', (tester) async {
    for (final (duration, text) in [
      (1.0, '1 min'),
      (30.0, '30 min'),
      (45.9, '45 min'),
    ]) {
      await pumpCard(tester, duration);
      expect(find.text(text), findsOneWidget, reason: '$duration');
    }
  });

  testWidgets('is as tall without a duration as with one', (tester) async {
    for (final scale in [1.0, 1.3, 2.0]) {
      await pumpCard(tester, 30, scale: scale);
      final height = tester.getSize(find.byType(ActivityCard)).height;
      final name = tester.getTopLeft(find.text('Gardening'));

      await pumpCard(tester, 0, scale: scale);
      expect(minutes, findsNothing);
      expect(
        tester.getSize(find.byType(ActivityCard)).height,
        height,
        reason: 'scale $scale',
      );
      expect(
        tester.getTopLeft(find.text('Gardening')),
        name,
        reason: 'scale $scale',
      );
      expect(tester.takeException(), isNull);
    }
  });
}
