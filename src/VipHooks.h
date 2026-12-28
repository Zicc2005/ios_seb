#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface VipHooks : NSObject

+ (void)installAll;
+ (NSString *)statusSummary;

@end

NS_ASSUME_NONNULL_END
