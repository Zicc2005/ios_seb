#import "VipOverlay.h"
#import "VipConfig.h"
#import "VipHooks.h"
#import "VipCapture.h"
#import "VipNetwork.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

@interface VipPassthroughWindow : UIWindow
@property (nonatomic, weak) UIView *pillView;
@property (nonatomic, weak) UIView *panelViewRef;
@end

@implementation VipPassthroughWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (self.pillView && !self.pillView.hidden) {
        CGPoint p = [self convertPoint:point toView:self.pillView];
        if ([self.pillView pointInside:p withEvent:event]) return hit;
    }
    if (self.panelViewRef && !self.panelViewRef.hidden) {
        CGPoint p = [self convertPoint:point toView:self.panelViewRef];
        if ([self.panelViewRef pointInside:p withEvent:event]) return hit;
    }
    return nil;
}
@end

@interface VipOverlay ()
@property (nonatomic, strong) VipPassthroughWindow *hudWindow;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UIButton *pillButton;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UILabel *statusLabel;

// AI Tab
@property (nonatomic, strong) UIView *aiContainer;
@property (nonatomic, strong) UITextField *aiPromptField;
@property (nonatomic, strong) UITextView *aiOutputView;

// Chat Tab
@property (nonatomic, strong) UIView *chatContainer;
@property (nonatomic, strong) UITextView *chatLogView;
@property (nonatomic, strong) UITextField *chatInputField;
@property (nonatomic, strong) NSTimer *chatTimer;
@property (nonatomic, assign) long long chatLastId;

// Config Tab
@property (nonatomic, strong) UIView *cfgContainer;
@property (nonatomic, strong) UITextField *cfgProviderField;
@property (nonatomic, strong) UITextField *cfgApiKeyField;
@property (nonatomic, strong) UITextField *cfgModelField;
@property (nonatomic, strong) UITextField *cfgAiBaseUrlField;
@property (nonatomic, strong) UITextField *cfgBackendField;
@property (nonatomic, strong) UITextField *cfgRoomField;
@property (nonatomic, strong) UISwitch *cfgHooksSwitch;

@property (nonatomic, assign) BOOL attached;
@property (nonatomic, assign) BOOL panelVisible;
@property (nonatomic, assign) BOOL hudHidden;
@property (nonatomic, assign) NSTimeInterval lastVolumeUpTime;
@property (nonatomic, assign) float lastObservedVolume;
@property (nonatomic, strong) MPVolumeView *hiddenVolumeView;
@property (nonatomic, assign) BOOL ignoringNextVolumeReset;
@end

@implementation VipOverlay

+ (instancetype)shared {
    static VipOverlay *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[VipOverlay alloc] init];
    });
    return inst;
}

- (UIWindowScene *)activeWindowScene {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                return (UIWindowScene *)scene;
            }
        }
    }
    return nil;
}

