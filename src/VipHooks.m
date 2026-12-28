#import "VipHooks.h"
#import "VipConfig.h"
#import "vip_fishhook.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

static BOOL (*orig_UIAccessibilityIsGuidedAccessEnabled)(void) = NULL;
static void (*orig_UIAccessibilityRequestGuidedAccessSession)(BOOL enable, void (^completionHandler)(BOOL didSucceed)) = NULL;
static BOOL g_fakeGuidedAccessActive = NO;

static BOOL hook_UIAccessibilityIsGuidedAccessEnabled(void) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.bypassGuidedAccess) {
        return g_fakeGuidedAccessActive;
    }
    return orig_UIAccessibilityIsGuidedAccessEnabled ? orig_UIAccessibilityIsGuidedAccessEnabled() : NO;
}

static void hook_UIAccessibilityRequestGuidedAccessSession(BOOL enable, void (^completionHandler)(BOOL didSucceed)) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.bypassGuidedAccess) {
        g_fakeGuidedAccessActive = enable;
        if (completionHandler) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completionHandler(YES);
            });
        }
        return;
    }
    if (orig_UIAccessibilityRequestGuidedAccessSession) {
        orig_UIAccessibilityRequestGuidedAccessSession(enable, completionHandler);
    }
}

static NSMutableArray<NSString *> *g_installedHooks = nil;

static void VipSwizzleInstanceMethod(Class cls, SEL origSel, IMP replacementImp, IMP *outOrigImp, const char *tag) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, origSel);
    if (!m) return;
    IMP orig = method_setImplementation(m, replacementImp);
    if (outOrigImp) *outOrigImp = orig;
    if (tag) [g_installedHooks addObject:@(tag)];
}

// --- UIScreen.isCaptured ---
static BOOL (*orig_isCaptured)(id self, SEL _cmd) = NULL;
static BOOL hook_isCaptured(id self, SEL _cmd) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.spoofScreenCapture) {
        return NO;
    }
    return orig_isCaptured ? orig_isCaptured(self, _cmd) : NO;
}

// --- SEBViewController hooks ---
static void (*orig_condScreenCap)(id self, SEL _cmd) = NULL;
static void hook_condScreenCap(id self, SEL _cmd) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.spoofScreenCapture) {
        return;
    }
    if (orig_condScreenCap) orig_condScreenCap(self, _cmd);
}

static BOOL (*orig_condSleepLock)(id self, SEL _cmd) = NULL;
static BOOL hook_condSleepLock(id self, SEL _cmd) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.bypassSleepLock) {
        return NO;
    }
    return orig_condSleepLock ? orig_condSleepLock(self, _cmd) : NO;
}

static void (*orig_openLockdown)(id self, SEL _cmd) = NULL;
static void hook_openLockdown(id self, SEL _cmd) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && (cfg.bypassAssessmentLock || cfg.spoofScreenCapture)) {
        return;
    }
    if (orig_openLockdown) orig_openLockdown(self, _cmd);
}

static void (*orig_showRestartSAM)(id self, SEL _cmd) = NULL;
static void hook_showRestartSAM(id self, SEL _cmd) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.bypassGuidedAccess) {
        return;
    }
    if (orig_showRestartSAM) orig_showRestartSAM(self, _cmd);
}

static BOOL (*orig_assessmentSessionActive)(id self, SEL _cmd) = NULL;
static BOOL hook_assessmentSessionActive(id self, SEL _cmd) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.bypassAssessmentLock) {
        return YES;
    }
    return orig_assessmentSessionActive ? orig_assessmentSessionActive(self, _cmd) : NO;
}

// --- AssessmentModeManager hooks (crucial when re-signed via ESign without AAC entitlement) ---
static BOOL (*orig_beginAssessment)(id self, SEL _cmd) = NULL;
static BOOL hook_beginAssessment(id self, SEL _cmd) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.bypassAssessmentLock) {
        SEL didBeginSel = NSSelectorFromString(@"assessmentSessionDidBegin:");
        if ([self respondsToSelector:didBeginSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(self, didBeginSel, nil);
        }
        return YES;
    }
    return orig_beginAssessment ? orig_beginAssessment(self, _cmd) : NO;
}

