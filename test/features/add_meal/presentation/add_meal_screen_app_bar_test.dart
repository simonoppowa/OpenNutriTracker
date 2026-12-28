// The add-food app bar holds the meal's name, a "Quick add" button and the
// custom meal button. In most languages the button's label left the title no
// room, and with large text the bar overflowed. Checked with the app's real
// font, since the stand-in test font draws every glyph as a wide square.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/l10n/shipped_locales.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/fake_favourites.dart';

class _FakeSearchProductsUseCase extends Fake
    implements SearchProductsUseCase {}

class _FakeGetIntakeUsecase extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getRecentIntake() async => const [];
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      ConfigEntity(true, true, false, AppThemeEntity.system);
}

void _register(FakeFavourites favourites) {
  final getIt = GetIt.instance;
  final config = _FakeGetConfigUsecase();
  final search = _FakeSearchProductsUseCase();
  getIt
    ..registerFactory(() => AddMealBloc(config))
    ..registerFactory(() => ProductsBloc(search, config))
    ..registerFactory(() => FoodBloc(search, config))
    ..registerFactory(() => RecentMealBloc(_FakeGetIntakeUsecase(), config))
    ..registerFactory(() => FavouriteMealBloc(favourites.get, config))
    ..registerFactory(
      () => FavouriteToggleBloc(favourites.get, favourites.toggle),
    );
}

Widget _app(String language, double textScale, WidgetBuilder screen) =>
    ChangeNotifierProvider(
      key: UniqueKey(),
      create: (_) => EnergyUnitProvider(usesKilojoules: false),
      child: MaterialApp(
        theme: buildAppTheme(AppPalette.light),
        locale: Locale(language),
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(builder: screen),
      ),
    );

/// Opens the screen the way the app does, on top of another one, so the bar
/// also holds the back button.
Future<void> _openScreen(
  WidgetTester tester,
  String language,
  double textScale,
  AddMealType type,
) async {
  late BuildContext home;
  await tester.pumpWidget(
    _app(language, textScale, (context) {
      home = context;
      return const SizedBox();
    }),
  );
  Navigator.of(home).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(
        arguments: AddMealScreenArguments(type, DateTime(2026, 10, 1)),
      ),
      builder: (_) => const AddMealScreen(),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _byIdentifier(String identifier) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == identifier,
);

RenderParagraph _titleIn(WidgetTester tester, String title) =>
    tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText() == title,
        ),
      ),
    );

double _fullWidth(RenderParagraph text) =>
    text.getMaxIntrinsicWidth(double.infinity);

/// Everything a screen reader says for [node] and what is inside it.
String _spokenBy(SemanticsNode node) {
  final data = node.getSemanticsData();
  final spoken = StringBuffer('${data.label} ${data.tooltip} ');
  node.visitChildren((child) {
    spoken.write(_spokenBy(child));
    return true;
  });
  return spoken.toString();
}