- (void)attachToActiveWindow {
    if (self.attached) return;

    UIWindowScene *ws = [self activeWindowScene];
    CGRect bounds = [UIScreen mainScreen].bounds;
    VipPassthroughWindow *win = nil;
    if (@available(iOS 13.0, *)) {
        if (ws) {
            win = [[VipPassthroughWindow alloc] initWithWindowScene:ws];
        }
    }
    if (!win) {
        win = [[VipPassthroughWindow alloc] initWithFrame:bounds];
    }
    win.frame = bounds;
    win.windowLevel = UIWindowLevelAlert + 100.0;
    win.backgroundColor = [UIColor clearColor];

    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor clearColor];
    win.rootViewController = vc;

    // Attach 3-finger tap gesture to the app's main window AND hudWindow to toggle full stealth (hide/show VIP pill + panel)
    for (UIWindow *appWin in [UIApplication sharedApplication].windows) {
        if (appWin != win) {
            UITapGestureRecognizer *tap3 = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleStealthMode)];
            tap3.numberOfTouchesRequired = 3;
            tap3.cancelsTouchesInView = NO;
            [appWin addGestureRecognizer:tap3];
        }
    }
    UITapGestureRecognizer *hudTap3 = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleStealthMode)];
    hudTap3.numberOfTouchesRequired = 3;
    hudTap3.cancelsTouchesInView = NO;
    [win addGestureRecognizer:hudTap3];

    // Small draggable floating pill (always accessible, tap to open/hide panel)
    UIButton *pill = [UIButton buttonWithType:UIButtonTypeSystem];
    pill.frame = CGRectMake(bounds.size.width - 56, 90, 44, 28);
    pill.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.55];
    [pill setTitle:@"VIP" forState:UIControlStateNormal];
    [pill setTitleColor:[UIColor colorWithRed:0.35 green:0.88 blue:0.65 alpha:1.0] forState:UIControlStateNormal];
    pill.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    pill.layer.cornerRadius = 14;
    pill.layer.borderWidth = 1.0;
    pill.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.18].CGColor;
    [pill addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePillPan:)];
    [pill addGestureRecognizer:pan];
    [vc.view addSubview:pill];

    // Build dark HUD panel
    CGFloat pw = MIN(bounds.size.width - 24, 380);
    CGFloat ph = MIN(bounds.size.height - 120, 460);
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((bounds.size.width - pw) * 0.5, 64, pw, ph)];
    panel.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.11 alpha:0.95];
    panel.layer.cornerRadius = 14;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithRed:0.22 green:0.26 blue:0.32 alpha:1.0].CGColor;
    panel.hidden = YES;
    [vc.view addSubview:panel];

    UIPanGestureRecognizer *panelPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanelPan:)];
    [panel addGestureRecognizer:panelPan];

    [self buildPanelContents:panel];

    win.pillView = pill;
    win.panelViewRef = panel;
    win.hidden = NO;
    // Keep hudWindow non-key so underlying WebView keeps focus, except when editing text
    self.hudWindow = win;
    self.pillButton = pill;
    self.panelView = panel;
    self.attached = YES;

    [self startChatPolling];
    [self setupVolumeTrigger];
}

- (void)buildPanelContents:(UIView *)panel {
    CGFloat w = panel.bounds.size.width;
    CGFloat h = panel.bounds.size.height;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(12, 10, w - 70, 22)];
    title.text = @"ZiccL3u Crack";
    title.textColor = [UIColor colorWithRed:0.35 green:0.88 blue:0.65 alpha:1.0];
    title.font = [UIFont boldSystemFontOfSize:14];
    [panel addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(w - 52, 8, 40, 26);
    [closeBtn setTitle:@"Hide" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:12];
    [closeBtn addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:closeBtn];

    UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(12, 32, w - 24, 16)];
    status.text = [VipHooks statusSummary];
    status.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    status.font = [UIFont systemFontOfSize:10];
    [panel addSubview:status];
    self.statusLabel = status;

    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"AI", @"Chat", @"Config"]];
    seg.frame = CGRectMake(12, 52, w - 24, 28);
    seg.selectedSegmentIndex = 0;
    [seg addTarget:self action:@selector(onTabChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:seg];
    self.tabControl = seg;

    CGRect bodyFrame = CGRectMake(12, 88, w - 24, h - 100);
    [self buildAiTabInParent:panel frame:bodyFrame];
    [self buildChatTabInParent:panel frame:bodyFrame];
    [self buildConfigTabInParent:panel frame:bodyFrame];
    [self onTabChanged:seg];
}

- (UITextField *)makeDarkField:(CGRect)frame placeholder:(NSString *)ph {
    UITextField *tf = [[UITextField alloc] initWithFrame:frame];
    tf.backgroundColor = [UIColor colorWithRed:0.13 green:0.15 blue:0.18 alpha:1.0];
    tf.textColor = [UIColor whiteColor];
    tf.attributedPlaceholder = [[NSAttributedString alloc] initWithString:ph attributes:@{NSForegroundColorAttributeName: [UIColor grayColor]}];
    tf.font = [UIFont systemFontOfSize:12];
    tf.layer.cornerRadius = 6;
    tf.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 1)];
    tf.leftViewMode = UITextFieldViewModeAlways;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    return tf;
}

