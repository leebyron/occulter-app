#define main appmain
#import "Shade.m"
#undef main
#include <assert.h>
@interface CommandTest:Shade
@end
@implementation CommandTest
- (void)schedule {}
- (void)requestWake { assert(advanceState(&flow,WakeInput)); }
- (void)run {
    [self makeStatusMenu];
    assert(commandMinutes(@"1h30m")==90 && commandMinutes(@"24h")==1440);
    assert(!commandMinutes(@"1h88m") && !commandMinutes(@"0m") && !commandMinutes(@"25h"));
    assert(commandTime(@"12am")==0 && commandTime(@"12pm")==720 && commandTime(@"17:30")==1050);
    assert(commandTime(@"24:00")==-1 && commandTime(@"14pm")==-1);
    assert([self handleCommand:@[@"hide"]][@"error"]);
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
    flow.requiresAuth=YES; flow.phase=Shaded;
    assert([self handleCommand:@[@"hide"]][@"error"]);
    [self handleCommand:@[@"stop"]];
    assert(!awakeMinutes && flow.phase==Shaded && flow.requiresAuth);
    flow.pauses=PauseLock;
    assert([self handleCommand:@[@"show"]][@"error"] && flow.phase==Shaded);
    flow.pauses=0;
    assert(![self handleCommand:@[@"show"]][@"error"] && flow.phase==Waking && flow.requiresAuth);
    assert(advanceState(&flow,RestoreFinished) && flow.phase==Authenticating);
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
