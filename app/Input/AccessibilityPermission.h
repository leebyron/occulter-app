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