- (UIButton *)makeActionBtn:(CGRect)frame title:(NSString *)title color:(UIColor *)color action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.backgroundColor = color;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    b.layer.cornerRadius = 6;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildAiTabInParent:(UIView *)parent frame:(CGRect)f {
    UIView *v = [[UIView alloc] initWithFrame:f];
    CGFloat w = f.size.width;
    CGFloat h = f.size.height;

    self.aiPromptField = [self makeDarkField:CGRectMake(0, 0, w, 32) placeholder:@"Prompt (bo trong = giai cau hoi trong anh)"];
    [v addSubview:self.aiPromptField];

    CGFloat bw = (w - 8) * 0.5;
    [v addSubview:[self makeActionBtn:CGRectMake(0, 38, bw, 32)
                                title:@"Capture & Ask AI"
                                color:[UIColor colorWithRed:0.16 green:0.55 blue:0.42 alpha:1.0]
                               action:@selector(onCaptureAndAsk)]];
    [v addSubview:[self makeActionBtn:CGRectMake(bw + 8, 38, bw, 32)
                                title:@"Upload PNG -> /seb"
                                color:[UIColor colorWithRed:0.20 green:0.42 blue:0.68 alpha:1.0]
                               action:@selector(onCaptureAndUpload)]];

    UITextView *out = [[UITextView alloc] initWithFrame:CGRectMake(0, 78, w, h - 78)];
    out.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.07 alpha:1.0];
    out.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    out.font = [UIFont systemFontOfSize:12];
    out.editable = NO;
    out.layer.cornerRadius = 8;
    out.text = @"San sang. Cham 'Capture & Ask AI' hoac 'Upload PNG'.";
    [v addSubview:out];
    self.aiOutputView = out;

    [parent addSubview:v];
    self.aiContainer = v;
}

- (void)buildChatTabInParent:(UIView *)parent frame:(CGRect)f {
    UIView *v = [[UIView alloc] initWithFrame:f];
    CGFloat w = f.size.width;
    CGFloat h = f.size.height;

    UITextView *log = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, w, h - 40)];
    log.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.07 alpha:1.0];
    log.textColor = [UIColor colorWithWhite:0.90 alpha:1.0];
    log.font = [UIFont systemFontOfSize:12];
    log.editable = NO;
    log.layer.cornerRadius = 8;
    [v addSubview:log];
    self.chatLogView = log;

    self.chatInputField = [self makeDarkField:CGRectMake(0, h - 34, w - 68, 34) placeholder:@"Nhan tin toi room..."];
    [v addSubview:self.chatInputField];
    [v addSubview:[self makeActionBtn:CGRectMake(w - 62, h - 34, 62, 34)
                                title:@"Send"
                                color:[UIColor colorWithRed:0.16 green:0.55 blue:0.42 alpha:1.0]
                               action:@selector(onSendChat)]];

    [parent addSubview:v];
    self.chatContainer = v;
}

- (void)buildConfigTabInParent:(UIView *)parent frame:(CGRect)f {
    UIView *v = [[UIView alloc] initWithFrame:f];
    CGFloat w = f.size.width;
    VipConfig *cfg = [VipConfig shared];

    self.cfgProviderField = [self makeDarkField:CGRectMake(0, 0, w, 30) placeholder:@"Provider (gemini / openai)"];
    self.cfgProviderField.text = cfg.aiProvider;
    [v addSubview:self.cfgProviderField];

    self.cfgApiKeyField = [self makeDarkField:CGRectMake(0, 36, w, 30) placeholder:@"AI API Key"];
    self.cfgApiKeyField.text = cfg.aiApiKey;
    self.cfgApiKeyField.secureTextEntry = YES;
    [v addSubview:self.cfgApiKeyField];

    self.cfgModelField = [self makeDarkField:CGRectMake(0, 72, w, 30) placeholder:@"Model (vd: gemini-2.5-flash)"];
    self.cfgModelField.text = cfg.aiModel;
    [v addSubview:self.cfgModelField];

    self.cfgAiBaseUrlField = [self makeDarkField:CGRectMake(0, 108, w, 30) placeholder:@"AI Base URL (trong = mac dinh, vd: .../v1)"];
    self.cfgAiBaseUrlField.text = cfg.aiBaseUrl;
    [v addSubview:self.cfgAiBaseUrlField];

    self.cfgBackendField = [self makeDarkField:CGRectMake(0, 144, w, 30) placeholder:@"Backend URL"];
    self.cfgBackendField.text = cfg.backendBaseUrl;
    [v addSubview:self.cfgBackendField];

    self.cfgRoomField = [self makeDarkField:CGRectMake(0, 180, w, 30) placeholder:@"Chat Room"];
    self.cfgRoomField.text = cfg.chatRoom;
    [v addSubview:self.cfgRoomField];

    UILabel *hkLbl = [[UILabel alloc] initWithFrame:CGRectMake(0, 218, w - 60, 28)];
    hkLbl.text = @"Bat Bypass Hooks (AAC / Capture / Lock)";
    hkLbl.textColor = [UIColor whiteColor];
    hkLbl.font = [UIFont systemFontOfSize:12];
    [v addSubview:hkLbl];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(w - 52, 216, 51, 31)];
    sw.on = cfg.hooksEnabled;
    [v addSubview:sw];
    self.cfgHooksSwitch = sw;

    [v addSubview:[self makeActionBtn:CGRectMake(0, 254, w, 34)
                                title:@"Save Config"
                                color:[UIColor colorWithRed:0.16 green:0.55 blue:0.42 alpha:1.0]
                               action:@selector(onSaveConfig)]];

    [parent addSubview:v];
    self.cfgContainer = v;
}

