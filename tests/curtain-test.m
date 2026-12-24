#import "Authentication/PrivacyCover.m"
#define main appmain
#include "Occulter.m"
#undef main
#import "authentication-fixture.h"
#include <assert.h>
@interface FakeButton : CurtainButton
@property(copy) void (^track)(void);
@property NSInteger choice;
@end
@implementation FakeButton
- (void)presentMenu:(NSMenu *)menu { self.track();
    NSMenuItem *entry=[menu itemWithTag:self.choice];
    if (self.choice) [NSApp sendAction:entry.action to:entry.target from:entry]; }
@end
@interface SystemSessionMonitor (Fixture)
- (void)observed:(PauseReason)reason active:(BOOL)active;
- (void)confirmLock;
@end
@interface FakeSession : SystemSessionMonitor
@property BOOL simulatedLock;
@end
@implementation FakeSession
- (BOOL)locked { return self.simulatedLock; }
@end
@interface CurtainTest:AppDelegate { NSInteger requested; BOOL failLock; }
@end
@implementation CurtainTest
- (OSStatus)performSystemAction:(CurtainAction)action { requested=action;return failLock?unimpErr:noErr; }
- (void)run {
    FakeSession *session=[[FakeSession alloc] initWithDelegate:self];
    systemSession=session;
    authentication=[[FakeAuthentication alloc] initWithDelegate:self];
    EyePair peek=curtainPose(),open={1,1};
    assert(peek.left==.62 && peek.right==0);
    CGFloat peak=0;
    for (int i=0;i<=380;i++) {
        EyePair pose=moveEyes((EyePair){0,0},peek,i*.001,NO);
        assert(pose.right==0 && pose.left>=0);
        peak=fmax(peak,pose.left);
    }
    assert(peak>peek.left*1.02 && peak<peek.left*1.08);
    assert(moveEyes((EyePair){0,0},peek,wakeDuration,NO).left==peek.left);
    BOOL spring=NO;
    for (int i=0;i<=24;i++) {
        double t=i/60.;
        EyePair pose=moveEyes(peek,open,t,NO);
        if (pose.right>1) {
            assert(pose.left==pose.right);
            spring=YES;
        }
    }
    EyePair settled=moveEyes(peek,open,.38,NO);
    assert(spring && settled.left==1 && settled.right==1);
    cover=[PrivacyCover new];
    flow=(SessionState){.phase=Authenticating,.requiresAuth=YES};
    NSMenu *m=curtainMenu(nil,NULL);
    assert([m.appearance.name isEqual:NSAppearanceNameDarkAqua]);
    assert(m.numberOfItems==5 && ![m itemWithTitle:@"Quit"] && ![m itemWithTitle:@"Settings…"]);
    assert([m itemWithTitle:@"Lock Screen"].tag==CurtainLock);
    assert(![m itemWithTitle:@"Authenticate…"]);
    assert([m itemWithTitle:@"Hide Screen"].tag==CurtainDarken);
    NSMenuItem *alt=[m itemWithTitle:@"Shut Down…"];
    assert(alt.alternate && alt.keyEquivalentModifierMask==NSEventModifierFlagOption);
    [self prompt];
    FakeButton *b=[FakeButton new];
    FakeContext *first=authentication.context;
    NSTimer *deadline=authentication.deadline;
    b.track=^{ assert(self->authentication.context==first && self->cover.trackingMenu); };
    [self showCurtainMenu:b];
    assert(authentication.context==first && authentication.deadline==deadline);
    NSError *interruption=[NSError errorWithDomain:LAErrorDomain code:LAErrorSystemCancel userInfo:nil];
    b.track=^{
        answer(first,NO,interruption);
        assert(!self->authentication.context && self->cover);
    };
    [self showCurtainMenu:b];
    assert(authentication.context && authentication.context!=first && authentication.deadline==deadline);
    answer(first,YES,nil);
    assert(cover && flow.requiresAuth);
    FakeContext *second=authentication.context;
    b.track=^{};
    [self showCurtainMenu:b];
    answer(second,NO,interruption);
    assert(authentication.context && authentication.context!=second && authentication.deadline==deadline);
    for (NSMenuItem *entry in m.itemArray) {
        if (entry.tag<CurtainLock) continue;
        b.choice=entry.tag;
        [self showCurtainMenu:b];
        assert(requested==entry.tag && cover && flow.requiresAuth && authentication.deadline.valid);
    }
    failLock=YES;
    [self handleCurtainChoice:CurtainLock];
    assert(cover && flow.requiresAuth && authentication.context && !session.requestingLock);
    failLock=NO;
    [self setPause:PauseLock active:YES];
    assert(!authentication.context && !authentication.deadline && cover && flow.requiresAuth);
    [self setPause:PauseLock active:NO];
    assert(authentication.context && authentication.deadline && cover && flow.requiresAuth);
    [self handleCurtainChoice:CurtainLock];
    assert(cover && session.requestingLock);
    session.simulatedLock=YES;
    [session confirmLock];
    assert((flow.pauses!=0) && !cover && !authentication.context && !authentication.deadline && !flow.requiresAuth && !session.requestingLock);
    session.simulatedLock=NO;
    [self setPause:PauseLock active:NO];
    assert(!cover && !authentication.context && !(flow.pauses!=0));
    // Unlock notification can arrive before the system flag is cleared.
    session.simulatedLock=YES;
    [self setPause:PauseLock active:YES];
    [session observed:PauseLock active:NO];
    assert(flow.pauses&PauseLock);
    session.simulatedLock=NO;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.35]];
    assert(!(flow.pauses&PauseLock));
    for (NSNumber *reason in @[@(PauseSleep),@(PauseLock)]) {
        flow=(SessionState){.phase=Authenticating,.requiresAuth=YES};
        cover=[PrivacyCover new];
        [self prompt];
        FakeContext *stale=authentication.context;
        [self setPause:PauseDisplays active:YES];
        assert(cover && !authentication.context && flow.requiresAuth);
        session.simulatedLock=reason.integerValue==PauseLock;
        [self setPause:reason.integerValue active:YES];
        assert(!cover && !authentication.context && !flow.requiresAuth);
        [self setPause:PauseDisplays active:NO];
        session.simulatedLock=NO;
        [self setPause:reason.integerValue active:NO];
        answer(stale,YES,nil);
        assert(flow.phase==Awake);
        assert(!(flow.pauses!=0) && !cover && !authentication.context && !authentication.deadline);
    }
}
@end
int main(){@autoreleasepool{
    [NSApplication sharedApplication];
    [[CurtainTest new] run];
    puts("Curtain menu and simulated lock, restart and shutdown passed");
}}
