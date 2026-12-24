#import <Cocoa/Cocoa.h>
#include <assert.h>
static uint32_t counts[32];
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) counts[type]
#import "input-fixture.h"
@interface WakeTest:InputMonitor <InputMonitorDelegate>
@end
@implementation WakeTest {
    BOOL paused;
    InputSource source;
    int wakes,queries;
}
- (InputSource)sourceWithin:(double)window {
    assert(window>0 && window<=.65);
    queries++;
    return source;
}
- (void)idleExpired { assert(0); }
- (void)requestWake { wakes++; }
- (InputMode)inputMode { return paused?InputStopped:InputProtected; }
- (NSTimeInterval)idleDelay { return 60; }
- (NSTimeInterval)awakeRemaining { return INFINITY; }
- (BOOL)inputPollAt:(NSTimeInterval)time { return YES; }
- (void)idleProgress {}
- (instancetype)init { return [super initWithDelegate:self]; }
- (void)run {
    InputMonitor *input=self;
    [input setSampleTime:inputTime()];
    [input beginHide];
    source=InputDevice;
    counts[kCGEventKeyDown]++;
    counts[kCGEventLeftMouseDown]++;
    counts[kCGEventScrollWheel]++;
    counts[kCGEventFlagsChanged]++;
    counts[kCGEventMouseMoved]++;
    [input tick];
    assert(!wakes && !input.checking);
    [input setIgnoreUntil:inputTime()];
    [input setSampleTime:inputTime()-.05];
    counts[kCGEventKeyDown]++;
    [input tick]; // A sample spanning the deadline is consumed once.
    [input tick];
    assert(!wakes && !input.checking && !queries);
    for (NSNumber *type in @[@(kCGEventKeyDown),@(kCGEventLeftMouseDown),
                              @(kCGEventRightMouseDown),@(kCGEventOtherMouseDown),
                              @(kCGEventScrollWheel),@(kCGEventLeftMouseDragged)]) {
        int before=wakes;
        counts[type.intValue]++;
        [input tick];
        assert(wakes==before+1 && !input.checking);
    }
    [input setIgnoreUntil:0];
    [input tick];
    assert(wakes==6);
    source=InputScripted;
    queries=0;
    for (int i=0;i<5;i++) {
        counts[kCGEventKeyDown]++;
        [input tick];
        assert(input.checking && wakes==6);
    }
    assert(queries==5);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(!input.checking && wakes==6 && queries==6); // Only one delayed check.
    counts[kCGEventMouseMoved]++;
    [input tick];
    source=InputDevice;
    counts[kCGEventLeftMouseDown]++;
    [input tick];
    assert(wakes==7 && !input.checking);
    int afterWake=queries;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(wakes==7 && queries==afterWake); // Superseded reply is inert.
    source=InputScripted;
    counts[kCGEventMouseMoved]++;
    [input tick];
    source=InputDevice;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(!input.checking && wakes==8); // Device attribution arrived late.
    source=InputUnknown;
    counts[kCGEventKeyDown]++;
    [input tick];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(wakes==9);

    // Replacing the poller does not necessarily replace the display helper.
    // Only the new sample's delayed attribution should run.
    source=InputScripted;
    counts[kCGEventKeyDown]++;
    [input tick];
    assert(input.checking);
    [self schedule];
    assert(!input.checking && input.polling);
    counts[kCGEventKeyDown]++;
    [input tick];
    assert(input.checking);
    int beforeReply=queries;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.16]];
    [input disableTimer];
    assert(!input.checking && queries==beforeReply+1 && wakes==9);
}
@end

int main(){ @autoreleasepool {
    uint64_t baseline=50;
    assert(!activityChanged(&baseline,53,10.2,10.65));
    for(int i=1;i<10000;i++) assert(!activityChanged(&baseline,53,10+i,10.65));
    assert(activityChanged(&baseline,54,10011,10.65));
    assert(!activityChanged(&baseline,54,10012,10.65));
    assert(activityChanged(&baseline,0,10013,10.65));
    NSDate *t=NSDate.date;
    NSDictionary *script=@{@"AssertType":@"UserIsActive", @"Process Name":@"WindowServer",
        @"AssertName":@"com.apple.iohideventsystem.queue.tickle.nxevent service:IOHIDSystem",
        @"AssertStartWhen":t};
    NSDictionary *device=@{@"AssertType":@"UserIsActive", @"Process Name":@"WindowServer",
        @"AssertName":@"com.apple.iohideventsystem.queue.tickle serviceID:123 service:AppleHIDKeyboardEventDriver",
        @"AssertStartWhen":[t dateByAddingTimeInterval:-60], @"AssertTimeoutUpdateTime":t};
    assert(inputSource(@{@1:@[script]},t,.15)==InputScripted);
    assert(inputSource(@{@1:@[script]},[t dateByAddingTimeInterval:.3],.15)==InputUnknown);
    assert(inputSource(@{@1:@[script]},[t dateByAddingTimeInterval:.3],.65)==InputScripted);
    assert(inputSource(@{@1:@[device,script]},t,.15)==InputDevice);
    assert(inputSource(@{@1:@[script,device]},t,.15)==InputDevice);
    assert(inputSource(@{@1:@[device]},[t dateByAddingTimeInterval:1],.65)==InputUnknown);
    [[WakeTest new] run];
    puts("Protected wake, shortcut release, concurrent automation and delayed attribution passed");
} }
