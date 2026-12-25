import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_pal_category_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

void main() {
  UserPALEntity? picked;

  Future<void> openDialog(WidgetTester tester) async {
    picked = null;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showDialog<UserPALEntity>(
              context: context,
              builder: (_) => const SetPALCategoryDialog(),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  // #1756: workouts are added on top of the goal, so a level that already
  // counts them would count them twice. Onboarding says so; this has to too.
  testWidgets('says that the level leaves workouts out', (tester) async {
    await openDialog(tester);

    expect(
      find.text(l10nEn.onboardingActivityQuestionSubtitle),
      findsOneWidget,
    );
  });

  testWidgets('every level can still be read and picked on a small screen at '
      '200 % text', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await openDialog(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.bySemanticsLabel(l10nEn.onboardingActivityQuestionSubtitle),
      findsOneWidget,
    );

    Navigator.of(tester.element(find.byType(SetPALCategoryDialog))).pop();
    await tester.pumpAndSettle();

    final levels = {
      l10nEn.palSedentaryLabel: UserPALEntity.sedentary,
      l10nEn.palLowLActiveLabel: UserPALEntity.lowActive,
      l10nEn.palActiveLabel: UserPALEntity.active,
      l10nEn.palVeryActiveLabel: UserPALEntity.veryActive,
    };
    for (final MapEntry(key: label, value: level) in levels.entries) {
      await openDialog(tester);
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(picked, level);
    }
    semantics.dispose();
  });
}