/// Whether the title and the written-out button fit next to each other,
/// asked of a plain bar with the same content.
Future<bool> _labelFits(
  WidgetTester tester,
  String language,
  double textScale,
  AddMealType type,
) async {
  const button = Key('button');
  late String title;
  await tester.pumpWidget(
    _app(language, textScale, (context) {
      title = type.getTypeName(context);
      return Scaffold(
        appBar: AppBar(
          leading: const BackButton(),
          title: Text(title),
          actions: [
            TextButton(
              key: button,
              onPressed: () {},
              child: Text(S.of(context).quickAddCardLabel),
            ),
            IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
          ],
        ),
      );
    }),
  );
  final overflowed = tester.takeException() != null;
  final paragraph = _titleIn(tester, title);
  return !overflowed && paragraph.size.width >= _fullWidth(paragraph) - 0.01;
}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Nunito',
    )..addFont(rootBundle.load('fonts/Nunito.ttf'))).load();
  });

  tearDown(() => GetIt.instance.reset());

  for (final language in shippedLocales.keys) {
    for (final width in [320.0, 360.0]) {
      for (final textScale in [1.0, 1.3, 2.0]) {
        testWidgets('$language, ${width.toInt()} dp, text $textScale: the '
            'title and both buttons fit', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 780);
          addTearDown(tester.view.reset);
          final favourites = FakeFavourites();
          addTearDown(favourites.dispose);
          _register(favourites);
          final s = lookupS(Locale(language));

          for (final type in AddMealType.values) {
            final labelFits = await _labelFits(
              tester,
              language,
              textScale,
              type,
            );
            await _openScreen(tester, language, textScale, type);
            expect(tester.takeException(), isNull);

            final title = type.getTypeName(
              tester.element(find.byType(AddMealScreen)),
            );
            final quickAdd = _byIdentifier('add-meal-quick-add');
            final customAdd = _byIdentifier('add-meal-custom-add');

            // Nothing runs over its neighbour or off the screen.
            final back = tester.getRect(find.byType(BackButton));
            final paragraph = _titleIn(tester, title);
            final titleRect =
                paragraph.localToGlobal(Offset.zero) & paragraph.size;
            final quickAddRect = tester.getRect(quickAdd);
            final customAddRect = tester.getRect(customAdd);
            expect(titleRect.left, greaterThanOrEqualTo(back.right));
            expect(quickAddRect.left, greaterThanOrEqualTo(titleRect.right));
            expect(
              customAddRect.left,
              greaterThanOrEqualTo(quickAddRect.right),
            );
            expect(customAddRect.right, lessThanOrEqualTo(width));

            // The title is whole, or has all the room two icon-only buttons
            // leave: 320 - 56 (back) - 2 * 48 - 2 * 16 (its margins) = 136.
            expect(
              titleRect.width,
              greaterThanOrEqualTo(
                math.min(_fullWidth(paragraph).floorToDouble(), 136),
              ),
              reason: '"$title" is cut to ${titleRect.width}',
            );

            // The label stays wherever it leaves the title whole.
            final label = find.descendant(
              of: quickAdd,
              matching: find.text(s.quickAddCardLabel),
            );
            expect(
              label,
              labelFits ? findsOneWidget : findsNothing,
              reason: title,
            );

            for (final button in [quickAddRect, customAddRect]) {
              expect(button.width, greaterThanOrEqualTo(48));
              expect(button.height, greaterThanOrEqualTo(48));
            }
            expect(
              find.bySemanticsIdentifier('add-meal-quick-add'),
              findsOneWidget,
            );
            expect(
              _spokenBy(tester.getSemantics(quickAdd)),
              contains(s.quickAddCardLabel),
            );
          }
        });
      }
    }
  }

  testWidgets('the icon-only button names itself and opens quick add', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 780);
    addTearDown(tester.view.reset);
    final favourites = FakeFavourites();
    addTearDown(favourites.dispose);
    _register(favourites);
    await _openScreen(tester, 'de', 1, AddMealType.dinnerType);

    final label = lookupS(const Locale('de')).quickAddCardLabel;
    expect(find.byTooltip(label), findsOneWidget);
    await tester.tap(find.byTooltip(label));
    await tester.pumpAndSettle();

    expect(find.byType(QuickAddBottomSheet), findsOneWidget);
  });

  testWidgets('a display cutout at the side counts as taken', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(411, 780);
    addTearDown(tester.view.reset);
    final favourites = FakeFavourites();
    addTearDown(favourites.dispose);
    _register(favourites);
    final label = lookupS(const Locale('de')).quickAddCardLabel;

    await _openScreen(tester, 'de', 1, AddMealType.breakfastType);
    expect(find.text(label), findsOneWidget);

    tester.view.padding = const FakeViewPadding(left: 60);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(label), findsNothing);
    final title = _titleIn(tester, 'Frühstück');
    expect(title.size.width, greaterThanOrEqualTo(_fullWidth(title) - 0.01));
  });
}
