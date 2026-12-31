import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/quick_add_activity_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/test_l10n.dart';

/// `LogUserActivityUsecase` waits for the lock without asking which profile
/// is open once it has it, so the sheet has to.
void main() {
  late _FakeLogActivity log;
  late ReloadRecorder reloads;

  setUp(() {
    log = _FakeLogActivity();
    locator.registerSingleton<LogUserActivityUsecase>(log);
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
  });

  tearDown(() async => locator.reset());

  testWidgets('a quick add that a profile switch overtook is not stored in '
      'the other profile', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: Text('main screen')),
        ),
      ),
    );
    unawaited(
      showModalBottomSheet<void>(
        context: tester.element(find.text('main screen')),
        isScrollControlled: true,
        builder: (_) =>
            QuickAddActivityBottomSheet(day: DateTime(2026, 10, 14)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.bySemanticsIdentifier('quick-add-activity-energy'),
        matching: find.byType(EditableText),
      ),
      '150',
    );
    await tester.pump();
    final submit = find.bySemanticsIdentifier('quick-add-activity-submit');

    final otherWrite = Completer<void>();
    unawaited(withTrackedDayLock(() => otherWrite.future));
    final switched = withProfileSwitchLock(() async {});
    await tester.tap(submit);
    await tester.pump();
    otherWrite.complete();
    await switched;
    await tester.pumpAndSettle();

    expect(log.logged, isEmpty);
    expect(find.text(l10nEn.quickAddActivityAddedSnack), findsNothing);
    expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
    expect(reloads.log, isEmpty);

    // The sheet is not left on its spinner.
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(log.logged, hasLength(1));
    expect(find.byType(QuickAddActivityBottomSheet), findsNothing);
  });
}

class _FakeLogActivity extends Fake implements LogUserActivityUsecase {
  final logged = <UserActivityEntity>[];

  @override
  Future<void> logActivity(
    UserActivityEntity activity, {
    required DateTime day,
  }) => withTrackedDayLock(() async => logged.add(activity));
}
