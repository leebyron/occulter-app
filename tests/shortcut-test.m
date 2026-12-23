#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include <assert.h>
static int registered,attempts,conflict;
static BOOL active[256];
static OSStatus reg(UInt32 code,UInt32 mods,EventHotKeyID ident,EventTargetRef target,UInt32 flags,EventHotKeyRef *ref){
    assert(code<256 && !active[code] && mods==0 && ident.id==2 && flags==0);
    attempts++;
    if(conflict==1 && code==kVK_ANSI_A) return -9868;
    registered++;active[code]=YES;*ref=(EventHotKeyRef)&active[code];return noErr;
}
static OSStatus unreg(EventHotKeyRef ref){
    assert(registered && *(BOOL *)ref);*(BOOL *)ref=NO;registered--;return noErr;
}
#define RegisterEventHotKey reg
#define UnregisterEventHotKey unreg
#define GetApplicationEventTarget() NULL
#define CGEventSourceCounterForEventType(source,type) ((uint32_t)(type)+1)
#define main shadeMain
#include "Shade.m"
#undef main
@interface TestShade: Shade
@end
@implementation TestShade
- (BOOL)automationActive { return conflict==2; }
- (void)runTest:(BOOL)enabled {
    flow=(ShadeState){.phase=enabled?Shading:Waking};
    attempts=0;
    if (!enabled) cover=[PrivacyCover new];
    helper=[NSTask new];helper.launchPath=@"/bin/cat";
    pipe=[NSPipe pipe];helper.standardInput=pipe;
    NSPipe *out=[NSPipe pipe];helper.standardOutput=out;
    [helper launch];[self waitForBlackout:helper output:out];
    assert(!registered);
    [pipe.fileHandleForWriting writeData:[@"1" dataUsingEncoding:NSUTF8StringEncoding]];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.25]];
    assert(attempts==(enabled?WakeKeyCount:0));
    assert(registered==(enabled?WakeKeyCount-(conflict==1):0));
    if(enabled) {
        int saved=conflict;
        baseline=inputCount();
        [self wakePressed];
        assert(!checkingInput && pipe);
        conflict=2;
        baseline++;
        [self wakePressed];
        assert(checkingInput);
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.2]];
        assert(pipe && registered && !checkingInput);
        conflict=saved;
        baseline++;
        [self wakePressed];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.2]];
    } else [self restore];
    assert(!registered && pipe==nil);
    [helper waitUntilExit];helper=nil;cover=nil;
    flow=(ShadeState){0};
    [self wakePressed];assert(!helper);
}
@end
int main(){@autoreleasepool{
    TestShade *s=[TestShade new];[s runTest:YES];[s runTest:NO];conflict=1;[s runTest:YES];
    puts("Shortcut lifecycle tests passed");
}}
