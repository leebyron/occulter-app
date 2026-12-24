#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include <assert.h>
static uint32_t counts[32];
static int registrations;
static CGEventFlags flags;
#define CGEventSourceFlagsState(source) flags
static OSStatus reg(UInt32 code,UInt32 mods,EventHotKeyID ident,EventTargetRef target,UInt32 flags,EventHotKeyRef *ref){
    assert(code==kVK_ANSI_S && mods==(controlKey|optionKey|cmdKey));
    assert(ident.id==1 && flags==kEventHotKeyExclusive && !registrations);
    registrations++;
    *ref=(EventHotKeyRef)&registrations;
    return noErr;
}
static OSStatus unreg(EventHotKeyRef ref){
    assert(ref==(EventHotKeyRef)&registrations && registrations==1);
    registrations--;
    return noErr;
}
#define RegisterEventHotKey reg
#define UnregisterEventHotKey unreg
#define GetApplicationEventTarget() NULL
#define CGEventSourceCounterForEventType(source,type) counts[type]
#define main occulterMain
#include "Occulter.m"
#undef main

@interface TestAppDelegate:AppDelegate
@end
@implementation TestAppDelegate {
    int wakes;
}
- (InputSource)sourceWithin:(double)window { return InputDevice; }
- (void)requestWake { wakes++; }
- (HideResult)dark:(int)duration {
    flow=(SessionState){.phase=HidingScreen,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self schedule];
    [poller invalidate];
    ignoreUntil=now()+inputSettleTime;
    return HideStarted;
}
- (void)run {
    assert([self installShortcut:defaultShortcut()] && registrations==1);
    assert([self installShortcut:defaultShortcut()] && registrations==1);
    assert((![self installShortcut:@{@"key":@(kVK_ANSI_X),@"mods":@0}]));
    assert([self installShortcut:@{}] && !registrations);
    [self toggle:nil];
    assert(!helper);
    assert([self installShortcut:defaultShortcut()]);
    [self toggle:nil];
    counts[kCGEventFlagsChanged]++;
    counts[kCGEventKeyDown]++;
    [self tick];
    [self toggle:nil];
    assert(!wakes && !sample.checking);
    ignoreUntil=0;
    counts[kCGEventKeyDown]++;
    [self tick];
    assert(wakes==1 && registrations==1);
    [self toggle:nil];
    assert(wakes==2);
    helper=nil;
    assert([self installShortcut:@{}] && !registrations);
}
- (void)checkHeldRelease:(CGEventType)extra {
    flags=kCGEventFlagMaskControl|kCGEventFlagMaskAlternate|kCGEventFlagMaskCommand;
    [self toggle:nil];
    ignoreUntil=0;
    flags=kCGEventFlagMaskControl;
    counts[kCGEventFlagsChanged]+=2;
    [self tick];
    assert(!wakes);
    flags=0;
    counts[kCGEventFlagsChanged]++;
    if (extra) counts[extra]+=extra==kCGEventFlagsChanged?2:1;
    [self tick];
    assert(wakes==(extra?1:0));
    if (!extra) {
        counts[kCGEventFlagsChanged]+=2; // Shift pressed and released between polls.
        [self tick];
        assert(wakes==1);
    }
}
- (void)checkSettlingInput:(CGEventType)type fromMenu:(BOOL)menu {
    [self toggle:menu?self:nil];
    counts[kCGEventFlagsChanged]++;
    counts[kCGEventKeyDown]++;
    if (type) counts[type]++;
    [self tick];
    assert(!wakes && !sample.checking);
    ignoreUntil=0;
    [self tick];
    assert(!wakes);
    counts[kCGEventFlagsChanged]++;
    [self tick];
    assert(wakes==1);
}
@end
int main(){@autoreleasepool{
    [[TestAppDelegate new] run];
    [[TestAppDelegate new] checkHeldRelease:0];
    [[TestAppDelegate new] checkHeldRelease:kCGEventLeftMouseDown];
    [[TestAppDelegate new] checkHeldRelease:kCGEventFlagsChanged];
    [[TestAppDelegate new] checkSettlingInput:0 fromMenu:YES];
    [[TestAppDelegate new] checkSettlingInput:kCGEventLeftMouseDown fromMenu:NO];
    [[TestAppDelegate new] checkSettlingInput:kCGEventScrollWheel fromMenu:NO];
    [[TestAppDelegate new] checkSettlingInput:kCGEventKeyDown fromMenu:NO];
    puts("Hide shortcut registration, release and settling input passed");
}}
