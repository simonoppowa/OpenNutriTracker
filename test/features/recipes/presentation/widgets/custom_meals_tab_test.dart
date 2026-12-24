import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/custom_meals_tab.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Holds one state; the dialog under test only opens over it.
class _FakeCustomMealsBloc extends Cubit<CustomMealsState>
    implements CustomMealsBloc {
  _FakeCustomMealsBloc(super.initialState);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

void main() {
  // The meal library is shared, so a delete reaches the diaries of profiles
  // the user is not looking at (#1421). They have to know before confirming.
  testWidgets('the delete dialog says entries go in every profile', (
    tester,
  ) async {
    final bloc = _FakeCustomMealsBloc(
      CustomMealsLoadedState(meals: [MealEntity.empty()]),
    );
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: BlocProvider<CustomMealsBloc>.value(
            value: bloc,
            child: const CustomMealsTab(usesImperialUnits: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('every profile'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('in this profile'), findsNothing);
  });
}
