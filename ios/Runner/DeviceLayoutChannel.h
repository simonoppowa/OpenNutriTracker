#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

/// Tells Dart what Flutter cannot see on its own about the window: the side
/// where iPhone Duo puts its vertical bar, its fold, and its status bar and
/// camera. See `lib/core/presentation/adaptive/` and `docs/iphone-duo.md`.
@interface DeviceLayoutChannel : NSObject

/// Starts reporting the layout of `controller`'s view over the
/// `com.opennutritracker/device_layout` channel.
+ (void)attachToViewController:(FlutterViewController *)controller
    NS_SWIFT_NAME(attach(to:));

@end

NS_ASSUME_NONNULL_END
