import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/activities_bloc.dart';

/// The activity list finds a name or a description with or without accents,
/// and puts the ones that hold the text as typed first (#576).
void main() {
  testWidgets('accents', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    final bloc = ActivitiesBloc(
      _Activities([
        _Activity('Pêche', 'sur la berge'),
        _Activity('Peche au gros', 'en mer'),
        _Activity('Turnen', 'leichte Übung'),
      ]),
    );
    addTearDown(bloc.close);
    Future<List<String>> found(String query) async {
      bloc.add(SearchActivitiesEvent(context: context, searchString: query));
      final state =
          await bloc.stream.firstWhere((s) => s is ActivitiesLoadedState)
              as ActivitiesLoadedState;
      return [for (final activity in state.activities) activity.code];
    }

    bloc.add(LoadActivitiesEvent(context: context));
    await bloc.stream.firstWhere((s) => s is ActivitiesLoadedState);

    expect(await found('peche'), ['Peche au gros', 'Pêche']);
    expect(await found('PÊCHE'), ['Pêche', 'Peche au gros']);
    expect(await found('ubung'), ['Turnen']);
    expect(await found('uebung'), ['Turnen']);
    expect(await found('tennis'), isEmpty);
    expect(await found(''), hasLength(3));
    expect(await found(' '), hasLength(3));
  });
}

class _Activity extends PhysicalActivityEntity {
  const _Activity(String name, String description)
    : super(
        name,
        name,
        description,
        5,
        const [],
        PhysicalActivityTypeEntity.sport,
      );

  @override
  String getName(BuildContext context) => specificActivity;

  @override
  String getDescription(BuildContext context) => description;
}

class _Activities implements GetPhysicalActivityUsecase {
  _Activities(this.activities);

  final List<PhysicalActivityEntity> activities;

  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async =>
      activities;
}
