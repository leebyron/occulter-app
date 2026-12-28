#import "Menu/MenuLayout.h"

MenuLayout measuredMenuLayout(NSSize plain,NSSize marked,NSSize pair) {
    MenuLayout layout;
    layout.height=pair.height-marked.height;
    layout.firstCenter=marked.height/2;
    // AppKit doesn't publish title or shortcut rects. Ventura's 22pt
    // rows have a 24pt marked inset, versus 30pt on 24pt rows.
    layout.compact=layout.height<24;
    layout.markedInset=layout.compact?24:30;
    layout.trailingInset=layout.compact?13:18;
    // The overlay uses the whole window. Keep the digits clear of the
    // disclosure arrow even on Ventura, where shortcut margins are smaller.
    layout.countdownInset=33;
    // Some menus reserve the state column even with no checkmark.
    layout.plainInset=marked.width==plain.width?layout.markedInset:
        layout.compact?layout.markedInset-(marked.width-plain.width):16;
    return layout;
}

static NSImage *emptyStateImage;

MenuLayout menuLayout(void) {
    static MenuLayout layout;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Measure a separate menu before tracking. A long title avoids the
        // minimum width, and a second row cancels the outer menu padding.
        NSMenu *probe=[NSMenu new];
        NSString *title=@"Hide Screen After Hide Screen After";
        NSMenuItem *item=[probe addItemWithTitle:title action:nil keyEquivalent:@""];
        NSSize plain=probe.size;
        item.state=NSControlStateValueOn;
        NSSize marked=probe.size;
        [probe addItemWithTitle:title action:nil keyEquivalent:@""];
        NSSize pair=probe.size;
        layout=measuredMenuLayout(plain,marked,pair);
        // A checkmark symbol's nominal size differs from its menu width.
        // Measure the extra width of an oversized blank image to find the
        // image size that reserves exactly the native checkmark column.
        if (marked.width>plain.width) {
            item.state=NSControlStateValueOff;
            item.offStateImage=[[NSImage alloc] initWithSize:NSMakeSize(24,1)];
            CGFloat width=24-(probe.size.width-pair.width);
            if (width>0) emptyStateImage=[[NSImage alloc] initWithSize:NSMakeSize(width,1)];
        }
    });
    return layout;
}

static BOOL hasVisibleMark(NSMenu *menu) {
    for (NSMenuItem *item in menu.itemArray)
        if (!item.hidden && item.state!=NSControlStateValueOff) return YES;
    return NO;
}

// Some menus shrink immediately when the last check disappears, others
// only on reopening. Keep both native and custom titles in place for the
// remainder of tracking, without changing any item's actual checked state.
void reserveMenuStateColumn(NSMenu *menu) {
    NSMenuItem *first=menu.itemArray.firstObject;
    if (!first.offStateImage && hasVisibleMark(menu)) {
        menuLayout();
        first.offStateImage=emptyStateImage;
    }
}

CGFloat menuTitleInset(NSMenu *menu) {
    return menu.itemArray.firstObject.offStateImage || hasVisibleMark(menu)
        ?menuLayout().markedInset:menuLayout().plainInset;
}

NSColor *menuDetailColor(void) {
    // Ventura's native key equivalents share the disabled text tone.
    // Only borrow the color. The controls remain enabled.
    return NSColor.disabledControlTextColor;
}

// AppKit recommends selection material for menu highlights. Blend against
// the menu itself so accent and appearance changes follow the system.
NSVisualEffectView *menuSelectionView(void) {
    NSVisualEffectView *selection=[[NSVisualEffectView alloc] initWithFrame:NSZeroRect];
    selection.material=NSVisualEffectMaterialSelection;
    selection.blendingMode=NSVisualEffectBlendingModeWithinWindow;
    selection.state=NSVisualEffectStateActive;
    selection.emphasized=YES;
    selection.hidden=YES;
    selection.wantsLayer=YES;
    selection.layer.cornerRadius=menuLayout().compact?4:8;
    selection.layer.cornerCurve=kCACornerCurveContinuous;
    selection.layer.masksToBounds=YES;
    return selection;
}
