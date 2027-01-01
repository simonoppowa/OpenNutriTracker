import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_activity_payload.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_activity_scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_reload_blocs.dart';
import '../../../helpers/test_l10n.dart';

const _running = PhysicalActivityFixtures.vigorousRunning;
final _runningCode = _running.code;

UserActivityEntity _custom(PhysicalActivityEntity activity, double kcal) =>
    UserActivityEntity(
      'custom',
      0,
      kcal,
      DateTime(2026, 12, 28),
      activity,
      userKcal: kcal,
    );

/// A shared workout with Custom activities, and one of which not everything
/// can be stored: what is stored, and what the user is told.
void main() {
  late _FakeActivityDetailBloc bloc;
  late ReloadRecorder reloads;

  setUp(() {
    bloc = _FakeActivityDetailBloc();
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton<ActivityDetailBloc>(bloc)
      ..registerSingleton<GetUserUsecase>(_FakeGetUser())
      ..registerSingleton<GetPhysicalActivityUsecase>(_FakeGetActivities());
  });

  tearDown(() async => locator.reset());

  Future<void> pushImport(WidgetTester tester, {String? initialCode}) async {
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
              settings: RouteSettings(
                arguments: ImportActivityScannerArguments(
                  initialCode: initialCode,
                ),
              ),
              builder: (_) => const ImportActivityScannerScreen(),
            ),
          ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> paste(WidgetTester tester, String code) async {
    await tester.tap(find.byTooltip(l10nEn.pasteCodeLabel));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), code);
    await tester.tap(
      find.widgetWithText(TextButton, l10nEn.importActivityLabel),
    );
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
  }

  /// The snack bars wait for each other, so this lets each one time out.
  Future<List<String>> messages(WidgetTester tester) async {
    final texts = <String>[];
    while (find.byType(SnackBar).evaluate().isNotEmpty) {
      final text = find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(Text),
      );
      texts.add(tester.widget<Text>(text).data!);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }
    return texts;
  }

  final shared = SharedActivityPayload.fromUserActivityList([
    _custom(PhysicalActivityEntity.customNamed('Evening ride'), 312.5),
    _custom(PhysicalActivityEntity.custom, 80),
  ]).toJsonString();

  void expectBothStored() {
    expect(
      [for (final (kcal, activity) in bloc.stored) (kcal, activity.customName)],
      [(312.5, 'Evening ride'), (80.0, null)],
    );
    expect(bloc.stored.every((entry) => entry.$2.isCustom), isTrue);
  }

  testWidgets('a pasted code brings Custom activities with name and kcal', (
    tester,
  ) async {
    await pushImport(tester);
    await paste(tester, shared);
    await confirm(tester);

    expectBothStored();
    expect(await messages(tester), [l10nEn.importActivitySuccessLabel]);
    expect(reloads.diaryReloaded, isTrue);
  });

  testWidgets('so does a code handed over by the barcode scanner', (
    tester,
  ) async {
    await pushImport(tester, initialCode: shared);
    await confirm(tester);

    expectBothStored();
    expect(await messages(tester), [l10nEn.importActivitySuccessLabel]);
  });

  testWidgets('a code of an older app stores the rest and says what is '
      'missing', (tester) async {
    await pushImport(tester);
    await paste(tester, '[1,[["99999",0.0],["$_runningCode",30.0]]]');
    await confirm(tester);

    expect(bloc.stored.single.$2.code, _runningCode);
    expect(await messages(tester), [
      l10nEn.importActivitySkippedLabel(1),
      l10nEn.importActivitySuccessLabel,
    ]);
  });

  testWidgets('no success when nothing could be stored', (tester) async {
    await pushImport(tester);
    await paste(tester, '[1,[["99999",0.0],["00000",30.0]]]');
    await confirm(tester);

    expect(bloc.stored, isEmpty);
    expect(await messages(tester), [l10nEn.importActivitySkippedLabel(2)]);
    expect(reloads.log, isEmpty);
    // The camera still sees the code and would ask again at once.
    expect(find.byType(ImportActivityScannerScreen), findsNothing);
    expect(find.text('main screen'), findsOneWidget);
  });

  testWidgets('kcal that would break the day are not stored', (tester) async {
    await pushImport(tester);
    await paste(
      tester,
      '[1,[["99999",0,-500,"a"],["99999",0,1e999,"b"],["99999",0,1e9,"c"],'
      '["99999",0,"250","d"],["99999",0,null,"e"],'
      '["$_runningCode",-30],'
      '["99999",0,250,"ok"]]]',
    );
    await confirm(tester);

    expect(bloc.stored.single.$1, 250);
    expect(bloc.stored.single.$2.customName, 'ok');
    expect(await messages(tester), [
      l10nEn.importActivitySkippedLabel(6),
      l10nEn.importActivitySuccessLabel,
    ]);
  });

  testWidgets('a code without activities is not a workout', (tester) async {
    await pushImport(tester);
    await paste(tester, '[1,[]]');

    expect(find.byType(AlertDialog), findsNothing);
    expect(await messages(tester), [l10nEn.importMealErrorLabel]);
  });

  testWidgets('a Custom activity that failed is offered again and stored '
      'once', (tester) async {
    await pushImport(tester);
    await paste(tester, shared);
    bloc.failOnKcal = 80;
    await confirm(tester);

    expect(bloc.stored.single.$1, 312.5);
    expect(find.text(l10nEn.importActivityConfirmTitle(1)), findsOneWidget);

    bloc.failOnKcal = null;
    await confirm(tester);

    expectBothStored();
    expect(await messages(tester), [l10nEn.importActivitySuccessLabel]);
  });

  group('without a weight (#1754)', () {
    setUp(() {
      (locator<GetUserUsecase>() as _FakeGetUser).user =
          UserEntity.withoutBodyData();
    });

    testWidgets('Custom activities are imported as they are', (tester) async {
      await pushImport(tester, initialCode: shared);
      expect(find.text(l10nEn.activityNeedsWeightLabel), findsNothing);
      await confirm(tester);
      expectBothStored();
    });

    testWidgets('any other asks for it first, and Cancel stores nothing', (
      tester,
    ) async {
      await pushImport(
        tester,
        initialCode: SharedActivityPayload.fromUserActivityList([
          UserActivityEntity('run', 30, 300, DateTime(2026, 12, 28), _running),
        ]).toJsonString(),
      );
      expect(find.text(l10nEn.activityNeedsWeightLabel), findsOneWidget);

      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
      expect(bloc.stored, isEmpty);
      expect(find.byType(ImportActivityScannerScreen), findsOneWidget);
    });
  });
}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {
  /// The number handed over, which is the kcal of a Custom activity, and the
  /// activity.
  final stored = <(double, PhysicalActivityEntity)>[];
  double? failOnKcal;

  @override
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day, {
    double? sourceReportedKcal,
  }) async {
    final quantity = double.parse(quantityText);
    if (quantity == failOnKcal) throw StateError('disk full');
    stored.add((quantity, activityEntity));
    return true;
  }
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  UserEntity user =
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;

  @override
  Future<UserEntity> getUserData() async => user;
}

class _FakeGetActivities extends Fake implements GetPhysicalActivityUsecase {
  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async =>
      const [_running];
}
