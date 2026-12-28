#import "VipNetwork.h"
#import "VipConfig.h"

@implementation VipNetwork

+ (NSURLSession *)sharedSession {
    static NSURLSession *sess = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 30.0;
        cfg.timeoutIntervalForResource = 60.0;
        sess = [NSURLSession sessionWithConfiguration:cfg];
    });
    return sess;
}

+ (void)queryAiWithPrompt:(NSString *)prompt
                 pngBytes:(nullable NSData *)pngData
               completion:(VipAiCompletion)completion {
    VipConfig *cfg = [VipConfig shared];
    NSString *apiKey = [cfg.aiApiKey stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (apiKey.length == 0) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, @"Chua nhap AI API Key trong tab Config."); });
        return;
    }

    NSString *effectivePrompt = prompt.length > 0 ? prompt : @"Giai cau hoi trong anh nay.";
    BOOL isGemini = [[cfg.aiProvider lowercaseString] isEqualToString:@"gemini"];

    NSURL *url = nil;
    NSMutableURLRequest *req = nil;
    NSDictionary *bodyObj = nil;

    if (isGemini) {
        NSString *base = cfg.aiBaseUrl.length > 0 ? cfg.aiBaseUrl : @"https://generativelanguage.googleapis.com";
        NSString *model = cfg.aiModel.length > 0 ? cfg.aiModel : @"gemini-2.5-flash";
        NSString *urlStr = [NSString stringWithFormat:@"%@/v1beta/models/%@:generateContent?key=%@", base, model, apiKey];
        url = [NSURL URLWithString:urlStr];
        req = [NSMutableURLRequest requestWithURL:url];

        NSMutableArray *parts = [NSMutableArray array];
        [parts addObject:@{@"text": effectivePrompt}];
        if (pngData.length > 0) {
            NSString *b64 = [pngData base64EncodedStringWithOptions:0];
            [parts addObject:@{@"inline_data": @{@"mime_type": @"image/png", @"data": b64}}];
        }
        NSMutableDictionary *payload = [NSMutableDictionary dictionary];
        if (cfg.aiSystemPrompt.length > 0) {
            payload[@"system_instruction"] = @{@"parts": @[@{@"text": cfg.aiSystemPrompt}]};
        }
        payload[@"contents"] = @[@{@"parts": parts}];
        bodyObj = payload;
    } else {
        NSString *base = cfg.aiBaseUrl.length > 0 ? cfg.aiBaseUrl : @"https://api.openai.com/v1";
        NSString *urlStr = [NSString stringWithFormat:@"%@/chat/completions", base];
        url = [NSURL URLWithString:urlStr];
        req = [NSMutableURLRequest requestWithURL:url];
        [req setValue:[NSString stringWithFormat:@"Bearer %@", apiKey] forHTTPHeaderField:@"Authorization"];

        NSMutableArray *msgs = [NSMutableArray array];
        if (cfg.aiSystemPrompt.length > 0) {
            [msgs addObject:@{@"role": @"system", @"content": cfg.aiSystemPrompt}];
        }
        if (pngData.length > 0) {
            NSString *b64 = [pngData base64EncodedStringWithOptions:0];
            NSString *dataUrl = [NSString stringWithFormat:@"data:image/png;base64,%@", b64];
            [msgs addObject:@{
                @"role": @"user",
                @"content": @[
                    @{@"type": @"text", @"text": effectivePrompt},
                    @{@"type": @"image_url", @"image_url": @{@"url": dataUrl}}
                ]
            }];
        } else {
            [msgs addObject:@{@"role": @"user", @"content": effectivePrompt}];
        }
        bodyObj = @{
            @"model": cfg.aiModel.length > 0 ? cfg.aiModel : @"gpt-4o-mini",
            @"messages": msgs
        };
    }

    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:bodyObj options:0 error:nil];

    [[[self sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
        if (err || !data) {
            NSString *msg = [NSString stringWithFormat:@"Network error: %@", err.localizedDescription ?: @"unknown"];
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, msg); });
            return;
        }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *answer = nil;
        if (isGemini) {
            NSArray *cands = json[@"candidates"];
            NSArray *parts = [cands.firstObject objectForKey:@"content"][@"parts"];
            answer = [parts.firstObject objectForKey:@"text"];
        } else {
            NSArray *choices = json[@"choices"];
            answer = [choices.firstObject objectForKey:@"message"][@"content"];
        }
        if (answer.length > 0) {
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, answer); });
        } else {
            NSString *raw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"Empty response";
            NSString *errText = [NSString stringWithFormat:@"HTTP %ld: %@", (long)code, raw];
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, errText); });
        }
    }] resume];
}

