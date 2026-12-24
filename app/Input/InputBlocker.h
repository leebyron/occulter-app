#import <Cocoa/Cocoa.h>

/// requested persists across revocation. enabled also checks the current grant.
/// The active tap belongs to one hidden session and stops before authentication.
@interface InputBlocker : NSObject
@property(class) BOOL requested;
@property(class,readonly) BOOL enabled;
+ (void)reset;
- (instancetype)initWithWake:(void (^)(InputBlocker *))wake;
- (BOOL)active;
- (void)stop;
@end
