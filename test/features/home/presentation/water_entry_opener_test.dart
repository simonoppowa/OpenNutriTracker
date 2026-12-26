import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/home/presentation/water_entry_opener.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _Config extends Fake implements GetConfigUsecase {
  bool fails = false;

  @override
  Future<ConfigEntity> getConfig() async =>
      fails ? throw StateError('switching') : _imperial;
}

class _ImperialConfig extends Fake implements ConfigEntity {
  @override
  bool get usesImperialFoodUnits => true;
}

final _imperial = _ImperialConfig();

/// #532: a tap on the Android water widget opens the water entry.
void main() {
  const channel = MethodChannel('com.opennutritracker/water_entry');
  late bool pending;
  late _Config config;

  setUp(() {
    pending = false;
    config = _Config();
    GetIt.instance.registerSingleton<GetConfigUsecase>(config);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
          final was = pending;
          pending = false;
          return was;
        });
  });

  tearDown(() async {
    await GetIt.instance.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<BuildContext> pumpApp(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold();
          },
        ),
      ),
    );
    return context;
  }

  testWidgets('opens it once, in the unit the user chose', (tester) async {
    final context = await pumpApp(tester);
    final opener = WaterEntryOpener();
    var opened = 0;

    opener.openIfRequested(context, onOpen: () => opened++);
    await tester.pumpAndSettle();
    expect(find.byType(LogWaterDialog), findsNothing);
    expect(opened, 0);

    pending = true;
    opener.openIfRequested(context, onOpen: () => opened++);
    await tester.pumpAndSettle();
    expect(find.byType(LogWaterDialog), findsOneWidget);
    expect(find.text('Add 8 fl.oz'), findsOneWidget);
    expect(opened, 1);
  });

  testWidgets('a tap while it is open neither stacks nor reopens it', (
    tester,
  ) async {
    final context = await pumpApp(tester);
    final opener = WaterEntryOpener();
    pending = true;
    opener.openIfRequested(context);
    await tester.pumpAndSettle();

    pending = true;
    opener.openIfRequested(context);
    await tester.pumpAndSettle();
    expect(find.byType(LogWaterDialog), findsOneWidget);

    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    opener.openIfRequested(context);
    await tester.pumpAndSettle();
    expect(find.byType(LogWaterDialog), findsNothing);
  });

  testWidgets('a tap does not stack on the entry opened from Home', (
    tester,
  ) async {
    final context = await pumpApp(tester);
    showDialog<void>(context: context, builder: (_) => const LogWaterDialog());
    await tester.pumpAndSettle();

    pending = true;
    WaterEntryOpener().openIfRequested(context);
    await tester.pumpAndSettle();
    expect(find.byType(LogWaterDialog), findsOneWidget);
  });

  testWidgets('a failed settings read does not block the next tap', (
    tester,
  ) async {
    final context = await pumpApp(tester);
    final opener = WaterEntryOpener();
    pending = true;
    config.fails = true;
    await expectLater(opener.openIfRequested(context), throwsStateError);

    pending = true;
    config.fails = false;
    opener.openIfRequested(context);
    await tester.pumpAndSettle();
    expect(find.byType(LogWaterDialog), findsOneWidget);
  });
}
