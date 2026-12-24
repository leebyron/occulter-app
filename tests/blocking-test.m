#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#include <assert.h>
static int checks,prompts;
static BOOL trusted;
#define AXIsProcessTrusted() (checks++,trusted)
#define AXIsProcessTrustedWithOptions(options) (prompts++,false)
#define CGEventTapCreate(...) NULL
static int counterReads;
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) (++counterReads)
#import "Input/AccessibilityPermission.m"
#import "Input/InputBlocker.m"
#import "input-fixture.h"
#define main appmain
#import "Occulter.m"
#undef main

@interface FakeBlocker:InputBlocker
@property BOOL stopped, enabled;
@end
@implementation FakeBlocker
- (BOOL)active { return self.enabled; }
- (void)stop { self.stopped=YES; }
@end

@interface PendingSettings:OcculterSettings
@end
@implementation PendingSettings
- (BOOL)awaitingAccess { return YES; }
@end

@interface BlockingTest:AppDelegate
@end
@implementation BlockingTest {
    int wakes, starts;
}
- (BOOL)advance:(SessionEvent)event {
    if (event==StartHide || event==StartProtectedHide) {
        starts++;
        return NO; // Stop before the display helper launches.
    }
    return [super advance:event];
}
- (void)requestWake { wakes++; }
- (void)showSettings:(id)sender { assert(0 && "Setup is already open"); }
- (void)refresh {}
- (void)run {
    assert(!InputBlocker.requested && !InputBlocker.enabled);
    settings=[PendingSettings new];
    [self toggle:nil];
    NSString *error=[self handleCommand:@[@"hide"]][@"error"];
    assert([error containsString:@"Accessibility setup"] && !helper && !blockingWarning && !starts);
    settings=nil;
    assert(!checks && !prompts);
    InputBlocker.requested=YES;
    [self toggle:nil];
    assert(starts==1 && checks==1 && !prompts && !blockingWarning && !blocker);
    assert(InputBlocker.requested);
    trusted=YES; // Access restored, but the mocked tap still fails to start.
    error=[self handleCommand:@[@"hide"]][@"error"];
    assert([error containsString:@"Could not block input"]);
    assert(starts==1 && checks==2 && !prompts && blockingWarning && !helper && flow.phase==Awake);
    assert(InputBlocker.enabled);
    trusted=NO;
    assert(!InputBlocker.enabled && InputBlocker.requested);
    trusted=YES;
    assert(InputBlocker.enabled && !prompts);
    [InputBlocker reset];
    assert(![NSUserDefaults.standardUserDefaults objectForKey:@"BlockInputWhileHidden"]);

    FakeBlocker *fake=[FakeBlocker new];
    blocker=fake;
    fake.enabled=YES;
    flow=(SessionState){.phase=Reblanking,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self finishBlackoutHandoff];
    assert(flow.phase==ScreenHidden && input.polling);
    [input tick];
    assert(!counterReads && !wakes && !input.checking);
    fake.enabled=NO;
    blockingWarning=NO;
    [input tick];
    assert(wakes==1 && blockingWarning);
    [input disableTimer];
    helper=nil;
    [self restore];
    assert(!blocker && fake.stopped);
}
@end

int main(void) { @autoreleasepool {
    CGEventFlags held=kCGEventFlagMaskCommand|kCGEventFlagMaskAlternate|kCGEventFlagMaskControl;
    assert(!shouldWakeForEvent(kCGEventFlagsChanged,NO,&held,kCGEventFlagMaskControl|kCGEventFlagMaskAlternate));
    assert(!shouldWakeForEvent(kCGEventFlagsChanged,NO,&held,kCGEventFlagMaskControl));
    assert(!shouldWakeForEvent(kCGEventFlagsChanged,NO,&held,0));
    assert(shouldWakeForEvent(kCGEventFlagsChanged,NO,&held,kCGEventFlagMaskCommand));
    assert(deviceEvent(0,0) && deviceEvent(42,kCGEventSourceStateHIDSystemState));
    assert(!deviceEvent(42,kCGEventSourceStateCombinedSessionState));
    assert(!deviceEvent(42,kCGEventSourceStatePrivate));
    assert(!shouldWakeForEvent(kCGEventKeyUp,NO,&held,0));
    assert(!shouldWakeForEvent(kCGEventFlagsChanged,YES,&held,0));
    assert(!shouldWakeForEvent(kCGEventFlagsChanged,YES,&held,kCGEventFlagMaskShift));
    assert(!shouldWakeForEvent(kCGEventFlagsChanged,NO,&held,0));
    assert(shouldWakeForEvent(kCGEventFlagsChanged,NO,&held,kCGEventFlagMaskShift));
    for (NSNumber *type in @[@(kCGEventMouseMoved),@(kCGEventKeyDown),@(kCGEventLeftMouseDown),
                              @(kCGEventLeftMouseDragged),@(kCGEventScrollWheel)]) {
        assert(!shouldWakeForEvent(type.intValue,YES,&held,0));
        assert(shouldWakeForEvent(type.intValue,NO,&held,0));
    }
    [[BlockingTest new] run];
    puts("input blocking policy, missing access, teardown and tap-only wake passed");
}}
