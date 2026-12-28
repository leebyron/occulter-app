#import "Authentication/EmergencyCurtain.h"
#import "Authentication/PrivacyCover.h"
#import "Session/SessionLock.h"
#import <LocalAuthentication/LocalAuthentication.h>

// Runs in the surviving helper, only if the OS lock could not be verified.
// Make recovery visible and actionable even if LocalAuthentication is unavailable.
@interface EmergencyCurtain : NSObject <NSApplicationDelegate>
@property PrivacyCover *shield;
@property LAContext *context;
@end
@implementation EmergencyCurtain
- (void)layout {
    [self.shield layoutWithContent:^(NSView *root){
        NSTextField *label=[NSTextField labelWithString:NSLocalizedString(@"Occulter couldn’t confirm that your Mac locked.",nil)];
        label.textColor=NSColor.whiteColor;
        NSButton *auth=[NSButton buttonWithTitle:NSLocalizedString(@"Authenticate to Show Screen",nil) target:self action:@selector(prompt)];
        NSButton *lock=[NSButton buttonWithTitle:NSLocalizedString(@"Lock Screen",nil) target:self action:@selector(lock)];
        NSStackView *stack=[NSStackView stackViewWithViews:@[label,auth,lock]];
        stack.orientation=NSUserInterfaceLayoutOrientationVertical;
        stack.spacing=16;
        stack.translatesAutoresizingMaskIntoConstraints=NO;
        [root addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[[stack.centerXAnchor constraintEqualToAnchor:root.centerXAnchor],
                                                  [stack.centerYAnchor constraintEqualToAnchor:root.centerYAnchor]]];
    }];
}
- (void)applicationDidChangeScreenParameters:(NSNotification *)note { [self layout]; }
- (void)finish {
    [self.context invalidate];
    self.context=nil;
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:YES];
}
- (void)checkLock:(NSNotification *)note {
    if (guardSessionLocked()) [self finish];
}
- (void)lock {
    requestSystemAction(CurtainLock);
    [self performSelector:@selector(checkLock:) withObject:nil afterDelay:1];
}
- (void)prompt {
    if (self.context) return;
    if (guardSessionLocked()) { [self finish]; return; }
    LAContext *context=[LAContext new];
    if (![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:nil]) { NSBeep(); return; }
    self.context=context;
    [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:NSLocalizedString(@"show the screen",nil)
        reply:^(BOOL success,NSError *error) {
            dispatch_async(dispatch_get_main_queue(),^{
                if (self.context!=context) return;
                self.context=nil;
                if (success || guardSessionLocked()) [self finish];
            });
        }];
}
@end
static EmergencyCurtain *emergency;
void runEmergencyIfNeeded(void) {
    if (!emergency) return;
    if (!guardSessionLocked()) {
        [NSDistributedNotificationCenter.defaultCenter addObserver:emergency selector:@selector(checkLock:)
            name:@"com.apple.screenIsLocked" object:nil];
        [emergency performSelector:@selector(prompt) withObject:nil afterDelay:.1];
        [NSApp run];
        [NSDistributedNotificationCenter.defaultCenter removeObserver:emergency];
    }
    [emergency.shield hide];
    emergency=nil;
}
/// Install the surviving helper’s fallback before brightness returns. Keep it in
/// place until the system lock is confirmed or native authentication succeeds.
void prepareEmergency(void) {
    [NSApplication sharedApplication];
    emergency=[EmergencyCurtain new];
    NSApp.delegate=emergency;
    emergency.shield=[PrivacyCover new];
    [emergency.shield show];
    [emergency layout];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.1]];
}
