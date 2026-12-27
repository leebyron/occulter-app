#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <ApplicationServices/ApplicationServices.h>
#include <assert.h>
static BOOL trusted;
static int trustReads,prompts;
#define AXIsProcessTrusted() (trustReads++, trusted)
#define AXIsProcessTrustedWithOptions(options) (prompts++,false)
#import "Input/AccessibilityPermission.m"
#import "Settings/AccessibilityGuide.m"
#import "Settings/InputBlockingSettings.m"
#import "Settings/Settings.m"

#import "shortcut-fixture.h"

@interface TestDragSession : NSObject
@property BOOL animatesToStartingPositionsOnCancelOrFail;
@end
@implementation TestDragSession
@end

@interface TestStatusItem : NSObject
@property(strong) NSMenu *menu;
@property(strong) NSButton *button;
@end
@implementation TestStatusItem
@end

@interface TestBlocking : InputBlockingSettings {
@public
    BOOL openFailed,lostFocus;
    int opens;
}
@end
@implementation TestBlocking
- (BOOL)guideLostFocus { return lostFocus; }
- (BOOL)openAccessibility { opens++; return !openFailed; }
- (NSRect)permissionWindowFrame { return NSZeroRect; }
- (void)toggle:(BOOL)enabled {
    blockInput.state=enabled;
    assert([blockInput sendAction:blockInput.action to:blockInput.target]);
}
- (void)expire { settingsDeadline=0; }
- (void)trackWindow { trackedWindow=42; }
- (AccessibilityGuide *)panel { return guide; }
- (BOOL)tracking { return accessTimer.valid; }
- (BOOL)closing { return deferredClose.valid; }
@end

