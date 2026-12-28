#import "VipCapture.h"

@implementation VipCapture

+ (UIWindow *)findActiveKeyWindow {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState != UISceneActivationStateForegroundActive) continue;
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow && !w.isHidden) return w;
            }
            for (UIWindow *w in ws.windows) {
                if (!w.isHidden && w.windowLevel == UIWindowLevelNormal) return w;
            }
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return [UIApplication sharedApplication].keyWindow ?: [UIApplication sharedApplication].windows.firstObject;
#pragma clang diagnostic pop
}

+ (nullable NSData *)captureWindowPngExcludingView:(nullable UIView *)excludeView {
    UIWindow *win = [self findActiveKeyWindow];
    if (!win || CGRectIsEmpty(win.bounds)) return nil;

    BOOL wasHidden = excludeView ? excludeView.hidden : YES;
    if (excludeView && !wasHidden) {
        excludeView.hidden = YES;
    }

    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = [UIScreen mainScreen].scale;
    fmt.opaque = YES;

    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:win.bounds.size format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
        [win drawViewHierarchyInRect:win.bounds afterScreenUpdates:NO];
    }];

    if (excludeView && !wasHidden) {
        excludeView.hidden = NO;
    }

    return img ? UIImagePNGRepresentation(img) : nil;
}

@end
