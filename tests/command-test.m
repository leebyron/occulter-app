#define main appmain
#import "Occulter.m"
#undef main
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
    helper=[NSTask new];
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
    assert(!awakeMinutes);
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

    [self applyAwake:-1 until:nil];
    [self setPause:PauseSleep active:YES];
    assert(!power.enabled);
    [self setPause:PauseSleep active:NO];
    assert(power.enabled && awakeMinutes==-1);
    [self applyAwake:0 until:nil];
}
- (void)testTemporaryAwake {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs setInteger:30 forKey:@"LastAwakeMinutes"];
    [prefs setInteger:5 forKey:@"IdleMinutes"];
    [self applyAwake:0 until:nil];
    assert(toggle.enabled && !power.enabled);
    NSDictionary *hidden=[self handleCommand:@[@"hide"]];
    assert([hidden[@"awake"] boolValue] && [hidden[@"temporaryAwake"] boolValue]);
    assert(power.enabled && !awakeMinutes && !awakeTimer && !awakeUntil && !minutes);
    assert(![prefs objectForKey:@"AwakeSession"] && [prefs integerForKey:@"LastAwakeMinutes"]==30);
    assert([self handleCommand:@[@"extend"]][@"error"]);
    assert([self handleCommand:@[@"hide"]][@"error"]);
    assert(![self handleCommand:@[@"show"]][@"error"]);
    helper=nil;
    assert([self advance:RestoreFinished] && power.enabled);
    assert([self advance:RequestBlack] && power.enabled);
    assert([self advance:PanelReady] && power.enabled);
    [self showAndAuthenticate];
    assert(!power.enabled && !flow.temporaryAwake && !awakeMinutes);

    [self toggle:toggle];
    assert(flow.temporaryAwake && power.enabled);
    [self handleCommand:@[@"toggle"]];
    assert(!power.enabled && !flow.temporaryAwake && flow.phase==ScreenHidden);
    [self handleCommand:@[@"toggle"]];
    assert(awakeMinutes==30 && minutes==5);
    NSDate *end=awakeUntil;
    [self showAndAuthenticate];
    assert(awakeUntil==end && power.enabled);
    [self handleCommand:@[@"hide"]];
    assert(!flow.temporaryAwake && awakeUntil==end);
    [self expireAwake:awakeTimer];
    assert(!power.enabled && flow.phase==ScreenHidden);
    [self showAndAuthenticate];
    assert(!power.enabled);

    [self handleCommand:@[@"hide"]];
    [self handleCommand:@[@"awake"]];
    [self showAndAuthenticate];
    assert(power.enabled && awakeMinutes==-1 && !flow.temporaryAwake);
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
    [self makeStatusMenu];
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
    assert(awakeMinutes==90 && awakeUntil.timeIntervalSinceNow>5399);
    [self handleCommand:@[@"extend",@"30m"]];
    assert(awakeMinutes==120 && awakeUntil.timeIntervalSinceNow>7199);
    [self handleCommand:@[@"toggle"]]; assert(!awakeMinutes);
    [self handleCommand:@[@"toggle"]]; assert(awakeMinutes==90);
    [self handleCommand:@[@"until",@"5pm"]]; assert(awakeMinutes==AwakeUntilTime);
    [self handleCommand:@[@"awake"]]; assert(awakeMinutes==-1);
    flow.requiresAuth=YES; flow.phase=ScreenHidden;
    assert([self handleCommand:@[@"hide"]][@"error"]);
    [self handleCommand:@[@"stop"]];
    assert(!awakeMinutes && flow.phase==ScreenHidden && flow.requiresAuth);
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
int main(void){@autoreleasepool{[NSApplication sharedApplication];[[CommandTest new] run];return 0;}}
