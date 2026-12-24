#import <Cocoa/Cocoa.h>
#import <IOKit/pwr_mgt/IOPMLib.h>

typedef NS_ENUM(unsigned, InputSource) { InputUnknown, InputScripted, InputDevice };

// WindowServer can keep assertions alive for minutes. Only consider updates
// within the sample window. A device report wins even during automation.
static InputSource inputSource(NSDictionary *all, NSDate *instant, double window) {
    InputSource result=InputUnknown;
    for (NSArray *entries in all.allValues) for (NSDictionary *entry in entries) {
        if (![entry[@"AssertType"] isEqual:@"UserIsActive"] ||
            ![entry[@"Process Name"] isEqual:@"WindowServer"]) continue;
        NSDate *updated=entry[@"AssertTimeoutUpdateTime"] ?: entry[@"AssertStartWhen"];
        if (![updated isKindOfClass:NSDate.class]) continue;
        double age=[instant timeIntervalSinceDate:updated];
        if (age<0 || age>window) continue;
        // These labels are observed WindowServer strings and may change
        // across macOS versions. Unknown labels alone must never suppress wake.
        NSString *name=entry[@"AssertName"];
        if ([name containsString:@"queue.tickle.nxevent"]) result=InputScripted;
        else if ([name containsString:@"queue.tickle serviceID:"]) return InputDevice;
    }
    return result;
}

static InputSource recentInputSource(double window) {
    CFDictionaryRef values=NULL;
    if (IOPMCopyAssertionsByProcess(&values)!=kIOReturnSuccess || !values) return InputUnknown;
    return inputSource(CFBridgingRelease(values),NSDate.date,window);
}

// One main-loop polling interval and its pending source check. A delayed
// reply can outlive the poller, even if the same helper is still running.
typedef struct {
    uint64_t baseline, generation;
    double sampledAt;
    CGEventFlags heldAtHide;
    BOOL checking;
} InputSample;

static void cancelInputCheck(InputSample *sample) {
    sample->generation++;
    sample->checking=NO;
}

// Computer Use can reset "any input" idle time without incrementing
// these HID counters. Keep only aggregate counts. Polling can detect a
// click or shortcut after delivery, but cannot stop it reaching another app.
static uint64_t inputCount(void) {
    static const CGEventType types[]={
        kCGEventKeyDown,kCGEventFlagsChanged,kCGEventMouseMoved,
        kCGEventLeftMouseDown,kCGEventRightMouseDown,kCGEventOtherMouseDown,
        kCGEventScrollWheel,kCGEventLeftMouseDragged,kCGEventRightMouseDragged,
        kCGEventOtherMouseDragged
    };
    uint64_t sum=0;
    for (size_t i=0;i<sizeof(types)/sizeof(*types);i++)
        sum+=CGEventSourceCounterForEventType(kCGEventSourceStateHIDSystemState,types[i]);
    return sum;
}

static CGEventFlags heldModifiers(void) {
    return CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState) &
        (kCGEventFlagMaskControl|kCGEventFlagMaskAlternate|kCGEventFlagMaskCommand|
         kCGEventFlagMaskShift|kCGEventFlagMaskSecondaryFn);
}

static BOOL activityChanged(uint64_t *previous,uint64_t current,double time,double armed) {
    BOOL changed=current!=*previous;
    // Consume changes even while settling. Otherwise releasing the hide
    // shortcut could wake the screen on the first poll after the grace period.
    *previous=current;
    return changed && time>=armed;
}

static void beginInputSample(InputSample *sample,double time,BOOL hidden) {
    sample->sampledAt=time;
    sample->baseline=inputCount();
    sample->heldAtHide=hidden?heldModifiers():0;
}

static BOOL sampleInput(InputSample *sample,double time,double armed) {
    double start=sample->sampledAt;
    sample->sampledAt=time;
    uint64_t count=inputCount();
    if (sample->heldAtHide && count!=sample->baseline) {
        // Assume one flags-changed event per released shortcut modifier.
        // Discount just those releases so a tap in the same poll still wakes.
        CGEventFlags remaining=sample->heldAtHide & heldModifiers();
        sample->baseline+=__builtin_popcountll(sample->heldAtHide ^ remaining);
        sample->heldAtHide=remaining;
    }
    // Counters lack timestamps. Consume the whole interval spanning the
    // settling deadline, even if some events arrived after it.
    return activityChanged(&sample->baseline,count,start,armed);
}
