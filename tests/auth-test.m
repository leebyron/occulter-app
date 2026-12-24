#define main appmain
#include "Occulter.m"
#undef main
#include <assert.h>
@interface MockCover:PrivacyCover
@end
@implementation MockCover
- (void)show {}
- (void)hide {}
@end
@interface AuthTest:AppDelegate
@end
@implementation AuthTest
- (void)showCover {cover=[MockCover new];}
- (void)refresh {}
- (HideResult)dark:(int)duration {
    assert(cover && (flow.phase==Reblanking) && duration==0);
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    return HideStarted;
}
- (void)run {
    flow.phase=ScreenHidden;
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self requestWake];
    assert(!cover && !helper.controlling && !auth);
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self requestWake];
    assert(cover && helper.controlling);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(cover && !helper.controlling);
    helper=nil;flow.phase=Authenticating;
    auth=[LAContext new];
    [self ensureDeadline];
    [self completeAuth:auth success:YES];
    assert(!authTimeout);
    assert(!auth && !cover && !helper);
    flow=(SessionState){.phase=Authenticating,.requiresAuth=YES}; [self showCover];auth=[LAContext new];
    [self completeAuth:auth success:NO];
    assert(cover && !auth && helper.controlling && (flow.phase==Reblanking));
    [self toggle:nil];
    assert(cover && helper.controlling && (flow.phase==Reblanking));
    flow=(SessionState){0}; [self removeCover];
    helper=nil;
    flow=(SessionState){.phase=Authenticating,.requiresAuth=YES}; [self showCover];
    LAContext *old=auth=[LAContext new];
    [self ensureDeadline];
    [self toggle:nil];
    assert(authTimeout && auth==old && cover);
    [self cancelPrompt];
    [self completeAuth:old success:YES];
    assert(!auth && cover && !helper);
    [self removeCover];
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self toggle:nil];
    assert(flow.requiresAuth && helper.controlling && cover);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(!helper.controlling && cover);
    helper=nil;flow.phase=Authenticating;
    LAContext *expired=auth=[LAContext new];
    [self ensureDeadline];
    assert(fabs(authTimeout.fireDate.timeIntervalSinceNow-30)<0.1);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:30.25]];
    assert(!auth && !authTimeout && cover && (flow.phase==Reblanking) && helper.controlling);
    [self completeAuth:expired success:YES];
    assert(cover && (flow.phase==Reblanking) && helper.controlling);
}
@end
int main(){@autoreleasepool{
    [[AuthTest new] run];
    puts("30s timeout, cover, success, failure, shortcut protection and stale reply tests passed");
}}
