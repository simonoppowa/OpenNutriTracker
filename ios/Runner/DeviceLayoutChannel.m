#import "DeviceLayoutChannel.h"

#import <objc/runtime.h>

// The iPhone Duo APIs (reserved regions, the vertical bar edge, the hinge)
// exist from the iOS 27.1 SDK on. An app built against an earlier SDK runs in
// iPhone Duo's compatibility mode, where there is no fold or vertical bar to
// report, so those builds always send an empty layout.
#if defined(__IPHONE_27_1) && __IPHONE_OS_VERSION_MAX_ALLOWED >= __IPHONE_27_1
#define ONT_HAS_IPHONE_DUO_SDK 1
#else
#define ONT_HAS_IPHONE_DUO_SDK 0
#endif

static NSDictionary *ONTRegionToMap(CGRect frame, BOOL active) {
  return @{
    @"left" : @(frame.origin.x),
    @"top" : @(frame.origin.y),
    @"width" : @(frame.size.width),
    @"height" : @(frame.size.height),
    @"active" : @(active),
  };
}

static NSString *const kChannelName = @"com.opennutritracker/device_layout";

/// A transparent, untouchable view that fills the Flutter view and calls back
/// whenever its size, safe area or the hinge changes.
@interface ONTLayoutSensorView : UIView
@property(nonatomic, copy, nullable) void (^onChange)(void);
@end

@implementation ONTLayoutSensorView

- (void)layoutSubviews {
  [super layoutSubviews];
  if (self.onChange) self.onChange();
}

- (void)safeAreaInsetsDidChange {
  [super safeAreaInsetsDidChange];
  if (self.onChange) self.onChange();
}

@end

@interface DeviceLayoutChannel ()
@property(nonatomic, strong) FlutterMethodChannel *channel;
@property(nonatomic, weak) ONTLayoutSensorView *sensor;
@property(nonatomic, copy, nullable) NSDictionary *lastSent;
@end

@implementation DeviceLayoutChannel

+ (void)attachToViewController:(FlutterViewController *)controller {
  DeviceLayoutChannel *instance = [[DeviceLayoutChannel alloc] init];
  instance.channel =
      [FlutterMethodChannel methodChannelWithName:kChannelName
                                  binaryMessenger:controller.binaryMessenger];

  ONTLayoutSensorView *sensor =
      [[ONTLayoutSensorView alloc] initWithFrame:controller.view.bounds];
  sensor.autoresizingMask =
      UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  sensor.userInteractionEnabled = NO;
  sensor.isAccessibilityElement = NO;
  sensor.backgroundColor = UIColor.clearColor;
  [controller.view insertSubview:sensor atIndex:0];
  instance.sensor = sensor;

  // The sensor owns the instance, so it lives exactly as long as the Flutter
  // view; everything else refers to it weakly.
  __weak DeviceLayoutChannel *weakInstance = instance;
  objc_setAssociatedObject(sensor, @selector(attachToViewController:),
                           instance, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  sensor.onChange = ^{
    [weakInstance sendIfChanged];
  };

#if ONT_HAS_IPHONE_DUO_SDK
  if (@available(iOS 27.1, *)) {
    [sensor registerForTraitChanges:UITraitCollection
                                        .systemTraitsAffectingVerticalBarEdge
                        withHandler:^(id<UITraitEnvironment> env,
                                      UITraitCollection *previous) {
                          [weakInstance sendIfChanged];
                        }];
    // Folding the device partway changes which reserved regions are active
    // without always resizing the view, so the hinge is watched as well.
    UIHingeInteraction *hinge = [[UIHingeInteraction alloc]
        initWithUpdateHandler:^(UIHingeInteraction *interaction,
                                UIHingeInteractionUpdate *update) {
          [weakInstance sendIfChanged];
        }];
    [sensor addInteraction:hinge];
  }
#endif

  [instance.channel setMethodCallHandler:^(FlutterMethodCall *call,
                                           FlutterResult result) {
    if ([call.method isEqualToString:@"get"]) {
      result([weakInstance currentLayout]);
    } else {
      result(FlutterMethodNotImplemented);
    }
  }];
}

- (void)sendIfChanged {
  NSDictionary *layout = [self currentLayout];
  if ([layout isEqualToDictionary:self.lastSent]) return;
  self.lastSent = layout;
  [self.channel invokeMethod:@"changed" arguments:layout];
}

- (NSDictionary *)currentLayout {
  UIView *view = self.sensor;
  NSString *verticalBarSide = @"none";
  NSMutableArray<NSDictionary *> *folds = [NSMutableArray array];
  NSMutableArray<NSDictionary *> *occlusions = [NSMutableArray array];

#if ONT_HAS_IPHONE_DUO_SDK
  if (@available(iOS 27.1, *)) {
    // The bar edge is leading/trailing; Dart lays it out on a physical side.
    BOOL rtl = view.effectiveUserInterfaceLayoutDirection ==
               UIUserInterfaceLayoutDirectionRightToLeft;
    switch (view.traitCollection.verticalBarEdge) {
      case UIVerticalBarEdgeLeading:
        verticalBarSide = rtl ? @"right" : @"left";
        break;
      case UIVerticalBarEdgeTrailing:
        verticalBarSide = rtl ? @"left" : @"right";
        break;
      default:
        break;
    }

    // The fold, active only while the device is partly folded. Inactive
    // folds are reported too, so the layout can stay put as the device folds.
    for (UIViewReservedRegion *region in [view
             reservedRegionsOfKind:[UIViewReservedRegionKind divisionRegionKind]
                           options:UIViewReservedRegionQueryOptionsIncludeInactive]) {
      if (CGRectIsEmpty(region.frame)) continue;
      [folds addObject:ONTRegionToMap(region.frame, region.isActive)];
    }
    // The status bar and camera, which sit inside the vertical bar's strip.
    for (UIViewReservedRegion *region in [view
             reservedRegionsOfKind:[UIViewReservedRegionKind occlusionRegionKind]]) {
      if (CGRectIsEmpty(region.frame)) continue;
      [occlusions addObject:ONTRegionToMap(region.frame, YES)];
    }
  }
#endif

  return @{
    @"verticalBarSide" : verticalBarSide,
    @"folds" : folds,
    @"occlusions" : occlusions,
  };
}

@end
