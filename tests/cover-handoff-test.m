#import <Cocoa/Cocoa.h>
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) ((uint32_t)(type)+1)
#import "input-fixture.h"
#import "Authentication/PrivacyCover.m"
#define main appmain
#import "Occulter.m"
#undef main
#import "connection-fixture.h"
#include <assert.h>
@interface TestCurtain:PrivacyCover
@end
@implementation TestCurtain
static int phase;
- (void)restoreMenu { assert(self.blanking && phase==0); phase++; }
- (void)reactivatePrevious { assert(self.blanking && phase==1); phase++; }
- (void)prepareForBlackout { self.blanking=YES; }
- (void)hide { assert(self.blanking && phase==2); self.blanking=NO; phase++; }
@end
@interface HandoffTest:AppDelegate
@end
@implementation HandoffTest { BOOL sentVerification; }
- (void)verifyBlack { [super verifyBlack]; sentVerification=YES; }
- (void)schedule { assert(phase==3 && !cover); [super schedule]; }
- (void)check {
    flow=(SessionState){.phase=Reblanking,.requiresAuth=YES};
    cover=[TestCurtain new];
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    NSTask *child=[NSTask new];
    child.executableURL=NSBundle.mainBundle.executableURL;
    child.arguments=@[@"test"];
    assert([helper launchTask:child]);
    for(int i=0;i<100 && !sentVerification;i++)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    assert(!cover.blanking && (flow.phase==Reblanking) && helper.watchdog.valid);
    assert(sentVerification);
    [self displayConfigurationChanged];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.08]];
    assert(!cover.blanking && (flow.phase==Reblanking) && helper.watchdog.valid);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.8]];
    assert(!cover && flow.phase==ScreenHidden && !helper.watchdog && input.hasBaseline && input.polling);
    [input disableTimer];
    [self handoffToSystem];
    [child waitUntilExit];assert(child.terminationStatus==0);
}
@end
int main(int argc,char **argv){@autoreleasepool{
    if(argc>1){
        assert(sendGuardCommand(1,'1'));
        assert(guardCommand(0)==VerifyBlack);
        assert(guardCommand(0)==DisplayChanged);
        assert(sendGuardCommand(1,BlackConfirmed));
        assert(guardCommand(0)==VerifyBlack);
        usleep(140000);
        assert(sendGuardCommand(1,BlackConfirmed));
        for (int i=0;i<3;i++) {
            assert(guardCommand(0)==VerifyBlack);
            usleep(140000);
            assert(sendGuardCommand(1,BlackConfirmed));
        }
        assert(guardCommand(0)==EndProtection);
        return 0;
    }
    [[HandoffTest new] check];
    puts("Held cover through stale confirmation and released on fresh confirmation");
}}
