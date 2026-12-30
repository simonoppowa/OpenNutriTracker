import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/auto_export_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_hive_db_provider.dart';
import 'fake_auto_export_folder.dart';

/// Only what the page reads and calls; the work behind it is covered by
/// auto_export_service_test.dart.
class _FakeService extends AutoExportService {
  _FakeService(FakeHiveDBProvider db)
    : super(
        db,
        ConfigDataSource(db),
        ProfileRepository(ProfileDataSource(db)),
        FakeAutoExportFolder(),
        () => throw UnimplementedError(),
      );

  AutoExportSettingsEntity current = const AutoExportSettingsEntity();
  int picks = 0;
  int exports = 0;

  @override
  AutoExportSettingsEntity get settings => current;

  void show(AutoExportSettingsEntity settings) {
    current = settings;
    notifyListeners();
  }

  @override
  Future<void> chooseFolder() async => picks++;

  @override
  Future<void> exportNow() async => exports++;

  @override
  Future<void> turnOff() async => show(const AutoExportSettingsEntity());
}

void main() {
  late _FakeService service;

  setUp(() => service = _FakeService(FakeHiveDBProvider()));

  Future<S> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: child,
      ),
    );
    await tester.pumpAndSettle();
    return S.of(tester.element(find.byWidget(child)));
  }

  final on = AutoExportSettingsEntity(
    folder: 'content://x',
    folderName: 'Sync',
    fileName: 'opennutritracker-export-0a1b2c3d.zip',
    lastSuccess: DateTime(2026, 12, 24, 18, 30),
  );

  testWidgets('warns before the picker, and Cancel asks for nothing', (
    tester,
  ) async {
    final s = await pump(tester, AutoExportScreen(service: service));
    expect(find.text(s.autoExportWarningBody), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(s.autoExportWarningBody), findsNWidgets(2));
    await tester.tap(find.text(s.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(service.picks, 0);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.autoExportChooseFolderAction));
    await tester.pumpAndSettle();
    expect(service.picks, 1);
  });

  testWidgets('shows the folder, the file, the last success and the error', (
    tester,
  ) async {
    service.current = on;
    final s = await pump(tester, AutoExportScreen(service: service));
    expect(find.textContaining('Sync\nopennutritracker'), findsOneWidget);
    expect(find.textContaining('Dec 24, 2026'), findsOneWidget);
    expect(find.text(s.autoExportFailedLabel), findsNothing);

    service.show(on.failed(AutoExportError.storageFull));
    await tester.pumpAndSettle();
    expect(find.text(s.autoExportErrorStorageFull), findsOneWidget);
    expect(find.textContaining('Dec 24, 2026'), findsOneWidget);

    await tester.tap(find.text(s.autoExportNowLabel));
    expect(service.exports, 1);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text(s.autoExportFolderLabel), findsNothing);
  });

  testWidgets('has a text for every error, and scrolls at a large font', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    service.current = on;
    await pump(tester, AutoExportScreen(service: service));
    for (final error in AutoExportError.values) {
      service.show(on.failed(error));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the Settings row tells off, last success and failure apart', (
    tester,
  ) async {
    final s = await pump(
      tester,
      Scaffold(
        body: AutoExportTile(service: service, palette: AppPalette.light),
      ),
    );
    expect(find.text(s.autoExportOffLabel), findsOneWidget);
    service.show(on);
    await tester.pumpAndSettle();
    expect(find.textContaining('Dec 24, 2026'), findsOneWidget);
    service.show(on.failed(AutoExportError.accessLost));
    await tester.pumpAndSettle();
    expect(find.text(s.autoExportFailedLabel), findsOneWidget);
  });
}
