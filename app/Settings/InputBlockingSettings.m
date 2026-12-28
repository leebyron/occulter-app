#import "Settings/InputBlockingSettings.h"
#import "Input/InputBlocker.h"
#import "Input/AccessibilityPermission.h"
#import "Settings/AccessibilityGuide.h"

@implementation InputBlockingSettings {
@protected
    __weak id<InputBlockingHost> host;
    __weak NSPopover *popover;
    NSTextField *blockLabel,*accessHint;
    NSSwitch *blockInput;
    AccessibilityPermission *permission;
    AccessibilityGuide *guide;
    NSTimer *accessTimer,*deferredClose;
    double settingsDeadline;
    CGWindowID trackedWindow;
}
- (void)configureWithHost:(id<InputBlockingHost>)owner popover:(NSPopover *)panel {
    permission=[AccessibilityPermission new];
    host=owner;
    popover=panel;
    blockLabel=[NSTextField labelWithString:NSLocalizedString(@"Block Input While Hidden",nil)];
    accessHint=[NSTextField labelWithString:NSLocalizedString(@"Grant Accessibility access to enable",nil)];
    accessHint.font=[NSFont systemFontOfSize:12];
    accessHint.textColor=NSColor.tertiaryLabelColor;
    accessHint.hidden=YES;
    blockInput=[NSSwitch new];
    blockInput.target=self;
    blockInput.action=@selector(toggleBlocking:);
    blockInput.accessibilityLabel=blockLabel.stringValue;
    _views=@[blockLabel,accessHint,blockInput];
}
- (CGFloat)labelWidth {
    return MAX(blockLabel.intrinsicContentSize.width,accessHint.intrinsicContentSize.width);
}
- (void)layoutWithLabelFrame:(NSRect)labelFrame switchFrame:(NSRect)switchFrame {
    blockLabel.frame=labelFrame;
    accessHint.frame=NSMakeRect(NSMinX(labelFrame),NSMinY(labelFrame)-9,NSWidth(labelFrame),17);
    blockInput.frame=switchFrame;
}

