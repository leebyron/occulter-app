#define main oldtest
#import "Occulter.m"
#undef main
#import "connection-fixture.h"
#include <assert.h>
@interface SimulatedPanel:NSObject
@property BOOL dismissed;
@end
@implementation SimulatedPanel
- (void)orderOut:(id)sender { self.dismissed=YES; }
@end
@interface InstantContext:LAContext
@property BOOL requested;
@end
@implementation InstantContext
- (BOOL)canEvaluatePolicy:(LAPolicy)p error:(NSError **)error {return YES;}
- (void)evaluatePolicy:(LAPolicy)p localizedReason:(NSString *)reason reply:(void (^)(BOOL,NSError *))reply {
    assert(p==LAPolicyDeviceOwnerAuthentication);
    self.requested=YES;
}
@end
@interface TestCover:PrivacyCover
@end
@implementation TestCover
- (void)layout {}
- (void)hide { [self.motion invalidate]; }
@end
@interface AttachmentAuthTest:AppDelegate
@end
@implementation AttachmentAuthTest
- (BOOL)canPrepareAttachment {return NO;}
- (LAContext *)newAuthenticationContext {return [InstantContext new];}
- (void)showCover {cover=[TestCover new];}
- (void)refresh {}
- (void)schedule {}
- (void)retryRestore { [self prompt]; }
- (HideResult)dark:(int)duration {
    assert(cover && flow.phase==Reblanking);
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    return HideStarted;
}
- (void)run:(int)mode {
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    reconnect=[ReconnectCover new];
    SimulatedPanel *window=[SimulatedPanel new];
    reconnect.windows[@3]=(id)window;
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=mode>0};
    if(mode!=4) [reconnect.wakeCandidates addObject:@3];
    lastDisplayChange=now();
    [self displayCoverCreated];
    assert(!auth && !cover && helper.controlling && !window.dismissed);
    assert(guardCommand(helper.commands.fileHandleForReading.fileDescriptor)==VerifyBlack);
    [self connectedDisplaysSettled];
    assert(!auth && !cover && helper.controlling && !window.dismissed);
    assert(guardCommand(helper.commands.fileHandleForReading.fileDescriptor)==VerifyBlack);
    lastDisplayChange=now()-1;
    [self connectedDisplaysSettled];
    if (!mode || mode==4) {
        assert(!auth && !cover && window.dismissed && (helper.controlling)==(mode==4));
        return;
    }
    assert(!auth && cover && helper.controlling && !window.dismissed);
    if (mode==3) {
        [self handoffToSystem];
        assert(window.dismissed && !auth && !cover && !flow.requiresAuth);
        return;
    }
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(!window.dismissed && !helper.controlling && cover && !auth);
    [self finishRestore:NO];
    assert(window.dismissed && cover && auth && ((InstantContext *)auth).requested && authTimeout);
    [self receiveAuth:auth success:mode!=2 error:nil];
    assert(!auth);
    if (mode==1) assert(!cover && !flow.requiresAuth);
    else assert(cover && (flow.phase==Reblanking) && flow.requiresAuth);
}
@end
int main(){ @autoreleasepool {
    for(int mode=0;mode<=4;mode++) [[AttachmentAuthTest new] run:mode];
    puts("Protected display settling, delayed native request, success, cancellation, OS handoff, fallback display and unprotected modes passed");
    return 0;
}}
