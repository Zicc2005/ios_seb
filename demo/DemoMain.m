#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface DemoViewController : UIViewController
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UILabel *probeLabel;
@end

@implementation DemoViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.10 green:0.11 blue:0.14 alpha:1.0];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(16, 52, self.view.bounds.size.width - 32, 44)];
    hdr.numberOfLines = 2;
    hdr.textColor = [UIColor whiteColor];
    hdr.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    hdr.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:hdr];
    self.probeLabel = hdr;

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    self.webView = [[WKWebView alloc] initWithFrame:CGRectMake(0, 102, self.view.bounds.size.width, self.view.bounds.size.height - 102) configuration:cfg];
    self.webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.webView];

    NSString *html = @"<html><body style='font-family:-apple-system;padding:24px;background:#f7f8fa;color:#111'>"
                     @"<h2>VIP iOS Demo Quiz</h2>"
                     @"<p><b>Cau 1:</b> Thu do cua Viet Nam la gi?</p>"
                     @"<p>A. TP. Ho Chi Minh<br>B. Ha Noi<br>C. Da Nang<br>D. Hue</p>"
                     @"<hr><p style='color:#555;font-size:13px'>Cham nut <b>VIP</b> (goc phai) hoac <b>cham 3 ngon</b> de mo HUD AI / Chat / Upload.</p>"
                     @"</body></html>";
    [self.webView loadHTMLString:html baseURL:nil];

    [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
        BOOL cap = NO;
        if (@available(iOS 11.0, *)) cap = UIScreen.mainScreen.isCaptured;
        BOOL ga = UIAccessibilityIsGuidedAccessEnabled();
        self.probeLabel.text = [NSString stringWithFormat:@"VipIosDemo | UIScreen.isCaptured=%@ | GuidedAccess=%@",
                                cap ? @"YES" : @"NO", ga ? @"YES" : @"NO"];
    }];
}

@end

@interface DemoAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation DemoAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [[DemoViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([DemoAppDelegate class]));
    }
}
