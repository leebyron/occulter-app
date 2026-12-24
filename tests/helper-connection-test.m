// Exercise both launch modes with a real child that only speaks the protocol.
#import "Display/DisplayHelperConnection.h"
#import "Display/DisplayHelperProtocol.h"
#import "connection-fixture.h"
#include <assert.h>

static void waitFor(BOOL (^done)(void)) {
    for (int i=0;i<200 && !done();i++)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    assert(done());
}

@interface ConnectionTest : NSObject <DisplayHelperDelegate>
@end
@implementation ConnectionTest {
    DisplayHelperConnection *guard,*replacement;
    int ready,exits;
    BOOL guarding,failedToHide;
}
- (void)helperReady:(DisplayHelperConnection *)connection {
    assert(NSThread.isMainThread && connection.controlling && connection.watchdog.valid);
    [connection completeStartup];
    ready++;
}
- (void)helperWatchingCurtain:(DisplayHelperConnection *)connection {
    assert(connection==guard && !connection.controlling && !connection.watchdog);
    guarding=YES;
}
- (void)helperExited:(DisplayHelperConnection *)connection failed:(BOOL)failed {
    assert(NSThread.isMainThread && !connection.controlling && !connection.watchdog);
    assert(connection==(exits?replacement:guard) && failed==(connection==replacement));
    exits++;
}
- (void)helperFailedToHide:(DisplayHelperConnection *)connection {
    assert(connection==replacement);
    failedToHide=YES;
    [connection restoreWatchingCurtain:NO];
}
- (void)helperWillTerminateStalledTask:(DisplayHelperConnection *)connection { abort(); }
- (void)helperDetectedSecondReset:(DisplayHelperConnection *)connection {
    assert(connection==guard && [connection verifyBlack]);
}
- (void)helperConfirmedBlack:(DisplayHelperConnection *)connection {
    assert(connection==guard && [connection restoreWatchingCurtain:YES]);
}
- (void)check {
    DisplayHelperConnection *missing=[[DisplayHelperConnection alloc] initWithDelegate:self];
    NSTask *task=[NSTask new];
    task.executableURL=[NSURL fileURLWithPath:@"/nonexistent/Occulter"];
    assert(![missing launchTask:task] && !missing.controlling && !missing.watchdog);

    guard=[[DisplayHelperConnection alloc] initWithDelegate:self];
    assert([guard launchForSeconds:7 animate:YES protect:YES]);
    waitFor(^BOOL{ return ready==1; });
    assert([guard heartbeatAt:NSProcessInfo.processInfo.systemUptime+6]);
    assert([guard verifyAttachment]);
    waitFor(^BOOL{ return guarding; });
    assert(guard.curtainHeartbeat.valid && ![guard verifyBlack]);
    [guard.curtainHeartbeat fire];

    replacement=[[DisplayHelperConnection alloc] initWithDelegate:self];
    assert([replacement launchForSeconds:0 animate:NO protect:NO]);
    waitFor(^BOOL{ return ready==2; });
    [guard endProtection];
    assert(!guard.curtainHeartbeat);
    waitFor(^BOOL{ return exits==1; });
    assert(replacement.controlling && ![replacement heartbeatAt:NSProcessInfo.processInfo.systemUptime+21]);
    [replacement displayChanged];
    waitFor(^BOOL{ return exits==2; });
    assert(failedToHide);
}
@end

int main(int argc,char **argv) { @autoreleasepool {
    if (argc>1) {
        assert(sendGuardCommand(1,'1'));
        if (argc==4) {
            assert(!strcmp(argv[1],"--blackout-fade") && !strcmp(argv[2],"7") && !strcmp(argv[3],"--guard"));
            assert(guardCommand(0)==OwnerAlive && sendGuardCommand(1,HelperAlive));
            assert(guardCommand(0)==VerifyAttachment && sendGuardCommand(1,SecondReset));
            assert(guardCommand(0)==VerifyBlack && sendGuardCommand(1,BlackConfirmed));
            assert(guardCommand(0)==ShowCurtain && sendGuardCommand(1,WatchingCurtain));
            assert(guardCommand(0)==OwnerAlive && guardCommand(0)==EndProtection);
            return 0;
        }
        assert(argc==3 && !strcmp(argv[1],"--blackout") && !strcmp(argv[2],"0"));
        assert(guardCommand(0)==DisplayChanged && sendGuardCommand(1,'!'));
        assert(guardCommand(0)==-1);
        return 2;
    }
    [[ConnectionTest new] check];
    puts("Launch failure, heartbeat, overlapping guard, replacement and display error passed");
}}
