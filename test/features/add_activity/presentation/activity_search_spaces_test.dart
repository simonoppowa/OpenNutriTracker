// Keyboards add a space after a suggested word, and the activity search
// compared that space too: "yoga " found nothing, and the All tab then stayed
// blank without saying so.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
import 'package:opennutritracker/core/data/repository/physical_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/recent_activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/activity_item_card.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/no_results_widget.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

class _NoRecentActivities extends Fake implements GetUserActivityUsecase {
  @override
  Future<List<UserActivityEntity>> getRecentUserActivity() async => const [];
}

void main() {
  late ActivitiesBloc bloc;

  setUp(() {
    GetIt.instance
      // The shipped activity list, so the names are the ones users search.
      ..registerFactory(
        () => bloc = ActivitiesBloc(
          GetPhysicalActivityUsecase(
            PhysicalActivityRepository(PhysicalActivityDataSource()),
          ),
        ),
      )
      ..registerFactory(() => RecentActivitiesBloc(_NoRecentActivities()));
  });

  tearDown(() => GetIt.instance.reset());

  Future<void> openScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          theme: buildAppTheme(AppPalette.light),
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: RouteSettings(
              arguments: AddActivityScreenArguments(day: DateTime(2026, 10, 1)),
            ),
            builder: (_) => const AddActivityScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<List<String>> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pumpAndSettle();
    final state = bloc.state as ActivitiesLoadedState;
    return [for (final activity in state.activities) activity.code];
  }

  testWidgets('spaces around and between words do not matter', (tester) async {
    await openScreen(tester);

    final yoga = await search(tester, 'yoga');
    expect(yoga, isNotEmpty);
    for (final typed in ['yoga ', ' yoga', '  Yoga \t', 'yoga\u00a0']) {
      expect(await search(tester, typed), yoga, reason: '"$typed"');
      expect(find.byType(ActivityItemCard), findsWidgets);
    }

    final dog = await search(tester, 'the dog');
    expect(dog, isNotEmpty);
    expect(await search(tester, 'the   dog '), dog);
    // The space between two words still counts.
    expect(await search(tester, 'thedog'), isEmpty);
  });

  testWidgets('only spaces shows every activity', (tester) async {
    await openScreen(tester);

    final all = (bloc.state as ActivitiesLoadedState).activities.length;
    expect(all, greaterThan(0));
    expect(await search(tester, 'zzz'), isEmpty);
    expect(await search(tester, '   '), hasLength(all));
    expect(await search(tester, ''), hasLength(all));
    expect(find.byType(NoResultsWidget), findsNothing);
  });

  testWidgets('no match says so on All, until something matches again', (
    tester,
  ) async {
    await openScreen(tester);
    expect(find.byType(NoResultsWidget), findsNothing);

    await search(tester, 'zzz ');
    expect(find.byType(NoResultsWidget), findsOneWidget);

    await search(tester, 'yoga');
    expect(find.byType(NoResultsWidget), findsNothing);
    expect(find.byType(ActivityItemCard), findsWidgets);
  });

  testWidgets('the text fits above an open keyboard', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await openScreen(tester);

    await search(tester, 'zzz');
    expect(find.byType(NoResultsWidget), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
