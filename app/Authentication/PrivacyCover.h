#import "Artwork/AlertEyes.h"
#import "Authentication/MenuClock.h"
#import "Authentication/CurtainActions.h"

@interface CurtainButton : NSButton
@property BOOL menuOpen;
- (void)presentMenu:(NSMenu *)menu;
@end
@implementation CurtainButton
- (void)drawRect:(NSRect)dirty {
    if (self.menuOpen) {
        [[NSColor colorWithWhite:1 alpha:.15] setFill];
        CGFloat r=NSHeight(self.bounds)/2;
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:r yRadius:r] fill];
    }
    NSSize size=self.image.size;
    [self.image drawInRect:NSMakeRect(NSMidX(self.bounds)-size.width/2,NSMidY(self.bounds)-size.height/2,size.width,size.height)];
}
- (void)presentMenu:(NSMenu *)menu {
    self.menuOpen=YES;
    [self setNeedsDisplay:YES];
    [self displayIfNeeded];
    // The native menu begins 3 pt left of the selection pill. The popup
    // includes a 5 pt content inset above the requested anchor.
    NSRect frame=[self.window convertRectToScreen:[self convertRect:self.bounds toView:nil]];
    CGFloat barBottom=NSMaxY(self.window.screen.frame)-2*(NSMaxY(self.window.screen.frame)-NSMidY(frame));
    NSPoint anchor=NSMakePoint(NSMinX(frame)-3,barBottom-6);
    [menu popUpMenuPositioningItem:nil atLocation:anchor inView:nil];
    self.menuOpen=NO;
    [self setNeedsDisplay:YES];
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)rightMouseDown:(NSEvent *)event { [self sendAction:self.action to:self.target]; }
@end

// This is an app-level privacy curtain. Only macOS draws the authentication
// dialog and receives credentials. The panels have no editable controls.
@interface PrivacyCoverWindow : NSWindow
@end
@implementation PrivacyCoverWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return YES; }
@end

/// Opaque app windows. A prepared cover may be discarded before show. Once shown,
/// keep it through authentication until reveal, verified blackout or system handoff.
@interface PrivacyCover : NSObject
@property(copy) NSArray<NSWindow *> *windows;
@property(weak) NSStatusBarButton *anchor;
@property(copy) void (^openMenu)(NSButton *);
@property(strong) NSTimer *clockTimer,*motion;
@property(strong) MenuClock *clock;
@property EyePair pose;
@property CGFloat rightInset,barHeight,buttonWidth,topInset;
@property BOOL busy,peekStarted,blanking,needsBarMeasurement;
@property CGDirectDisplayID hiddenCursorDisplay;
@property(strong) NSRunningApplication *previous;
@property NSApplicationPresentationOptions savedOptions;
@end

