import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/core/utils/calc/bmi_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_info_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_overview.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/test_l10n.dart';

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {
  final UserEntity user;

  _FakeGetUserUsecase(this.user);

  @override
  Future<UserEntity> getUserData() async => user;
}

/// 180 cm, so the weight alone sets the category.
UserEntity _user(double weightKG) {
  final base = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  return UserEntity(
    birthday: base.birthday,
    heightCM: 180,
    weightKG: weightKG,
    gender: base.gender,
    goal: base.goal,
    pal: base.pal,
  );
}

const _weightPerCategory = {
  UserNutritionalStatus.underWeight: 55.0,
  UserNutritionalStatus.normalWeight: 70.0,
  UserNutritionalStatus.preObesity: 88.0,
  UserNutritionalStatus.obesityClassI: 110.0,
  UserNutritionalStatus.obesityClassII: 125.0,
  UserNutritionalStatus.obesityClassIII: 140.0,
};

/// Every word that names a category or rates its risk.
final _labels = [
  l10nEn.nutritionalStatusUnderweight,
  l10nEn.nutritionalStatusNormalWeight,
  l10nEn.nutritionalStatusPreObesity,
  l10nEn.nutritionalStatusObeseClassI,
  l10nEn.nutritionalStatusRiskLabel(''),
];

/// Contained, not equal: a card's lines are read as one node.
Finder _spoken(String text) =>
    find.bySemanticsLabel(RegExp(RegExp.escape(text)));

Future<void> _pump(WidgetTester tester, UserEntity user) async {
  await locator.reset();
  locator.registerSingleton<GetUserUsecase>(_FakeGetUserUsecase(user));
  final bmi = BMICalc.getBMI(user)!;
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: Scaffold(
        body: BMIOverview(
          bmiValue: bmi,
          nutritionalStatus: BMICalc.getNutritionalStatus(bmi),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => locator.reset());

  for (final MapEntry(key: status, value: weight)
      in _weightPerCategory.entries) {
    testWidgets('${status.name}: the card shows the number and no category', (
      tester,
    ) async {
      final user = _user(weight);
      expect(BMICalc.getNutritionalStatus(BMICalc.getBMI(user)!), status);
      await _pump(tester, user);

      expect(
        find.text(BMICalc.getBMI(user)!.toStringAsFixed(1)),
        findsOneWidget,
      );
      for (final label in _labels) {
        expect(find.textContaining(label), findsNothing, reason: label);
        expect(_spoken(label), findsNothing, reason: 'spoken: $label');
      }
    });

    testWidgets('${status.name}: a screen reader finds the category through '
        'the labelled info button', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _user(weight));

      final button = find.bySemanticsIdentifier('profile-bmi-details');
      expect(
        tester.getSemantics(
          find.descendant(of: button, matching: find.byType(IconButton)),
        ),
        isSemantics(
          tooltip: l10nEn.bmiDetailsLabel,
          isButton: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(find.byType(BmiInfoScreen), findsOneWidget);
      final context = tester.element(find.byType(BmiInfoScreen));
      expect(
        _spoken(l10nEn.bmiInfoYourCategory(status.getName(context))),
        findsOneWidget,
      );
      expect(
        _spoken(
          l10nEn.nutritionalStatusRiskLabel(status.getRiskStatus(context)),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  }

  testWidgets('the info icon leads to the category, the book to the sources', (
    tester,
  ) async {
    await _pump(tester, _user(88));
    await tester.tap(find.byIcon(Icons.info_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(BmiInfoScreen), findsOneWidget);

    await _pump(tester, _user(88));
    await tester.tap(find.byIcon(Icons.menu_book_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(SourcesScreen), findsOneWidget);
  });

  testWidgets('fits a small phone at 3x text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _pump(tester, _user(140));
    expect(tester.takeException(), isNull);

    await tester.tap(find.bySemanticsIdentifier('profile-bmi-details'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
