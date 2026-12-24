// Real child task and both pipes, with a simulated display and lock target.
#define main appmain
#include "Occulter.m"
#undef main
#import "proximity-fixture.h"
#import "authentication-fixture.h"
#import "connection-fixture.h"
#include <assert.h>
#import "guard-fixture.h"
static void unexpectedLock(void){_exit(45);}
@interface GuardIntegration : AppDelegate
@end
@implementation GuardIntegration
- (void)refresh {}
- (void)showCover { cover=[PrivacyCover new]; }
- (void)check {
    authentication=[[FakeAuthentication alloc] initWithDelegate:self];
    for(int i=0;i<5;i++){
        flow=(SessionState){.phase=ScreenHidden,.requiresAuth=YES,.temporaryAwake=YES};
        helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
        NSTask *child=[NSTask new];
        child.executableURL=NSBundle.mainBundle.executableURL;
        child.arguments=@[@"guard"];
        assert([helper launchTask:child]);
        if(i==4) {
            // A nearby wake must send EndProtection before closing the pipe.
            proximity=[Proximity new];
            for(int j=0;j<3;j++) [proximity.signal observeRSSI:-55 at:now()];
            flow.nearbyTicket=[proximity.signal ticketAt:now()];
            assert(flow.nearbyTicket);
        }
        if(i==3) [self setPause:PauseSleep active:YES]; else [self requestWake];
        if (i==0) [self handoffToSystem];
        for(int j=0;j<50 && (i==1 || i==2) && helper;j++)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
        if (i==1) {
            assert(!helper && curtainGuard.task.running && curtainGuard.commands && cover);
            [self prompt];
            answer(authentication.context,YES,nil);
        }
        if (i==2) {
            assert(!helper && curtainGuard.task.running && curtainGuard.commands && cover);
            [self setPause:PauseSleep active:YES];
        }
        assert(!curtainGuard && !flow.requiresAuth && !cover && !helper.controlling);
        for(int j=0;j<100 && (helper || child.running);j++)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        assert(!helper && !child.running && child.terminationStatus==0);
        if (i>=2) {
            assert(flow.phase==Awake && !flow.temporaryAwake);
            [self setPause:PauseSleep active:NO];
            assert(!flow.pauses && !cover && !authentication.context);
        }
    }
}
@end
int main(int argc,char **argv){@autoreleasepool{
    if(argc>1){
        if(guardBeforeRestore(guardCommand(0),unexpectedLock))watchCurtain(0,1,unexpectedLock);
        return 0;
    }
    [[GuardIntegration new] check];
    puts("Protected helper, prompt, success, nearby wake and sleep handoffs passed");
}}
