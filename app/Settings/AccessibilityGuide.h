#pragma once
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

// Drag the running bundle, even when another build is installed or registered.
@interface OcculterDragRow : NSView <NSDraggingSource>
@end
// Light from above casts a wider, lower shadow as the card lifts.
static CGFloat shadowBlur(CGFloat lift) { return 2+lift*.8; }
static CGSize shadowOffset(CGFloat lift) { return CGSizeMake(0,-1-lift*1.15); }

@implementation OcculterDragRow {
    NSView *card;
    NSPanel *dragPanel;
    NSPoint grabOffset;
    BOOL hovered,held;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.wantsLayer=YES;
    card=[[NSView alloc] initWithFrame:NSInsetRect(self.bounds,12,12)];
    card.wantsLayer=YES;
    card.layer.cornerRadius=10;
    card.layer.cornerCurve=kCACornerCurveContinuous;
    card.clipsToBounds=NO;
    card.layer.masksToBounds=NO;
    CGPathRef path=CGPathCreateWithRoundedRect(card.bounds,10,10,NULL);
    card.layer.shadowPath=path;
    CGPathRelease(path);
    // AppKit resets the backing layer's shadow opacity when attaching the
    // view. Give the view its shadow, then animate only blur and offset.
    NSShadow *shadow=[NSShadow new];
    shadow.shadowColor=[NSColor.blackColor colorWithAlphaComponent:.25];
    shadow.shadowBlurRadius=shadowBlur(0);
    shadow.shadowOffset=shadowOffset(0);
    card.shadow=shadow;
    [self addSubview:card];
    NSImageView *icon=[NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.imageScaling=NSImageScaleProportionallyUpOrDown;
    icon.frame=NSMakeRect(8,8,24,24);
    [card addSubview:icon];
    NSTextField *name=[NSTextField labelWithString:@"Occulter.app"];
    name.frame=NSMakeRect(38,11,400,18);
    [card addSubview:name];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect owner:self userInfo:nil]];
    return self;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *well=[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:18 yRadius:18];
    [[NSColor.blackColor colorWithAlphaComponent:.09] setFill];
    [well fill];
    card.layer.backgroundColor=NSColor.controlBackgroundColor.CGColor;
}
// Hit-test the stationary well. Moving the target with the card would make
// hovering at its edge alternate between enter and exit events.
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point]?self:nil; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.openHandCursor]; }
// Hover eases to the peak from the current presentation position. One
// animation group keeps the shadow, its blur and the card in phase.
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; [self updateLift]; }
- (void)updateLift {
    CALayer *layer=card.layer;
    BOOL animate=self.window && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    CGFloat peak=held?5:4;
    BOOL floating=!held && !hovered;
    CGFloat target=animate?peak:0;
    CALayer *visible=layer.presentationLayer?:layer;
    CGFloat start=visible.transform.m42;
    [layer removeAnimationForKey:@"lift"];
    [layer removeAnimationForKey:@"float"];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [layer setValue:@(target) forKeyPath:@"transform.translation.y"];
    layer.shadowRadius=shadowBlur(target);
    layer.shadowOffset=shadowOffset(target);
    [CATransaction commit];
    if (!animate) return;
    double duration=floating && start<1?1.35:.16;
    [self animateFrom:start to:target duration:duration delay:0 repeat:NO];
    if (floating) [self animateFrom:target to:0 duration:1.35 delay:duration repeat:YES];
}
- (void)animateFrom:(CGFloat)start to:(CGFloat)end duration:(double)duration delay:(double)delay repeat:(BOOL)repeat {
    CABasicAnimation *height=[CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
    height.fromValue=@(start);
    height.toValue=@(end);
    CABasicAnimation *blur=[CABasicAnimation animationWithKeyPath:@"shadowRadius"];
    blur.fromValue=@(shadowBlur(start));
    blur.toValue=@(shadowBlur(end));
    CABasicAnimation *offset=[CABasicAnimation animationWithKeyPath:@"shadowOffset"];
    offset.fromValue=[NSValue valueWithSize:shadowOffset(start)];
    offset.toValue=[NSValue valueWithSize:shadowOffset(end)];
    CAAnimationGroup *group=[CAAnimationGroup animation];
    NSArray *animations=@[height,blur,offset];
    for (CAAnimation *animation in animations) animation.duration=duration;
    group.animations=animations;
    group.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    group.duration=duration;
    group.beginTime=CACurrentMediaTime()+delay;
    group.autoreverses=repeat;
    if (repeat) group.repeatCount=HUGE_VALF;
    [card.layer addAnimation:group forKey:repeat?@"float":@"lift"];
}
- (void)mouseEntered:(NSEvent *)event { hovered=YES; [self updateLift]; }
- (void)mouseExited:(NSEvent *)event { hovered=NO; [self updateLift]; }
- (void)mouseDown:(NSEvent *)event { held=YES; [NSCursor.closedHandCursor set]; [self updateLift]; }
- (void)mouseUp:(NSEvent *)event { held=NO; [NSCursor.openHandCursor set]; [self updateLift]; }
// AppKit scales and fades its preview before reporting cancellation.
// Keep the original card and shadow in a click-through child panel so the
// file drag can cross window edges without swapping images or clipping.
- (NSRect)dragHome {
    NSRect frame=[self.window convertRectToScreen:[self convertRect:self.bounds toView:nil]];
    return NSInsetRect(frame,-12,-12);
}
- (void)draggingSession:(NSDraggingSession *)session willBeginAtPoint:(NSPoint)point {
    session.animatesToStartingPositionsOnCancelOrFail=NO;
    NSRect home=[self dragHome];
    grabOffset=NSMakePoint(point.x-home.origin.x,point.y-home.origin.y);
    dragPanel=[[NSPanel alloc] initWithContentRect:home
        styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    dragPanel.opaque=NO;
    dragPanel.backgroundColor=NSColor.clearColor;
    dragPanel.hasShadow=NO;
    dragPanel.ignoresMouseEvents=YES;
    dragPanel.hidesOnDeactivate=NO;
    dragPanel.animationBehavior=NSWindowAnimationBehaviorNone;
    [dragPanel.contentView addSubview:card];
    [card setFrameOrigin:NSMakePoint(24,24)];
    [self.window addChildWindow:dragPanel ordered:NSWindowAbove];
    [self updateLift];
}
- (void)draggingSession:(NSDraggingSession *)session movedToPoint:(NSPoint)point {
    [dragPanel setFrameOrigin:NSMakePoint(point.x-grabOffset.x,point.y-grabOffset.y)];
}
- (void)restoreCard {
    [self addSubview:card];
    card.frame=NSInsetRect(self.bounds,12,12);
    [dragPanel.parentWindow removeChildWindow:dragPanel];
    [dragPanel orderOut:nil];
    dragPanel=nil;
    held=NO;
    hovered=NSPointInRect([self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil],self.bounds);
    [self updateLift];
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)point operation:(NSDragOperation)operation {
    if (operation!=NSDragOperationNone || !self.window.visible ||
        NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [self restoreCard];
        return;
    }
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration=.18;
        context.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [self->dragPanel.animator setFrame:[self dragHome] display:YES];
    } completionHandler:^{ [self restoreCard]; }];
}
- (NSDraggingItem *)appDragItem {
    // Use NSURL as the writer so AppKit supplies both the file URL and
    // the Finder-compatible file list to the receiving application.
    return [[NSDraggingItem alloc] initWithPasteboardWriter:NSBundle.mainBundle.bundleURL];
}
- (void)mouseDragged:(NSEvent *)event {
    if (!held || dragPanel) return;
    NSDraggingItem *item=[self appDragItem];
    [item setDraggingFrame:card.frame contents:nil];
    [self beginDraggingSessionWithItems:@[item] event:event source:self];
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return NSDragOperationCopy|NSDragOperationLink|NSDragOperationGeneric;
}
@end