- (void)toggleStealthMode {
    self.hudHidden = !self.hudHidden;
    if (self.hudHidden) {
        if (self.panelVisible) {
            self.panelVisible = NO;
            self.panelView.hidden = YES;
        }
        [self.hudWindow endEditing:YES];
        self.hudWindow.hidden = YES;
    } else {
        self.hudWindow.hidden = NO;
    }
}

- (void)togglePanel {
    if (self.hudHidden) {
        self.hudHidden = NO;
        self.hudWindow.hidden = NO;
    }
    self.panelVisible = !self.panelVisible;
    self.panelView.hidden = !self.panelVisible;
    if (self.panelVisible) {
        self.statusLabel.text = [VipHooks statusSummary];
        [self.hudWindow makeKeyAndVisible];
    } else {
        [self.hudWindow endEditing:YES];
    }
}

- (void)activateAudioSessionForVolume {
    AVAudioSession *sess = [AVAudioSession sharedInstance];
    [sess setCategory:AVAudioSessionCategoryAmbient
          withOptions:AVAudioSessionCategoryOptionMixWithOthers
                error:nil];
    [sess setActive:YES error:nil];
    self.lastObservedVolume = sess.outputVolume;
}

- (void)clampMaxVolumeIfNeeded {
    if (self.lastObservedVolume < 0.98f) return;
    for (UIView *sub in self.hiddenVolumeView.subviews) {
        if ([sub isKindOfClass:[UISlider class]]) {
            UISlider *slider = (UISlider *)sub;
            self.ignoringNextVolumeReset = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                [slider setValue:0.90f animated:NO];
                self.lastObservedVolume = 0.90f;
            });
            break;
        }
    }
}

- (void)setupVolumeTrigger {
    // Hidden MPVolumeView keeps hardware volume routing alive & suppresses system volume HUD
    if (!self.hiddenVolumeView && self.hudWindow.rootViewController.view) {
        MPVolumeView *mv = [[MPVolumeView alloc] initWithFrame:CGRectMake(-1000, -1000, 1, 1)];
        mv.alpha = 0.01f;
        [self.hudWindow.rootViewController.view addSubview:mv];
        self.hiddenVolumeView = mv;
    }

    [self activateAudioSessionForVolume];
    self.lastVolumeUpTime = 0;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(activateAudioSessionForVolume)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onAudioInterruption:)
                                                 name:AVAudioSessionInterruptionNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onSystemVolumeChanged:)
                                                 name:@"AVSystemController_SystemVolumeDidChangeNotification"
                                               object:nil];
    [[AVAudioSession sharedInstance] addObserver:self
                                      forKeyPath:@"outputVolume"
                                         options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
                                         context:NULL];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self clampMaxVolumeIfNeeded];
    });
}

- (void)onAudioInterruption:(NSNotification *)note {
    NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
    if (type && type.unsignedIntegerValue == AVAudioSessionInterruptionTypeEnded) {
        [self activateAudioSessionForVolume];
    }
}

