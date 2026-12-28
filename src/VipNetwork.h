#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^VipAiCompletion)(BOOL ok, NSString *textOrError);
typedef void (^VipUploadCompletion)(BOOL ok, NSInteger statusCode, NSString *detail);
typedef void (^VipChatPollCompletion)(BOOL ok, long long lastId, NSArray<NSDictionary *> *messages, NSString * _Nullable error);
typedef void (^VipChatSendCompletion)(BOOL ok, NSString * _Nullable error);

@interface VipNetwork : NSObject

+ (void)queryAiWithPrompt:(NSString *)prompt
                 pngBytes:(nullable NSData *)pngData
               completion:(VipAiCompletion)completion;

+ (void)uploadPng:(NSData *)pngData
       completion:(VipUploadCompletion)completion;

+ (void)pollChatSince:(long long)sinceId
           completion:(VipChatPollCompletion)completion;

+ (void)sendChatMessage:(NSString *)text
             completion:(VipChatSendCompletion)completion;

@end

NS_ASSUME_NONNULL_END
