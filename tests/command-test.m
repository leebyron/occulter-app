#define main appmain
#import "Occulter.m"
#undef main
#import "Automation/Commands.h"
#import "Settings/CLIInstall.h"
#import "awake-fixture.h"
#include <assert.h>
@interface FakePower:NSObject
@property BOOL enabled;
@end
@implementation FakePower
@end
@interface CommandTest:AppDelegate
@end
@implementation CommandTest
- (void)schedule {}
// Exercise the production transitions without launching a display helper.
- (HideResult)dark:(int)duration {
    assert([self advance:StartProtectedHide]);
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    assert([self advance:PanelReady]);
    return HideStarted;
}
- (void)requestWake { assert([self advance:WakeInput]); }
- (void)showAndAuthenticate {
    assert(![self handleCommand:@[@"show"]][@"error"]);
    helper=nil;
    assert([self advance:RestoreFinished] && flow.phase==Authenticating);
    assert([self advance:AuthAccepted]);
    assert([self advance:RevealFinished]);
}
- (void)testSleepDuringHide {
    assert(!awakeSession.choice);
    [self dark:0];
    [self requestWake];
    helper=nil;
    assert([self advance:RestoreFinished] && power.enabled && flow.temporaryAwake);
    [self setPause:PauseDisplays active:YES];
    assert(flow.temporaryAwake && !power.enabled);
    [self setPause:PauseSleep active:YES];
    [self setPause:PauseSleep active:NO];
    [self setPause:PauseDisplays active:NO];
    assert(flow.phase==Awake && !flow.requiresAuth && !flow.temporaryAwake && !power.enabled);

    [awakeSession select:-1];
    [self setPause:PauseSleep active:YES];
    assert(!power.enabled);
    [self setPause:PauseSleep active:NO];
    assert(power.enabled && awakeSession.choice==-1);
    [awakeSession stop];
}
- (void)testTemporaryAwake {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs setInteger:30 forKey:@"LastAwakeMinutes"];
    [prefs setInteger:5 forKey:@"IdleMinutes"];
    [awakeSession stop];
    assert(!power.enabled);
    NSDictionary *hidden=[self handleCommand:@[@"hide"]];
    assert([hidden[@"awake"] boolValue] && [hidden[@"temporaryAwake"] boolValue]);
    assert(power.enabled && !awakeSession.choice && !awakeSession.timer && !awakeSession.deadline && !awakeSession.idleMinutes);
    assert(![prefs objectForKey:@"AwakeSession"] && [prefs integerForKey:@"LastAwakeMinutes"]==30);
    assert([self handleCommand:@[@"extend"]][@"error"]);
    assert([self handleCommand:@[@"hide"]][@"error"]);
    assert(![self handleCommand:@[@"show"]][@"error"]);
    helper=nil;
    assert([self advance:RestoreFinished] && power.enabled);
    assert([self advance:RequestBlack] && power.enabled);
    assert([self advance:PanelReady] && power.enabled);
    [self showAndAuthenticate];
    assert(!power.enabled && !flow.temporaryAwake && !awakeSession.choice);

    [self handleCommand:@[@"hide"]];
    assert(flow.temporaryAwake && power.enabled);
    [self handleCommand:@[@"toggle"]];
    assert(!power.enabled && !flow.temporaryAwake && flow.phase==ScreenHidden);
    [self handleCommand:@[@"toggle"]];
    assert(awakeSession.choice==30 && awakeSession.idleMinutes==5);
    NSDate *end=awakeSession.deadline;
    [self showAndAuthenticate];
    assert(awakeSession.deadline==end && power.enabled);
    [self handleCommand:@[@"hide"]];
    assert(!flow.temporaryAwake && awakeSession.deadline==end);
    [awakeSession expire:awakeSession.timer];
    assert(!power.enabled && flow.phase==ScreenHidden);
    [self showAndAuthenticate];
    assert(!power.enabled);

    [self handleCommand:@[@"hide"]];
    [self handleCommand:@[@"awake"]];
    [self showAndAuthenticate];
    assert(power.enabled && awakeSession.choice==-1 && !flow.temporaryAwake);
    [self handleCommand:@[@"stop"]];
    [self handleCommand:@[@"hide"]];
    [self handleCommand:@[@"stop"]];
    assert(!power.enabled && flow.phase==ScreenHidden && flow.requiresAuth);
    [self showAndAuthenticate];
    assert(!power.enabled);

    assert([self advance:StartHide] && power.enabled);
    assert([self advance:RestoreFinished] && !power.enabled);
    assert([self advance:StartProtectedHide] && power.enabled);
    assert([self advance:SystemHandoff] && !power.enabled);
}
- (void)run {
    power=(id)[FakePower new];
    assert(!statusMenu); // Automation must work before menu construction.
    assert(commandMinutes(@"1h30m")==90 && commandMinutes(@"24h")==1440);
    assert(!commandMinutes(@"1h88m") && !commandMinutes(@"0m") && !commandMinutes(@"25h"));
    assert(commandTime(@"12am")==0 && commandTime(@"12pm")==720 && commandTime(@"17:30")==1050);
    assert(commandTime(@"24:00")==-1 && commandTime(@"14pm")==-1);
    [self testTemporaryAwake];
    [self testSleepDuringHide];
    assert(![self handleCommand:@[@"show"]][@"error"] && flow.phase==Awake);
    assert(([self handleCommand:@[@"show",@"force"]][@"error"]));
    assert([self handleCommand:@[@"extend"]][@"error"]);
    assert(([self handleCommand:@[@"stop",@"1"]][@"error"]));
    [self handleCommand:@[@"awake",@"1h30m"]];
    assert(awakeSession.choice==90 && awakeSession.deadline.timeIntervalSinceNow>5399);
    [self setPause:PauseDisplays active:YES];
    NSDictionary *paused=[self handleCommand:@[@"status"]];
    assert([paused[@"paused"] boolValue] && [paused[@"secondsRemaining"] integerValue]==5400);
    assert([self handleCommand:@[@"toggle"]][@"error"]);
    [self setPause:PauseDisplays active:NO];
    assert(([self handleCommand:@[@"extend",@"24h"]][@"error"]));
    assert(awakeSession.choice==90);
    [self handleCommand:@[@"extend",@"30m"]];
    assert(awakeSession.choice==120 && awakeSession.deadline.timeIntervalSinceNow>7199);
    [self handleCommand:@[@"toggle"]]; assert(!awakeSession.choice);
    [self handleCommand:@[@"toggle"]]; assert(awakeSession.choice==90);
    [self handleCommand:@[@"until",@"5pm"]]; assert(awakeSession.choice==AwakeUntilTime);
    NSDate *until=awakeSession.deadline;
    [self handleCommand:@[@"stop"]];
    [self handleCommand:@[@"toggle"]];
    assert(awakeSession.choice==AwakeUntilTime && [awakeSession.deadline isEqual:until]);
    [self handleCommand:@[@"awake"]]; assert(awakeSession.choice==-1);
    assert(!statusMenu);
    flow.requiresAuth=YES; flow.phase=ScreenHidden;
    assert([self handleCommand:@[@"hide"]][@"error"]);
    [self handleCommand:@[@"stop"]];
    assert(!awakeSession.choice && flow.phase==ScreenHidden && flow.requiresAuth);
    flow.pauses=PauseLock;
    assert([self handleCommand:@[@"show"]][@"error"] && flow.phase==ScreenHidden);
    flow.pauses=0;
    assert(![self handleCommand:@[@"show"]][@"error"] && flow.phase==Waking && flow.requiresAuth);
    assert([self advance:RestoreFinished] && flow.phase==Authenticating);
    assert(![self handleCommand:@[@"show"]][@"error"] && flow.phase==Authenticating);
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *link=[dir stringByAppendingPathComponent:@"occulter"];
    assert(setCLILink(link,@"/bin/echo",YES,NULL));
    assert(cliLinked(link,@"/bin/echo"));
    assert(!setCLILink(link,@"/bin/ls",YES,NULL));
    assert(!setCLILink(link,@"/bin/ls",NO,NULL));
    assert(setCLILink(link,@"/bin/echo",NO,NULL));
    assert(!cliLinked(link,@"/bin/echo"));
    rmdir(dir.fileSystemRepresentation);
    puts("Command parsing, timers, protected screen and opt-in link checks passed");
}
@end
int main(void){@autoreleasepool{[[CommandTest new] run];return 0;}}
