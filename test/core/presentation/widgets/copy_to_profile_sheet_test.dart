import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/send_intake_to_profiles_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_to_profile_sheet.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/generated/l10n.dart';

ProfileEntity _profile(String id, String name) =>
    ProfileEntity(id: id, name: name, createdAt: DateTime(2026), boxSuffix: id);

class _Profiles extends Fake implements GetProfilesUsecase {
  @override
  String get activeProfileId => 'me';

  @override
  List<ProfileEntity> getProfiles() => [
    _profile('me', 'Me'),
    _profile('partner', 'Partner'),
    _profile('guest', 'Guest'),
  ];
}

/// Copies to every target but the ones with an id in [skip].
class _Copies extends Fake implements SendIntakeToProfilesUsecase {
  final Set<String> skip;
  final bool fails;

  _Copies(this.skip, {this.fails = false});

  @override
  Future<List<ProfileEntity>> copyToProfiles(
    List<IntakeEntity> intakes,
    List<ProfileEntity> targetProfiles,
  ) async {
    if (fails) throw StateError('cannot open a box');
    return [
      for (final target in targetProfiles)
        if (skip.contains(target.id)) target,
    ];
  }
}

/// Copies wait until the test ends them.
class _SlowCopies extends _Copies {
  final List<Completer<List<ProfileEntity>>> copies = [];

  _SlowCopies() : super({});

  @override
  Future<List<ProfileEntity>> copyToProfiles(
    List<IntakeEntity> intakes,
    List<ProfileEntity> targetProfiles,
  ) {
    copies.add(Completer());
    return copies.last.future;
  }
}

void main() {
  tearDown(locator.reset);

  Future<void> copyToBoth(
    WidgetTester tester,
    Set<String> skip, {
    bool fails = false,
  }) async {
    locator.registerSingleton<GetProfilesUsecase>(_Profiles());
    locator.registerSingleton<SendIntakeToProfilesUsecase>(
      _Copies(skip, fails: fails),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCopyToProfileSheet(context, const []),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Partner'));
    await tester.tap(find.text('Guest'));
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    // Not pumpAndSettle: a spinner left running would never settle.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('says the meal was copied when every profile got it', (
    tester,
  ) async {
    await copyToBoth(tester, {});

    expect(find.text('Meal copied to profile'), findsOneWidget);
  });

  testWidgets('names the profiles that got nothing instead of reporting a '
      'copy', (tester) async {
    await copyToBoth(tester, {'partner'});

    expect(find.text('Nothing was copied to Partner.'), findsOneWidget);
    expect(find.text('Meal copied to profile'), findsNothing);
  });

  // The sheet closes, as copying again from it would give the profiles
  // already copied to a second entry.
  testWidgets('says that a copy failed and closes the sheet', (tester) async {
    await copyToBoth(tester, {}, fails: true);

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.textContaining("Couldn't finish copying."), findsOneWidget);
    expect(find.text('Meal copied to profile'), findsNothing);
  });

  testWidgets('names every profile that got nothing', (tester) async {
    await copyToBoth(tester, {'partner', 'guest'});

    expect(find.text('Nothing was copied to Partner, Guest.'), findsOneWidget);
  });

  // The sheet opens over the main screen: one pop too many leaves the app
  // without a screen.
  group('while copying', () {
    late _SlowCopies copies;

    Future<void> openSheet(WidgetTester tester) async {
      copies = _SlowCopies();
      locator.registerSingleton<GetProfilesUsecase>(_Profiles());
      locator.registerSingleton<SendIntakeToProfilesUsecase>(copies);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCopyToProfileSheet(context, const []),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Partner'));
      await tester.pump();
    }

    testWidgets('a second tap before the button is disabled does nothing', (
      tester,
    ) async {
      await openSheet(tester);

      await tester.tap(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      expect(copies.copies, hasLength(1));
      copies.copies.single.complete([]);
      await tester.pumpAndSettle();

      expect(find.text('open'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.text('Meal copied to profile'), findsOneWidget);
    });

    testWidgets('Back closes only the sheet', (tester) async {
      await openSheet(tester);

      await tester.tap(find.byType(FilledButton));
      await tester.binding.handlePopRoute();
      // The copy ends while the sheet is still sliding out.
      copies.copies.single.complete([]);
      await tester.pumpAndSettle();

      expect(find.text('open'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
    });
  });
}
