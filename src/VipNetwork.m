#import "VipNetwork.h"
#import "VipConfig.h"
#import <Network/Network.h>

typedef void (^VipRawHttpCompletion)(NSData * _Nullable data, NSInteger statusCode, NSError * _Nullable error);

static BOOL g_cellularSatisfied = NO;
static nw_path_monitor_t g_cellularMonitor = nil;
static dispatch_queue_t g_netQueue = nil;

@implementation VipNetwork

+ (void)initialize {
    if (self == [VipNetwork class]) {
        g_netQueue = dispatch_queue_create("com.vip.network.queue", DISPATCH_QUEUE_SERIAL);
        g_cellularMonitor = nw_path_monitor_create_with_type(nw_interface_type_cellular);
        nw_path_monitor_set_update_handler(g_cellularMonitor, ^(nw_path_t path) {
            nw_path_status_t st = nw_path_get_status(path);
            g_cellularSatisfied = (st == nw_path_status_satisfied);
        });
        nw_path_monitor_set_queue(g_cellularMonitor, g_netQueue);
        nw_path_monitor_start(g_cellularMonitor);
    }
}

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

+ (NSData *)decodeChunkedBody:(NSData *)raw {
    const uint8_t *bytes = (const uint8_t *)raw.bytes;
    NSUInteger len = raw.length;
    NSUInteger pos = 0;
    NSMutableData *out = [NSMutableData dataWithCapacity:len];

    while (pos < len) {
        // Find \r\n ending chunk size line
        NSUInteger lineEnd = pos;
        while (lineEnd + 1 < len && !(bytes[lineEnd] == '\r' && bytes[lineEnd + 1] == '\n')) {
            lineEnd++;
        }
        if (lineEnd + 1 >= len) break;

        NSString *sizeStr = [[NSString alloc] initWithBytes:bytes + pos length:lineEnd - pos encoding:NSASCIIStringEncoding];
        NSRange semi = [sizeStr rangeOfString:@";"];
        if (semi.location != NSNotFound) {
            sizeStr = [sizeStr substringToIndex:semi.location];
        }
        unsigned long chunkSize = strtoul([sizeStr UTF8String] ?: "0", NULL, 16);
        pos = lineEnd + 2;
        if (chunkSize == 0) break;
        if (pos + chunkSize > len) {
            [out appendBytes:bytes + pos length:len - pos];
            break;
        }
        [out appendBytes:bytes + pos length:chunkSize];
        pos += chunkSize;
        if (pos + 1 < len && bytes[pos] == '\r' && bytes[pos + 1] == '\n') {
            pos += 2;
        }
    }
    return out;
}