static BOOL (*orig_beginAssessmentWithConfig)(id self, SEL _cmd, id config) = NULL;
static BOOL hook_beginAssessmentWithConfig(id self, SEL _cmd, id config) {
    VipConfig *cfg = [VipConfig shared];
    if (cfg.hooksEnabled && cfg.bypassAssessmentLock) {
        SEL didBeginSel = NSSelectorFromString(@"assessmentSessionDidBegin:");
        if ([self respondsToSelector:didBeginSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(self, didBeginSel, nil);
        }
        return YES;
    }
    return orig_beginAssessmentWithConfig ? orig_beginAssessmentWithConfig(self, _cmd, config) : NO;
}

@implementation VipHooks

+ (void)installAll {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        g_installedHooks = [NSMutableArray array];

        // 1. C symbol hooks via Mach-O fishhook
        struct vip_rebinding rebindings[] = {
            { "UIAccessibilityIsGuidedAccessEnabled",
              (void *)hook_UIAccessibilityIsGuidedAccessEnabled,
              (void **)&orig_UIAccessibilityIsGuidedAccessEnabled },
            { "UIAccessibilityRequestGuidedAccessSession",
              (void *)hook_UIAccessibilityRequestGuidedAccessSession,
              (void **)&orig_UIAccessibilityRequestGuidedAccessSession }
        };
        if (vip_rebind_symbols(rebindings, 2) == 0) {
            [g_installedHooks addObject:@"C:GuidedAccess"];
        }

        // 2. UIScreen.isCaptured spoof
        if (@available(iOS 11.0, *)) {
            VipSwizzleInstanceMethod([UIScreen class],
                                     @selector(isCaptured),
                                     (IMP)hook_isCaptured,
                                     (IMP *)&orig_isCaptured,
                                     "UIScreen.isCaptured");
        }

        // 3. SEBViewController hooks (only present when running inside SEB)
        Class sebVC = NSClassFromString(@"SEBViewController");
        if (sebVC) {
            VipSwizzleInstanceMethod(sebVC,
                                     NSSelectorFromString(@"conditionallyOpenScreenCaptureLockdownWindows"),
                                     (IMP)hook_condScreenCap,
                                     (IMP *)&orig_condScreenCap,
                                     "SEB.ScreenCapLock");
            VipSwizzleInstanceMethod(sebVC,
                                     NSSelectorFromString(@"conditionallyOpenSleepModeLockdownWindows"),
                                     (IMP)hook_condSleepLock,
                                     (IMP *)&orig_condSleepLock,
                                     "SEB.SleepLock");
            VipSwizzleInstanceMethod(sebVC,
                                     NSSelectorFromString(@"openLockdownWindows"),
                                     (IMP)hook_openLockdown,
                                     (IMP *)&orig_openLockdown,
                                     "SEB.OpenLockdown");
            VipSwizzleInstanceMethod(sebVC,
                                     NSSelectorFromString(@"showRestartSingleAppMode"),
                                     (IMP)hook_showRestartSAM,
                                     (IMP *)&orig_showRestartSAM,
                                     "SEB.RestartSAM");
            VipSwizzleInstanceMethod(sebVC,
                                     NSSelectorFromString(@"assessmentSessionActive"),
                                     (IMP)hook_assessmentSessionActive,
                                     (IMP *)&orig_assessmentSessionActive,
                                     "SEB.AssessmentActive");
        }

        // 4. AssessmentModeManager hooks (bypasses missing AAC entitlement on ESign)
        Class amm = NSClassFromString(@"AssessmentModeManager");
        if (amm) {
            VipSwizzleInstanceMethod(amm,
                                     NSSelectorFromString(@"beginAssessmentMode"),
                                     (IMP)hook_beginAssessment,
                                     (IMP *)&orig_beginAssessment,
                                     "AMM.Begin");
            VipSwizzleInstanceMethod(amm,
                                     NSSelectorFromString(@"beginAssessmentModeWithConfiguration:"),
                                     (IMP)hook_beginAssessmentWithConfig,
                                     (IMP *)&orig_beginAssessmentWithConfig,
                                     "AMM.BeginConfig");
        }
    });
}

+ (NSString *)statusSummary {
    NSString *bundleId = [[NSBundle mainBundle] bundleIdentifier] ?: @"unknown";
    NSString *hooks = g_installedHooks.count > 0 ? [g_installedHooks componentsJoinedByString:@", "] : @"none";
    return [NSString stringWithFormat:@"Bundle: %@ | Hooks (%lu): %@",
            bundleId, (unsigned long)g_installedHooks.count, hooks];
}

@end
