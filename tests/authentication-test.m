#import "authentication-fixture.h"

@interface AuthenticationTest : NSObject <AuthenticationDelegate>
@end
@implementation AuthenticationTest {
    unsigned prompts,successes,failures,expirations,interruptions;
}
- (void)authenticationWillBegin { prompts++; }
- (void)authenticationFinished:(BOOL)success {
    assert(NSThread.isMainThread);
    if (success) successes++;
    else failures++;
}
- (void)authenticationTimedOut { expirations++; }
- (void)authenticationInterruptedByMenu { interruptions++; }
- (void)check {
    FakeAuthentication *auth=[[FakeAuthentication alloc] initWithDelegate:self];
    [auth beginPromptDeferringResult:NO];
    FakeContext *first=auth.context;
    assert(![auth shouldCancelForActivationOfBundle:@"com.apple.LocalAuthentication.UIAgent"]);
    assert(![auth shouldCancelForActivationOfBundle:@"com.apple.loginwindow"]);
    assert([auth shouldCancelForActivationOfBundle:@"another.app"]);
    [auth beginPromptDeferringResult:NO];
    assert(prompts==1 && auth.context==first);

    // Pausing invalidates the request but preserves only the remaining budget.
    auth.deadline.fireDate=[NSDate dateWithTimeIntervalSinceNow:7];
    [auth pause];
    assert(first.invalidated && !auth.deadline && !auth.context);
    [auth beginPromptDeferringResult:NO];
    assert(auth.deadline.fireDate.timeIntervalSinceNow>6 && auth.deadline.fireDate.timeIntervalSinceNow<=7);
    answer(first,YES,nil);
    assert(!successes && auth.context!=first);
    [auth menuWillOpen];
    answer(auth.context,NO,[NSError errorWithDomain:LAErrorDomain code:LAErrorUserCancel userInfo:nil]);
    assert(failures==1 && !interruptions && !auth.deadline);

    // Restoration may finish before or after the reply. Deliver exactly once.
    [auth beginPromptDeferringResult:YES];
    answer(auth.context,YES,nil);
    assert(!successes);
    [auth.deadline fire]; // A completed reply is already awaiting handoff.
    [auth deliverDeferredResult];
    [auth deliverDeferredResult];
    assert(successes==1 && !auth.deadline);
    [auth beginPromptDeferringResult:YES];
    [auth deliverDeferredResult];
    answer(auth.context,NO,nil);
    assert(failures==2);

    [auth beginPromptDeferringResult:YES];
    answer(auth.context,YES,nil);
    [auth cancel];
    [auth deliverDeferredResult];
    assert(successes==1 && !auth.deadline);
    [auth beginPromptDeferringResult:YES];
    FakeContext *late=auth.context;
    [auth.deadline fire];
    answer(late,YES,nil);
    assert(!expirations);
    [auth deliverDeferredResult];
    assert(expirations==1 && successes==1);

    // Proximity must not override an attachment handoff, a pause, or a
    // deadline that elapsed before the main run loop delivered its timer.
    [auth beginPromptDeferringResult:YES];
    [auth acceptNearbyReturn];
    assert(auth.context && successes==1);
    [auth pause];
    [auth acceptNearbyReturn];
    assert(!auth.context && successes==1);
    [auth beginPromptDeferringResult:NO];
    auth.deadline.fireDate=[NSDate dateWithTimeIntervalSinceNow:-1];
    [auth acceptNearbyReturn];
    assert(auth.context && successes==1);
    [auth.deadline fire];
    assert(expirations==2 && !auth.context);

    auth.unavailable=YES;
    [auth beginPromptDeferringResult:YES];
    assert(failures==2);
    [auth deliverDeferredResult];
    assert(failures==3 && !auth.context && !auth.deadline);
}
@end
int main(void) { @autoreleasepool {
    [[AuthenticationTest new] check];
    puts("Native prompt reuse, pause budget, cancellation, deferred replies and timeout passed");
}}
