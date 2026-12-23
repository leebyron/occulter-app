// Real child task and both pipes, with a simulated display and lock target.
#define main appmain
#include "Shade.m"
#undef main
#include <assert.h>
#import "guard-fixture.h"
static void unexpectedLock(void){_exit(45);}
@interface GuardIntegration : Shade
@end
@implementation GuardIntegration
- (void)prompt {}
- (void)retryRestore {}
- (void)refresh {}
- (void)showCover { cover=[PrivacyCover new]; }
- (void)check {
    for(int i=0;i<3;i++){
        flow=(ShadeState){.phase=Shaded,.requiresAuth=YES};
        helper=[NSTask new];
        helper.launchPath=NSBundle.mainBundle.executablePath;
        helper.arguments=@[@"guard"];
        pipe=[NSPipe pipe];helper.standardInput=pipe;
        NSPipe *output=[NSPipe pipe];helper.standardOutput=output;
        NSTask *child=helper;
        [child launch];
        [self waitForBlackout:helper output:output];
        [self requestWake];
        if (i==0) [self handoffToSystem];
        for(int j=0;j<50 && i!=0 && helper;j++)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
        if (i==1) {
            assert(!helper && curtainGuard.running && curtainPipe && cover);
            auth=[LAContext new];
            [self completeAuth:auth success:YES];
        }
        if (i==2) {
            assert(!helper && curtainGuard.running && curtainPipe && cover);
            [self setPause:PauseSleep active:YES];
            [self setPause:PauseSleep active:NO];
        }
        assert(!curtainPipe && !flow.requiresAuth && !cover && !pipe);
        for(int j=0;j<100 && child.running;j++) usleep(10000);
        assert(!child.running && child.terminationStatus==0);
        helper=nil;
    }
}
@end
int main(int argc,char **argv){@autoreleasepool{
    if(argc>1){
        if(guardBeforeRestore(guardCommand(0),unexpectedLock))watchCurtain(0,1,unexpectedLock);
        return 0;
    }
    [[GuardIntegration new] check];
    puts("Protected helper, prompt, success and sleep handoffs passed");
}}
