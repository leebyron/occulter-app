#pragma once
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>

// Read-only. Only the setting's explicit enable action may open System Settings.
@interface AccessibilityPermission : NSObject
@property(class,readonly) BOOL granted;
// Main thread. Delivers the current value immediately, then changes only.
- (void)startObserving:(void (^)(BOOL granted))handler;
- (void)stopObserving;
@end

// Undocumented, shared by all apps, and sometimes delivered before trust
// settles. Treat it as a hint and also recheck when the app becomes active.
static NSString *const accessibilityChanged=@"com.apple.accessibility.api";

@implementation AccessibilityPermission {
    void (^onChange)(BOOL);
    BOOL lastReported;
}
+ (BOOL)granted { return AXIsProcessTrusted(); }

- (void)startObserving:(void (^)(BOOL))handler {
    [self stopObserving];
    onChange=[handler copy];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(recheck:)
        name:NSApplicationDidBecomeActiveNotification object:NSApp];
    [NSDistributedNotificationCenter.defaultCenter addObserver:self selector:@selector(accessibilityChanged:)
        name:accessibilityChanged object:nil suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    lastReported=AccessibilityPermission.granted;
    onChange(lastReported);
}
- (void)accessibilityChanged:(NSNotification *)note {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(recheck:) object:nil];
    [self performSelector:@selector(recheck:) withObject:nil afterDelay:.3 inModes:@[NSRunLoopCommonModes]];
}
- (void)recheck:(NSNotification *)note {
    if (!onChange) return;
    BOOL granted=AccessibilityPermission.granted;
    if (granted==lastReported) return;
    lastReported=granted;
    onChange(granted);
}
- (void)stopObserving {
    if (!onChange) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(recheck:) object:nil];
    [NSDistributedNotificationCenter.defaultCenter removeObserver:self name:accessibilityChanged object:nil];
    [NSNotificationCenter.defaultCenter removeObserver:self name:NSApplicationDidBecomeActiveNotification object:NSApp];
    onChange=nil;
}
@end
