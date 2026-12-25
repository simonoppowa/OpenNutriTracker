import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/quick_action_opener.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action_base_route.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../fixture/user_entity_fixtures.dart';

class _Config extends Fake implements GetConfigUsecase {
  bool fails = false;

  @override
  Future<ConfigEntity> getConfig() async => fails
      ? throw StateError('the profile is being switched')
      : const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _User extends Fake implements GetUserUsecase {
  UserEntity user =
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;

  @override
  Future<UserEntity> getUserData() async => user;
}

/// Stands in for a running camera preview.
class _Camera extends MobileScanner {
  const _Camera();

  @override
  State<MobileScanner> createState() => _CameraState();
}

class _CameraState extends State<MobileScanner> {
  @override
  Widget build(BuildContext context) => const Text('camera');
}

/// #832: a tap on a button of the Android widget opens one screen on top of
/// whatever is open, and nothing typed there is lost.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.opennutritracker/quick_action');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Object? pending;
  late _Config config;
  late _User user;
  late QuickActionOpener opener;
  late BuildContext mainContext;

  setUp(() {
    pending = null;
    config = _Config();
    user = _User();
    opener = QuickActionOpener();
    locator
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerSingleton<GetUserUsecase>(user);
    messenger.setMockMethodCallHandler(channel, (_) async {
      final was = pending;
      pending = null;
      return was;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await locator.reset();
  });

  Widget screen(String name) => Scaffold(
    appBar: AppBar(title: Text(name)),
    body: name == NavigationOptions.scannerRoute
        ? const _Camera()
        : const SizedBox(),
  );

  Future<NavigatorState> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        initialRoute: NavigationOptions.mainRoute,
        onGenerateInitialRoutes: (name) => [
          MaterialPageRoute<void>(
            settings: RouteSettings(name: name),
            builder: (context) {
              mainContext = context;
              return screen(name);
            },
          ),
        ],
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => screen(settings.name!),
        ),
      ),
    );
    return tester.state<NavigatorState>(find.byType(Navigator));
  }

  /// A form without a route name and without a guard, like Edit Meal.
  Future<void> openFormWithText(
    WidgetTester tester,
    NavigatorState navigator,
  ) async {
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: TextField()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'half a soup');
  }

  Future<void> tapWidget(WidgetTester tester, Object? action) async {
    pending = action;
    await opener.openIfRequested(mainContext);
    await tester.pumpAndSettle();
  }

  List<String?> stack(NavigatorState navigator) {
    // Reads the screens from the widget tree, bottom first.
    return find
        .byType(AppBar, skipOffstage: false)
        .evaluate()
        .map((e) => ((e.widget as AppBar).title as Text).data)
        .toList();
  }

  group('from the main screen', () {
    testWidgets('food opens add-food for the meal + suggests now', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      await tapWidget(tester, 'food');

      expect(stack(navigator), ['main', 'addMeal']);
      final args =
          ModalRoute.of(
                tester.element(find.widgetWithText(AppBar, 'addMeal')),
              )!.settings.arguments!
              as AddMealScreenArguments;
      expect(
        args.mealType.getIntakeType(),
        MealTypeSuggester.suggestFromTime(DateTime.now()),
      );
      expect(DateUtils.isSameDay(args.day, DateTime.now()), isTrue);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(stack(navigator), ['main']);
      expect(QuickActionBaseRoute.isOpen, isFalse);
    });

    testWidgets('scan opens the barcode scanner ready to log', (tester) async {
      final navigator = await pumpApp(tester);
      await tapWidget(tester, 'scan');

      expect(stack(navigator), ['main', 'scanner']);
      final args =
          ModalRoute.of(
                tester.element(find.byType(_Camera)),
              )!.settings.arguments!
              as ScannerScreenArguments;
      expect(args.pickMode, isFalse);
      expect(args.day, isNotNull);
      expect(args.intakeTypeEntity, isNotNull);
    });

    testWidgets('water opens the water entry', (tester) async {
      await pumpApp(tester);
      await tapWidget(tester, 'water');
      expect(find.byType(LogWaterDialog), findsOneWidget);
    });

    testWidgets('weight starts from the active profile\'s weight', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapWidget(tester, 'weight');
      expect(
        tester.widget<SetWeightDialog>(find.byType(SetWeightDialog)).initialKg,
        user.user.weightKG,
      );
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();

      // Another profile is active now.
      user.user = UserEntityFixtures.middleAgedActiveFemaleWantingToLoseWeight;
      await tapWidget(tester, 'weight');
      expect(
        tester.widget<SetWeightDialog>(find.byType(SetWeightDialog)).initialKg,
        user.user.weightKG,
      );
    });
  });

  group('nothing opens for', () {
    for (final (what, value) in [
      ('no tap', null),
      ('an unknown action', 'delete_everything'),
      ('an empty action', ''),
      ('a value that is not text', 7),
    ]) {
      testWidgets(what, (tester) async {
        final navigator = await pumpApp(tester);
        await tapWidget(tester, value);
        expect(tester.takeException(), isNull);
        expect(stack(navigator), ['main']);
        expect(find.byType(Dialog), findsNothing);
      });
    }

    // Not a widget test: its fake clock never delivers the missing answer.
    test('a platform without the Android side', () async {
      messenger.setMockMethodCallHandler(channel, null);
      expect(await QuickAction.consumePendingRequest(), isNull);
    });

    testWidgets('a platform side that fails', (tester) async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'error'),
      );
      final navigator = await pumpApp(tester);
      await tapWidget(tester, 'food');
      expect(stack(navigator), ['main']);
    });
  });

  group('the same tap twice', () {
    for (final (action, type) in [
      ('water', LogWaterDialog),
      ('weight', SetWeightDialog),
      ('scan', _Camera),
    ]) {
      testWidgets('opens one $action screen', (tester) async {
        await pumpApp(tester);
        await tapWidget(tester, action);
        await tapWidget(tester, action);
        expect(find.byType(type, skipOffstage: false), findsOneWidget);
      });
    }

    testWidgets('opens one food screen', (tester) async {
      final navigator = await pumpApp(tester);
      await tapWidget(tester, 'food');
      await tapWidget(tester, 'food');
      expect(stack(navigator), ['main', 'addMeal']);
    });

    testWidgets('opens one screen when both arrive at once', (tester) async {
      final navigator = await pumpApp(tester);
      pending = 'food';
      final first = opener.openIfRequested(mainContext);
      await Future<void>.value();
      pending = 'food';
      final second = opener.openIfRequested(mainContext);
      await Future.wait([first, second]);
      await tester.pumpAndSettle();
      expect(stack(navigator), ['main', 'addMeal']);
      expect(pending, isNull);
    });

    testWidgets('does not stack on the entry opened from Home', (tester) async {
      await pumpApp(tester);
      showDialog<void>(
        context: mainContext,
        builder: (_) => const LogWaterDialog(),
      );
      await tester.pumpAndSettle();
      await tapWidget(tester, 'water');
      expect(find.byType(LogWaterDialog), findsOneWidget);
    });
  });

  testWidgets('a failed settings read does not block the next tap', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    config.fails = true;
    pending = 'food';
    await expectLater(opener.openIfRequested(mainContext), throwsStateError);
    config.fails = false;
    await tapWidget(tester, 'food');
    expect(stack(navigator), ['main', 'addMeal']);
  });

  group('over a form with unsaved text', () {
    for (final action in ['food', 'scan', 'water', 'weight']) {
      testWidgets('$action keeps it, going back', (tester) async {
        final navigator = await pumpApp(tester);
        await openFormWithText(tester, navigator);
        await tapWidget(tester, action);

        navigator.pop();
        await tester.pumpAndSettle();
        expect(find.text('half a soup'), findsOneWidget);
        expect(QuickActionBaseRoute.isOpen, isFalse);

        // And the form is where it was: one step above the main screen.
        navigator.pop();
        await tester.pumpAndSettle();
        expect(stack(navigator), ['main']);
      });
    }

    testWidgets('logging the food returns to it, not past it', (tester) async {
      final navigator = await pumpApp(tester);
      await openFormWithText(tester, navigator);
      await tapWidget(tester, 'scan');
      // The scanner replaces itself with the detail screen, which unwinds
      // to the main screen once the food is logged.
      navigator.pushReplacementNamed(NavigationOptions.mealDetailRoute);
      await tester.pumpAndSettle();
      expect(QuickActionBaseRoute.isOpen, isTrue);
      navigator.popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
      await tester.pumpAndSettle();

      expect(find.text('half a soup'), findsOneWidget);
      expect(QuickActionBaseRoute.isOpen, isFalse);
    });

    testWidgets('bulk add, which unwinds by name only, returns to it', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      await openFormWithText(tester, navigator);
      await tapWidget(tester, 'food');
      navigator.popUntil(ModalRoute.withName(NavigationOptions.mainRoute));
      await tester.pumpAndSettle();
      expect(find.text('half a soup'), findsOneWidget);
    });

    testWidgets('editing the scanned food does not unwind past it', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      navigator.pushNamed(NavigationOptions.addMealRoute);
      await tester.pumpAndSettle();
      await openFormWithText(tester, navigator);
      await tapWidget(tester, 'scan');
      // Edit Meal unwinds to add-food and opens the detail screen there.
      navigator.pushNamedAndRemoveUntil(
        NavigationOptions.mealDetailRoute,
        namedRouteOrFirst(NavigationOptions.addMealRoute),
      );
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('half a soup'), findsOneWidget);
    });

    testWidgets('once it is back, its own unwinding works as before', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      await openFormWithText(tester, navigator);
      await tapWidget(tester, 'food');
      navigator.pop();
      await tester.pumpAndSettle();
      navigator.popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
      await tester.pumpAndSettle();
      expect(stack(navigator), ['main']);
      expect(find.byType(TextField), findsNothing);
    });
  });

  group('while a camera is open', () {
    testWidgets('scan leaves a code half typed over the scanner alone', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      await tapWidget(tester, 'scan');
      showDialog<void>(
        context: mainContext,
        builder: (_) => const AlertDialog(content: TextField()),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '4001');

      for (final action in ['scan', 'food']) {
        await tapWidget(tester, action);
        expect(stack(navigator), ['main', 'scanner'], reason: action);
        expect(find.text('4001'), findsOneWidget, reason: action);
      }
    });

    testWidgets('food closes the bare scanner instead of covering it', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      await tapWidget(tester, 'scan');
      await tapWidget(tester, 'food');
      expect(stack(navigator), ['main', 'addMeal']);
    });

    testWidgets('food returns to the add-food screen the scanner came from', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      navigator.pushNamed(NavigationOptions.addMealRoute);
      navigator.pushNamed(NavigationOptions.scannerRoute);
      await tester.pumpAndSettle();
      await tapWidget(tester, 'food');
      expect(stack(navigator), ['main', 'addMeal']);
    });
  });
}
