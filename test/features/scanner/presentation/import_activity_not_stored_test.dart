import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_activity_payload.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_activity_scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_reload_blocs.dart';
import '../../../helpers/test_l10n.dart';

const _workout = [
  PhysicalActivityFixtures.moderateBicycling,
  PhysicalActivityFixtures.lightDancing,
  PhysicalActivityFixtures.vigorousRunning,
];

/// A shared workout of three activities that is stored only in part, or not
/// at all, must not be reported as imported, and the part that is left must
/// not go to another profile.
void main() {
  late _FakeActivityDetailBloc bloc;
  late _FakeGetUser getUser;
  late ReloadRecorder reloads;

  setUp(() {
    bloc = _FakeActivityDetailBloc();
    getUser = _FakeGetUser();
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton<ActivityDetailBloc>(bloc)
      ..registerSingleton<GetUserUsecase>(getUser)
      ..registerSingleton<GetPhysicalActivityUsecase>(_FakeGetActivities());
  });

  tearDown(() async => locator.reset());

  /// Pastes the code of [items] and stops at the confirm dialog.
  Future<void> openConfirm(
    WidgetTester tester, [
    List<PhysicalActivityEntity> items = _workout,
  ]) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const Scaffold(body: Text('main screen')),
      ),
    );
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => const ImportActivityScannerScreen(),
            ),
          ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l10nEn.pasteCodeLabel));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      SharedActivityPayload(
        version: 1,
        items: [
          for (final activity in items)
            SharedActivityItem(code: activity.code, duration: 30),
        ],
      ).toJsonString(),
    );
    await tester.tap(
      find.widgetWithText(TextButton, l10nEn.importActivityLabel),
    );
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
  }

  void expectProfileChanged() {
    expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
    expect(find.text(l10nEn.importActivitySuccessLabel), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  }

  testWidgets('a switch before the first activity stores none of them', (
    tester,
  ) async {
    await openConfirm(tester);
    final other = Completer<void>();
    unawaited(withTrackedDayLock(() => other.future));
    final switched = withProfileSwitchLock(() async {});

    await confirm(tester);
    other.complete();
    await switched;
    await tester.pumpAndSettle();

    expect(bloc.stored, isEmpty);
    expectProfileChanged();
    expect(reloads.log, isEmpty);
  });

  testWidgets('a switch while the user is read stores none of them', (
    tester,
  ) async {
    await openConfirm(tester);
    getUser.gate = Completer<void>();

    await confirm(tester);
    await withProfileSwitchLock(() async {});
    getUser.gate!.complete();
    await tester.pumpAndSettle();

    expect(bloc.stored, isEmpty);
    expectProfileChanged();
  });

  testWidgets('a switch between two activities stops the import', (
    tester,
  ) async {
    await openConfirm(tester);
    bloc.gate = Completer<void>();

    await confirm(tester);
    final switched = withProfileSwitchLock(() async {});
    bloc.gate!.complete();
    await switched;
    await tester.pumpAndSettle();

    expect(bloc.stored, [_workout.first.code]);
    expectProfileChanged();
    // The first one is stored, so the pages have to show it.
    expect(reloads.diaryReloaded, isTrue);
  });

  testWidgets('a failure halfway offers only the rest again', (tester) async {
    await openConfirm(tester);
    bloc.failOn = _workout[1].code;

    await confirm(tester);

    expect(bloc.stored, [_workout[0].code]);
    expect(find.text(l10nEn.importActivitySuccessLabel), findsNothing);
    expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
    expect(find.text(l10nEn.importActivityConfirmTitle(2)), findsOneWidget);
    expect(reloads.diaryReloaded, isTrue);

    bloc.failOn = null;
    await confirm(tester);

    expect(bloc.stored, [for (final activity in _workout) activity.code]);
    expect(find.text(l10nEn.importActivitySuccessLabel), findsOneWidget);
    expect(find.byType(ImportActivityScannerScreen), findsNothing);
  });

  // Offering it again would log it twice.
  testWidgets('an activity that failed but could not be taken back is not '
      'offered again', (tester) async {
    await openConfirm(tester);
    bloc
      ..notUndoneOn = _workout[0].code
      ..failOn = _workout[1].code;

    await confirm(tester);

    expect(bloc.stored, [_workout[0].code]);
    expect(find.text(l10nEn.importActivityConfirmTitle(2)), findsOneWidget);
    expect(reloads.diaryReloaded, isTrue);

    bloc.failOn = null;
    await confirm(tester);

    expect(bloc.stored, [for (final activity in _workout) activity.code]);
    expect(find.text(l10nEn.importActivitySuccessLabel), findsOneWidget);
  });

  testWidgets('declining the rest leaves the import screen usable', (
    tester,
  ) async {
    await openConfirm(tester);
    bloc.failOn = _workout[0].code;

    await confirm(tester);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(bloc.stored, isEmpty);
    expect(reloads.log, isEmpty);
    expect(find.byType(ImportActivityScannerScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a failure after Back is said without a dialog', (tester) async {
    await openConfirm(tester);
    bloc
      ..gate = Completer<void>()
      ..failOn = _workout[1].code;

    await confirm(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    bloc.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('main screen'), findsOneWidget);
  });
}

/// Writes as the real bloc does: under the lock, where a profile switch can
/// drop it.
class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {
  final stored = <String>[];
  String? failOn;
  String? notUndoneOn;

  /// Set to make every write wait for it.
  Completer<void>? gate;

  @override
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day, {
    double? sourceReportedKcal,
  }) async {
    final written = await withTrackedDayLockOnProfile(() async {
      await gate?.future;
      if (activityEntity.code == failOn) throw StateError('disk full');
      stored.add(activityEntity.code);
      if (activityEntity.code == notUndoneOn) {
        throw ActivityNotUndoneException('disk full');
      }
      return true;
    });
    return written ?? false;
  }
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  Completer<void>? gate;

  @override
  Future<UserEntity> getUserData() async {
    await gate?.future;
    return UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  }
}

class _FakeGetActivities extends Fake implements GetPhysicalActivityUsecase {
  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async =>
      _workout;
}
