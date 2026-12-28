#import "Menu/MenuLayout.h"
#import "Menu/StatusMenu.h"
#import "Menu/AwakeUntil.h"
#import "Session/AwakeSession.h"
#import <Carbon/Carbon.h>
#import "Menu/ShortcutRow.h"
#import "Artwork/AlertEyes.h"

static double now(void) { return NSProcessInfo.processInfo.systemUptime; }

// Native submenu tracking consumes events before sendEvent: or local
// monitors. Observe releases as AppKit dequeues them, only for our menu.
@interface OcculterApplication ()
@property(copy) void (^menuRelease)(NSEvent *);
@end
@implementation OcculterApplication
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)limit
                           inMode:(NSRunLoopMode)mode dequeue:(BOOL)dequeue {
    NSEvent *event=[super nextEventMatchingMask:mask untilDate:limit inMode:mode dequeue:dequeue];
    while (dequeue && event && _menuInput && _menuInput(event))
        event=[super nextEventMatchingMask:mask untilDate:limit inMode:mode dequeue:YES];
    if (dequeue && _menuRelease && event.type==NSEventTypeLeftMouseUp)
        _menuRelease(event);
    return event;
}
@end

// Leave pointer tracking on the native Stay Awake row beneath the countdown.
@interface CountdownLabel : NSTextField
@end
@implementation CountdownLabel
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

@interface StatusMenu ()
@property(nonatomic,readonly) NSTextField *countdown;
@property(nonatomic,readonly) NSTimer *countdownTimer;
@end

@implementation StatusMenu {
    __weak id<StatusMenuDelegate> delegate;
    NSStatusItem *item;
    AwakeSession *awakeSession;
    NSMenuItem *keepAwake,*untilItem;
    UntilRow *untilRow;
    UntilTimePicker *untilPicker;
    NSMenuItem *toggle, *input, *automatic, *aboutItem, *settingsItem, *quitItem, *restartItem;
    ShortcutRow *shortcutRow,*aboutRow;
    BOOL awakeHighlighted, durationHasFocus, menuTracking, durationsTracking;
    NSTimer *eyeAnimation, *poseTimer;
    NSInteger eyePose;
    CGFloat eyeLevel, rightEyeLevel, eyeTilt;
}

