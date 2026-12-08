import 'dart:ui' show DisplayFeature, DisplayFeatureState;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';

Map<String, Object> _region(
  double l,
  double t,
  double w,
  double h, {
  bool active = true,
}) => {'left': l, 'top': t, 'width': w, 'height': h, 'active': active};

void main() {
  group('DeviceLayout.fromMap', () {
    test('reads what the iPhone Duo reports in the book pose', () {
      // Values measured on the Xcode 27.2 iPhone Duo simulator, partly folded.
      final layout = DeviceLayout.fromMap({
        'verticalBarSide': 'right',
        'folds': [_region(455.5, 0, 40, 669, active: true)],
        'occlusions': [_region(867, 0, 84, 124)],
      });

      expect(layout.verticalBarSide, VerticalBarSide.right);
      expect(layout.activeFold?.bounds, const Rect.fromLTWH(455.5, 0, 40, 669));
      expect(layout.activeFold?.isVertical, isTrue);
      expect(layout.occlusions, [const Rect.fromLTWH(867, 0, 84, 124)]);
    });

    test('keeps an inactive fold without calling it active', () {
      final layout = DeviceLayout.fromMap({
        'verticalBarSide': 'none',
        'folds': [_region(0, 455.5, 669, 40, active: false)],
      });

      expect(layout.activeFold, isNull);
      expect(layout.anyFold?.isVertical, isFalse);
      expect(layout.occlusions, isEmpty);
    });

    test('falls back to the phone layout for an older SDK build', () {
      // Built against an SDK before iOS 27.1, nothing but empty lists arrives.
      final layout = DeviceLayout.fromMap({
        'verticalBarSide': 'none',
        'folds': <Object>[],
      });

      expect(layout, DeviceLayout.compact);
    });
  });

  group('DeviceLayoutScope', () {
    Future<List<DisplayFeature>> featuresUnder(
      WidgetTester tester,
      DeviceLayout layout,
    ) async {
      late List<DisplayFeature> features;
      await tester.pumpWidget(
        DeviceLayoutScope(
          layout: ValueNotifier(layout),
          child: Builder(
            builder: (context) {
              features = MediaQuery.displayFeaturesOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      return features;
    }

    testWidgets('reports a fold that runs top to bottom, flat or folded', (
      tester,
    ) async {
      const bounds = Rect.fromLTWH(455.5, 0, 40, 669);

      final folded = await featuresUnder(
        tester,
        const DeviceLayout(
          verticalBarSide: VerticalBarSide.right,
          folds: [DeviceFold(bounds: bounds, active: true)],
        ),
      );
      expect(folded, hasLength(1));
      expect(folded.single.bounds, bounds);
      expect(folded.single.state, DisplayFeatureState.postureHalfOpened);

      // Flat open: dialogs still keep to one side, as the content does.
      final flat = await featuresUnder(
        tester,
        const DeviceLayout(
          verticalBarSide: VerticalBarSide.right,
          folds: [DeviceFold(bounds: bounds, active: false)],
        ),
      );
      expect(flat.single.bounds, bounds);
      expect(flat.single.state, DisplayFeatureState.postureFlat);

      // Open in portrait: the fold runs side to side; nothing splits.
      final portrait = await featuresUnder(
        tester,
        const DeviceLayout(
          verticalBarSide: VerticalBarSide.none,
          folds: [
            DeviceFold(bounds: Rect.fromLTWH(0, 455.5, 669, 40), active: true),
          ],
        ),
      );
      expect(portrait, isEmpty);
    });
  });

  group('DeviceLayoutService', () {
    const channel = MethodChannel('com.opennutritracker/device_layout');

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('stays the phone layout off iOS', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final service = DeviceLayoutService();
      addTearDown(service.dispose);
      expect(service.value, DeviceLayout.compact);
    });

    test('reads the layout on start and follows changes', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'get');
        return {
          'verticalBarSide': 'right',
          'folds': <Object>[],
          'occlusions': [_region(382, 0, 84, 174)],
        };
      });
      final service = DeviceLayoutService();
      addTearDown(service.dispose);
      await pumpEventQueue();
      expect(service.value.verticalBarSide, VerticalBarSide.right);

      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          const MethodCall('changed', {
            'verticalBarSide': 'none',
            'folds': <Object>[],
          }),
        ),
        (_) {},
      );
      expect(service.value, DeviceLayout.compact);
    });
  });
}
