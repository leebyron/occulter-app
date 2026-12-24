#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include <assert.h>
static uint32_t counts[32];
static int registrations;
static CGEventFlags flags;
#define CGEventSourceFlagsState(source) flags
static int attempts;
static BOOL active[128],busy,failRemoval;
static OSStatus reg(UInt32 code,UInt32 mods,EventHotKeyID ident,EventTargetRef target,UInt32 flags,EventHotKeyRef *ref){
    assert((code==kVK_ANSI_S && mods==(controlKey|optionKey|cmdKey)) ||
           (code==kVK_Space && mods==optionKey));
    assert(ident.signature=='Occl' && ident.id==1 && flags==kEventHotKeyExclusive && !active[code]);
    attempts++;
    if (busy) return eventHotKeyExistsErr;
    registrations++;
    active[code]=YES;
    *ref=(EventHotKeyRef)&active[code];
    return noErr;
}
static OSStatus unreg(EventHotKeyRef ref){
    assert(*(BOOL *)ref);
    if (failRemoval) { failRemoval=NO; return paramErr; }
    *(BOOL *)ref=NO;
    registrations--;
    return noErr;
}
static EventHandlerUPP callback;
static void *context;
static OSStatus installHandler(EventHandlerUPP fn,UInt32 count,EventTypeSpec *type,void *ctx,EventHandlerRef *out) {
    assert(!callback && count==1 && type->eventClass==kEventClassKeyboard && type->eventKind==kEventHotKeyPressed);
    callback=fn;
    context=ctx;
    *out=(EventHandlerRef)ctx;
    return noErr;
}
static OSStatus removeHandler(EventHandlerRef ref) {
    assert(ref==context && callback);
    callback=NULL;
    context=NULL;
    return noErr;
}
static OSStatus press(UInt32 number) {
    EventRef event=NULL;
    EventHotKeyID ident={'Occl',number};
    assert(CreateEvent(NULL,kEventClassKeyboard,kEventHotKeyPressed,0,0,&event)==noErr);
    assert(SetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,sizeof(ident),&ident)==noErr);
    OSStatus result=callback(NULL,event,context);
    ReleaseEvent(event);
    return result;
}
#undef InstallApplicationEventHandler
#define InstallApplicationEventHandler installHandler
#define RemoveEventHandler removeHandler
#define RegisterEventHotKey reg
#define UnregisterEventHotKey unreg
#define GetApplicationEventTarget() NULL
#import "Input/ShortcutRegistration.m"

static NSEvent *space(NSEventModifierFlags mods) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods
        timestamp:0 windowNumber:0 context:nil characters:@" " charactersIgnoringModifiers:@" "
        isARepeat:NO keyCode:kVK_Space];
}
#define CGEventSourceCounterForEventType(source,type) counts[type]
#import "input-fixture.h"
#define main occulterMain
#include "Occulter.m"
#undef main

@interface ShortcutMonitor : InputMonitor
@end
@implementation ShortcutMonitor
- (InputSource)sourceWithin:(double)window { return InputDevice; }
@end

@interface TestAppDelegate:AppDelegate
@end
@implementation TestAppDelegate {
    int wakes;
}

