import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_activity_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../helpers/test_l10n.dart';

final _dialog = find.byType(EditActivityDialog);
final _field = find.byType(TextField);
final _invalid = find.text(l10nEn.bulkAddRowQuantityInvalid);
final _tooSmall = find.text(l10nEn.bulkAddRowQuantityTooSmall);

UserActivityEntity _ride(double minutes) => UserActivityEntity(
  'ride',
  minutes,
  150,
  DateTime(2026, 10, 4, 18),
  PhysicalActivityFixtures.moderateBicycling,
);

UserActivityEntity _custom(double kcal) => UserActivityEntity(
  'custom',
  0,
  kcal,
  DateTime(2026, 10, 4, 18),
  PhysicalActivityEntity.custom,
  userKcal: kcal,
);

/// What the dialog closed with. Neither caller writes anything on null.
class _Closed {
  bool done = false;
  double? result;
}

Future<_Closed> _open(
  WidgetTester tester,
  UserActivityEntity activity, {
  EnergyUnit energyUnit = EnergyUnit.kcal,
  double textScale = 1,
}) async {
  final closed = _Closed();
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
      child: MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              closed.result = await showDialog<double>(
                context: context,
                builder: (_) => EditActivityDialog(activityEntity: activity),
              );
              closed.done = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return closed;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _tapOk(WidgetTester tester) => _tap(tester, l10nEn.dialogOKLabel);

String _text(WidgetTester tester) =>
    tester.widget<TextField>(_field).controller!.text;

void main() {
  for (final (name, activity, unit, shown) in [
    ('whole minutes', _ride(30), EnergyUnit.kcal, '30'),
    ('12.5 minutes', _ride(12.5), EnergyUnit.kcal, '12.5'),
    ('half a minute', _ride(0.5), EnergyUnit.kcal, '0.5'),
    ('a second', _ride(1 / 60), EnergyUnit.kcal, '0.02'),
    ('less than shown', _ride(0.004), EnergyUnit.kcal, '0'),
    ('a long tail of minutes', _ride(37 + 1 / 3), EnergyUnit.kcal, '37.33'),
    ('whole kcal', _custom(200), EnergyUnit.kcal, '200'),
    ('150.75 kcal', _custom(150.75), EnergyUnit.kcal, '150.75'),
    ('200 kcal as kJ', _custom(200), EnergyUnit.kJ, '836.8'),
    ('200 kcal as Wh', _custom(200), EnergyUnit.wh, '232.44'),
    ('1500 kJ typed before', _custom(1500 / 4.184), EnergyUnit.kJ, '1500'),
  ]) {
    testWidgets('$name: shows $shown, and OK without a change stores '
        'nothing', (tester) async {
      final closed = await _open(tester, activity, energyUnit: unit);
      expect(_text(tester), shown);

      await _tapOk(tester);

      expect(_dialog, findsNothing);
      expect(closed.done, isTrue);
      expect(closed.result, isNull);
    });
  }

  testWidgets('the shown amount typed again stores nothing', (tester) async {
    final closed = await _open(tester, _ride(37 + 1 / 3));
    await tester.enterText(_field, '40');
    await tester.enterText(_field, '37,33');
    await _tapOk(tester);

    expect(closed.done, isTrue);
    expect(closed.result, isNull);
  });

  for (final typed in ['12.5', '12,5']) {
    for (final (name, activity, unit, result) in [
      ('minutes', _ride(30), EnergyUnit.kcal, 12.5),
      ('minutes with kJ on', _ride(30), EnergyUnit.kJ, 12.5),
      ('kcal', _custom(200), EnergyUnit.kcal, 12.5),
      ('kJ', _custom(200), EnergyUnit.kJ, 12.5 / 4.184),
      ('minutes with Wh on', _ride(30), EnergyUnit.wh, 12.5),
      ('Wh', _custom(200), EnergyUnit.wh, 45 / 4.184),
    ]) {
      testWidgets('$typed is read as $name', (tester) async {
        final closed = await _open(tester, activity, energyUnit: unit);
        await tester.enterText(_field, typed);
        await _tapOk(tester);

        expect(_dialog, findsNothing);
        expect(closed.result, closeTo(result, 1e-9));
      });
    }
  }

  for (final (name, activity, unit) in [
    ('minutes', _ride(30), EnergyUnit.kcal),
    ('kcal', _custom(200), EnergyUnit.kcal),
    ('kJ', _custom(200), EnergyUnit.kJ),
    ('Wh', _custom(200), EnergyUnit.wh),
  ]) {
    for (final (kind, typed, error) in [
      ('empty', '', _invalid),
      ('only a separator', ',', _invalid),
      // More than a double can hold.
      ('too high', '9' * 400, _invalid),
      ('0', '0', _tooSmall),
      ('0,00', '0,00', _tooSmall),
    ]) {
      testWidgets('$name, $kind: says so, stays open, and takes a corrected '
          'amount', (tester) async {
        final closed = await _open(tester, activity, energyUnit: unit);
        await tester.enterText(_field, typed);
        await tester.pumpAndSettle();
        await _tapOk(tester);

        expect(_dialog, findsOneWidget);
        expect(error, findsOneWidget);
        expect(closed.done, isFalse);

        await tester.enterText(_field, '45');
        await tester.pumpAndSettle();
        expect(error, findsNothing);
        await _tapOk(tester);

        expect(_dialog, findsNothing);
        expect(closed.result, closeTo(
            activity.physicalActivityEntity.isCustom ? unit.toKcal(45) : 45,
            1e-9,
          ));
      });
    }
  }

  testWidgets('a long but finite amount is taken, as when logging it', (
    tester,
  ) async {
    final closed = await _open(tester, _custom(200));
    await tester.enterText(_field, '12000');
    await _tapOk(tester);

    expect(closed.result, 12000);
  });

  testWidgets('a key that is no part of a number is dropped', (tester) async {
    await _open(tester, _ride(30));
    await tester.enterText(_field, '-5');
    expect(_text(tester), '30');
  });

  testWidgets('the keyboard has a decimal key', (tester) async {
    await _open(tester, _ride(30));
    expect(
      tester.widget<TextField>(_field).keyboardType,
      const TextInputType.numberWithOptions(decimal: true),
    );
  });

  for (final typed in ['45', '', '0']) {
    testWidgets('Cancel with "$typed" typed stores nothing', (tester) async {
      final closed = await _open(tester, _ride(30));
      await tester.enterText(_field, typed);
      await _tap(tester, l10nEn.dialogCancelLabel);

      expect(_dialog, findsNothing);
      expect(closed.done, isTrue);
      expect(closed.result, isNull);
    });
  }

  testWidgets('the whole error can be reached above the keyboard on a small '
      'phone at a large font', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1
      ..viewInsets = const FakeViewPadding(bottom: 253);
    addTearDown(tester.view.reset);
    await _open(tester, _ride(30), textScale: 2);
    await tester.enterText(_field, '');
    await tester.ensureVisible(find.text(l10nEn.dialogOKLabel));
    await _tapOk(tester);
    await tester.ensureVisible(_invalid);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_invalid.hitTestable(), findsOneWidget);
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: _invalid, matching: find.byType(RichText)),
          )
          .didExceedMaxLines,
      isFalse,
    );
  });
}
