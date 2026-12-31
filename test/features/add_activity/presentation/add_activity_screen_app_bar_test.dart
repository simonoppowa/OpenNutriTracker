// The add-activity app bar holds the title, a "Quick add" button and the
// custom activity button. In most languages the button's label left the title
// too little room, and with large text the bar overflowed. Checked with the
// app's real font, since the stand-in test font draws every glyph as a wide
// square.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/l10n/shipped_locales.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/recent_activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/quick_add_activity_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

class _FakeGetPhysicalActivityUsecase extends Fake
    implements GetPhysicalActivityUsecase {
  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async =>
      const [];
}

class _FakeGetUserActivityUsecase extends Fake
    implements GetUserActivityUsecase {
  @override
  Future<List<UserActivityEntity>> getRecentUserActivity() async => const [];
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
        arguments: AddActivityScreenArguments(day: DateTime(2026, 10, 1)),
      ),
      builder: (_) => const AddActivityScreen(),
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

/// The width [text] needs to stand on one line. Every title here is a single
/// word, so anything less breaks it in the middle.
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
) async {
  final s = lookupS(Locale(language));
  await tester.pumpWidget(
    _app(
      language,
      textScale,
      (context) => Scaffold(
        appBar: AppBar(
          leading: const BackButton(),
          title: Text(s.activityLabel),
          actions: [
            TextButton(onPressed: () {}, child: Text(s.quickAddCardLabel)),
            IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
          ],
        ),
      ),
    ),
  );
  final overflowed = tester.takeException() != null;
  final paragraph = _titleIn(tester, s.activityLabel);
  return !overflowed && paragraph.size.width >= _fullWidth(paragraph) - 0.01;
}

void _setWidth(WidgetTester tester, double width) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 780);
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Nunito',
    )..addFont(rootBundle.load('fonts/Nunito.ttf'))).load();
  });

  setUp(() {
    GetIt.instance
      ..registerFactory(() => ActivitiesBloc(_FakeGetPhysicalActivityUsecase()))
      ..registerFactory(
        () => RecentActivitiesBloc(_FakeGetUserActivityUsecase()),
      );
  });

  tearDown(() => GetIt.instance.reset());

  for (final language in shippedLocales.keys) {
    for (final width in [320.0, 360.0, 411.0]) {
      for (final textScale in [1.0, 1.3, 2.0]) {
        testWidgets('$language, ${width.toInt()} dp, text $textScale: the '
            'title and both buttons fit', (tester) async {
          _setWidth(tester, width);
          final s = lookupS(Locale(language));
          final labelFits = await _labelFits(tester, language, textScale);
          await _openScreen(tester, language, textScale);
          expect(tester.takeException(), isNull);

          final quickAdd = _byIdentifier('add-activity-quick-add');
          final custom = _byIdentifier('add-activity-custom');

          // Nothing runs over its neighbour or off the screen.
          final back = tester.getRect(find.byType(BackButton));
          final paragraph = _titleIn(tester, s.activityLabel);
          final titleRect =
              paragraph.localToGlobal(Offset.zero) & paragraph.size;
          final quickAddRect = tester.getRect(quickAdd);
          final customRect = tester.getRect(custom);
          expect(titleRect.left, greaterThanOrEqualTo(back.right));
          expect(quickAddRect.left, greaterThanOrEqualTo(titleRect.right));
          expect(customRect.left, greaterThanOrEqualTo(quickAddRect.right));
          expect(customRect.right, lessThanOrEqualTo(width));

          // The title is whole, or has all the room two icon-only buttons
          // leave: 56 for back, 2 * 48 for them and 2 * 16 for its margins.
          expect(
            titleRect.width,
            greaterThanOrEqualTo(
              math.min(_fullWidth(paragraph).floorToDouble(), width - 184),
            ),
            reason: '"${s.activityLabel}" is cut to ${titleRect.width}',
          );

          // The label stays wherever it leaves the title whole.
          expect(
            find.descendant(
              of: quickAdd,
              matching: find.text(s.quickAddCardLabel),
            ),
            labelFits ? findsOneWidget : findsNothing,
          );

          for (final button in [quickAddRect, customRect]) {
            expect(button.width, greaterThanOrEqualTo(48));
            expect(button.height, greaterThanOrEqualTo(48));
          }
          for (final (identifier, name) in [
            ('add-activity-quick-add', s.quickAddCardLabel),
            ('add-activity-custom', s.customActivityName),
          ]) {
            expect(find.bySemanticsIdentifier(identifier), findsOneWidget);
            expect(
              _spokenBy(tester.getSemantics(_byIdentifier(identifier))),
              contains(name),
            );
          }
        });
      }
    }
  }

  testWidgets('the icon-only button names itself and opens quick add', (
    tester,
  ) async {
    _setWidth(tester, 320);
    await _openScreen(tester, 'de', 1);

    final label = lookupS(const Locale('de')).quickAddCardLabel;
    expect(find.byTooltip(label), findsOneWidget);
    await tester.tap(find.byTooltip(label));
    await tester.pumpAndSettle();

    expect(find.byType(QuickAddActivityBottomSheet), findsOneWidget);
  });

  testWidgets('the written-out button opens quick add', (tester) async {
    _setWidth(tester, 411);
    await _openScreen(tester, 'en', 1);

    await tester.tap(find.text(lookupS(const Locale('en')).quickAddCardLabel));
    await tester.pumpAndSettle();

    expect(find.byType(QuickAddActivityBottomSheet), findsOneWidget);
  });

  testWidgets('a display cutout at the side counts as taken', (tester) async {
    _setWidth(tester, 411);
    final s = lookupS(const Locale('de'));

    await _openScreen(tester, 'de', 1);
    expect(find.text(s.quickAddCardLabel), findsOneWidget);

    tester.view.padding = const FakeViewPadding(left: 60);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(s.quickAddCardLabel), findsNothing);
    final title = _titleIn(tester, s.activityLabel);
    expect(title.size.width, greaterThanOrEqualTo(_fullWidth(title) - 0.01));
  });
}
