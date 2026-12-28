#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface VipConfig : NSObject

@property (nonatomic, assign) BOOL hooksEnabled;
@property (nonatomic, assign) BOOL spoofScreenCapture;
@property (nonatomic, assign) BOOL bypassAssessmentLock;
@property (nonatomic, assign) BOOL bypassGuidedAccess;
@property (nonatomic, assign) BOOL bypassSleepLock;

// AI settings (mirrors vip.txt)
@property (nonatomic, copy) NSString *aiProvider;     // "gemini" or "openai"
@property (nonatomic, copy) NSString *aiApiKey;
@property (nonatomic, copy) NSString *aiModel;
@property (nonatomic, copy) NSString *aiBaseUrl;
@property (nonatomic, copy) NSString *aiSystemPrompt;

// Backend upload & 2-way chat (mirrors vip.txt)
@property (nonatomic, assign) BOOL uploadEnabled;
@property (nonatomic, copy) NSString *backendBaseUrl; // e.g. "https://smashfeel-backend.onrender.com"
@property (nonatomic, copy) NSString *uploadPath;     // "/seb/api/tool/upload-image"
@property (nonatomic, assign) BOOL chatEnabled;
@property (nonatomic, copy) NSString *chatRoom;
@property (nonatomic, copy) NSString *chatSender;
@property (nonatomic, copy) NSString *chatSendPath;
@property (nonatomic, copy) NSString *chatPollPath;
@property (nonatomic, copy) NSString *remoteSecret;

+ (instancetype)shared;
- (void)load;
- (void)save;

@end

NS_ASSUME_NONNULL_END
