import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

// Deleting the active profile activates another one first. The tabs keep
// their loaded state until the coordinator reloads them, so it has to run
// whatever happens to this screen or to the rest of the deletion.

ProfileEntity _profile(String id) => ProfileEntity(
  id: id,
  name: id,
  createdAt: DateTime(2026),
  boxSuffix: '_$id',
);

class _Profiles extends Fake implements GetProfilesUsecase {
  List<ProfileEntity> profiles = [_profile('Anna'), _profile('Ben')];

  @override
  String activeProfileId = 'Anna';

  @override
  List<ProfileEntity> getProfiles() => profiles;

  @override
  ProfileEntity? getActiveProfile() =>
      profiles.where((p) => p.id == activeProfileId).firstOrNull;
}

/// Switches first and removes the boxes after, as the real one does.
class _Delete extends Fake implements DeleteProfileUsecase {
  final _Profiles profiles;
  _Delete(this.profiles);

  // Lazy, so it is created inside the test's fake clock.
  late final boxesRemoved = Completer<void>();

  @override
  Future<bool> deleteProfile(ProfileEntity profile) async {
    final others = profiles.profiles.where((p) => p.id != profile.id).toList();
    if (profiles.activeProfileId == profile.id) {
      profiles.activeProfileId = others.first.id;
    }
    await boxesRemoved.future;
    profiles.profiles = others;
    return true;
  }
}

class _Coordinator extends Fake implements ProfileSwitchCoordinator {
  final switchedTo = <String>[];

  @override
  Future<void> switchTo(BuildContext context, ProfileEntity profile) async {
    expect(context.mounted, isTrue);
    expect(Navigator.maybeOf(context), isNotNull);
    switchedTo.add(profile.id);
  }
}

void main() {
  late _Profiles profiles;
  late _Delete delete;
  late _Coordinator coordinator;

  setUp(() {
    profiles = _Profiles();
    delete = _Delete(profiles);
    coordinator = _Coordinator();
    locator
      ..registerSingleton<GetProfilesUsecase>(profiles)
      ..registerSingleton<DeleteProfileUsecase>(delete)
      ..registerSingleton<ProfileSwitchCoordinator>(coordinator);
  });

  tearDown(() async => locator.reset());

  /// [onError] gets what the deletion throws; without it the test fails.
  Future<void> deleteFromScreen(
    WidgetTester tester,
    String id, {
    void Function(Object error)? onError,
  }) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Text('tabs'),
      ),
    );
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => const ManageProfilesScreen(),
            ),
          ),
    );
    await tester.pumpAndSettle();
    final deleteButton = find.descendant(
      of: find.ancestor(of: find.text(id), matching: find.byType(ListTile)),
      matching: find.byIcon(Icons.delete_outline),
    );
    if (onError == null) {
      await tester.tap(deleteButton);
    } else {
      await runZonedGuarded(
        () => tester.tap(deleteButton),
        (e, _) => onError(e),
      );
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogDeleteLabel));
    // Not settling: a progress indicator runs until the deletion ends.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('deleting the active profile moves the tabs to the next one', (
    tester,
  ) async {
    await deleteFromScreen(tester, 'Anna');
    delete.boxesRemoved.complete();
    await tester.pumpAndSettle();

    expect(coordinator.switchedTo, ['Ben']);
  });

  testWidgets('so it does when the screen is left while it is deleting', (
    tester,
  ) async {
    await deleteFromScreen(tester, 'Anna');
    // The user cannot go back meanwhile, but a tapped notification can.
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    expect(find.byType(ManageProfilesScreen), findsNothing);
    delete.boxesRemoved.complete();
    await tester.pumpAndSettle();

    expect(coordinator.switchedTo, ['Ben']);
  });

  testWidgets('and when the deletion fails after it activated the next one', (
    tester,
  ) async {
    final errors = <Object>[];
    await deleteFromScreen(tester, 'Anna', onError: errors.add);
    delete.boxesRemoved.completeError(StateError('disk is full'));
    await tester.pumpAndSettle();

    expect(errors, [isStateError]);
    expect(coordinator.switchedTo, ['Ben']);
  });

  testWidgets('deleting another profile leaves the tabs alone', (tester) async {
    await deleteFromScreen(tester, 'Ben');
    delete.boxesRemoved.complete();
    await tester.pumpAndSettle();

    expect(coordinator.switchedTo, isEmpty);
    expect(find.text('Ben'), findsNothing);
    expect(find.text('Anna'), findsOneWidget);
  });
}