- (void)requestWake { wakes++; }
- (HideResult)dark:(int)duration {
    flow=(SessionState){.phase=HidingScreen,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    input=[[ShortcutMonitor alloc] initWithDelegate:self];
    [self schedule];
    [input disableTimer];
    [input setIgnoreUntil:now()+inputSettleTime];
    return HideStarted;
}
- (void)run {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs removeObjectForKey:toggleShortcutKey];
    NSDictionary *hyper=@{@"mods":@(controlKey|optionKey|shiftKey|cmdKey),@"name":@"S"};
    assert([shortcutTitle(hyper) isEqual:@"✦S"]);
    shortcut=[[ShortcutRegistration alloc] initWithDelegate:self];
    [shortcut start];
    assert([shortcut.title isEqual:@"⌃⌥⌘S"] && registrations==1 && ![prefs objectForKey:@"ToggleShortcut"]);
    NSEvent *original=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagControl|NSEventModifierFlagOption|NSEventModifierFlagCommand
        timestamp:0 windowNumber:0 context:nil characters:@"s" charactersIgnoringModifiers:@"s"
        isARepeat:NO keyCode:kVK_ANSI_S];
    assert([shortcut recordEvent:original]==ShortcutAccepted && attempts==1);
    NSDictionary *saved=[prefs dictionaryForKey:toggleShortcutKey];
    assert([shortcut recordEvent:space(NSEventModifierFlagShift)]==ShortcutInvalid && attempts==1);
    NSEvent *edit=space(NSEventModifierFlagOption);
    busy=YES;
    assert([shortcut recordEvent:edit]==ShortcutConflict);
    busy=NO;
    failRemoval=YES;
    assert([shortcut recordEvent:edit]==ShortcutConflict);
    assert([shortcut.title isEqual:@"⌃⌥⌘S"] && active[kVK_ANSI_S] && registrations==1);
    assert([[prefs dictionaryForKey:toggleShortcutKey] isEqual:saved]);
    assert([shortcut recordEvent:edit]==ShortcutAccepted && registrations==1);
    assert([shortcut.title isEqual:@"⌥Space"]);
    [shortcut stop];
    assert(!registrations && !callback);
    busy=YES;
    [shortcut start];
    assert(shortcut.unavailable && shortcut.retryTimer.valid);
    busy=NO;
    [shortcut.retryTimer fire];
    assert([shortcut.title isEqual:@"⌥Space"] && !shortcut.retryTimer && active[kVK_Space]);
    [shortcut stop];
    attempts=0;
    busy=YES;
    [shortcut start];
    for (int i=0;i<19;i++) [shortcut.retryTimer fire];
    assert(shortcut.unavailable && !shortcut.retryTimer && attempts==20);
    [shortcut start];
    NSTimer *retry=shortcut.retryTimer;
    assert(retry.valid && [shortcut clear] && !retry.valid);
    busy=NO;
    [shortcut stop];
    [shortcut start];
    assert(!shortcut.unavailable && !shortcut.title.length && !registrations);
    assert(!callback);
    assert([shortcut recordEvent:original]==ShortcutAccepted);
    assert([shortcut clear] && press(1)==noErr && !helper);
    assert([shortcut recordEvent:original]==ShortcutAccepted);
    assert(press(2)==eventNotHandledErr && !helper);
    assert(press(1)==noErr);
    assert(helper && ![shortcut clear]);
    counts[kCGEventFlagsChanged]++;
    counts[kCGEventKeyDown]++;
    [input tick];
    [self toggle:nil];
    assert(!wakes && !input.checking);
    [input setIgnoreUntil:0];
    counts[kCGEventKeyDown]++;
    [input tick];
    assert(wakes==1 && registrations==1);
    [self toggle:nil];
    assert(wakes==2);
    helper=nil;
    assert([shortcut clear] && !registrations);
    [shortcut stop];
    [prefs removeObjectForKey:toggleShortcutKey];
}
- (void)checkHeldRelease:(CGEventType)extra {
    flags=kCGEventFlagMaskControl|kCGEventFlagMaskAlternate|kCGEventFlagMaskCommand;
    [self toggle:nil];
    [input setIgnoreUntil:0];
    flags=kCGEventFlagMaskControl;
    counts[kCGEventFlagsChanged]+=2;
    [input tick];
    assert(!wakes);
    flags=0;
    counts[kCGEventFlagsChanged]++;
    if (extra) counts[extra]+=extra==kCGEventFlagsChanged?2:1;
    [input tick];
    assert(wakes==(extra?1:0));
    if (!extra) {
        counts[kCGEventFlagsChanged]+=2; // Shift pressed and released between polls.
        [input tick];
        assert(wakes==1);
    }
}
- (void)checkSettlingInput:(CGEventType)type fromMenu:(BOOL)menu {
    [self toggle:menu?self:nil];
    counts[kCGEventFlagsChanged]++;
    counts[kCGEventKeyDown]++;
    if (type) counts[type]++;
    [input tick];
    assert(!wakes && !input.checking);
    [input setIgnoreUntil:0];
    [input tick];
    assert(!wakes);
    counts[kCGEventFlagsChanged]++;
    [input tick];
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
