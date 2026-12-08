import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

// iPhone Duo held like a book, as the Xcode 27.2 simulator reports it: the
// strip on the right of a 951 pt window, the fold 40 pt wide including
// UIKit's touch margins, so the page is 867 pt with columns 455.5 | 371.5.
const _fold = Rect.fromLTWH(455.5, 0, 40, 669);
const _book = DeviceLayout(
  verticalBarSide: VerticalBarSide.right,
  folds: [DeviceFold(bounds: _fold, active: false)],
  occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
);
const _stripLeft = 867.0;

void _bookWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(951, 669);
  tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
}

/// Open in portrait: the phone layout, no strip and no split.
void _portraitWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(669, 951);
  tester.view.padding = const FakeViewPadding(top: 82, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 82, bottom: 34);
}

const _meal = MealEntity(
  code: 'uuid-oats',
  name: 'Oats',
  url: null,
  mealQuantity: '100',
  mealUnit: 'gml',
  servingQuantity: 100,
  servingUnit: 'gml',
  servingSize: '',
  nutriments: MealNutrimentsEntity(
    energyKcal100: 370,
    carbohydrates100: 60,
    fat100: 7,
    proteins100: 13,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

Finder _field(String label) => find.descendant(
  of: find.widgetWithText(TextFormField, label),
  matching: find.byType(EditableText),
);

void main() {
  setUp(() {
    GetIt.instance.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(),
        _UnusedCustomMealDataSource(),
        _FakeConfigRepository(),
        _UnusedFavouriteMealRepository(),
        _UnusedIntakeRepository(),
      ),
    );
  });

  tearDown(() => GetIt.instance.reset());

  Future<ValueNotifier<DeviceLayout>> pumpEditor(
    WidgetTester tester, {
    required DeviceLayout layout,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = ValueNotifier(layout);
    addTearDown(notifier.dispose);
    final observer = VerticalBarRoutes();
    addTearDown(observer.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          // iOS, where AppBar centres a title with fewer than two actions.
          theme: ThemeData(platform: TargetPlatform.iOS),
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          navigatorObservers: [observer],
          builder: (context, child) => DeviceLayoutScope(
            layout: notifier,
            child: VerticalBarHost(routes: observer, child: child!),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: RouteSettings(
                      arguments: EditMealScreenArguments(
                        DateTime(2026, 12, 8),
                        _meal,
                        IntakeTypeEntity.breakfast,
                        false,
                        editOnly: true,
                      ),
                    ),
                    builder: (_) => const EditMealScreen(),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return notifier;
  }

  testWidgets('held like a book, Save is in the strip and the form splits', (
    tester,
  ) async {
    _bookWindow(tester);
    await pumpEditor(tester, layout: _book);

    final save = find.byTooltip(l10nEn.buttonSaveLabel);
    expect(tester.getRect(save).left, greaterThanOrEqualTo(_stripLeft));
    expect(
      tester.getCenter(find.byType(BackButton)).dy,
      lessThan(tester.getCenter(save).dy),
    );
    expect(find.byType(FilledButton), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.identifier == 'edit-meal-save',
      ),
      findsOneWidget,
    );

    // Leading: what the food is. Trailing: its nutrition.
    expect(
      tester.getRect(_field(l10nEn.mealNameLabel)).right,
      lessThanOrEqualTo(_fold.left),
    );
    final energy = tester.getRect(
      find.ancestor(
        of: find.textContaining(l10nEn.mealEnergyLabel),
        matching: find.byType(TextFormField),
      ),
    );
    expect(energy.left, greaterThanOrEqualTo(_fold.right));
    expect(energy.right, lessThanOrEqualTo(_stripLeft));

    final checked = find.descendant(
      of: find.byType(EditMealScreen),
      matching: find.byWidgetPredicate(
        (w) => w is RichText || w is InkWell || w is EditableText,
      ),
    );
    expect(checked, findsWidgets);
    for (final element in checked.evaluate()) {
      final box = element.renderObject! as RenderBox;
      // Through the full transform: a floating label is scaled down.
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      expect(
        rect.right <= _fold.left || rect.left >= _fold.right,
        isTrue,
        reason: '${element.widget.runtimeType} at $rect reaches into the fold',
      );
    }

    // The strip's Save runs the same save: a blank name is refused.
    await tester.enterText(_field(l10nEn.mealNameLabel), '');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.mealNameValidationError), findsOneWidget);
  });

  testWidgets('typed values survive opening and turning the device', (
    tester,
  ) async {
    _portraitWindow(tester);
    final layout = await pumpEditor(tester, layout: DeviceLayout.compact);
    expect(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel), findsOne);

    await tester.enterText(_field(l10nEn.mealNameLabel), 'Porridge');
    await tester.enterText(_field(l10nEn.mealCarbsLabel), '55');
    await tester.pumpAndSettle();

    String text(String label) =>
        tester.widget<EditableText>(_field(label)).controller.text;

    _bookWindow(tester);
    layout.value = _book;
    await tester.pumpAndSettle();
    expect(text(l10nEn.mealNameLabel), 'Porridge');
    expect(text(l10nEn.mealCarbsLabel), '55');

    _portraitWindow(tester);
    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    expect(text(l10nEn.mealNameLabel), 'Porridge');
    expect(text(l10nEn.mealCarbsLabel), '55');
  });
}

/// Throws on any call the test doesn't expect.
mixin _Unexpected {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetConfigUsecase with _Unexpected implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeConfigRepository with _Unexpected implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.simple.name;
}

class _UnusedCustomMealDataSource
    with _Unexpected
    implements CustomMealDataSource {}

class _UnusedFavouriteMealRepository
    with _Unexpected
    implements FavouriteMealRepository {}

class _UnusedIntakeRepository with _Unexpected implements IntakeRepository {}
