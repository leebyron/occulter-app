#import <IOKit/pwr_mgt/IOPMLib.h>

// WindowServer labels scripted input in its power assertions. Treat only a
// recent, attributed software event as evidence; an assertion lasts minutes.
static BOOL syntheticActivity(NSDictionary *entry, NSDate *nowDate) {
    if (![entry[@"AssertType"] isEqual:@"UserIsActive"] ||
        ![entry[@"Process Name"] isEqual:@"WindowServer"] ||
        ![entry[@"AssertName"] containsString:@"queue.tickle.nxevent"]) return NO;
    NSDate *updated=entry[@"AssertTimeoutUpdateTime"] ?: entry[@"AssertStartWhen"];
    return [updated isKindOfClass:NSDate.class] && fabs([nowDate timeIntervalSinceDate:updated])<0.65;
}
static BOOL recentAutomation(void) {
    CFDictionaryRef values=NULL;
    if (IOPMCopyAssertionsByProcess(&values)!=kIOReturnSuccess || !values) return NO;
    NSDictionary *all=CFBridgingRelease(values);
    NSDate *instant=[NSDate date];
    for (NSArray *entries in all.allValues)
        for (NSDictionary *entry in entries)
            if (syntheticActivity(entry,instant)) return YES;
    return NO;
}