- (instancetype)initWithItem:(NSStatusItem *)statusItem session:(AwakeSession *)session
                    delegate:(id<StatusMenuDelegate>)owner {
    if ((self=[super init])) {
        delegate=owner;
        item=statusItem;
        awakeSession=session;
        _menu=[self makeStatusMenu];
    }
    return self;
}
- (void)dealloc {
    [poseTimer invalidate];
    [eyeAnimation invalidate];
    [_countdownTimer invalidate];
}
- (void)pause {
    [poseTimer invalidate]; poseTimer=nil;
    [eyeAnimation invalidate]; eyeAnimation=nil;
    [_countdownTimer invalidate]; _countdownTimer=nil;
    [_menu cancelTracking];
}
- (void)sessionChanged {
    [self scheduleCountdown];
    [self rescheduleIcon];
    [self refresh];
}
- (void)rescheduleIcon {
    [self updateIcon];
    [self scheduleAwakePose];
}
- (int)revealPose {
    return awakeSession.choice?alertPose(awakeSession.remaining,INFINITY):0;
}
- (CGFloat)revealLevel { return poseLevel([self revealPose]); }
- (void)finishReveal {
    // Match the cover without animating a second opening on the status item.
    [eyeAnimation invalidate]; eyeAnimation=nil;
    eyePose=[self revealPose];
    CGFloat level=poseLevel((int)eyePose);
    [self renderEyes:level right:level tilt:0];
}
- (void)renderEyes:(CGFloat)level right:(CGFloat)right tilt:(CGFloat)tilt {
    eyeTilt=tilt;
    rightEyeLevel=right;
    eyeLevel=level;
    NSImage *eye=eyeImage((EyePair){level,right},tilt,NO);
    eye.accessibilityDescription=delegate.statusMenuState.powerEnabled?NSLocalizedString(@"Occulter, Stay Awake is on",nil):NSLocalizedString(@"Occulter, Stay Awake is off",nil);
    item.button.image=eye;
}
- (void)updateIcon {
    StatusMenuState state=delegate.statusMenuState;
    if (state.paused || !item) return;
    double idle=state.idleRemaining;
    double awake=awakeSession.remaining;
    int pose=state.powerEnabled && !state.covered?alertPose(awake,idle):0;
    // Keep the final motion on the countdown clock, including late idle polls.
    BOOL timedClose=pose==0 && state.powerEnabled && !state.covered;
    double phase=timedClose?CloseSteps/4.-fmin(awake,idle):0;
    if (timedClose && phase>=closeDuration) {
        [eyeAnimation invalidate];
        eyeAnimation=nil;
        if (!item.button.image || eyePose || eyeLevel || rightEyeLevel || eyeTilt)
            [self renderEyes:0 right:0 tilt:0];
        eyePose=0;
        return;
    }
    if (item.button.image && pose==eyePose) return;
    // Keep following a moving deadline during the opening animation.
    if (eyeAnimation.valid && eyePose>0 && pose>0) { eyePose=pose; return; }
    CGFloat target=poseLevel(pose);
    BOOL waking=eyePose>0 || eyeTilt!=0;
    BOOL animate=(pose>eyePose || pose==0) && item.button.image && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    eyePose=pose;
    [eyeAnimation invalidate]; eyeAnimation=nil;
    if (!animate) { [self renderEyes:target right:target tilt:0]; return; }
    double start=now()-phase;
    CGFloat from=eyeLevel, rightFrom=rightEyeLevel, startTilt=eyeTilt;
    __weak StatusMenu *owner=self;
    BOOL closing=pose==0;
    CGFloat (*closeEyes)(CGFloat,double)=timedClose?closingLevel:manualClosingLevel;
    double lag=state.powerEnabled?0:manualLag;
    eyeAnimation=[NSTimer timerWithTimeInterval:1.0/60 repeats:YES block:^(NSTimer *timer) {
        StatusMenu *menu=owner;
        if (!menu) { [timer invalidate]; return; }
        double elapsed=now()-start;
        CGFloat goal=poseLevel((int)menu->eyePose);
        if (closing) {
            [menu renderEyes:closeEyes(from,elapsed)
                     right:closeEyes(rightFrom,elapsed-lag)
                      tilt:timedClose?countdownTilt(elapsed):0];
        } else {
            CGFloat progress=waking?wakeEyesProgress(elapsed):openEyesProgress(elapsed);
            [menu renderEyes:from+(goal-from)*progress right:rightFrom+(goal-rightFrom)*progress tilt:startTilt*(1-progress)];
        }
        if (elapsed>=(closing?(timedClose?closeDuration:manualCloseDuration+lag):
                      (waking?wakeDuration:manualOpenDuration))) [timer invalidate];
    }];
    [NSRunLoop.mainRunLoop addTimer:eyeAnimation forMode:NSRunLoopCommonModes];
}
// The idle poll already tracks activity. Wake only at pose boundaries for the
// absolute awake deadline, including when automatic hiding is disabled.
- (void)scheduleAwakePose {
    [poseTimer invalidate]; poseTimer=nil;
    StatusMenuState state=delegate.statusMenuState;
    if (state.paused || !awakeSession.deadline || awakeSession.idleMinutes || state.covered) return;
    int pose=alertPose(awakeSession.remaining,INFINITY);
    if (pose<=1) return;
    NSDate *boundary=[awakeSession.deadline dateByAddingTimeInterval:-(pose-1)/4.0+.001];
    __weak StatusMenu *owner=self;
    poseTimer=[[NSTimer alloc] initWithFireDate:boundary interval:0 repeats:NO block:^(NSTimer *timer) {
        [owner updateIcon];
        [owner scheduleAwakePose];
    }];
    [NSRunLoop.mainRunLoop addTimer:poseTimer forMode:NSRunLoopCommonModes];
}
- (void)refreshUntil {
    if (!untilRow) return;
    NSDate *date=awakeSession.choice==AwakeUntilTime?awakeSession.deadline:awakeSession.preferredUntilDeadline;
    [untilRow setDisplayedTime:date];
    untilRow.needsDisplay=YES;
}
- (void)editUntil {
    if (delegate.statusMenuState.paused || untilPicker || !untilRow.window.visible) return;
    UntilTimePicker *picker=[UntilTimePicker new];
    untilPicker=picker;
    NSInteger current=untilRow.displayedMinute;
    NSNumber *picked=[picker trackFrom:untilRow initial:current];
    untilPicker=nil;
    if (!picked || delegate.statusMenuState.paused || picked.integerValue==current) return;
    [awakeSession editUntilMinute:picked.integerValue];
    if (awakeSession.choice!=AwakeUntilTime) [self refreshUntil];
}
- (void)activateUntil {
    [self selectAwake:untilItem];
    [keepAwake.menu cancelTracking];
}
- (BOOL)handleUntilEvent:(NSEvent *)event {
    if (untilPicker || delegate.statusMenuState.paused || !untilRow.window.visible || !untilItem.enabled) return NO;
    // AppKit owns row focus. Only actual pointer movement can narrow it to the time.
    if (event.type==NSEventTypeMouseMoved || event.type==NSEventTypeLeftMouseDragged) {
        NSPoint screen=event.window?[event.window convertPointToScreen:event.locationInWindow]:event.locationInWindow;
        // Returning to an already-open parent need not generate another
        // willHighlightItem callback. Use the same row center as the timer.
        if (awakeHighlighted && _countdown.window) {
            NSView *content=_countdown.superview;
            NSPoint local=[content convertPoint:[_countdown.window convertPointFromScreen:screen] fromView:nil];
            [self trackCountdownPointer:local inBounds:content.bounds];
        }
        NSPoint point=[untilRow convertPoint:[untilRow.window convertPointFromScreen:screen] fromView:nil];
        untilRow.timeHovered=NSPointInRect(point,[untilRow timeRect]);
    } else if (event.type==NSEventTypeKeyDown) untilRow.timeHovered=NO;
    if (event.type==NSEventTypeLeftMouseUp && event.windowNumber==untilRow.window.windowNumber) {
        NSPoint point=[untilRow convertPoint:event.locationInWindow fromView:nil];
        if (!NSPointInRect(point,untilRow.bounds)) return NO;
        if (NSPointInRect(point,[untilRow timeRect])) [self editUntil];
        else [self activateUntil];
        return YES;
    }
    if (event.type!=NSEventTypeKeyDown || !untilRow.menuFocused ||
        event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagOption|NSEventModifierFlagControl|NSEventModifierFlagShift)) return NO;
    switch (event.keyCode) {
        case kVK_RightArrow:
            if (!event.isARepeat) [self editUntil];
            return YES;
        case kVK_Space: case kVK_Return: case kVK_ANSI_KeypadEnter:
            if (!event.isARepeat) [self activateUntil];
            return YES;
        default: return NO;
    }
}
- (void)selectAwake:(NSMenuItem *)sender {
    if (!delegate.statusMenuState.paused) [awakeSession select:sender.tag];
}
- (void)chooseDelay:(NSMenuItem *)sender { [delegate selectDelay:sender.tag]; }
- (void)toggleParent:(NSMenuItem *)row {
    if (!row.enabled || delegate.statusMenuState.paused) return;
    if (row==keepAwake) [delegate toggleAwake];
    else if (row==automatic) [delegate selectDelay:awakeSession.hideChoice?0:awakeSession.lastDelay];
}
- (void)handleMenuRelease:(NSEvent *)event {
    NSWindow *window=shortcutRow.window;
    if (!window.visible || event.windowNumber!=window.windowNumber ||
        !NSPointInRect(event.locationInWindow,window.contentView.frame)) return;
    NSMenu *menu=keepAwake.menu;
    NSMenuItem *row=menu.highlightedItem;
    if ((row!=keepAwake && row!=automatic) || !row.enabled) return;
    [self toggleParent:row];
}
- (void)trackCountdownPointer:(NSPoint)point inBounds:(NSRect)bounds {
    NSRect row=NSMakeRect(NSMinX(bounds),NSMidY(_countdown.frame)-menuLayout().height/2,NSWidth(bounds),menuLayout().height);
    BOOL away=!NSPointInRect(point,row);
    if (durationHasFocus==away) return;
    durationHasFocus=away;
    [self updateCountdownColor];
}
- (void)updateCountdownColor {
    // AppKit also reports the parent as highlighted during submenu tracking.
    _countdown.textColor=awakeHighlighted && !durationHasFocus
        ? NSColor.selectedMenuItemTextColor : menuDetailColor();
}
- (void)updateCountdown {
    if (!keepAwake || delegate.statusMenuState.paused) return;
    if (!awakeSession.deadline) {
        [_countdown removeFromSuperview];
        _countdown.stringValue=@"";
        keepAwake.accessibilityValue=delegate.statusMenuState.temporaryAwake?NSLocalizedString(@"While Hidden",nil):awakeSession.choice?NSLocalizedString(@"Always",nil):NSLocalizedString(@"Off",nil);
        return;
    }
    NSString *value=menuCountdownText(awakeSession.remaining);
    // Leave submenu tracking and the disclosure arrow to AppKit.
    NSFont *font=[NSFont menuFontOfSize:0];
    NSFont *digits=[NSFont monospacedDigitSystemFontOfSize:font.pointSize weight:NSFontWeightRegular];
    if (!_countdown) {
        _countdown=[CountdownLabel labelWithString:@""];
        _countdown.alignment=NSTextAlignmentLeft;
        _countdown.accessibilityElement=NO;
        _countdown.autoresizingMask=NSViewMinXMargin|NSViewMinYMargin;
    }
    _countdown.font=digits;
    _countdown.stringValue=value;
    [self updateCountdownColor];
    keepAwake.accessibilityValue=value;
    NSView *content=shortcutRow.window.contentView;
    if (!content) return;
    if (_countdown.superview!=content) [content addSubview:_countdown];
    CGFloat height=ceil(_countdown.intrinsicContentSize.height);
    CGFloat center=menuLayout().firstCenter;
    CGFloat y=content.isFlipped?center:NSHeight(content.bounds)-center;
    // Anchor the measured text, not the field. AppKit can report just the
    // glyph width for a label that still draws with 2pt padding on each side.
    CGFloat width=ceil([value sizeWithAttributes:@{NSFontAttributeName:digits}].width);
    CGFloat x=NSWidth(content.bounds)-menuLayout().countdownInset-width;
    _countdown.frame=NSMakeRect(x,round(y-height/2),width+4,height);
}
- (void)refresh {
    StatusMenuState state=delegate.statusMenuState;
    BOOL hadCheckmark=keepAwake.state || automatic.state;
    [self updateCountdown];
    keepAwake.state=(awakeSession.choice || state.temporaryAwake)?NSControlStateValueOn:NSControlStateValueOff;
    for (NSMenuItem *entry in keepAwake.submenu.itemArray)
        entry.state=!state.temporaryAwake && entry.tag==awakeSession.choice;
    if (durationsTracking) reserveMenuStateColumn(keepAwake.submenu);
    [self refreshUntil];
    [shortcutRow configure:toggle.title keys:delegate.statusMenuShortcut];
    shortcutRow.needsDisplay=YES;
    if (toggle.view!=shortcutRow) toggle.view=shortcutRow;
    StatusMenuWarning warning=delegate.statusMenuWarning;
    input.hidden=warning==NoMenuWarning;
    switch (warning) {
        case NoMenuWarning: break;
        case RestoringDisplay: input.title=NSLocalizedString(@"Restoring screen…",nil); break;
        case InputBlockingFailed: input.title=NSLocalizedString(@"Couldn’t block input",nil); break;
        case HideScreenFailed: input.title=NSLocalizedString(@"Couldn’t hide the screen",nil); break;
        case ShortcutUnavailable: input.title=NSLocalizedString(@"Shortcut unavailable",nil); break;
    }
    aboutItem.enabled=settingsItem.enabled=!state.covered;
    quitItem.enabled=!state.requiresAuth;
    restartItem.hidden=!state.canRestartToUpdate;
    [self refreshDelayChoices:!state.covered];
    if (menuTracking) reserveMenuStateColumn(keepAwake.menu);
    // Both custom rows follow AppKit's shared checkmark column.
    if (hadCheckmark!=(keepAwake.state || automatic.state)) {
        shortcutRow.needsDisplay=YES;
        aboutItem.view.needsDisplay=YES;
    }
}
- (void)refreshDelayChoices:(BOOL)available {
    BOOL hasDelay=NO;
    automatic.state=awakeSession.hideChoice?NSControlStateValueOn:NSControlStateValueOff;
    for (NSMenuItem *entry in automatic.submenu.itemArray) {
        entry.state=awakeSession.hideChoice==entry.tag;
        BOOL selectable=available && [awakeSession canSelectDelay:entry.tag];
        entry.enabled=selectable;
        if (selectable && entry.tag!=0) hasDelay=YES;
    }
    automatic.enabled=hasDelay;
}
- (NSMenu *)makeStatusMenu {
    NSMenu *menu=[NSMenu new];
    menu.delegate=self;
    menu.autoenablesItems=NO;
    keepAwake=[menu addItemWithTitle:NSLocalizedString(@"Stay Awake",nil) action:nil keyEquivalent:@""];
    // AppKit doesn't measure the countdown overlay or the custom time row.
    NSFont *font=[NSFont menuFontOfSize:0];
    NSDictionary *style=@{NSFontAttributeName:font};
    NSFont *digits=[NSFont monospacedDigitSystemFontOfSize:font.pointSize weight:NSFontWeightRegular];
    CGFloat timerWidth=ceil([menuCountdownText(23*3600+59*60) sizeWithAttributes:@{NSFontAttributeName:digits}].width);
    CGFloat insets=menuLayout().markedInset+menuLayout().countdownInset;
    menu.minimumWidth=MAX(224,ceil([keepAwake.title sizeWithAttributes:style].width+12+timerWidth+insets));
    NSMenu *durations=[NSMenu new];
    keepAwake.submenu=durations;
    durations.delegate=self;
    for (NSNumber *value in @[@(-1),@5,@15,@30,@60,@360]) {
        long minutes=value.longValue;
        NSString *title=minutes<0?NSLocalizedString(@"Always",nil):minutes<60?
            [NSString stringWithFormat:NSLocalizedString(@"%ldm",nil),minutes]:
            [NSString stringWithFormat:NSLocalizedString(@"%ldh",nil),minutes/60];
        NSMenuItem *entry=[durations addItemWithTitle:title action:@selector(selectAwake:) keyEquivalent:@""];
        entry.tag=minutes; entry.target=self;
    }
    untilItem=[durations addItemWithTitle:NSLocalizedString(@"Until",nil) action:@selector(selectAwake:) keyEquivalent:@""];
    untilItem.target=self;
    untilItem.tag=AwakeUntilTime;
    untilRow=[[UntilRow alloc] initWithFrame:NSMakeRect(0,0,145,menuLayout().height)];
    untilRow.autoresizingMask=NSViewWidthSizable;
    untilRow.accessibilityRole=NSAccessibilityMenuItemRole;
    untilRow.accessibilityLabel=untilItem.title;
    __weak StatusMenu *owner=self;
    untilRow.select=^{ [owner activateUntil]; };
    untilRow.edit=^{ [owner editUntil]; };
    untilRow.accessibilityCustomActions=@[[[NSAccessibilityCustomAction alloc] initWithName:NSLocalizedString(@"Edit time",nil)
        handler:^BOOL{ [owner editUntil]; return YES; }]];
    untilItem.view=untilRow;
    NSMenuItem *off=[durations addItemWithTitle:NSLocalizedString(@"Off",nil) action:@selector(selectAwake:) keyEquivalent:@""];
    off.target=self;
    off.tag=0;
    [self refreshUntil];
    [menu addItem:NSMenuItem.separatorItem];
    toggle=[menu addItemWithTitle:NSLocalizedString(@"Hide Screen",nil) action:@selector(toggle:) keyEquivalent:@""];
    shortcutRow=[ShortcutRow new];
    automatic=[menu addItemWithTitle:NSLocalizedString(@"Hide Screen After",nil) action:nil keyEquivalent:@""];
    automatic.submenu=[NSMenu new];
    automatic.submenu.autoenablesItems=NO;
    automatic.submenu.delegate=self;
    for (NSNumber *n in AwakeSession.idleChoices) {
        NSString *title=n.integerValue==HideWalkingAway?NSLocalizedString(@"Walking Away",nil):
            n.intValue?[NSString stringWithFormat:NSLocalizedString(@"%@ min",nil),n]:NSLocalizedString(@"Off",nil);
        NSMenuItem *entry=[automatic.submenu addItemWithTitle:title action:@selector(chooseDelay:) keyEquivalent:@""];
        entry.tag=n.intValue; entry.target=self;
    }
    input=[menu addItemWithTitle:@"" action:nil keyEquivalent:@""]; input.enabled=NO;
    [menu addItem:NSMenuItem.separatorItem];
    aboutItem=[menu addItemWithTitle:NSLocalizedString(@"About Occulter…",nil) action:@selector(showAbout:) keyEquivalent:@""];
    aboutRow=[ShortcutRow new];
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    [aboutRow configure:aboutItem.title keys:version.length ? [@"v" stringByAppendingString:version] : @""];
    aboutItem.view=aboutRow;
    settingsItem=[menu addItemWithTitle:NSLocalizedString(@"Settings…",nil) action:@selector(showSettings:) keyEquivalent:@","];
    quitItem=[menu addItemWithTitle:NSLocalizedString(@"Quit",nil) action:@selector(terminate:) keyEquivalent:@"q"];
    quitItem.target=NSApp;
    restartItem=[menu addItemWithTitle:NSLocalizedString(@"Restart to Update",nil) action:@selector(restartToUpdate:) keyEquivalent:@""];
    restartItem.hidden=YES;
    for (NSMenuItem *entry in menu.itemArray) if (entry.action && !entry.target) entry.target=delegate;
    return menu;
}
- (void)menuWillOpen:(NSMenu *)menu {
    if (menu==keepAwake.submenu) {
        // Opening on hover leaves primary focus on Stay Awake.
        durationHasFocus=NO;
        [self updateCountdownColor];
        untilRow.menuFocused=NO;
        durationsTracking=YES;
        reserveMenuStateColumn(menu);
        [self refreshUntil];
        return;
    }
    [self refresh];
    if (menu!=keepAwake.menu || delegate.statusMenuState.paused) return;
    __weak StatusMenu *weakSelf=self;
    if ([NSApp isKindOfClass:OcculterApplication.class]) {
        ((OcculterApplication *)NSApp).menuInput=^BOOL(NSEvent *event){ return [weakSelf handleUntilEvent:event]; };
        ((OcculterApplication *)NSApp).menuRelease=^(NSEvent *event){ [weakSelf handleMenuRelease:event]; };
    }
    shortcutRow.didAttach=^{ [weakSelf updateCountdown]; };
    menuTracking=YES;
    reserveMenuStateColumn(menu);
    [self scheduleCountdown];
}
- (void)scheduleCountdown {
    [_countdownTimer invalidate]; _countdownTimer=nil;
    if (!menuTracking || delegate.statusMenuState.paused || !awakeSession.deadline) return;
    double remaining=awakeSession.remaining;
    if (remaining<=0) return;
    double period=remaining>900?60:1;
    double delay=remaining-(ceil(remaining/period)-1)*period+.01;
    __weak StatusMenu *owner=self;
    _countdownTimer=[NSTimer timerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer){
        [owner updateCountdown];
        [owner scheduleCountdown];
    }];
    _countdownTimer.tolerance=.025;
    [NSRunLoop.mainRunLoop addTimer:_countdownTimer forMode:NSRunLoopCommonModes];
}
- (void)menu:(NSMenu *)menu willHighlightItem:(NSMenuItem *)entry {
    if (menu==keepAwake.menu) {
        // AppKit arbitrates between a stationary pointer and arrow keys.
        shortcutRow.menuFocused=entry==toggle;
        aboutRow.menuFocused=entry==aboutItem;
        awakeHighlighted=entry==keepAwake;
        if (awakeHighlighted) durationHasFocus=NO;
    }
    if (menu==keepAwake.submenu) {
        // A nil child can mean empty space beyond the submenu, not a return
        // to the parent. Retain focus until a real parent event or close.
        if (entry) durationHasFocus=YES;
        untilRow.menuFocused=entry==untilItem;
    }
    [self updateCountdownColor];
}
- (void)menuDidClose:(NSMenu *)menu {
    if (menu==keepAwake.submenu) {
        durationsTracking=NO;
        menu.itemArray.firstObject.offStateImage=nil;
        [untilPicker dismiss];
        untilRow.menuFocused=NO;
        durationHasFocus=NO;
        [self updateCountdownColor];
        return;
    }
    if (menu!=keepAwake.menu) return;
    [untilPicker dismiss];
    if ([NSApp isKindOfClass:OcculterApplication.class]) {
        ((OcculterApplication *)NSApp).menuRelease=nil;
        ((OcculterApplication *)NSApp).menuInput=nil;
    }
    shortcutRow.menuFocused=aboutRow.menuFocused=NO;
    awakeHighlighted=durationHasFocus=menuTracking=durationsTracking=NO;
    keepAwake.offStateImage=nil;
    keepAwake.submenu.itemArray.firstObject.offStateImage=nil;
    shortcutRow.needsDisplay=aboutRow.needsDisplay=YES;
    [_countdownTimer invalidate];
    _countdownTimer=nil;
    shortcutRow.didAttach=nil;
    [_countdown removeFromSuperview];
}
@end
