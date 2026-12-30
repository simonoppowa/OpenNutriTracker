import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/daily_kcal_overview.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Like Android 14 and later: small text grows by [factor], large text less,
/// and 40 and up not at all.
class _NonLinearScaler extends TextScaler {
  final double factor;

  const _NonLinearScaler(this.factor);

  @override
  double scale(double fontSize) => fontSize <= 20
      ? fontSize * factor
      : max(fontSize, 20 * factor + (fontSize - 20) * (2 - factor));

  @override
  double get textScaleFactor => factor;
}

/// How much taller the two lines are than the height the app bar sets aside.
Future<double> missingHeight(WidgetTester tester, TextScaler scaler) async {
  late double reserved;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(AppPalette.light),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(textScaler: scaler),
        child: Builder(
          builder: (context) {
            reserved = DailyKcalOverview.heightOf(context);
            return const Align(
              child: DailyKcalOverview(
                dayKcalConsumed: 800,
                dayKcalGoal: 2000,
                currentSelectionKcal: 300,
              ),
            );
          },
        ),
      ),
    ),
  );
  return tester.getSize(find.byType(DailyKcalOverview)).height - reserved;
}

void main() {
  for (final scaler in const [
    TextScaler.linear(1.3),
    TextScaler.linear(2),
    _NonLinearScaler(1.3),
    _NonLinearScaler(1.5),
    _NonLinearScaler(2),
  ]) {
    testWidgets('the bar is no tighter than at normal size with '
        '${scaler.runtimeType} ${scaler.scale(10) / 10}', (tester) async {
      final normal = await missingHeight(tester, TextScaler.noScaling);
      expect(await missingHeight(tester, scaler), lessThanOrEqualTo(normal));
    });
  }
}
