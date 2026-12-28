#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface VipOverlay : NSObject

+ (instancetype)shared;
- (void)attachToActiveWindow;
- (void)togglePanel;

@end

NS_ASSUME_NONNULL_END
