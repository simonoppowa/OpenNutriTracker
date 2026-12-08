import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/widgets/demo_mode_banner.dart';

import '../../../helpers/book_pose_harness.dart';
import '../../../helpers/test_l10n.dart';

void main() {
  testWidgets('book pose: the banner keeps to the leading side of the fold, '
      'and spans the page again without one', (tester) async {
    // Above a tab, as MainScreen shows it.
    final layout = await pumpInBookPose(
      tester,
      const Column(
        children: [
          DemoModeBanner(),
          Expanded(child: SizedBox.expand()),
        ],
      ),
      push: false,
    );

    final banner = find.bySemanticsIdentifier('main-demo-banner');
    expect(tester.getRect(banner).right, lessThanOrEqualTo(bookFold.left));
    for (final text in [
      l10nEn.homeDemoBannerLabel,
      l10nEn.homeDemoBannerAction,
    ]) {
      expect(tester.getRect(find.text(text)).right, lessThan(bookFold.left));
    }
    expectClearOfFold(tester, find.byType(DemoModeBanner));

    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    // No strip either: the whole 951 pt window, less the side padding.
    expect(tester.getRect(banner).width, 951 - 2 * 16);
  });
}
