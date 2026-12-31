import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_info_button.dart';
import 'package:opennutritracker/features/add_meal/data/dto/fdc/fdc_const.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_info_button.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

const _channel = MethodChannel('plugins.flutter.io/url_launcher');

Future<void> pumpAndTap(WidgetTester tester, Widget button) async {
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    home: Scaffold(body: Center(child: button)),
  ));
  await tester.tap(find.byType(TextButton));
  await tester.pumpAndSettle();
}

void mockLauncher(Future<Object?> Function(MethodCall call) handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, handler);
}

void main() {
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  final buttons = <String, Widget>{
    'meal info button': const MealInfoButton(
      url: 'https://example.org/food',
      source: MealSourceEntity.off,
    ),
    'activity info button': const ActivityInfoButton(),
  };

  for (final entry in buttons.entries) {
    group(entry.key, () {
      testWidgets('shows an error instead of throwing when no app can open it',
          (tester) async {
        mockLauncher((call) async {
          throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
        });

        await pumpAndTap(tester, entry.value);

        expect(find.text(l10nEn.errorOpeningBrowser), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('says nothing when the link opens', (tester) async {
        mockLauncher((call) async => true);

        await pumpAndTap(tester, entry.value);

        expect(find.byType(SnackBar), findsNothing);
      });
    });
  }

  testWidgets('a TACO food names its table and opens its page', (tester) async {
    final opened = <Object?>[];
    mockLauncher((call) async {
      if (call.method == 'launch') {
        opened.add((call.arguments as Map)['url']);
      }
      return true;
    });

    await pumpAndTap(
      tester,
      const MealInfoButton(
        url: null,
        source: MealSourceEntity.fdc,
        backendSource: 'taco',
      ),
    );

    expect(
      find.text(
        l10nEn.additionalInfoLabelSource(
          'Tabela Brasileira de Composição de Alimentos (TACO)',
        ),
      ),
      findsOneWidget,
    );
    expect(opened, [
      'https://www.nepa.unicamp.br/publicacoes/tabela-taco-pdf/',
    ]);
  });

  testWidgets('a meal URL the platform rejects shows an error, not a crash',
      (tester) async {
    mockLauncher((call) async {
      throw PlatformException(
        code: 'argument_error',
        message: 'Unable to parse URL',
      );
    });

    await pumpAndTap(
      tester,
      const MealInfoButton(url: 'not a url', source: MealSourceEntity.off),
    );

    expect(find.text(l10nEn.errorOpeningBrowser), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('a backend food without its own page', () {
    Future<List<Object?>> openedBy(WidgetTester tester, String source) async {
      final opened = <Object?>[];
      mockLauncher((call) async {
        if (call.method == 'launch') {
          opened.add((call.arguments as Map)['url']);
        }
        return true;
      });
      await pumpAndTap(
        tester,
        MealInfoButton(
          url: null,
          source: MealSourceEntity.fdc,
          backendSource: source,
        ),
      );
      return opened;
    }

    testWidgets('names TFDA and opens its website', (tester) async {
      final opened = await openedBy(tester, 'tfda');

      expect(
        find.text(
          l10nEn.additionalInfoLabelSource(
            'Taiwan Food Nutrient Composition Dataset (TFDA)',
          ),
        ),
        findsOneWidget,
      );
      expect(opened, ['https://data.gov.tw/dataset/8543']);
    });

    // Why a source has to be named here before its foods are imported: a
    // code the app does not know is presented as a USDA food.
    testWidgets('falls back to FoodData Central for an unknown source', (
      tester,
    ) async {
      final opened = await openedBy(tester, 'not_a_known_source');

      expect(find.text(l10nEn.additionalInfoLabelFDC), findsOneWidget);
      expect(opened, [FDCConst.fdcWebsiteUrl]);
    });
  });
}
