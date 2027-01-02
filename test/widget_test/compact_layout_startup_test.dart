import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/presentation/splash_screen.dart';
import 'package:opennutritracker/core/utils/compact_layout_provider.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/main.dart';
import 'package:provider/provider.dart';

class _FakeWidgetStore extends Fake implements CalorieWidgetStore {}

void main() {
  tearDown(() async => locator.reset());

  for (final saved in [true, false]) {
    testWidgets('the app starts with the saved layout, compact: $saved '
        '(#1758)', (tester) async {
      locator.registerSingleton<CalorieWidgetStore>(_FakeWidgetStore());

      runAppWithChangeNotifiers(
        true,
        AppThemeEntity.light,
        const Locale('en'),
        EnergyUnit.kcal,
        false,
        null,
        shownNutrients: const ShownNutrients(),
        compactLayout: saved,
      );
      await tester.pump();

      final app = tester.element(find.byType(SplashScreen));
      expect(app.read<CompactLayoutProvider>().isCompact, saved);

      // Before the splash screen moves on to Home.
      await tester.pumpWidget(const SizedBox());
    });
  }
}