- (void)onSystemVolumeChanged:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    NSString *reason = info[@"AVSystemController_AudioVolumeChangeReasonNotificationParameter"];
    if (reason && ![reason isEqualToString:@"ExplicitVolumeChange"]) return;

    NSNumber *volNum = info[@"AVSystemController_AudioVolumeNotificationParameter"];
    if (!volNum) return;
    float newVol = volNum.floatValue;
    if (self.ignoringNextVolumeReset) {
        self.ignoringNextVolumeReset = NO;
        self.lastObservedVolume = newVol;
        return;
    }
    BOOL isVolumeUp = (newVol > self.lastObservedVolume + 0.001f) || (newVol >= 0.999f && self.lastObservedVolume >= 0.999f);
    self.lastObservedVolume = newVol;

    if (isVolumeUp) {
        [self registerVolumeUpPress];
        [self clampMaxVolumeIfNeeded];
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey,id> *)change
                       context:(void *)context {
    if ([keyPath isEqualToString:@"outputVolume"]) {
        float newVol = [change[NSKeyValueChangeNewKey] floatValue];
        float oldVol = [change[NSKeyValueChangeOldKey] floatValue];
        self.lastObservedVolume = newVol;
        if (self.ignoringNextVolumeReset) {
            self.ignoringNextVolumeReset = NO;
            return;
        }
        if (newVol > oldVol + 0.001f) {
            [self registerVolumeUpPress];
            [self clampMaxVolumeIfNeeded];
        }
        return;
    }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

- (void)registerVolumeUpPress {
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    NSTimeInterval delta = now - self.lastVolumeUpTime;
    if (delta < 0.08) {
        return; // debounce duplicate KVO + notification for the same press
    }
    if (delta <= 0.85) {
        self.lastVolumeUpTime = 0; // reset so 3rd press doesn't re-trigger immediately
        dispatch_async(dispatch_get_main_queue(), ^{
            [self performSilentCaptureAndSend];
        });
    } else {
        self.lastVolumeUpTime = now;
    }
}

- (void)performSilentCaptureAndSend {
    NSData *png = [VipCapture captureWindowPngExcludingView:self.hudWindow];
    if (!png) return;

    if (@available(iOS 10.0, *)) {
        UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [haptic impactOccurred];
    }

    VipConfig *cfg = [VipConfig shared];
    if (cfg.uploadEnabled && cfg.backendBaseUrl.length > 0) {
        self.aiOutputView.text = [NSString stringWithFormat:@"[2x Vol+] Dang upload PNG (%lu bytes)...", (unsigned long)png.length];
        [VipNetwork uploadPng:png completion:^(BOOL ok, NSInteger statusCode, NSString *detail) {
            self.aiOutputView.text = [NSString stringWithFormat:@"[2x Vol+ %@] HTTP %ld - %@", ok ? @"OK" : @"FAIL", (long)statusCode, detail];
        }];
    }
    if (cfg.aiApiKey.length > 0) {
        NSString *prompt = self.aiPromptField.text ?: @"";
        [VipNetwork queryAiWithPrompt:prompt pngBytes:png completion:^(BOOL ok, NSString *textOrError) {
            self.aiOutputView.text = textOrError;
        }];
    }
}

- (void)onTabChanged:(UISegmentedControl *)seg {
    self.aiContainer.hidden = (seg.selectedSegmentIndex != 0);
    self.chatContainer.hidden = (seg.selectedSegmentIndex != 1);
    self.cfgContainer.hidden = (seg.selectedSegmentIndex != 2);
}

- (void)handlePillPan:(UIPanGestureRecognizer *)pan {
    CGPoint tr = [pan translationInView:self.hudWindow];
    self.pillButton.center = CGPointMake(self.pillButton.center.x + tr.x, self.pillButton.center.y + tr.y);
    [pan setTranslation:CGPointZero inView:self.hudWindow];
}

- (void)handlePanelPan:(UIPanGestureRecognizer *)pan {
    CGPoint tr = [pan translationInView:self.hudWindow];
    self.panelView.center = CGPointMake(self.panelView.center.x + tr.x, self.panelView.center.y + tr.y);
    [pan setTranslation:CGPointZero inView:self.hudWindow];
}

- (void)onCaptureAndAsk {
    [self.hudWindow endEditing:YES];
    NSData *png = [VipCapture captureWindowPngExcludingView:self.hudWindow];
    if (!png) {
        self.aiOutputView.text = @"[ERR] Khong chup duoc man hinh.";
        return;
    }
    self.aiOutputView.text = [NSString stringWithFormat:@"Da chup (%lu bytes). Dang hoi AI...", (unsigned long)png.length];
    NSString *prompt = self.aiPromptField.text ?: @"";
    [VipNetwork queryAiWithPrompt:prompt pngBytes:png completion:^(BOOL ok, NSString *textOrError) {
        self.aiOutputView.text = textOrError;
    }];
}

- (void)onCaptureAndUpload {
    [self.hudWindow endEditing:YES];
    NSData *png = [VipCapture captureWindowPngExcludingView:self.hudWindow];
    if (!png) {
        self.aiOutputView.text = @"[ERR] Khong chup duoc man hinh.";
        return;
    }
    self.aiOutputView.text = [NSString stringWithFormat:@"Dang upload PNG (%lu bytes)...", (unsigned long)png.length];
    [VipNetwork uploadPng:png completion:^(BOOL ok, NSInteger statusCode, NSString *detail) {
        self.aiOutputView.text = [NSString stringWithFormat:@"[%@] HTTP %ld - %@", ok ? @"OK" : @"FAIL", (long)statusCode, detail];
    }];
}

- (void)startChatPolling {
    if (self.chatTimer) return;
    self.chatTimer = [NSTimer scheduledTimerWithTimeInterval:2.5 repeats:YES block:^(NSTimer * _Nonnull timer) {
        if (![VipConfig shared].chatEnabled) return;
        [VipNetwork pollChatSince:self.chatLastId completion:^(BOOL ok, long long lastId, NSArray<NSDictionary *> *messages, NSString *error) {
            if (!ok || messages.count == 0) return;
            self.chatLastId = MAX(self.chatLastId, lastId);
            NSMutableString *buf = [NSMutableString stringWithString:self.chatLogView.text ?: @""];
            for (NSDictionary *m in messages) {
                NSString *line = [NSString stringWithFormat:@"[%@] %@: %@\n",
                                  m[@"ts"] ?: @"", m[@"sender"] ?: @"Anon", m[@"text"] ?: @""];
                [buf appendString:line];
            }
            self.chatLogView.text = buf;
            if (buf.length > 0) {
                [self.chatLogView scrollRangeToVisible:NSMakeRange(buf.length - 1, 1)];
            }
        }];
    }];
}

- (void)onSendChat {
    NSString *txt = [self.chatInputField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (txt.length == 0) return;
    self.chatInputField.text = @"";
    [VipNetwork sendChatMessage:txt completion:^(BOOL ok, NSString *error) {
        if (!ok && error) {
            self.chatLogView.text = [self.chatLogView.text stringByAppendingFormat:@"[ERR] %@\n", error];
        }
    }];
}

- (void)onSaveConfig {
    [self.hudWindow endEditing:YES];
    VipConfig *cfg = [VipConfig shared];
    cfg.aiProvider = self.cfgProviderField.text.length > 0 ? self.cfgProviderField.text : @"gemini";
    cfg.aiApiKey = self.cfgApiKeyField.text ?: @"";
    cfg.aiModel = self.cfgModelField.text.length > 0 ? self.cfgModelField.text : @"gemini-2.5-flash";
    NSString *baseUrl = [self.cfgAiBaseUrlField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    while ([baseUrl hasSuffix:@"/"]) {
        baseUrl = [baseUrl substringToIndex:baseUrl.length - 1];
    }
    cfg.aiBaseUrl = baseUrl;
    cfg.backendBaseUrl = self.cfgBackendField.text ?: @"";
    cfg.chatRoom = self.cfgRoomField.text.length > 0 ? self.cfgRoomField.text : @"default";
    cfg.hooksEnabled = self.cfgHooksSwitch.on;
    [cfg save];
    self.statusLabel.text = @"Da luu vip_config.json!";
}

@end
