import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/activity_detail/activity_detail_screen.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_detail_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../fixture/user_entity_fixtures.dart';

/// The line under the icon repeats the typed minutes next to the energy.
void main() {
  setUp(
    () => GetIt.instance.registerFactory<ActivityDetailBloc>(
      () => ActivityDetailBloc(
        _FakeGetUser(),
        _FakeAddActivity(),
        _FakeAddTrackedDay(),
        _FakeGetKcalGoal(),
        _FakeGetMacroGoal(),
        _FakeAddTemplate(),
        _FakeGetTemplates(),
      ),
    ),
  );

  tearDown(GetIt.instance.reset);

  for (final (typed, shown) in [
    ('0', ' / 0 min'),
    ('0.5', ' / <1 min'),
    ('1', ' / 1 min'),
    ('30', ' / 30 min'),
  ]) {
    testWidgets('$typed typed minutes read "$shown"', (tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<EnergyUnitProvider>(
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.supportedLocales,
            onGenerateInitialRoutes: (_) => [
              MaterialPageRoute<void>(
                settings: RouteSettings(
                  arguments: ActivityDetailScreenArguments(
                    PhysicalActivityFixtures.moderateBicycling,
                    DateTime(2026, 12, 28),
                  ),
                ),
                builder: (_) => const ActivityDetailScreen(),
              ),
            ],
            onGenerateRoute: (_) => null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(ActivityDetailBottomSheet),
              matching: find.byType(EditableText),
            )
            .first,
        typed,
      );
      await tester.pumpAndSettle();

      expect(find.text(shown, skipOffstage: false), findsOneWidget);
    });
  }
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _FakeAddActivity extends Fake implements AddUserActivityUsecase {}

class _FakeAddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _FakeGetKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoal extends Fake implements GetMacroGoalUsecase {}

class _FakeAddTemplate extends Fake
    implements AddCustomActivityTemplateUsecase {}

class _FakeGetTemplates extends Fake
    implements GetCustomActivityTemplatesUsecase {}
