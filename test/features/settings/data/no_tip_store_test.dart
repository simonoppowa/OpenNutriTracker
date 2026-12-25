import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/settings/data/no_tip_store.dart';
import 'package:opennutritracker/features/settings/domain/entity/tip_entity.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/tip_jar_cubit.dart';

import '../../../helpers/fake_tip_store.dart';

void main() {
  group('NoTipStore', () {
    late FakeTipConfig config;
    late TipJarCubit tipJar;

    setUp(() {
      config = FakeTipConfig();
      tipJar = TipJarCubit(NoTipStore(), config);
    });

    tearDown(() => tipJar.close());

    test('start-up finds nothing to recover and records no tip', () async {
      await tipJar.start();
      // Purchases are handled after start() returns.
      await Future<void>.delayed(Duration.zero);

      expect(config.writes, 0);
    });

    test('the Support page shows that tips could not load', () async {
      await tipJar.start();
      await tipJar.load();

      expect(tipJar.state.status, TipJarStatus.failed);
      expect(tipJar.state.tips, isEmpty);
    });

    test('a tip left in another build is still remembered', () async {
      config.hasLeftTip = true;
      await tipJar.load();

      expect(tipJar.state.hasTipped, isTrue);
    });

    test('sells nothing', () async {
      final store = NoTipStore();

      final response = await store.queryProductDetails(TipSize.productIds);

      expect(response.productDetails, isEmpty);
      expect(response.notFoundIDs, unorderedEquals(TipSize.productIds));
      expect(await store.buyConsumable(tipProducts().first), isFalse);
    });
  });

  // A build without a store swaps this one file out and drops the plugins
  // from pubspec.yaml (docs/fdroid-submission-feasibility.md). An import
  // anywhere else would put Play Billing back in the way.
  test('only InAppPurchaseTipStore imports the store plugins', () {
    final plugin = RegExp(r'''package:in_app_purchase(_android|_storekit)?/''');
    final importers = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            plugin.hasMatch(file.readAsStringSync()))
          file.uri.pathSegments.last,
    ];

    expect(importers, ['in_app_purchase_tip_store.dart']);
  });
}
