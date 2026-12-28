// Test presentation and action routing without a live status item or app delegate.
#import "Session/AwakeSession.h"
#import "status-menu-fixture.h"

@interface TestItem : NSObject
@property NSButton *button;
@end
@implementation TestItem
@end

// Simulate two independently laid-out menus without opening a popup or
// depending on the host OS's particular state-column behavior.
static void checkLiveTitleOrigins(NSMenu *menu, NSMenu *durations) {
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,240,100)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    NSView *content=window.contentView;
    NSView *row=[[NSView alloc] initWithFrame:NSMakeRect(3,0,237,22)];
    [content addSubview:row];
    NSTextField *parent=[NSTextField labelWithString:menu.itemArray.firstObject.title];
    NSTextField *child=[NSTextField labelWithString:durations.itemArray.firstObject.title];
    [content addSubview:parent];
    [content addSubview:child];
    [child setFrameOrigin:NSMakePoint(25,30)];
    for (NSNumber *origin in @[@15,@25,@34,@25,@15]) {
        [parent setFrameOrigin:NSMakePoint(origin.doubleValue,60)];
        assert(menuTitleLabelX(menu,row,YES)==origin.doubleValue-3);
        assert(menuTitleLabelX(durations,row,NO)==22);
    }
    parent.hidden=YES;
    assert(menuTitleLabelX(menu,row,NO)==menuLayout().plainInset-2);

    // Reproduce a custom row that loses width when the state column
    // appears. Offset its container so window and row coordinates differ.
    ShortcutRow *shortcut=[ShortcutRow new];
    [shortcut configure:@"Hide Screen" keys:@"⌃⌥⌘S"];
    shortcut.menuFocused=YES;
    [row addSubview:shortcut];
    for (NSNumber *width in @[@237,@227,@227,@237]) {
        shortcut.frame=NSMakeRect(0,0,width.doubleValue,22);
        [shortcut viewWillDraw];
        NSRect highlight=[shortcut convertRect:shortcut.selection.frame toView:content];
        NSRect detail=[shortcut convertRect:shortcut.detailLabel.frame toView:content];
        assert(NSMaxX(highlight)==NSMaxX(content.bounds)-5);
        assert(NSMaxX(detail)-2==NSMaxX(content.bounds)-menuLayout().trailingInset);
        assert(NSWidth(shortcut.frame)==237 && NSHeight(shortcut.frame)==22);
    }
}