// The switch is provisionally on during setup. Revocation suspends the
// saved opt-in, while cancelling a first grant leaves it unset.
- (void)renderEnabled:(BOOL)enabled {
    BOOL needsAccess=!enabled && (guide || InputBlocker.requested);
    if (blockInput.state!=enabled) blockInput.state=enabled;
    if (accessHint.hidden==needsAccess) {
        blockLabel.frame=NSOffsetRect(blockLabel.frame,0,needsAccess?8:-8);
        accessHint.hidden=!needsAccess;
    }
}
// Observe only a saved opt-in. While granting access, the guide's existing
// window tracking timer checks trust instead, including during a drag.
- (void)refresh {
    if (guide) return;
    if (!InputBlocker.requested) {
        [permission stopObserving];
        [self renderEnabled:NO];
        return;
    }
    __weak InputBlockingSettings *owner=self;
    [permission startObserving:^(BOOL granted) {
        [owner renderEnabled:granted];
    }];
}
- (BOOL)awaitingAccess { return guide!=nil; }
- (BOOL)openAccessibility {
    return [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}
- (void)endGuide {
    [accessTimer invalidate]; accessTimer=nil;
    [guide orderOut:nil]; guide=nil;
    if (!deferredClose && !host.ignoresOutsideClicks) popover.behavior=NSPopoverBehaviorTransient;
    trackedWindow=kCGNullWindowID;
}
- (void)finishGuide:(BOOL)granted {
    if (!guide) return;
    [self endGuide];
    if (granted) InputBlocker.requested=YES;
    else [blockInput.animator setState:NSControlStateValueOff];
    [self refresh];
    // The guide’s own close button returns to Settings. An outside click
    // dismisses both windows and must not reactivate Occulter.
    if (popover.shown && !granted && !deferredClose) {
        [NSApp activateIgnoringOtherApps:YES];
        [blockInput.window makeKeyWindow];
    }
}
- (BOOL)guideLostFocus {
    NSRunningApplication *app=NSWorkspace.sharedWorkspace.frontmostApplication;
    return app && app.processIdentifier!=NSProcessInfo.processInfo.processIdentifier &&
        ![app.bundleIdentifier isEqual:@"com.apple.systempreferences"];
}
- (void)cancelGuide:(id)sender { [self finishGuide:NO]; }
- (NSRect)permissionWindowFrame { return settingsWindowFrame(&trackedWindow); }
- (void)checkAccess {
    if (AccessibilityPermission.granted) { [self finishGuide:YES]; return; }
    // Wait for the initial handoff to System Settings before treating
    // another foreground app as a click outside the permission flow.
    if (trackedWindow && [self guideLostFocus]) {
        if (host.ignoresOutsideClicks) {
            [self endGuide];
            [self refresh];
        } else [host close];
        return;
    }
    NSRect frame=[self permissionWindowFrame];
    if (!NSIsEmptyRect(frame)) {
        [guide positionBy:frame];
        settingsDeadline=NSProcessInfo.processInfo.systemUptime+.5;
    } else {
        [guide orderOut:nil];
        if (NSProcessInfo.processInfo.systemUptime>=settingsDeadline) [self finishGuide:NO];
    }
}
- (void)toggleBlocking:(NSSwitch *)sender {
    [deferredClose invalidate]; deferredClose=nil;
    [host stopRecording];
    BOOL enabled=sender.state==NSControlStateValueOn;
    [self endGuide];
    if (!enabled || AccessibilityPermission.granted) {
        InputBlocker.requested=enabled;
        [self refresh];
        return;
    }
    // Opening System Settings deactivates Occulter. Keep the provisional
    // switch visible until System Settings closes or the grant is confirmed.
    [permission stopObserving];
    popover.behavior=NSPopoverBehaviorApplicationDefined;
    guide=[[AccessibilityGuide alloc] initWithTarget:self cancel:@selector(cancelGuide:)];
    [self renderEnabled:YES];
    if (![self openAccessibility]) {
        [self endGuide];
        [self refresh];
        [host message:NSLocalizedString(@"Couldn’t open System Settings.",nil)];
        return;
    }
    settingsDeadline=NSProcessInfo.processInfo.systemUptime+6;
    __weak InputBlockingSettings *owner=self;
    // Sample quickly only during a drag. No timer survives the permission flow.
    accessTimer=[NSTimer timerWithTimeInterval:.15 repeats:YES block:^(NSTimer *timer){
        if (!owner) { [timer invalidate]; return; }
        [owner checkAccess];
        if (timer.valid && (NSEvent.pressedMouseButtons&1))
            timer.fireDate=[NSDate dateWithTimeIntervalSinceNow:1./30];
    }];
    [NSRunLoop.mainRunLoop addTimer:accessTimer forMode:NSRunLoopCommonModes];
}

- (BOOL)prepareToClose {
    if (deferredClose) return NO;
    if (!guide) return YES;
    // A grant can arrive between the last poll and the user's dismissal.
    if (AccessibilityPermission.granted) { [self finishGuide:YES]; return YES; }
    // NSSwitch can complete its NSAnimationContext immediately, before the
    // visible toggle finishes. Allow 300 ms for it to finish before dismissal.
    deferredClose=[NSTimer timerWithTimeInterval:.30 repeats:NO block:^(NSTimer *timer) {
        if (self->deferredClose!=timer) return;
        self->deferredClose=nil;
        [self->popover close];
        self->popover.behavior=NSPopoverBehaviorTransient;
    }];
    [NSRunLoop.mainRunLoop addTimer:deferredClose forMode:NSRunLoopCommonModes];
    [self finishGuide:NO];
    return NO;
}
- (void)willClose {
    [permission stopObserving];
    [deferredClose invalidate]; deferredClose=nil;
    if (guide) {
        [self endGuide];
        [self renderEnabled:NO];
    }
}
@end
