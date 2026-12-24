#import <Cocoa/Cocoa.h>
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) ((uint32_t)(type)+1)
#import "input-fixture.h"
#import "Authentication/PrivacyCover.m"
#define main appmain
#import "Occulter.m"
#undef main
#include <assert.h>

@interface TimerSample:AppDelegate
@end
@implementation TimerSample {
    unsigned ticks;
}
- (BOOL)inputPollAt:(NSTimeInterval)time {
    ticks++;
    return [super inputPollAt:time];
}
- (void)sample:(const char *)label seconds:(double)seconds low:(unsigned)low high:(unsigned)high {
    ticks=0;
    [self schedule];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
    printf("%s: %u input timer callbacks in %.1f seconds\n",label,ticks,seconds);
    assert(ticks>=low && ticks<=high);
}
- (void)run {
    [self sample:"Awake (no idle timer)" seconds:1 low:0 high:0];
    [awakeSession select:-1];
    assert([awakeSession selectDelay:5]);
    input.activity=now();
    [self sample:"Awake (idle timer enabled)" seconds:2 low:3 high:5];
    // Match dark: when switching from visible idle polling to a live connection.
    [input disableTimer];
    flow.phase=ScreenHidden;
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self sample:"Hidden" seconds:2 low:14 high:18];
    flow.requiresAuth=YES;
    [self sample:"Hidden with authentication" seconds:2 low:14 high:18];
    helper=nil;
    flow.phase=Authenticating;
    cover=[PrivacyCover new];
    [self sample:"Authentication cover" seconds:1 low:0 high:0];
    flow.pauses=PauseLock;
    [self sample:"OS lock" seconds:1 low:0 high:0];
    cover.clock=[[MenuClock alloc] initWithPreferences:@{} locale:NSLocale.currentLocale useSystem:NO];
    [cover scheduleClock];
    assert(cover.clockTimer.timeInterval==60);
    cover.clock=[[MenuClock alloc] initWithPreferences:@{@"ShowSeconds":@YES} locale:NSLocale.currentLocale useSystem:NO];
    [cover scheduleClock];
    assert(cover.clockTimer.timeInterval==1);
    [cover.clockTimer invalidate];
    puts("Minute and second clock cadences passed");
}
@end

int main(void) {@autoreleasepool { [[TimerSample new] run]; return 0; }}
