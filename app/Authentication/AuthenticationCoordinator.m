#import "Authentication/AuthenticationCoordinator.h"
#import <LocalAuthentication/LocalAuthentication.h>

typedef NS_ENUM(unsigned, PromptResult) {
    NoResult, PromptAccepted, PromptRejected, PromptExpired
};

@interface AuthenticationCoordinator ()
@property(nonatomic,readonly) LAContext *context;
@property(nonatomic,readonly) NSTimer *deadline;
@end

@implementation AuthenticationCoordinator {
    __weak id<AuthenticationDelegate> delegate;
    __weak LAContext *menuContext;
    NSTimeInterval pausedRemaining;
    BOOL deferringResult;
    PromptResult pending;
}
+ (BOOL)available {
    LAContext *check=[LAContext new];
    BOOL available=[check canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:nil];
    [check invalidate];
    return available;
}
- (instancetype)initWithDelegate:(id<AuthenticationDelegate>)owner {
    if ((self=[super init])) delegate=owner;
    return self;
}
- (void)dealloc {
    [_deadline invalidate];
    [_context invalidate];
}
// The native agent becomes frontmost while it owns the dialog.
- (BOOL)shouldCancelForActivationOfBundle:(NSString *)identifier {
    return _context && ![identifier isEqual:@"com.apple.LocalAuthentication.UIAgent"] &&
        ![identifier isEqual:@"com.apple.loginwindow"];
}
- (void)invalidateContext {
    LAContext *old=_context;
    _context=nil;
    menuContext=nil;
    [old invalidate];
}
- (void)cancel {
    [_deadline invalidate];
    _deadline=nil;
    pausedRemaining=0;
    deferringResult=NO;
    pending=NoResult;
    [self invalidateContext];
}
- (void)pause {
    NSTimeInterval remaining=_deadline.valid?MAX(.01,_deadline.fireDate.timeIntervalSinceNow):0;
    [self cancel];
    pausedRemaining=remaining;
}
- (void)ensureDeadline {
    if (_deadline.valid) return;
    NSTimeInterval timeout=pausedRemaining>0?pausedRemaining:30;
    pausedRemaining=0;
    __weak AuthenticationCoordinator *owner=self;
    _deadline=[NSTimer timerWithTimeInterval:timeout repeats:NO block:^(NSTimer *timer){
        [owner expire:timer];
    }];
    [NSRunLoop.mainRunLoop addTimer:_deadline forMode:NSRunLoopCommonModes];
}
- (void)expire:(NSTimer *)timer {
    if (timer!=_deadline || pending) return;
    [self finish:PromptExpired];
}
- (void)menuWillOpen {
    menuContext=_context;
    [self ensureDeadline];
}
- (LAContext *)newContext { return [LAContext new]; }
- (void)beginPromptDeferringResult:(BOOL)defer {
    if (_context || pending) return;
    deferringResult=defer;
    LAContext *context=_context=[self newContext];
    [delegate authenticationWillBegin];
    context.localizedCancelTitle=NSLocalizedString(@"Hide Screen",nil);
    if (![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:nil]) {
        [self receive:context success:NO error:nil];
        return;
    }
    [self ensureDeadline];
    __weak AuthenticationCoordinator *owner=self;
    __weak LAContext *request=context;
    [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:NSLocalizedString(@"show the screen",nil)
        reply:^(BOOL success,NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [owner receive:request success:success error:error];
            });
        }];
}
- (void)receive:(LAContext *)context success:(BOOL)success error:(NSError *)error {
    if (!context || context!=_context || pending) return;
    // AppKit can interrupt the request during tracking or just after it ends.
    // Keep the same deadline for a replacement. User cancellation is final.
    if (!success && context==menuContext && [error.domain isEqual:LAErrorDomain] &&
        (error.code==LAErrorSystemCancel || error.code==LAErrorAppCancel)) {
        [self invalidateContext];
        [delegate authenticationInterruptedByMenu];
        return;
    }
    [self finish:success?PromptAccepted:PromptRejected];
}
- (void)acceptNearbyReturn {
    // Invalidate the context before revealing so a late native cancellation
    // cannot reblank the screen. Never extend the deadline for a Bluetooth event.
    if (!_context || deferringResult || pending || !_deadline.valid || _deadline.fireDate.timeIntervalSinceNow<=0) return;
    [self finish:PromptAccepted];
}
- (void)deliverDeferredResult {
    deferringResult=NO;
    if (pending) [self finish:pending];
}
- (void)finish:(PromptResult)result {
    if (deferringResult) {
        // Keep the first outcome. Neither reveal nor reblank until the
        // display handoff finishes, even if the prompt times out first.
        pending=result;
        [self invalidateContext];
        return;
    }
    [self cancel];
    if (result==PromptExpired) [delegate authenticationTimedOut];
    else [delegate authenticationFinished:result==PromptAccepted];
}
@end