+ (void)sendOverCellularRequest:(NSURLRequest *)req completion:(VipRawHttpCompletion)completion {
    NSURL *url = req.URL;
    NSString *host = url.host;
    if (!host.length) {
        NSError *err = [NSError errorWithDomain:@"VipNetwork" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"Invalid URL"}];
        if (completion) completion(nil, 0, err);
        return;
    }

    BOOL isHttps = [[url.scheme lowercaseString] isEqualToString:@"https"];
    NSNumber *portNum = url.port;
    NSString *portStr = portNum ? [portNum stringValue] : (isHttps ? @"443" : @"80");

    NSURLComponents *comps = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSString *path = comps.percentEncodedPath.length > 0 ? comps.percentEncodedPath : @"/";
    if (comps.percentEncodedQuery.length > 0) {
        path = [NSString stringWithFormat:@"%@?%@", path, comps.percentEncodedQuery];
    }

    NSString *method = req.HTTPMethod.length > 0 ? req.HTTPMethod : @"GET";
    NSData *body = req.HTTPBody;

    NSMutableString *headerStr = [NSMutableString stringWithFormat:@"%@ %@ HTTP/1.1\r\n", method, path];
    if (portNum) {
        [headerStr appendFormat:@"Host: %@:%@\r\n", host, portStr];
    } else {
        [headerStr appendFormat:@"Host: %@\r\n", host];
    }
    [headerStr appendString:@"Connection: close\r\n"];
    [headerStr appendString:@"Accept: */*\r\n"];

    NSDictionary<NSString *, NSString *> *headers = req.allHTTPHeaderFields;
    for (NSString *k in headers) {
        if ([k caseInsensitiveCompare:@"Host"] == NSOrderedSame ||
            [k caseInsensitiveCompare:@"Connection"] == NSOrderedSame ||
            [k caseInsensitiveCompare:@"Content-Length"] == NSOrderedSame) {
            continue;
        }
        [headerStr appendFormat:@"%@: %@\r\n", k, headers[k]];
    }
    if (body.length > 0 || [method isEqualToString:@"POST"] || [method isEqualToString:@"PUT"]) {
        [headerStr appendFormat:@"Content-Length: %lu\r\n", (unsigned long)body.length];
    }
    [headerStr appendString:@"\r\n"];

    NSMutableData *wireData = [[headerStr dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    if (body.length > 0) {
        [wireData appendData:body];
    }

    nw_parameters_t params = nw_parameters_create_secure_tcp(
        isHttps ? NW_PARAMETERS_DEFAULT_CONFIGURATION : NW_PARAMETERS_DISABLE_PROTOCOL,
        NW_PARAMETERS_DEFAULT_CONFIGURATION
    );
    nw_parameters_set_required_interface_type(params, nw_interface_type_cellular);

    nw_endpoint_t endpoint = nw_endpoint_create_host([host UTF8String], [portStr UTF8String]);
    nw_connection_t conn = nw_connection_create(endpoint, params);
    nw_connection_set_queue(conn, g_netQueue);

    __block BOOL finished = NO;
    __block NSMutableData *rxBuf = [NSMutableData data];

    void (^finishWith)(NSData *, NSInteger, NSError *) = ^(NSData *d, NSInteger code, NSError *e) {
        if (finished) return;
        finished = YES;
        nw_connection_cancel(conn);
        if (completion) completion(d, code, e);
    };

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(35.0 * NSEC_PER_SEC)), g_netQueue, ^{
        if (!finished) {
            NSError *toErr = [NSError errorWithDomain:@"VipNetwork" code:-1001 userInfo:@{NSLocalizedDescriptionKey: @"Cellular request timed out"}];
            finishWith(nil, 0, toErr);
        }
    });

    __block void (^receiveLoop)(void) = nil;
    __weak __block void (^weakReceiveLoop)(void) = nil;

    receiveLoop = ^{
        if (finished) return;
        nw_connection_receive(conn, 1, 65536, ^(dispatch_data_t content, nw_content_context_t context, bool is_complete, nw_error_t receive_error) {
            if (finished) return;
            if (content) {
                const void *ptr = NULL;
                size_t sz = 0;
                dispatch_data_t mapped = dispatch_data_create_map(content, &ptr, &sz);
                if (ptr && sz > 0) {
                    [rxBuf appendBytes:ptr length:sz];
                }
                (void)mapped;
            }
            if (receive_error) {
                NSError *err = [NSError errorWithDomain:@"VipNetwork" code:nw_error_get_error_code(receive_error) userInfo:@{NSLocalizedDescriptionKey: @"Cellular receive error"}];
                finishWith(nil, 0, err);
                return;
            }
            if (is_complete) {
                NSData *sep = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
                NSRange sepRange = [rxBuf rangeOfData:sep options:0 range:NSMakeRange(0, rxBuf.length)];
                if (sepRange.location == NSNotFound) {
                    NSError *parseErr = [NSError errorWithDomain:@"VipNetwork" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"Invalid HTTP response"}];
                    finishWith(nil, 0, parseErr);
                    return;
                }
                NSData *hdrData = [rxBuf subdataWithRange:NSMakeRange(0, sepRange.location)];
                NSString *hdrStr = [[NSString alloc] initWithData:hdrData encoding:NSISOLatin1StringEncoding] ?: @"";
                NSArray<NSString *> *hdrLines = [hdrStr componentsSeparatedByString:@"\r\n"];
                NSInteger statusCode = 0;
                if (hdrLines.count > 0) {
                    NSArray<NSString *> *parts = [hdrLines.firstObject componentsSeparatedByString:@" "];
                    if (parts.count >= 2) {
                        statusCode = [parts[1] integerValue];
                    }
                }
                BOOL isChunked = ([[hdrStr lowercaseString] rangeOfString:@"transfer-encoding: chunked"].location != NSNotFound);
                NSUInteger bodyStart = sepRange.location + sepRange.length;
                NSData *rawBody = [rxBuf subdataWithRange:NSMakeRange(bodyStart, rxBuf.length - bodyStart)];
                NSData *finalBody = isChunked ? [self decodeChunkedBody:rawBody] : rawBody;
                finishWith(finalBody, statusCode, nil);
                return;
            }
            void (^next)(void) = weakReceiveLoop;
            if (next) next();
        });
    };
    weakReceiveLoop = receiveLoop;

    nw_connection_set_state_changed_handler(conn, ^(nw_connection_state_t state, nw_error_t error) {
        if (finished) return;
        if (state == nw_connection_state_ready) {
            dispatch_data_t ddata = dispatch_data_create(wireData.bytes, wireData.length, g_netQueue, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
            nw_connection_send(conn, ddata, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t send_error) {
                if (finished) return;
                if (send_error) {
                    NSError *err = [NSError errorWithDomain:@"VipNetwork" code:nw_error_get_error_code(send_error) userInfo:@{NSLocalizedDescriptionKey: @"Cellular send error"}];
                    finishWith(nil, 0, err);
                    return;
                }
                receiveLoop();
            });
        } else if (state == nw_connection_state_failed) {
            int code = error ? nw_error_get_error_code(error) : -1;
            NSError *err = [NSError errorWithDomain:@"VipNetwork" code:code userInfo:@{NSLocalizedDescriptionKey: @"Cellular connection failed"}];
            finishWith(nil, 0, err);
        }
    });

    nw_connection_start(conn);
}

+ (void)sendRequest:(NSURLRequest *)req completion:(VipRawHttpCompletion)completion {
    if (g_cellularSatisfied) {
        [self sendOverCellularRequest:req completion:completion];
        return;
    }
    [[[self sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
        if (completion) completion(data, code, err);
    }] resume];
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

    [self sendRequest:req completion:^(NSData *data, NSInteger code, NSError *err) {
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
    }];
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

    [self sendRequest:req completion:^(NSData *data, NSInteger code, NSError *err) {
        BOOL ok = (!err && code >= 200 && code < 300);
        NSString *detail = ok ? @"Uploaded" : (err.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)code]);
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, code, detail); });
    }];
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

    [self sendRequest:req completion:^(NSData *data, NSInteger code, NSError *err) {
        if (err || !data) {
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, sinceId, @[], err.localizedDescription); });
            return;
        }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        BOOL ok = [json[@"ok"] boolValue];
        long long lastId = json[@"lastId"] ? [json[@"lastId"] longLongValue] : sinceId;
        NSArray *msgs = [json[@"messages"] isKindOfClass:[NSArray class]] ? json[@"messages"] : @[];
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, lastId, msgs, nil); });
    }];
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

    [self sendRequest:req completion:^(NSData *data, NSInteger code, NSError *err) {
        BOOL ok = (!err && code >= 200 && code < 300);
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, err.localizedDescription); });
    }];
}

@end
