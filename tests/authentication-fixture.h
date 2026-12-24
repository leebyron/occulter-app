#import "Authentication/AuthenticationCoordinator.h"
#import <LocalAuthentication/LocalAuthentication.h>
#include <assert.h>

// Drive the real asynchronous reply path without presenting a system prompt.
@interface FakeContext : LAContext
@property BOOL unavailable,invalidated;
@property(copy) NSString *cancelTitle;
@property(copy) void (^reply)(BOOL,NSError *);
@end
@implementation FakeContext
- (void)setLocalizedCancelTitle:(NSString *)title { self.cancelTitle=title; }
- (BOOL)canEvaluatePolicy:(LAPolicy)policy error:(NSError **)error {
    assert(policy==LAPolicyDeviceOwnerAuthentication);
    return !self.unavailable;
}
- (void)evaluatePolicy:(LAPolicy)policy localizedReason:(NSString *)reason reply:(void (^)(BOOL,NSError *))reply {
    assert(policy==LAPolicyDeviceOwnerAuthentication && [reason isEqual:@"show the screen"]);
    assert([self.cancelTitle isEqual:@"Hide Screen"]);
    self.reply=reply;
}
- (void)invalidate { self.invalidated=YES; }
@end

@interface AuthenticationCoordinator (Fixture)
@property(nonatomic,readonly) FakeContext *context;
@property(nonatomic,readonly) NSTimer *deadline;
@end
@interface FakeAuthentication : AuthenticationCoordinator
@property BOOL unavailable;
@end
@implementation FakeAuthentication
- (LAContext *)newContext {
    FakeContext *context=[FakeContext new];
    context.unavailable=self.unavailable;
    return context;
}
@end

static void answer(FakeContext *context,BOOL success,NSError *error) {
    assert(context.reply);
    context.reply(success,error);
    __block BOOL delivered=NO;
    dispatch_async(dispatch_get_main_queue(), ^{ delivered=YES; });
    for (int i=0;i<100 && !delivered;i++)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    assert(delivered);
}
