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
        layout=measuredMenuLayout(plain,marked,probe.size);
    });
    return layout;
}

// Menu items don't expose a title rect. Match an actual native label in
// this menu's window, without relying on private classes or view indices.
static NSTextField *nativeTitle(NSView *view,NSMenu *menu) {
    if (!view || view.hidden || view.enclosingMenuItem.view==view) return nil;
    if ([view isKindOfClass:NSTextField.class]) {
        NSTextField *label=(NSTextField *)view;
        NSMenuItem *item=[menu itemWithTitle:label.stringValue];
        if (item && !item.view && !item.hidden && item.title.length && NSWidth(label.bounds)>0)
            return label;
    }
    for (NSView *child in view.subviews) {
        NSTextField *label=nativeTitle(child,menu);
        if (label) return label;
    }
    return nil;
}

CGFloat menuTitleLabelX(NSMenu *menu,NSView *row,BOOL hadMark) {
    NSTextField *label=nativeTitle(row.window.contentView,menu);
    if (label) {
        CGFloat x=NSMinX([label convertRect:label.bounds toView:row]);
        if (x>=0 && x<NSWidth(row.bounds)) return x;
    }
    // Before attachment, or if AppKit draws titles without text fields,
    // estimate the column and subtract the label's two points of padding.
    if (hadMark) return menuLayout().markedInset-2;
    for (NSMenuItem *item in menu.itemArray)
        if (!item.hidden && item.state!=NSControlStateValueOff) return menuLayout().markedInset-2;
    return menuLayout().plainInset-2;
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
