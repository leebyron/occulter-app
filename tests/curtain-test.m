#define main appmain
#include "Occulter.m"
#undef main
#include <assert.h>
@interface FakeContext : LAContext
@end
@implementation FakeContext
- (BOOL)canEvaluatePolicy:(LAPolicy)policy error:(NSError **)error { return YES; }
- (void)evaluatePolicy:(LAPolicy)policy localizedReason:(NSString *)reason reply:(void (^)(BOOL,NSError *))reply {}
@end
@interface FakeButton : CurtainButton
@property(copy) void (^track)(void);
@end
@implementation FakeButton
- (void)presentMenu:(NSMenu *)menu { self.track(); }
@end
@interface CurtainTest:AppDelegate { NSInteger requested; BOOL locked,failLock; }
@end
@implementation CurtainTest
- (BOOL)sessionIsLocked { return locked; }
- (LAContext *)newAuthenticationContext { return [FakeContext new]; }
- (OSStatus)performSystemAction:(CurtainAction)action { requested=action;return failLock?unimpErr:noErr; }
- (void)run {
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
    NSMenu *m=curtainMenu(self,@selector(chooseCurtainAction:));
    assert([m.appearance.name isEqual:NSAppearanceNameDarkAqua]);
    assert(m.numberOfItems==5 && ![m itemWithTitle:@"Quit"] && ![m itemWithTitle:@"Settings…"]);
    assert([m itemWithTitle:@"Lock Screen"].tag==CurtainLock);
    assert(![m itemWithTitle:@"Authenticate…"]);
    assert([m itemWithTitle:@"Hide Screen"].tag==CurtainDarken);
    NSMenuItem *alt=[m itemWithTitle:@"Shut Down…"];
    assert(alt.alternate && alt.keyEquivalentModifierMask==NSEventModifierFlagOption);
    [self prompt];
    FakeButton *b=[FakeButton new];
    LAContext *first=auth;
    NSTimer *deadline=authTimeout;
    b.track=^{ assert(self->auth==first && self->curtainTracking); };
    [self showCurtainMenu:b];
    assert(auth==first && authTimeout==deadline);
    NSError *interruption=[NSError errorWithDomain:LAErrorDomain code:LAErrorSystemCancel userInfo:nil];
    b.track=^{
        [self receiveAuth:first success:NO error:interruption];
        assert(!self->auth && self->cover);
    };
    [self showCurtainMenu:b];
    assert(auth && auth!=first && authTimeout==deadline);
    [self receiveAuth:first success:YES error:nil];
    assert(cover && flow.requiresAuth);
    LAContext *second=auth;
    b.track=^{};
    [self showCurtainMenu:b];
    [self receiveAuth:second success:NO error:interruption];
    assert(auth && auth!=second && authTimeout==deadline);
    for (NSMenuItem *entry in m.itemArray) {
        if (entry.tag<CurtainLock) continue;
        [self chooseCurtainAction:entry];
        assert(curtainChoice==entry.tag);
        [self handleCurtainChoice:curtainChoice];
        assert(requested==entry.tag && cover && flow.requiresAuth && authTimeout.valid);
    }
    failLock=YES;
    [self handleCurtainChoice:CurtainLock];
    assert(cover && flow.requiresAuth && auth && !lockCheck);
    failLock=NO;
    [self setPause:PauseLock active:YES];
    assert(!auth && !authTimeout && cover && flow.requiresAuth);
    [self setPause:PauseLock active:NO];
    assert(auth && authTimeout && cover && flow.requiresAuth);
    [self handleCurtainChoice:CurtainLock];
    assert(cover && lockCheck);
    locked=YES;
    [self checkLockHandoff:lockCheck];
    assert((flow.pauses!=0) && !cover && !auth && !authTimeout && !flow.requiresAuth && !lockCheck);
    locked=NO;
    [self setPause:PauseLock active:NO];
    assert(!cover && !auth && !(flow.pauses!=0));
    // Unlock notification can arrive before the system flag is cleared.
    locked=YES;
    [self setPause:PauseLock active:YES];
    uint64_t generation=++lockObservation;
    [self reconcileLockEvent:generation expected:NO attempts:2];
    assert(flow.pauses&PauseLock);
    locked=NO;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.35]];
    assert(!(flow.pauses&PauseLock));
    for (NSNumber *reason in @[@(PauseSleep),@(PauseLock)]) {
        flow=(SessionState){.phase=Authenticating,.requiresAuth=YES};
        cover=[PrivacyCover new];
        [self prompt];
        LAContext *stale=auth;
        [self setPause:PauseDisplays active:YES];
        assert(cover && !auth && flow.requiresAuth);
        locked=reason.integerValue==PauseLock;
        [self setPause:reason.integerValue active:YES];
        assert(!cover && !auth && !flow.requiresAuth);
        [self setPause:PauseDisplays active:NO];
        locked=NO;
        [self setPause:reason.integerValue active:NO];
        [self completeAuth:stale success:YES];
        assert(flow.phase==Awake);
        assert(!(flow.pauses!=0) && !cover && !auth && !authTimeout);
    }
}
@end
int main(){@autoreleasepool{
    [NSApplication sharedApplication];
    [[CurtainTest new] run];
    puts("Curtain menu and simulated lock, restart and shutdown passed");
}}