+ (void)uploadPng:(NSData *)pngData completion:(VipUploadCompletion)completion {
    VipConfig *cfg = [VipConfig shared];
    if (!cfg.uploadEnabled || cfg.backendBaseUrl.length == 0) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, 0, @"Upload disabled"); });
        return;
    }
    NSString *urlStr = [cfg.backendBaseUrl stringByAppendingString:cfg.uploadPath ?: @"/seb/api/tool/upload-image"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    if (cfg.remoteSecret.length > 0) {
        [req setValue:cfg.remoteSecret forHTTPHeaderField:@"x-chat-secret"];
    }
    NSString *b64 = [pngData base64EncodedStringWithOptions:0];
    NSDictionary *body = @{@"source": @"SVA_SCREEN", @"imageBase64": b64};
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    [[[self sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
        BOOL ok = (!err && code >= 200 && code < 300);
        NSString *detail = ok ? @"Uploaded" : (err.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)code]);
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, code, detail); });
    }] resume];
}

+ (void)pollChatSince:(long long)sinceId completion:(VipChatPollCompletion)completion {
    VipConfig *cfg = [VipConfig shared];
    if (!cfg.chatEnabled || cfg.backendBaseUrl.length == 0) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, sinceId, @[], @"Chat disabled"); });
        return;
    }
    NSString *room = [cfg.chatRoom stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: @"default";
    NSString *urlStr = [NSString stringWithFormat:@"%@%@?room=%@&since=%lld",
                        cfg.backendBaseUrl, cfg.chatPollPath ?: @"/seb/api/chat/messages", room, sinceId];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    if (cfg.remoteSecret.length > 0) {
        [req setValue:cfg.remoteSecret forHTTPHeaderField:@"x-chat-secret"];
    }

    [[[self sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || !data) {
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, sinceId, @[], err.localizedDescription); });
            return;
        }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        BOOL ok = [json[@"ok"] boolValue];
        long long lastId = json[@"lastId"] ? [json[@"lastId"] longLongValue] : sinceId;
        NSArray *msgs = [json[@"messages"] isKindOfClass:[NSArray class]] ? json[@"messages"] : @[];
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, lastId, msgs, nil); });
    }] resume];
}

+ (void)sendChatMessage:(NSString *)text completion:(VipChatSendCompletion)completion {
    VipConfig *cfg = [VipConfig shared];
    if (!cfg.chatEnabled || cfg.backendBaseUrl.length == 0 || text.length == 0) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, @"Empty or disabled"); });
        return;
    }
    NSString *urlStr = [cfg.backendBaseUrl stringByAppendingString:cfg.chatSendPath ?: @"/seb/api/chat/send"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    if (cfg.remoteSecret.length > 0) {
        [req setValue:cfg.remoteSecret forHTTPHeaderField:@"x-chat-secret"];
    }
    NSDictionary *body = @{
        @"room": cfg.chatRoom ?: @"default",
        @"sender": cfg.chatSender ?: @"iPhone-SEB",
        @"text": text
    };
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    [[[self sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
        BOOL ok = (!err && code >= 200 && code < 300);
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, err.localizedDescription); });
    }] resume];
}

@end
