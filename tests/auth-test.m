#define main appmain
#include "Occulter.m"
#undef main
#import "authentication-fixture.h"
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
    authentication=[[FakeAuthentication alloc] initWithDelegate:self];
    flow.phase=ScreenHidden;
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self requestWake];
    assert(!cover && !helper.controlling && !authentication.context);
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self requestWake];
    assert(cover && helper.controlling);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(cover && !helper.controlling);
    helper=nil;flow.phase=Authenticating;
    [self prompt];
    answer(authentication.context,YES,nil);
    assert(!authentication.deadline);
    assert(!authentication.context && !cover && !helper);
    flow=(SessionState){.phase=Authenticating,.requiresAuth=YES}; [self showCover];[self prompt];
    answer(authentication.context,NO,nil);
    assert(cover && !authentication.context && helper.controlling && (flow.phase==Reblanking));
    [self toggle:nil];
    assert(cover && helper.controlling && (flow.phase==Reblanking));
    flow=(SessionState){0}; [self removeCover];
    helper=nil;
    flow=(SessionState){.phase=Authenticating,.requiresAuth=YES}; [self showCover];
    [self prompt];
    FakeContext *old=authentication.context;
    [self toggle:nil];
    assert(authentication.deadline && authentication.context==old && cover);
    [authentication cancel];
    answer(old,YES,nil);
    assert(!authentication.context && cover && !helper);
    [self removeCover];
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self toggle:nil];
    assert(flow.requiresAuth && helper.controlling && cover);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(!helper.controlling && cover);
    helper=nil;flow.phase=Authenticating;
    [self prompt];
    FakeContext *expired=authentication.context;
    assert(fabs(authentication.deadline.fireDate.timeIntervalSinceNow-30)<0.1);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:30.25]];
    assert(!authentication.context && !authentication.deadline && cover && (flow.phase==Reblanking) && helper.controlling);
    answer(expired,YES,nil);
    assert(cover && (flow.phase==Reblanking) && helper.controlling);
}
@end
int main(){@autoreleasepool{
    [[AuthTest new] run];
    puts("30s timeout, cover, success, failure, shortcut protection and stale reply tests passed");
}}
