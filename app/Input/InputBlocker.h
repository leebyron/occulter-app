#pragma once
#import "PreferenceKeys.h"
#import "Input/AccessibilityPermission.h"

static const NSTimeInterval inputSettleTime=.65;

// Event provenance is a compatibility heuristic, not a trust boundary.
// Don't inspect key codes, characters, coordinates or event payloads.
static BOOL deviceEvent(int64_t pid,int64_t state) {
    return pid<=0 || state==kCGEventSourceStateHIDSystemState;
}
// The user may hold the shortcut modifiers for several seconds. Only
// newly pressed modifiers should wake, regardless of release timing.
static BOOL pressedModifier(CGEventFlags *previous,CGEventFlags flags) {
    const CGEventFlags mask=kCGEventFlagMaskControl|kCGEventFlagMaskAlternate|
        kCGEventFlagMaskCommand|kCGEventFlagMaskShift|kCGEventFlagMaskSecondaryFn|kCGEventFlagMaskAlphaShift;
    BOOL pressed=(flags & mask & ~*previous)!=0;
    *previous=flags & mask;
    return pressed;
}
static BOOL shouldWakeForEvent(CGEventType type,BOOL settling,CGEventFlags *previous,CGEventFlags flags) {
    // Track releases even while settling, so the next modifier tap wakes.
    if (type==kCGEventFlagsChanged) return pressedModifier(previous,flags) && !settling;
    switch (type) {
        case kCGEventKeyUp: case kCGEventLeftMouseUp:
        case kCGEventRightMouseUp: case kCGEventOtherMouseUp: return NO;
        default: return !settling;
    }
}

@interface InputBlocker : NSObject
@property(class) BOOL requested;
@property(class,readonly) BOOL enabled;
+ (void)reset;
- (instancetype)initWithWake:(void (^)(InputBlocker *))wake;
- (BOOL)active;
- (void)stop;
@end

@implementation InputBlocker {
    CFMachPortRef tap;
    void (^request)(InputBlocker *);
    double settleUntil;
    BOOL queued;
    CGEventFlags modifiers;
}
// Keep the user's choice across revocation. Hide can run with Settings closed,
// so check trust at the point of use and skip the check entirely when off.
+ (BOOL)requested { return [NSUserDefaults.standardUserDefaults boolForKey:blockInputWhileHiddenKey]; }
+ (void)setRequested:(BOOL)requested {
    [NSUserDefaults.standardUserDefaults setBool:requested forKey:blockInputWhileHiddenKey];
}
+ (BOOL)enabled { return self.requested && AccessibilityPermission.granted; }
+ (void)reset { [NSUserDefaults.standardUserDefaults removeObjectForKey:blockInputWhileHiddenKey]; }

- (void)queueWake {
    if (queued) return;
    queued=YES;
    // Finish filtering this event before AppKit can present the auth UI.
    dispatch_async(dispatch_get_main_queue(),^{
        self->queued=NO;
        if (self->tap) self->request(self);
    });
}
static CGEventRef filterInput(CGEventTapProxy proxy,CGEventType type,CGEventRef event,void *context) {
    InputBlocker *blocker=(__bridge InputBlocker *)context;
    if (type==kCGEventTapDisabledByTimeout || type==kCGEventTapDisabledByUserInput) {
        [blocker queueWake];
        return event;
    }
    if (!deviceEvent(CGEventGetIntegerValueField(event,kCGEventSourceUnixProcessID),
                     CGEventGetIntegerValueField(event,kCGEventSourceStateID))) return event;
    if (shouldWakeForEvent(type,NSProcessInfo.processInfo.systemUptime<blocker->settleUntil,
                           &blocker->modifiers,CGEventGetFlags(event)))
        [blocker queueWake];
    return NULL;
}
- (instancetype)initWithWake:(void (^)(InputBlocker *))wake {
    if (!(self=[super init])) return nil;
    request=[wake copy];
    CGEventMask mask=0;
    CGEventType types[]={kCGEventKeyDown,kCGEventKeyUp,kCGEventFlagsChanged,
        kCGEventLeftMouseDown,kCGEventLeftMouseUp,kCGEventLeftMouseDragged,
        kCGEventRightMouseDown,kCGEventRightMouseUp,kCGEventRightMouseDragged,
        kCGEventOtherMouseDown,kCGEventOtherMouseUp,kCGEventOtherMouseDragged,
        kCGEventMouseMoved,kCGEventScrollWheel};
    for (unsigned i=0;i<sizeof(types)/sizeof(*types);i++) mask|=CGEventMaskBit(types[i]);
    tap=CGEventTapCreate(kCGSessionEventTap,kCGHeadInsertEventTap,kCGEventTapOptionDefault,
                         mask,filterInput,(__bridge void *)self);
    if (!tap) return nil;
    CFRunLoopSourceRef source=CFMachPortCreateRunLoopSource(NULL,tap,0);
    if (!source) return nil;
    // Serialize callbacks and teardown on the same run loop. Invalidating
    // the port also removes its source, including during helper failures.
    CFRunLoopAddSource(CFRunLoopGetMain(),source,kCFRunLoopCommonModes);
    CFRelease(source);
    modifiers=CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState);
    settleUntil=NSProcessInfo.processInfo.systemUptime+inputSettleTime;
    return [self active]?self:nil;
}
- (BOOL)active { return tap && CFMachPortIsValid(tap) && CGEventTapIsEnabled(tap); }
- (void)stop {
    if (!tap) return;
    CFMachPortInvalidate(tap);
    CFRelease(tap);
    tap=NULL;
}
- (void)dealloc { [self stop]; }
@end
