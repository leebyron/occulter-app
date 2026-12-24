#import <Cocoa/Cocoa.h>

/// Track window geometry without requiring Accessibility access to its contents.
NSRect settingsWindowFrame(CGWindowID *tracked);

@interface AccessibilityGuide : NSPanel
- (instancetype)initWithTarget:(id)target cancel:(SEL)action;
- (void)positionBy:(NSRect)settings;
@end
