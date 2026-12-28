#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface VipCapture : NSObject

/// Captures the active app window (excluding the VIP overlay view/window) to PNG bytes.
+ (nullable NSData *)captureWindowPngExcludingView:(nullable UIView *)excludeView;

@end

NS_ASSUME_NONNULL_END
