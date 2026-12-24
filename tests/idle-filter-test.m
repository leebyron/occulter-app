#import <Cocoa/Cocoa.h>
#include <assert.h>
static uint32_t events;
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) events
#define main appmain
#include "Occulter.m"
#undef main
@interface FilterTest:AppDelegate
@end
@implementation FilterTest {
    BOOL scripted;
    int darkens,checks;
}
- (InputSource)sourceWithin:(double)window { checks++; return scripted?InputScripted:InputUnknown; }
- (HideResult)dark:(int)duration { darkens++; return HideStarted; }
- (void)updateIcon {}
- (void)sample {
    events++;
    [self tick];
    [self tick];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
}
- (void)run {
    [awakeSession select:-1];
    assert([awakeSession selectDelay:1]);
    double old=activity=now()-58;
    scripted=YES;
    [self sample];
    assert(activity==old && !darkens && checks==1);
    activity=now()-61;
    [self sample];
    assert(darkens==1 && checks==2);
    scripted=NO;
    [self sample];
    assert(darkens==1 && now()-activity<.3 && checks==3);
    old=activity;
    events++;
    [self tick];
    flow.pauses=PauseLock;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
    assert(activity==old && checks==3);
}
@end
int main(){ @autoreleasepool { [[FilterTest new] run]; puts("Idle attribution, deadline and pause passed"); } }
