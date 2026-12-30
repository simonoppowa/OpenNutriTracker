import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_gender_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_about_you_page_body.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/contrast.dart';
import '../../../../helpers/test_l10n.dart';

/// The adult-equation notice on the birthday page. The calorie goal comes
/// from the IOM 2005 adult equations, so a 13-17 year old is told where the
/// number comes from rather than handed it silently.
void main() {
  final noticeText = l10nEn.onboardingAdultEquationNotice;

  Future<void> pumpFirstPage(
    WidgetTester tester, {
    DateTime? birthday,
    UserGenderSelectionEntity? gender,
    void Function(bool active, DateTime? birthday)? onChanged,
    AppPalette? palette,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: palette == null ? null : buildAppTheme(palette),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: OnboardingAboutYouPageBody(
            setPageContent: (active, _, _, birthday) =>
                onChanged?.call(active, birthday),
            initialGender: gender,
            initialBirthday: birthday,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  DateTime yearsAgo(int years) {
    final now = DateTime.now();
    return DateTime(now.year - years, now.month, now.day);
  }

  testWidgets('no birthday chosen yet shows no notice', (tester) async {
    await pumpFirstPage(tester);

    expect(find.text(noticeText), findsNothing);
  });

  testWidgets('a 15 year old sees the notice', (tester) async {
    await pumpFirstPage(tester, birthday: yearsAgo(15));

    expect(find.text(noticeText), findsOneWidget);
  });

  testWidgets('a 13 year old sees the notice', (tester) async {
    await pumpFirstPage(tester, birthday: yearsAgo(13));

    expect(find.text(noticeText), findsOneWidget);
  });

  testWidgets('an adult does not', (tester) async {
    await pumpFirstPage(tester, birthday: yearsAgo(30));

    expect(find.text(noticeText), findsNothing);
  });

  // 18 still sees it: the IOM equations behind the goal are published for
  // "ages 19 years and older", so an 18-year-old is outside their stated
  // range even though they are legally an adult (#987).
  testWidgets('exactly 18 still sees the notice', (tester) async {
    await pumpFirstPage(tester, birthday: yearsAgo(18));

    expect(find.text(noticeText), findsOneWidget);
  });

  // Someone born 19 years ago may still be 18, and the year alone does not
  // say, so the notice errs towards showing (#1313).
  testWidgets('a year whose youngest are 18 still shows the notice', (
    tester,
  ) async {
    await pumpFirstPage(tester, birthday: yearsAgo(19));

    // On the last day of the year they have all turned 19.
    final now = DateTime.now();
    final allTurned = now.month == DateTime.december && now.day == 31;
    expect(find.text(noticeText), allTurned ? findsNothing : findsOneWidget);
  });

  testWidgets('a year whose youngest are 19 does not', (tester) async {
    await pumpFirstPage(tester, birthday: yearsAgo(20));

    expect(find.text(noticeText), findsNothing);
  });

  group('chosen gender', () {
    Finder chip(UserGenderSelectionEntity gender) => find.descendant(
      of: find.bySemanticsIdentifier('onboarding-gender-${gender.name}'),
      matching: find.byType(ChoiceChip),
    );
    ShapeDecoration decorationOf(WidgetTester tester, Finder chip) =>
        tester
                .widget<Ink>(
                  find.descendant(of: chip, matching: find.byType(Ink)),
                )
                .decoration!
            as ShapeDecoration;
    Color fillOf(WidgetTester tester, Finder chip) =>
        decorationOf(tester, chip).color!;
    BorderSide sideOf(WidgetTester tester, Finder chip) =>
        (decorationOf(tester, chip).shape as OutlinedBorder).side;

    void expectOnlyChosen(
      WidgetTester tester,
      AppPalette palette,
      UserGenderSelectionEntity selection,
    ) {
      final chosen = chip(selection);
      for (final gender in UserGenderSelectionEntity.values) {
        if (gender == selection) continue;
        final other = chip(gender);
        expect(fillOf(tester, chosen), isNot(fillOf(tester, other)));
        expect(sideOf(tester, other).width, 0);
      }
      expect(sideOf(tester, chosen).width, 1.5);
      expect(sideOf(tester, chosen).color, palette.accent);
      expect(tester.widget<ChoiceChip>(chosen).showCheckmark, isFalse);

      final label = tester.widget<RichText>(
        find.descendant(
          of: find.descendant(of: chosen, matching: find.byType(Text)),
          matching: find.byType(RichText),
        ),
      );
      expect(
        contrastRatio(
          label.text.style!.color!,
          Color.alphaBlend(fillOf(tester, chosen), palette.canvas),
        ),
        greaterThanOrEqualTo(4.5),
      );
    }

    for (final palette in [AppPalette.light, AppPalette.dark]) {
      testWidgets('the chosen gender stands out from the others, '
          '${palette.brightness.name}', (tester) async {
        await pumpFirstPage(
          tester,
          gender: UserGenderSelectionEntity.genderFemale,
          palette: palette,
        );

        expectOnlyChosen(
          tester,
          palette,
          UserGenderSelectionEntity.genderFemale,
        );

        await tester.tap(chip(UserGenderSelectionEntity.genderMale));
        await tester.pumpAndSettle();

        expectOnlyChosen(tester, palette, UserGenderSelectionEntity.genderMale);
      });
    }
  });

  group('year of birth (#1313)', () {
    Finder field() => find.bySemanticsIdentifier('onboarding-birthday-field');
    String shown(WidgetTester tester) => tester
        .widget<TextFormField>(find.byType(TextFormField))
        .controller!
        .text;

    testWidgets('a picked year is all that is shown and kept', (tester) async {
      final reports = <(bool, DateTime?)>[];
      await pumpFirstPage(
        tester,
        gender: UserGenderSelectionEntity.genderFemale,
        onChanged: (active, birthday) => reports.add((active, birthday)),
      );
      final year = DateTime.now().year - 32;

      await tester.tap(field());
      await tester.pumpAndSettle();
      await tester.tap(find.text('$year'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(shown(tester), '$year');
      expect(reports, [(true, DateTime(year, 7, 1))]);
    });

    testWidgets('cancelling leaves the field empty and the page blocked', (
      tester,
    ) async {
      final reports = <(bool, DateTime?)>[];
      await pumpFirstPage(
        tester,
        gender: UserGenderSelectionEntity.genderFemale,
        onChanged: (active, birthday) => reports.add((active, birthday)),
      );

      await tester.tap(field());
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();

      expect(shown(tester), isEmpty);
      expect(reports, isEmpty);
    });

    testWidgets('a year without a gender does not unlock the page', (
      tester,
    ) async {
      final reports = <(bool, DateTime?)>[];
      await pumpFirstPage(
        tester,
        onChanged: (active, birthday) => reports.add((active, birthday)),
      );

      await tester.tap(field());
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(reports, [(false, null)]);
    });
  });
}
