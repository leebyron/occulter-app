#import <Cocoa/Cocoa.h>
#include <assert.h>
static uint32_t counts[32];
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) counts[type]
#define main appmain
#include "Occulter.m"
#undef main

@interface WakeTest:AppDelegate
@end
@implementation WakeTest {
    InputSource source;
    int wakes,queries;
}
- (InputSource)sourceWithin:(double)window {
    assert(window>0 && window<=.65);
    queries++;
    return source;
}
- (void)requestWake { wakes++; }
- (void)run {
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    sample.sampledAt=now();
    ignoreUntil=now()+.65;
    source=InputDevice;
    counts[kCGEventKeyDown]++;
    counts[kCGEventLeftMouseDown]++;
    counts[kCGEventScrollWheel]++;
    counts[kCGEventFlagsChanged]++;
    counts[kCGEventMouseMoved]++;
    [self tick];
    assert(!wakes && !sample.checking);
    ignoreUntil=now();
    sample.sampledAt=ignoreUntil-.05;
    counts[kCGEventKeyDown]++;
    [self tick]; // A sample spanning the deadline is consumed once.
    [self tick];
    assert(!wakes && !sample.checking && !queries);
    for (NSNumber *type in @[@(kCGEventKeyDown),@(kCGEventLeftMouseDown),
                              @(kCGEventRightMouseDown),@(kCGEventOtherMouseDown),
                              @(kCGEventScrollWheel),@(kCGEventLeftMouseDragged)]) {
        int before=wakes;
        counts[type.intValue]++;
        [self tick];
        assert(wakes==before+1 && !sample.checking);
    }
    ignoreUntil=0;
    [self tick];
    assert(wakes==6);
    source=InputScripted;
    queries=0;
    for (int i=0;i<5;i++) {
        counts[kCGEventKeyDown]++;
        [self tick];
        assert(sample.checking && wakes==6);
    }
    assert(queries==5);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(!sample.checking && wakes==6 && queries==6); // Only one delayed check.
    counts[kCGEventMouseMoved]++;
    [self tick];
    source=InputDevice;
    counts[kCGEventLeftMouseDown]++;
    [self tick];
    assert(wakes==7 && !sample.checking);
    int afterWake=queries;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(wakes==7 && queries==afterWake); // Superseded reply is inert.
    source=InputScripted;
    counts[kCGEventMouseMoved]++;
    [self tick];
    source=InputDevice;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(!sample.checking && wakes==8); // Device attribution arrived late.
    source=InputUnknown;
    counts[kCGEventKeyDown]++;
    [self tick];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(wakes==9);

    // Replacing the poller does not necessarily replace the display helper.
    // Only the new sample's delayed attribution should run.
    source=InputScripted;
    counts[kCGEventKeyDown]++;
    [self tick];
    assert(sample.checking);
    [self schedule];
    assert(!sample.checking && poller.valid);
    counts[kCGEventKeyDown]++;
    [self tick];
    assert(sample.checking);
    int beforeReply=queries;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.16]];
    [poller invalidate];
    assert(!sample.checking && queries==beforeReply+1 && wakes==9);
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