@interface GuideTest : OcculterSettings
@end
@implementation GuideTest {
    TestBlocking *rowSettings;
    int closes;
}
- (InputBlockingSettings *)newBlockingSettings {
    rowSettings=[TestBlocking new];
    return rowSettings;
}
- (void)close { closes++; [super close]; }
- (void)testLaunch {
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:settingsShownVersionsKey];
    self.shortcut=[TestShortcutSelection new];
    [self buildPopover];
    popover.animates=NO;
    TestStatusItem *anchor=[TestStatusItem new];
    anchor.button=[NSButton new];
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(400,500,24,24)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.contentView=anchor.button;
    [window orderFront:nil];
    NSStatusItem *item=(id)anchor;
    NSMenu *menu=[NSMenu new];
    item.menu=menu;
    [self showFrom:item onFirstLaunchOfSchema:1];
    assert(popover.shown);
    assert(popover.behavior==NSPopoverBehaviorApplicationDefined);
    assert(!item.menu);
    [self dismissForOutsideClick:nil];
    awaitingBluetooth=YES;
    [self finishBluetoothPrompt];
    [rowSettings toggle:YES];
    [rowSettings trackWindow];
    rowSettings->lostFocus=YES;
    [rowSettings checkAccess];
    assert(!rowSettings.panel && !rowSettings.tracking && !closes);
    assert(popover.shown && popover.behavior==NSPopoverBehaviorApplicationDefined);
    [item.button sendAction:item.button.action to:item.button.target];
    assert(!popover.shown && item.menu==menu);
    [self showFrom:item onFirstLaunchOfSchema:1];
    assert(!popover.shown);
    [self showFrom:item];
    assert(popover.shown && popover.behavior==NSPopoverBehaviorTransient);
    [self dismissForOutsideClick:nil];
    assert(!popover.shown);
    [self showFrom:item onFirstLaunchOfSchema:2];
    assert(popover.shown && popover.behavior==NSPopoverBehaviorApplicationDefined);
    [popover.contentViewController cancelOperation:nil];
    assert(!popover.shown);
    [self showFrom:item onFirstLaunchOfSchema:1];
    assert(!popover.shown);
    for (NSString *release in @[@"0.123",@"0.124"]) {
        [defaults setObject:@[@"0.122",release] forKey:settingsShownVersionsKey];
        [self showFrom:item onFirstLaunchOfSchema:1];
        assert(!popover.shown);
        [self showFrom:item onFirstLaunchOfSchema:2];
        assert(popover.shown);
        [self close];
    }
    [defaults setObject:@[@"0.122"] forKey:settingsShownVersionsKey];
    [self showFrom:item onFirstLaunchOfSchema:1];
    assert(popover.shown);
    [self close];
    assert(([[defaults stringArrayForKey:settingsShownVersionsKey] isEqual:@[@"0.122",@"schema-1"]]));
    [window orderOut:nil];
    [defaults removeObjectForKey:settingsShownVersionsKey];
}
- (void)run {
    self.shortcut=[TestShortcutSelection new];
    [self buildPopover];
    NSTextField *blockLabel=(id)blocking.views[0], *accessHint=(id)blocking.views[1];
    NSSwitch *blockInput=(id)blocking.views[2];
    [blocking refresh];
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    assert(!trustReads && !prompts && !rowSettings->opens);
    assert(!blockInput.toolTip && accessHint.hidden);
    CGFloat titleOffset=NSMidY(blockLabel.frame)-NSMidY(blockInput.frame);
    [rowSettings toggle:YES];
    assert(rowSettings.panel && rowSettings.tracking);
    assert(rowSettings.panel.level==NSFloatingWindowLevel);
    assert(blockInput.state && !InputBlocker.requested);
    assert(popover.behavior==NSPopoverBehaviorApplicationDefined);
    OcculterDragRow *row=rowSettings.panel.contentView.subviews.firstObject;
    NSButton *closeButton=rowSettings.panel.contentView.subviews.lastObject;
    NSTextField *detail=rowSettings.panel.contentView.subviews[2];
    assert(NSMidX(closeButton.frame)+11==NSMaxX(row.frame));
    assert([closeButton.contentTintColor isEqual:NSColor.tertiaryLabelColor]);
    assert(NSMinX(closeButton.frame)-NSMaxX(detail.frame)>=8);
    assert([detail.cell cellSizeForBounds:NSMakeRect(0,0,NSWidth(detail.frame),1000)].height<=NSHeight(detail.frame));
    assert([row hitTest:NSMakePoint(NSMidX(row.frame),NSMidY(row.frame))]==row);
    NSURL *url=[row appDragItem].item;
    assert(url.isFileURL && [url isEqual:NSBundle.mainBundle.bundleURL]);
    NSView *source=row.subviews.firstObject;
    assert(source.shadow && source.shadow.shadowColor.alphaComponent>.2);
    TestDragSession *drag=[TestDragSession new];
    drag.animatesToStartingPositionsOnCancelOrFail=YES;
    NSPoint pickup=[row.window convertPointToScreen:NSMakePoint(120,100)];
    NSPoint drop=NSMakePoint(pickup.x+35,pickup.y-50);
    [row draggingSession:(id)drag willBeginAtPoint:pickup];
    assert(!drag.animatesToStartingPositionsOnCancelOrFail);
    NSWindow *preview=source.window;
    assert(preview!=row.window && preview.ignoresMouseEvents && preview.parentWindow==row.window);
    NSPoint origin=preview.frame.origin;
    [row draggingSession:(id)drag movedToPoint:drop];
    assert(NSEqualPoints(preview.frame.origin,NSMakePoint(origin.x+35,origin.y-50)));
    assert(source.alphaValue==1 && source.shadow);
    [row draggingSession:(id)drag endedAtPoint:drop operation:NSDragOperationNone];
    assert(!preview.parentWindow && !preview.visible);
    assert(row.subviews.firstObject==source && source.alphaValue==1 && source.shadow);
    [row draggingSession:(id)drag willBeginAtPoint:pickup];
    [row draggingSession:(id)drag endedAtPoint:drop operation:NSDragOperationCopy];
    assert(row.subviews.firstObject==source && !row.window.childWindows.count);
    [row mouseEntered:[NSEvent new]];
    CALayer *card=source.layer;
    assert(![card animationForKey:@"float"]);
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        assert(card.transform.m42==4);
        [row mouseExited:[NSEvent new]];
        CAAnimationGroup *floating=(CAAnimationGroup *)[card animationForKey:@"float"];
        NSArray *keys=[floating.animations valueForKey:@"keyPath"];
        assert(![keys containsObject:@"shadowOpacity"]);
        assert([keys containsObject:@"shadowRadius"] && [keys containsObject:@"shadowOffset"]);
        assert(shadowBlur(4)>shadowBlur(0) && shadowOffset(4).height<shadowOffset(0).height);
    }
    [rowSettings checkAccess]; // A cold System Settings launch can take time.
    assert(rowSettings.panel && !closes);
    [rowSettings expire];
    [rowSettings checkAccess];
    assert(!rowSettings.tracking && !blockInput.state && !rowSettings.panel && !closes);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.35]];
    assert(!closes && !self.awaitingAccess && !InputBlocker.requested);
    assert(popover.behavior==NSPopoverBehaviorTransient);

    [rowSettings toggle:YES];
    [rowSettings cancelGuide:nil];
    assert(!blockInput.state && !rowSettings.tracking);
    [rowSettings toggle:YES]; // A retry must keep the popover open.
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.35]];
    assert(!closes && rowSettings.panel && rowSettings.tracking);
    trusted=YES;
    [rowSettings checkAccess];
    assert(InputBlocker.requested && !rowSettings.tracking && blockInput.state);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.35]];
    assert(!closes && !rowSettings.panel);
    [rowSettings toggle:NO];
    [rowSettings toggle:YES];
    assert(rowSettings->opens==3 && !rowSettings.panel && InputBlocker.requested);
    trusted=NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    assert(!blockInput.state && hint.hidden && InputBlocker.requested);
    assert(!accessHint.hidden && NSMaxY(accessHint.frame)<=NSMinY(blockLabel.frame));
    assert(NSMaxX(accessHint.frame)<NSMinX(blockInput.frame));
    assert(accessHint.intrinsicContentSize.width<=NSWidth(accessHint.frame));
    [self message:@"Shortcut unavailable"];
    assert(!accessHint.hidden && NSMaxY(accessHint.frame)<=NSMinY(blockLabel.frame));
    [self message:nil];

    trusted=YES;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    assert(blockInput.state && hint.hidden && accessHint.hidden);
    assert(NSMidY(blockLabel.frame)-NSMidY(blockInput.frame)==titleOffset);
    trusted=NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    assert(!blockInput.state && hint.hidden && InputBlocker.requested);
    [rowSettings toggle:YES];
    assert(rowSettings.panel && rowSettings.tracking && accessHint.hidden);
    [rowSettings cancelGuide:nil];
    assert(!accessHint.hidden && !blockInput.state);
    [rowSettings toggle:YES];
    [rowSettings toggle:NO];
    assert(accessHint.hidden);
    assert(!rowSettings.panel && !InputBlocker.requested);
    trusted=YES;
    int before=trustReads;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    assert(trustReads==before);
    assert(!blockInput.state && !InputBlocker.requested);
    trusted=NO;
    rowSettings->openFailed=YES;
    [rowSettings toggle:YES];
    assert(!rowSettings.panel && !rowSettings.tracking && !blockInput.state && !InputBlocker.requested);
    rowSettings->openFailed=NO;
    TestStatusItem *item=[TestStatusItem new];
    NSMenu *original=[NSMenu new];
    item.menu=original;
    item.button=[NSButton new];
    statusItem=(id)item;
    [self popoverWillShow:[NSNotification notificationWithName:NSPopoverWillShowNotification object:popover]];
    assert(!item.menu && item.button.target==self);
    [rowSettings toggle:YES];
    assert([item.button sendAction:item.button.action to:item.button.target]);
    assert(!rowSettings.panel && !blockInput.state && rowSettings.closing && !item.menu);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.36]];
    [self popoverDidClose:[NSNotification notificationWithName:NSPopoverDidCloseNotification object:popover]];
    assert(item.menu==original && !item.button.action && !savedMenu);
    closes=0;
    [rowSettings toggle:YES];
    [rowSettings trackWindow];
    [rowSettings checkAccess];
    assert(rowSettings.panel && !closes);
    rowSettings->lostFocus=YES;
    [rowSettings checkAccess];
    rowSettings->lostFocus=NO;
    assert(closes==1 && !rowSettings.panel && !blockInput.state && rowSettings.closing && !rowSettings.tracking);
    assert(popover.behavior==NSPopoverBehaviorApplicationDefined);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.36]];
    assert(!rowSettings.closing && popover.behavior==NSPopoverBehaviorTransient);
    [rowSettings toggle:YES];
    assert(![self popoverShouldClose:popover]);
    assert(!rowSettings.panel && !blockInput.state && rowSettings.closing && !rowSettings.tracking);
    assert(![self popoverShouldClose:popover]);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.36]];
    assert(!rowSettings.closing && [self popoverShouldClose:popover]);
    [rowSettings toggle:YES];
    assert(![self popoverShouldClose:popover]);
    [rowSettings toggle:YES];
    assert(!rowSettings.closing && rowSettings.panel && blockInput.state);
    trusted=YES;
    assert([self popoverShouldClose:popover]);
    assert(InputBlocker.requested && !rowSettings.panel && blockInput.state);
    [rowSettings toggle:NO];
    trusted=NO;
    [rowSettings toggle:YES];
    [self popoverWillClose:[NSNotification notificationWithName:NSPopoverWillCloseNotification object:popover]];
    assert(!self.awaitingAccess && !blockInput.state && !rowSettings.tracking && !prompts);
}
@end
static void testPermissionObservation(void) {
    trusted=NO;
    AccessibilityPermission *permission=[AccessibilityPermission new];
    __block int reports=0;
    __block BOOL last=YES;
    [permission startObserving:^(BOOL granted){ reports++; last=granted; }];
    assert(reports==1 && !last);
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    assert(reports==1);

    // A system-wide hint can arrive twice before the actual grant settles.
    NSNotification *change=[NSNotification notificationWithName:accessibilityChanged object:nil];
    [permission accessibilityChanged:change];
    [permission accessibilityChanged:change];
    trusted=YES;
    assert(AccessibilityPermission.granted && reports==1);
    int reads=trustReads;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.4]];
    assert(trustReads==reads+1 && reports==2 && last);

    trusted=NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    assert(reports==3 && !last);
    [permission accessibilityChanged:change];
    [permission stopObserving];
    trusted=YES;
    reads=trustReads;
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.4]];
    assert(reports==3 && trustReads==reads && !prompts);
}
int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    NSRect visible=NSMakeRect(-1700,0,1700,1000);
    NSRect window=NSMakeRect(-1400,240,736,625);
    NSRect panel=guideFrame(window,visible);
    assert(NSMaxY(panel)==NSMinY(window)+48 && NSMaxX(panel)==NSMaxX(window));
    assert(NSEqualRects(NSOffsetRect(panel,20,10),guideFrame(NSOffsetRect(window,20,10),visible)));
    assert(NSContainsRect(visible,guideFrame(NSMakeRect(-500,8,736,625),visible)));
    [[GuideTest new] run];
    trusted=NO;
    [[GuideTest new] testLaunch];
    testPermissionObservation();
    puts("Permission observation, prompt-free checks, guide cancellation, retry and grant passed");
}}
