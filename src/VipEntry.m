#import <UIKit/UIKit.h>
#import "VipConfig.h"
#import "VipHooks.h"
#import "VipOverlay.h"

__attribute__((constructor))
static void VipIosEntryPoint(void) {
    @autoreleasepool {
        [VipConfig shared];
        [VipHooks installAll];

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification * _Nonnull note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[VipOverlay shared] attachToActiveWindow];
            });
        }];
    }
}
