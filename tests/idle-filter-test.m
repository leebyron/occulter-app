#import <Cocoa/Cocoa.h>
#include <assert.h>
static uint32_t events;
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) events
#import "input-fixture.h"
@interface FilterTest:InputMonitor <InputMonitorDelegate>
@end
@implementation FilterTest {
    BOOL paused,scripted;
    int darkens,checks;
}
- (InputSource)sourceWithin:(double)window { checks++; return scripted?InputScripted:InputUnknown; }
- (void)idleExpired { darkens++; }
- (void)requestWake { assert(0); }
- (void)sample {
    InputMonitor *input=self;
    events++;
    [input tick];
    [input tick];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
}
- (InputMode)inputMode { return paused?InputStopped:InputIdle; }
- (NSTimeInterval)idleDelay { return 60; }
- (NSTimeInterval)awakeRemaining { return INFINITY; }
- (BOOL)inputPollAt:(NSTimeInterval)time { return YES; }
- (void)idleProgress {}
- (instancetype)init { return [super initWithDelegate:self]; }
- (void)run {
    InputMonitor *input=self;

    double old=input.activity=inputTime()-58;
    scripted=YES;
    [self sample];
    assert(input.activity==old && !darkens && checks==1);
    input.activity=inputTime()-61;
    [self sample];
    assert(darkens==1 && checks==2);
    scripted=NO;
    [self sample];
    assert(darkens==1 && inputTime()-input.activity<.3 && checks==3);
    old=input.activity;
    events++;
    [input tick];
    paused=YES;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(input.activity==old && checks==3);
}
@end
int main(){ @autoreleasepool { [[FilterTest new] run]; puts("Idle attribution, deadline and pause passed"); } }