// WindowServer uses a top-left origin on the primary screen. Only inspect
// window bounds while waiting for permission, without capturing any pixels.
static NSRect settingsWindowFrame(CGWindowID *tracked) {
    pid_t pid=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.systempreferences"].firstObject.processIdentifier;
    if (!pid) return NSZeroRect;
    // After discovery follow just this window, including during a live drag.
    CGWindowListOption options=*tracked?kCGWindowListOptionIncludingWindow:
        kCGWindowListOptionOnScreenOnly|kCGWindowListExcludeDesktopElements;
    NSArray *windows=CFBridgingRelease(CGWindowListCopyWindowInfo(options,*tracked));
    *tracked=kCGNullWindowID;
    NSRect largest=NSZeroRect;
    for (NSDictionary *window in windows) {
        if ([window[(id)kCGWindowOwnerPID] intValue]!=pid || [window[(id)kCGWindowLayer] intValue]!=0) continue;
        if (![window[(id)kCGWindowIsOnscreen] boolValue]) continue;
        CGRect frame;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds],&frame)) continue;
        if (NSWidth(frame)*NSHeight(frame)>NSWidth(largest)*NSHeight(largest)) {
            largest=frame;
            *tracked=[window[(id)kCGWindowNumber] unsignedIntValue];
        }
    }
    if (NSIsEmptyRect(largest)) return NSZeroRect;
    largest.origin.y=NSMaxY(NSScreen.screens.firstObject.frame)-NSMaxY(largest);
    return largest;
}

