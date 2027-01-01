import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';

import '../../helpers/day_screens.dart';
import '../../helpers/no_health_export.dart';

void main() {
  tearDown(locator.reset);

  testWidgets('Home starts the nutrition export on launch, when the app is '
      'left and when it comes back (#103)', (tester) async {
    await pumpDayScreen(tester, DayScreen.home);
    final export = locator<ExportDiaryToHealthUsecase>() as NoHealthExport;
    expect(export.calls, 1);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(export.calls, 2);

    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(export.calls, 3);
    await tester.pumpAndSettle();
  });
}
