#import "VipConfig.h"
#import <UIKit/UIKit.h>

@implementation VipConfig

+ (instancetype)shared {
    static VipConfig *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[VipConfig alloc] init];
        [inst applyDefaults];
        [inst load];
    });
    return inst;
}

- (void)applyDefaults {
    self.hooksEnabled = YES;
    self.spoofScreenCapture = YES;
    self.bypassAssessmentLock = YES;
    self.bypassGuidedAccess = YES;
    self.bypassSleepLock = YES;

    self.aiProvider = @"gemini";
    self.aiApiKey = @"";
    self.aiModel = @"gemini-2.5-flash";
    self.aiBaseUrl = @"";
    self.aiSystemPrompt = @"Tra loi ngan gon, chinh xac bang tieng Viet. Neu la cau hoi trac nghiem, neu ro dap an dung truoc roi giai thich ngan.";

    self.uploadEnabled = YES;
    self.backendBaseUrl = @"https://smashfeel-backend.onrender.com";
    self.uploadPath = @"/seb/api/tool/upload-image";

    self.chatEnabled = YES;
    self.chatRoom = @"default";
    self.chatSender = [[UIDevice currentDevice] name] ?: @"iPhone-SEB";
    self.chatSendPath = @"/seb/api/chat/send";
    self.chatPollPath = @"/seb/api/chat/messages";
    self.remoteSecret = @"";
}

- (NSString *)configFilePath {
    NSArray<NSString *> *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *dir = docs.firstObject ?: NSTemporaryDirectory();
    return [dir stringByAppendingPathComponent:@"vip_config.json"];
}

- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:[self configFilePath]];
    if (!data) return;
    NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![dict isKindOfClass:[NSDictionary class]]) return;

    if (dict[@"hooksEnabled"]) self.hooksEnabled = [dict[@"hooksEnabled"] boolValue];
    if (dict[@"spoofScreenCapture"]) self.spoofScreenCapture = [dict[@"spoofScreenCapture"] boolValue];
    if (dict[@"bypassAssessmentLock"]) self.bypassAssessmentLock = [dict[@"bypassAssessmentLock"] boolValue];
    if (dict[@"bypassGuidedAccess"]) self.bypassGuidedAccess = [dict[@"bypassGuidedAccess"] boolValue];
    if (dict[@"bypassSleepLock"]) self.bypassSleepLock = [dict[@"bypassSleepLock"] boolValue];

    if ([dict[@"aiProvider"] isKindOfClass:[NSString class]]) self.aiProvider = dict[@"aiProvider"];
    if ([dict[@"aiApiKey"] isKindOfClass:[NSString class]]) self.aiApiKey = dict[@"aiApiKey"];
    if ([dict[@"aiModel"] isKindOfClass:[NSString class]]) self.aiModel = dict[@"aiModel"];
    if ([dict[@"aiBaseUrl"] isKindOfClass:[NSString class]]) self.aiBaseUrl = dict[@"aiBaseUrl"];
    if ([dict[@"aiSystemPrompt"] isKindOfClass:[NSString class]]) self.aiSystemPrompt = dict[@"aiSystemPrompt"];

    if (dict[@"uploadEnabled"]) self.uploadEnabled = [dict[@"uploadEnabled"] boolValue];
    if ([dict[@"backendBaseUrl"] isKindOfClass:[NSString class]]) self.backendBaseUrl = dict[@"backendBaseUrl"];
    if ([dict[@"uploadPath"] isKindOfClass:[NSString class]]) self.uploadPath = dict[@"uploadPath"];

    if (dict[@"chatEnabled"]) self.chatEnabled = [dict[@"chatEnabled"] boolValue];
    if ([dict[@"chatRoom"] isKindOfClass:[NSString class]]) self.chatRoom = dict[@"chatRoom"];
    if ([dict[@"chatSender"] isKindOfClass:[NSString class]]) self.chatSender = dict[@"chatSender"];
    if ([dict[@"chatSendPath"] isKindOfClass:[NSString class]]) self.chatSendPath = dict[@"chatSendPath"];
    if ([dict[@"chatPollPath"] isKindOfClass:[NSString class]]) self.chatPollPath = dict[@"chatPollPath"];
    if ([dict[@"remoteSecret"] isKindOfClass:[NSString class]]) self.remoteSecret = dict[@"remoteSecret"];
}

- (void)save {
    NSDictionary *dict = @{
        @"hooksEnabled": @(self.hooksEnabled),
        @"spoofScreenCapture": @(self.spoofScreenCapture),
        @"bypassAssessmentLock": @(self.bypassAssessmentLock),
        @"bypassGuidedAccess": @(self.bypassGuidedAccess),
        @"bypassSleepLock": @(self.bypassSleepLock),
        @"aiProvider": self.aiProvider ?: @"gemini",
        @"aiApiKey": self.aiApiKey ?: @"",
        @"aiModel": self.aiModel ?: @"gemini-2.5-flash",
        @"aiBaseUrl": self.aiBaseUrl ?: @"",
        @"aiSystemPrompt": self.aiSystemPrompt ?: @"",
        @"uploadEnabled": @(self.uploadEnabled),
        @"backendBaseUrl": self.backendBaseUrl ?: @"",
        @"uploadPath": self.uploadPath ?: @"/seb/api/tool/upload-image",
        @"chatEnabled": @(self.chatEnabled),
        @"chatRoom": self.chatRoom ?: @"default",
        @"chatSender": self.chatSender ?: @"iPhone-SEB",
        @"chatSendPath": self.chatSendPath ?: @"/seb/api/chat/send",
        @"chatPollPath": self.chatPollPath ?: @"/seb/api/chat/messages",
        @"remoteSecret": self.remoteSecret ?: @""
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        [data writeToFile:[self configFilePath] atomically:YES];
    }
}

@end
