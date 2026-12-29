import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/custom_activity_template_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_detail_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// A Custom activity template is stored in kcal. Its energy has to read as
/// it was typed, in the list of templates and in the field it fills.
void main() {
  late TextEditingController quantity;

  setUp(() => quantity = TextEditingController(text: '0'));
  tearDown(() => quantity.dispose());

  Future<void> openPicker(
    WidgetTester tester,
    double storedKcal, {
    required bool kj,
  }) async {
    _ignoreListTileInkAssertion();
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(usesKilojoules: kj),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: ActivityDetailBottomSheet(
              activityEntity: PhysicalActivityEntity.custom,
              quantityTextController: quantity,
              activityDetailBloc: _FakeActivityDetailBloc(storedKcal),
              onAddButtonPressed: (_, {customName, saveAsTemplate = false}) =>
                  Future.value(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.bookmark_rounded));
    await tester.pumpAndSettle();
  }

  // 25, 100, 400 and 9805 came back 1 kJ low.
  for (final typed in [1, 25, 100, 399, 400, 9805, 10000]) {
    testWidgets('a template saved with $typed kJ comes back as $typed kJ', (
      tester,
    ) async {
      await openPicker(tester, UnitCalc.kjToKcal(typed.toDouble()), kj: true);
      expect(find.text('$typed kJ'), findsOneWidget);

      await tester.tap(find.text('Boxing'));
      await tester.pumpAndSettle();
      expect(quantity.text, '$typed');
    });
  }

  // 400 kJ is 95.6 kcal.
  for (final (stored, shown) in [
    (250.0, '250'),
    (UnitCalc.kjToKcal(400), '96'),
  ]) {
    testWidgets('$stored kcal reads as $shown kcal', (tester) async {
      await openPicker(tester, stored, kj: false);
      expect(find.text('$shown kcal'), findsOneWidget);

      await tester.tap(find.text('Boxing'));
      await tester.pumpAndSettle();
      expect(quantity.text, shown);
    });
  }

  test('every whole kJ from 1 to 10000 survives the way through kcal', () {
    for (var kj = 1; kj <= 10000; kj++) {
      final stored = UnitCalc.kjToKcal(kj.toDouble());
      expect(UnitCalc.kcalToKj(stored).round(), kj);
    }
  });
}

/// The "Save as template" tile trips a debug-only ink assertion on the
/// sheet's coloured container; see activity_detail_custom_name_test.dart.
void _ignoreListTileInkAssertion() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains(
      'ListTile background color or ink splashes may be invisible',
    )) {
      return;
    }
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {
  _FakeActivityDetailBloc(this.storedKcal);

  final double storedKcal;

  @override
  Future<List<CustomActivityTemplateEntity>>
  loadCustomActivityTemplates() async => [
    CustomActivityTemplateEntity(name: 'Boxing', typicalKcal: storedKcal),
  ];
}