@implementation PrivacyCover {
    NSMenu *tracking;
    CurtainAction selection;
}
- (BOOL)trackingMenu { return tracking!=nil; }
- (void)cancelMenu { [tracking cancelTracking]; }
- (void)chooseCurtainAction:(NSMenuItem *)sender { selection=sender.tag; }
- (CurtainAction)trackMenuFrom:(NSButton *)button {
    selection=0;
    tracking=curtainMenu(self,@selector(chooseCurtainAction:));
    [(CurtainButton *)button presentMenu:tracking];
    tracking=nil;
    return selection;
}
- (void)beginTransition { self.busy=YES; }
- (void)pauseClock { self.clockTimer.fireDate=NSDate.distantFuture; }
- (void)resumeClock { [self tickClock]; [self scheduleClock]; }
- (void)discard {
    for (NSWindow *window in self.windows) [window orderOut:nil];
    self.windows=nil;
}
- (void)layoutWithContent:(void (^)(NSView *))configure {
    [self layout];
    for (NSWindow *window in self.windows) {
        configure(window.contentView);
        [window display];
    }
}
// During a mode switch the status window can still be positioned in
// the previous screen's coordinates even after w.screen has changed.
- (BOOL)acceptBarRect:(NSRect)r screenFrame:(NSRect)frame {
    CGFloat top=NSMaxY(frame)-NSMidY(r),right=NSMaxX(frame)-NSMidX(r);
    if (!NSContainsRect(NSInsetRect(frame,-1,-1),r) || NSWidth(r)<10 || NSWidth(r)>100 ||
        NSHeight(r)<12 || NSHeight(r)>64 || top<6 || top>40 || right<10 ||
        right>MIN(900,NSWidth(frame)*.65)) return NO;
    self.rightInset=right;
    self.topInset=top;
    self.buttonWidth=NSWidth(r);
    self.barHeight=NSHeight(r);
    return YES;
}
- (void)measureBar {
    NSStatusBarButton *button=self.anchor;
    NSWindow *w=button.window;
    NSScreen *screen=w.screen;
    NSRect r=[w convertRectToScreen:[button convertRect:button.bounds toView:nil]];
    self.needsBarMeasurement=!(screen && [self acceptBarRect:r screenFrame:screen.frame]);
    if (self.needsBarMeasurement && !self.buttonWidth) {
        self.barHeight=MAX(18,MIN(40,NSStatusBar.systemStatusBar.thickness));
        self.buttonWidth=40;
        self.topInset=self.barHeight/2;
        self.rightInset=195;
    }
}
- (void)clicked:(NSButton *)button {
    if (!self.busy && self.openMenu) self.openMenu(button);
}
- (void)refreshClock:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(),^{[self refreshClock:nil];});
        return;
    }
    self.clock=nil;
    [self tickClock];
    if (self.clockTimer.valid && self.clockTimer.fireDate.timeIntervalSinceNow<86400) [self scheduleClock];
}
- (void)tickClock {
    if (self.windows.count && self.needsBarMeasurement && !self.blanking && !self.busy) {
        [self measureBar];
        if (!self.needsBarMeasurement) [self layout];
    }
    NSDictionary *prefs=[NSUserDefaults.standardUserDefaults persistentDomainForName:@"com.apple.menuextra.clock"]?:@{};
    if (![self.clock.preferences isEqual:prefs])
        self.clock=[[MenuClock alloc] initWithPreferences:prefs locale:NSLocale.currentLocale useSystem:YES];
    NSDate *date=NSDate.date;
    for (NSWindow *w in self.windows)
        [(MenuClockField *)[w.contentView viewWithTag:2] updateWithClock:self.clock atDate:date];
}
- (void)render:(EyePair)pose {
    self.pose=pose;
    NSImage *image=eyeImage(pose,0,YES);
    for (NSWindow *w in self.windows)
        ((NSButton *)[w.contentView viewWithTag:1]).image=image;
}
- (void)animateTo:(EyePair)to completion:(void (^)(void))done {
    [self.motion invalidate];
    EyePair from=self.pose;
    BOOL closing=to.left==0 && to.right==0;
    if (!self.windows.count || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ||
        (from.left==to.left && from.right==to.right)) {
        [self render:to];
        if (done) done();
        return;
    }
    __weak PrivacyCover *owner=self;
    double start=NSProcessInfo.processInfo.systemUptime;
    self.motion=[NSTimer timerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *timer) {
        PrivacyCover *c=owner;
        double elapsed=NSProcessInfo.processInfo.systemUptime-start;
        if (c && closing && c.busy) {
            // Fade the foreground independently of the display ramp. Keep the
            // window itself opaque even if WindowServer resets the ramp.
            CGFloat alpha=MAX(0,MIN(1,(.22-elapsed)/.13));
            for (NSWindow *w in c.windows)
                for (NSView *v in w.contentView.subviews) v.alphaValue=alpha;
        }
        if (!c || elapsed>=(closing?.22:.38)) {
            [timer invalidate];
            [c render:to];
            if (c && done) done();
        } else [c render:moveEyes(from,to,elapsed,closing)];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.motion forMode:NSRunLoopCommonModes];
}
// Only fade this opaque cover after local authentication succeeds.
- (void)revealDesktop:(void (^)(void))done {
    if (!self.windows.count || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        done();
        return;
    }
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context){
        context.duration=.25;
        for (NSWindow *window in self.windows) window.animator.alphaValue=0;
    } completionHandler:done];
}
- (void)beginPeek {
    // A replacement authentication request can reuse the same cover.
    // Keep the original delay and let any subsequent animation cancel it.
    if (self.peekStarted) return;
    self.peekStarted=YES;
    [self.motion invalidate];
    __weak PrivacyCover *owner=self;
    self.motion=[NSTimer timerWithTimeInterval:1./3 repeats:NO block:^(NSTimer *timer) {
        [owner animateTo:curtainPose() completion:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.motion forMode:NSRunLoopCommonModes];
}
- (NSTextField *)clockFieldInBounds:(NSRect)bounds after:(CGFloat)start centerY:(CGFloat)y {
    MenuClockField *clock=[MenuClockField labelWithString:@""];
    clock.tag=2;
    clock.font=[NSFont monospacedDigitSystemFontOfSize:[NSFont menuBarFontOfSize:0].pointSize weight:NSFontWeightRegular];
    clock.textColor=[NSColor colorWithWhite:1 alpha:.9];
    clock.alignment=NSTextAlignmentRight;
    // Account for the label's own padding and the menu clock's fractional text origin.
    const CGFloat trailingInset=18.284;
    clock.frame=NSMakeRect(start,round(y-10),MAX(0,NSWidth(bounds)-start-trailingInset),19);
    [clock updateWithClock:self.clock atDate:NSDate.date];
    return clock;
}
- (void)layout {
    [self measureBar];
    NSMutableArray *next=[NSMutableArray array];
    for (NSScreen *screen in NSScreen.screens) {
        PrivacyCoverWindow *w=[[PrivacyCoverWindow alloc] initWithContentRect:screen.frame
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        w.releasedWhenClosed=NO;
        w.opaque=YES;
        w.backgroundColor=NSColor.blackColor;
        w.hasShadow=NO;
        w.hidesOnDeactivate=NO;
        w.animationBehavior=NSWindowAnimationBehaviorNone;
        w.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces |
            NSWindowCollectionBehaviorFullScreenAuxiliary |
            NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
        // Keep the menu bar covered even when macOS takes focus for authentication.
        w.level=self.blanking?NSScreenSaverWindowLevel:NSStatusWindowLevel+1;
        [w setFrame:screen.frame display:YES];
        NSView *root=w.contentView;
        CGFloat width=NSWidth(root.bounds), y=NSHeight(root.bounds)-self.topInset;
        CGFloat x=width-self.rightInset;
        if (x<self.buttonWidth/2) x=self.buttonWidth/2+8;
        CurtainButton *button=[[CurtainButton alloc] initWithFrame:NSMakeRect(x-self.buttonWidth/2-10,y-self.barHeight/2-1,self.buttonWidth+20,self.barHeight+2)];
        button.tag=1;
        button.bordered=NO;
        button.imagePosition=NSImageOnly;
        button.imageScaling=NSImageScaleNone;
        button.image=eyeImage(self.pose,0,YES);
        button.accessibilityLabel=@"Occulter";
        button.target=self;
        button.action=@selector(clicked:);
        [button sendActionOn:NSEventMaskLeftMouseDown];
        [root addSubview:button];
        NSTextField *clock=[self clockFieldInBounds:root.bounds after:NSMaxX(button.frame) centerY:y];
        [root addSubview:clock];
        button.autoresizingMask=clock.autoresizingMask=NSViewMinXMargin|NSViewMinYMargin;
        if (self.blanking) for (NSView *v in root.subviews) v.hidden=YES;
        [w orderFrontRegardless];
        [w display];
        [next addObject:w];
    }
    for (NSWindow *w in self.windows) [w orderOut:nil];
    self.windows=next;
}
- (void)configureClock {
    [self measureBar];
    [self tickClock];
}
- (void)scheduleClock {
    [self.clockTimer invalidate];
    BOOL animate=self.clock.analog || self.clock.flash ||
        [self.clock.preferences[@"ShowSeconds"] boolValue];
    double cadence=animate?1.:60.;
    double stamp=NSDate.date.timeIntervalSince1970;
    NSDate *boundary=[NSDate dateWithTimeIntervalSince1970:(floor(stamp/cadence)+1)*cadence+.01];
    __weak PrivacyCover *owner=self;
    self.clockTimer=[[NSTimer alloc] initWithFireDate:boundary interval:cadence
        repeats:YES block:^(NSTimer *timer){ [owner tickClock]; }];
    self.clockTimer.tolerance=animate?.025:.25;
    [NSRunLoop.mainRunLoop addTimer:self.clockTimer forMode:NSRunLoopCommonModes];
}
- (void)show {
    [self configureClock];
    for (NSString *name in @[NSCurrentLocaleDidChangeNotification,NSSystemTimeZoneDidChangeNotification,
        NSSystemClockDidChangeNotification,@"ControlCenterClockDateFormatterChangedNotification"])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshClock:) name:name object:nil];
    [self scheduleClock];
    self.previous=NSWorkspace.sharedWorkspace.frontmostApplication;
    self.savedOptions=NSApp.presentationOptions;
    // Reuse a prebuilt single-screen curtain only while it still fits.
    if (self.windows.count!=1 || NSScreen.screens.count!=1 ||
        !NSEqualRects(self.windows.firstObject.frame,NSScreen.screens.firstObject.frame))
        [self layout];
    [NSApp activateIgnoringOtherApps:YES];
    NSApp.presentationOptions=NSApplicationPresentationHideDock | NSApplicationPresentationHideMenuBar |
        NSApplicationPresentationDisableProcessSwitching;
    [self.windows.firstObject makeKeyAndOrderFront:nil];
}
- (void)restoreMenu {
    NSApp.presentationOptions=self.savedOptions;
}
- (void)reactivatePrevious {
    if (NSApp.active && self.previous && self.previous.processIdentifier!=getpid())
        [self.previous activateWithOptions:0];
}
- (void)concealControls {
    if (self.blanking) return;
    self.blanking=YES;
    [self.motion invalidate];
    if (self.windows.count) {
        CGDirectDisplayID d=CGMainDisplayID();
        if (CGDisplayHideCursor(d)==kCGErrorSuccess) self.hiddenCursorDisplay=d;
    }
    for (NSWindow *w in self.windows) {
        for (NSView *v in w.contentView.subviews) v.hidden=YES;
        [w display];
    }
}
- (void)prepareForBlackout {
    [self concealControls];
    for (NSWindow *w in self.windows) w.level=NSScreenSaverWindowLevel;
}
- (void)restoreCursor {
    if (self.hiddenCursorDisplay) CGDisplayShowCursor(self.hiddenCursorDisplay);
    self.hiddenCursorDisplay=0;
}
- (void)cancelBlackout {
    self.busy=NO;
    if (!self.blanking) return;
    [self restoreCursor];
    self.blanking=NO;
    self.peekStarted=NO;
    [self layout];
    [NSApp activateIgnoringOtherApps:YES];
    NSApp.presentationOptions=NSApplicationPresentationHideDock | NSApplicationPresentationHideMenuBar |
        NSApplicationPresentationDisableProcessSwitching;
    [self.windows.firstObject makeKeyAndOrderFront:nil];
}
- (void)hide {
    [self.motion invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self.clockTimer invalidate];
    self.openMenu=nil;
    if (!self.blanking) { [self restoreMenu]; [self reactivatePrevious]; }
    [self restoreCursor];
    self.blanking=NO;
    [self discard];
    self.previous=nil;
}
@end