// The app list is in the trailing pane, inset 20 pt from the window edge.
// Its contents are not available through AX until permission is granted.
static const NSRect guideBounds={{0,0},{508,154}};
static NSRect guideFrame(NSRect settings,NSRect visible) {
    CGFloat w=NSWidth(guideBounds),h=NSHeight(guideBounds);
    CGFloat x=NSMaxX(settings)-w;
    CGFloat y=NSMinY(settings)+48-h;
    return NSMakeRect(MAX(NSMinX(visible),MIN(x,NSMaxX(visible)-w)),
                      MAX(NSMinY(visible),MIN(y,NSMaxY(visible)-h)),w,h);
}

@interface AccessibilityGuide : NSPanel
- (instancetype)initWithTarget:(id)target cancel:(SEL)action;
- (void)positionBy:(NSRect)settings;
@end
@implementation AccessibilityGuide
- (instancetype)initWithTarget:(id)target cancel:(SEL)action {
    if (!(self=[super initWithContentRect:guideBounds styleMask:NSWindowStyleMaskNonactivatingPanel|NSWindowStyleMaskTitled|NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO])) return nil;
    self.level=NSFloatingWindowLevel;
    self.hidesOnDeactivate=NO;
    self.releasedWhenClosed=NO;
    self.collectionBehavior=NSWindowCollectionBehaviorMoveToActiveSpace|NSWindowCollectionBehaviorFullScreenAuxiliary;
    self.titleVisibility=NSWindowTitleHidden;
    self.titlebarAppearsTransparent=YES;
    self.movable=NO;
    self.hasShadow=YES;
    self.movableByWindowBackground=NO;
    NSVisualEffectView *pane=[NSVisualEffectView new];
    pane.material=NSVisualEffectMaterialPopover;
    pane.state=NSVisualEffectStateActive;
    self.contentView=pane;

    OcculterDragRow *row=[[OcculterDragRow alloc] initWithFrame:NSMakeRect(12,78,484,64)];
    row.accessibilityElement=YES;
    row.accessibilityRole=NSAccessibilityImageRole;
    row.accessibilityLabel=@"Drag Occulter.app to the app list";
    [pane addSubview:row];
    NSMenu *menu=[NSMenu new];
    [menu addItemWithTitle:@"Show in Finder" action:@selector(revealApp:) keyEquivalent:@""].target=self;
    row.menu=menu;
    NSTextField *instruction=[NSTextField labelWithString:@"Drag Occulter into the list above"];
    instruction.font=[NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    instruction.frame=NSMakeRect(22,51,432,18);
    [pane addSubview:instruction];
    NSTextField *detail=[NSTextField wrappingLabelWithString:@"While the screen is hidden, Occulter filters keystrokes, clicks, scrolling and pointer movement. It doesn’t record what you type."];
    detail.font=[NSFont systemFontOfSize:13];
    detail.textColor=NSColor.tertiaryLabelColor;
    detail.frame=NSMakeRect(22,10,434,38);
    [pane addSubview:detail];
    NSImage *closeIcon=[[NSImage imageWithSystemSymbolName:@"xmark.circle.fill" accessibilityDescription:@"Close"]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:22 weight:NSFontWeightRegular]];
    NSButton *cancel=[NSButton buttonWithImage:closeIcon target:target action:action];
    cancel.bordered=NO;
    cancel.contentTintColor=NSColor.tertiaryLabelColor;
    // The 22 pt circle is inset 5 pt inside the 32 pt hit target.
    cancel.frame=NSMakeRect(NSMaxX(row.frame)-27,23.5,32,32);
    [pane addSubview:cancel];
    return self;
}
- (void)revealApp:(id)sender {
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[NSBundle.mainBundle.bundleURL]];
}
- (void)positionBy:(NSRect)settings {
    NSScreen *screen=NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens)
        if (NSPointInRect(NSMakePoint(NSMidX(settings),NSMidY(settings)),candidate.frame)) { screen=candidate; break; }
    NSRect frame=guideFrame(settings,screen.visibleFrame);
    if (!NSEqualRects(frame,self.frame)) [self setFrame:frame display:YES];
    if (!self.visible) [self orderFrontRegardless];
}
@end
