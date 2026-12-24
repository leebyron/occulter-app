#import "Display/ReconnectCover.m"
#define main oldtest
#import "Occulter.m"
#undef main
#import "authentication-fixture.h"
#import "connection-fixture.h"
#include <assert.h>
@interface SimulatedPanel:NSObject
@property BOOL dismissed;
@end
@implementation SimulatedPanel
- (void)orderOut:(id)sender { self.dismissed=YES; }
@end
@interface TestCover:PrivacyCover
@end
@implementation TestCover
- (void)layout {}
- (void)hide { [self discard]; }
@end
@interface WatchingHelper : DisplayHelperConnection
@end
@implementation WatchingHelper
- (BOOL)restoreWatchingCurtain:(BOOL)watch {
    assert(watch);
    [super restoreWatchingCurtain:NO];
    return YES;
}
@end
@interface AttachmentAuthTest:AppDelegate
@end
@implementation AttachmentAuthTest
- (BOOL)canPrepareAttachment {return NO;}
- (void)showCover {cover=[TestCover new];}
- (void)refresh {}
- (void)schedule {}
- (HideResult)dark:(int)duration {
    assert(cover && flow.phase==Reblanking);
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    return HideStarted;
}
- (void)checkEarlyReply:(BOOL)success {
    authentication=[[FakeAuthentication alloc] initWithDelegate:self];
    helper=[[WatchingHelper alloc] initWithDelegate:self];
    flow=(SessionState){.phase=AttachmentWake,.requiresAuth=YES};
    [self showCover];
    [self restore];
    answer(authentication.context,success,nil);
    assert(cover && helper && flow.phase==AttachmentWake && flow.requiresAuth);
    [self finishRestore:NO];
    [self displayRecoveryFinished];
    if (success) assert(!cover && !helper && flow.phase==Awake && !flow.requiresAuth);
    else assert(cover && helper.controlling && flow.phase==Reblanking && flow.requiresAuth);
}
- (void)run:(int)mode {
    authentication=[[FakeAuthentication alloc] initWithDelegate:self];
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    reconnect=[ReconnectCover new];
    SimulatedPanel *window=[SimulatedPanel new];
    reconnect.windows[@3]=(id)window;
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=mode>0};
    if(mode!=4) [reconnect.wakeCandidates addObject:@3];
    lastDisplayChange=now();
    [self displayCoverCreated];
    assert(!authentication.context && !cover && helper.controlling && !window.dismissed);
    assert(guardCommand(helper.commands.fileHandleForReading.fileDescriptor)==VerifyBlack);
    [self connectedDisplaysSettled];
    assert(!authentication.context && !cover && helper.controlling && !window.dismissed);
    assert(guardCommand(helper.commands.fileHandleForReading.fileDescriptor)==VerifyBlack);
    lastDisplayChange=now()-1;
    [self connectedDisplaysSettled];
    if (!mode || mode==4) {
        assert(!authentication.context && !cover && window.dismissed && (helper.controlling)==(mode==4));
        return;
    }
    assert(!authentication.context && cover && helper.controlling && !window.dismissed);
    if (mode==3) {
        [self handoffToSystem];
        assert(window.dismissed && !authentication.context && !cover && !flow.requiresAuth);
        return;
    }
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(!window.dismissed && !helper.controlling && cover && !authentication.context);
    [self finishRestore:NO];
    [self displayRecoveryFinished];
    assert(window.dismissed && cover && authentication.context && authentication.context.reply && authentication.deadline);
    answer(authentication.context,mode!=2,nil);
    assert(!authentication.context);
    if (mode==1) assert(!cover && !flow.requiresAuth);
    else assert(cover && (flow.phase==Reblanking) && flow.requiresAuth);
}
@end
int main(){ @autoreleasepool {
    [[AttachmentAuthTest new] checkEarlyReply:YES];
    [[AttachmentAuthTest new] checkEarlyReply:NO];
    for(int mode=0;mode<=4;mode++) [[AttachmentAuthTest new] run:mode];
    puts("Protected display settling, delayed native request, success, cancellation, OS handoff, fallback display and unprotected modes passed");
    return 0;
}}