@interface MenuTest : NSObject <StatusMenuDelegate>
@end
@implementation MenuTest {
    StatusMenuState state;
    StatusMenuWarning warning;
    NSInteger delay;
    unsigned toggles,hides,settings,about;
}
- (StatusMenuState)statusMenuState { return state; }
- (StatusMenuWarning)statusMenuWarning { return warning; }
- (NSString *)statusMenuShortcut { return @"⌃⌥⌘S"; }
- (void)toggleAwake { toggles++; }
- (void)selectDelay:(NSInteger)value { delay=value; }
- (void)toggle:(id)sender { hides++; }
- (void)restartToUpdate:(id)sender { abort(); }
- (void)showAbout:(id)sender { about++; }
- (void)showSettings:(id)sender { settings++; }
- (void)run {
    TestItem *item=[TestItem new];
    item.button=[NSButton new];
    AwakeSession *session=[AwakeSession new];
    StatusMenu *status=[[StatusMenu alloc] initWithItem:(id)item session:session delegate:self];
    NSMenu *menu=status.menu;
    NSMenuItem *awake=[menu itemWithTitle:@"Stay Awake"];
    NSMenuItem *automatic=[menu itemWithTitle:@"Hide Screen After"];
    NSMenuItem *hide=[menu itemWithTitle:@"Hide Screen"];
    NSMenuItem *preferences=[menu itemWithTitle:@"Settings…"];
    NSMenuItem *info=[menu itemWithTitle:@"About Occulter…"];
    NSMenuItem *quit=[menu itemWithTitle:@"Quit"];
    state.idleRemaining=INFINITY;
    [status sessionChanged];
    assert(menu.delegate==status && quit.target==NSApp && quit.enabled);
    assert([item.button.image.accessibilityDescription isEqual:@"Occulter, Stay Awake is off"]);
    assert([((ShortcutRow *)hide.view).keys isEqual:@"⌃⌥⌘S"]);
    ShortcutRow *shortcut=(ShortcutRow *)hide.view,*version=(ShortcutRow *)info.view;
    UntilRow *until=(UntilRow *)[awake.submenu itemWithTitle:@"Until"].view;
    checkLiveTitleOrigins(menu,awake.submenu);
    [status menuWillOpen:menu];
    assert(!awake.offStateImage && menuTitleLabelX(menu,shortcut,shortcut.hadMark)==menuLayout().plainInset-2);
    state.temporaryAwake=YES;
    [status refresh];
    assert(awake.state && !awake.offStateImage && menuTitleLabelX(menu,shortcut,shortcut.hadMark)==menuLayout().markedInset-2);
    state.temporaryAwake=NO;
    [status refresh];
    assert(!awake.state && !awake.offStateImage && shortcut.hadMark && version.hadMark);
    [shortcut viewWillDraw];
    assert(NSMinX(shortcut.titleLabel.frame)==menuLayout().markedInset-2);
    [status menuDidClose:menu];
    [status menuWillOpen:menu];
    assert(!awake.offStateImage && menuTitleLabelX(menu,shortcut,shortcut.hadMark)==menuLayout().plainInset-2);
    [status menu:menu willHighlightItem:hide];
    [shortcut viewWillDraw];
    assert(!shortcut.selection.hidden && shortcut.selection.emphasized);
    assert(shortcut.selection.material==NSVisualEffectMaterialSelection);
    assert(shortcut.selection.material==until.selection.material);
    assert(shortcut.selection.blendingMode==until.selection.blendingMode);
    [status menu:menu willHighlightItem:info];
    [shortcut viewWillDraw];
    [version viewWillDraw];
    assert(shortcut.selection.hidden && !version.selection.hidden);
    [status menu:menu willHighlightItem:preferences];
    assert(!shortcut.menuFocused && !version.menuFocused);
    [status menu:menu willHighlightItem:info];
    [status menuDidClose:menu];
    assert(!version.menuFocused);
    assert([hide.view accessibilityPerformPress] && hides==1);
    assert([info.view accessibilityPerformPress] && about==1);
    chooseMenuItem(preferences);
    [status toggleParent:awake];
    assert(settings==1 && toggles==1);

    state.temporaryAwake=state.covered=state.requiresAuth=YES;
    warning=RestoringDisplay;
    [status refresh];
    NSMenuItem *message=[menu itemWithTitle:@"Restoring screen…"];
    assert(message && !message.hidden && !message.enabled);
    assert(!quit.enabled && !info.enabled && !preferences.enabled && !automatic.enabled);
    assert(![info.view accessibilityPerformPress] && about==1);
    assert(awake.state && [awake.accessibilityValue isEqual:@"While Hidden"]);
    for (NSMenuItem *choice in awake.submenu.itemArray) assert(!choice.state);

    state.temporaryAwake=state.covered=state.requiresAuth=NO;
    state.powerEnabled=YES;
    warning=NoMenuWarning;
    [session select:30];
    [status sessionChanged];
    assert(message.hidden && quit.enabled && automatic.enabled && info.enabled && preferences.enabled);
    chooseMenuItem([automatic.submenu itemWithTag:10]);
    assert(delay==10);
    NSMenuItem *walking=[automatic.submenu itemWithTitle:@"Walking Away"];
    assert(walking.enabled);
    chooseMenuItem(walking);
    assert(delay==HideWalkingAway);
    [session selectDelay:delay];
    [status refresh];
    assert(walking.state && automatic.state && ![automatic.submenu itemWithTag:0].state);
    [status toggleParent:automatic];
    assert(!delay);
    [session selectDelay:0];
    assert(status.revealLevel==1);
    [status finishReveal];
    assert([item.button.image.accessibilityDescription isEqual:@"Occulter, Stay Awake is on"]);
    [status menuWillOpen:menu];
    assert(status.countdownTimer.valid && [status.countdown.stringValue isEqual:@"30m"]);
    assert(![status.countdown hitTest:NSZeroPoint]);
    state.paused=YES;
    [status pause];
    assert(!status.countdownTimer);
    [status toggleParent:awake];
    chooseMenuItem([awake.submenu itemWithTag:5]);
    assert(toggles==1 && session.choice==30);
    [status menuDidClose:menu];
    [session stop];
}
@end
int main(void) { @autoreleasepool {
    [OcculterApplication sharedApplication];
    [[MenuTest new] run];
    puts("Status icon, temporary Stay Awake, menu actions, protected controls and pause passed");
}}
