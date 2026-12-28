#import <UIKit/UIKit.h>
#import "VipConfig.h"
#import "VipHooks.h"
#import "VipOverlay.h"

__attribute__((constructor))
static void VipIosEntryPoint(void) {
    @autoreleasepool {
        // Satisfy SEB's startup _mainTLS check (prevents voluntary exit(0) when libSEBSupport is stubbed/re-signed)
        [[NSThread mainThread] threadDictionary][@"_mainTLS"] = @YES;
        NSLog(@"[VIP_IOS] Constructor loaded on mainThread=%d _mainTLS=%@",
              [NSThread isMainThread], [[NSThread mainThread] threadDictionary][@"_mainTLS"]);

        [VipConfig shared];
        [VipHooks installAll];
        NSLog(@"[VIP_IOS] Hooks status: %@", [VipHooks statusSummary]);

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
