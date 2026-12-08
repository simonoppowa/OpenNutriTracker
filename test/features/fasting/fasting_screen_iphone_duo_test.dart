import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';

import '../../helpers/book_pose_harness.dart';
import '../../helpers/test_l10n.dart';

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {}

class _FakeGetActive extends Fake implements GetActiveFastingSessionUseCase {}

class _FakeStart extends Fake implements StartFastingUseCase {}

class _FakeCancel extends Fake implements CancelFastingUseCase {}

class _FakeComplete extends Fake implements CompleteFastingUseCase {}

class _FakeAcknowledge extends Fake
    implements AcknowledgeFastingWarningUseCase {}

/// A FastingBloc pinned to one state: the screen's events are ignored.
class _SeededFastingBloc extends FastingBloc {
  _SeededFastingBloc(FastingState seeded)
    : super(
        _FakeGetConfigUsecase(),
        _FakeGetActive(),
        _FakeStart(),
        _FakeCancel(),
        _FakeComplete(),
        _FakeAcknowledge(),
      ) {
    emit(seeded);
  }

  @override
  void add(FastingEvent event) {}
}

final _session = FastingSessionEntity(
  id: 's1',
  startedAt: DateTime(2026, 12, 8, 8),
  targetDurationMinutes: 16 * 60,
);

Future<ValueNotifier<DeviceLayout>> _pump(
  WidgetTester tester,
  FastingState state,
) {
  locator.registerFactory<FastingBloc>(() => _SeededFastingBloc(state));
  return pumpInBookPose(tester, const FastingScreen());
}

void main() {
  tearDown(() async => locator.reset());

  final screen = find.byType(FastingScreen);

  testWidgets('idle, book pose: the windows with Start, Back in the strip', (
    tester,
  ) async {
    final layout = await _pump(tester, const FastingIdle());

    expect(inBookStrip(tester, find.byType(BackButton)), isTrue);
    expect(
      tester.getRect(find.text(l10nEn.fastingSubtitle)).right,
      lessThan(bookFold.left),
    );
    expect(
      tester.getRect(find.bySemanticsIdentifier('fasting-preset-16h')).left,
      greaterThanOrEqualTo(bookFold.right),
    );
    expect(
      tester.getRect(find.bySemanticsIdentifier('fasting-start')).left,
      greaterThanOrEqualTo(bookFold.right),
    );
    expectClearOfFold(tester, screen);

    // The picked window stays picked as the device opens and closes.
    await tester.tap(find.text('20h'));
    await tester.pumpAndSettle();
    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    final chip = tester.widget<ChoiceChip>(
      find.ancestor(of: find.text('20h'), matching: find.byType(ChoiceChip)),
    );
    expect(chip.selected, isTrue);
  });

  testWidgets('active, book pose: the timer beside what is left and Cancel', (
    tester,
  ) async {
    await _pump(
      tester,
      FastingActive(session: _session, now: DateTime(2026, 12, 8, 12)),
    );

    expect(
      tester.getRect(find.byType(CircularProgressIndicator)).right,
      lessThan(bookFold.left),
    );
    expect(
      tester.getRect(find.bySemanticsIdentifier('fasting-cancel')).left,
      greaterThanOrEqualTo(bookFold.right),
    );
    expectClearOfFold(tester, screen);
  });

  testWidgets('completed, book pose: the check mark beside the message', (
    tester,
  ) async {
    await _pump(tester, FastingCompleted(_session));

    expect(
      tester.getRect(find.byIcon(Icons.check_rounded)).right,
      lessThan(bookFold.left),
    );
    expect(
      tester.getRect(find.text(l10nEn.fastingComplete)).left,
      greaterThanOrEqualTo(bookFold.right),
    );
    expectClearOfFold(tester, screen);
  });
}
