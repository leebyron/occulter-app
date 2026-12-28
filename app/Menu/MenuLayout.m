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

CGFloat menuTitleInset(NSMenu *menu) {
    for (NSMenuItem *item in menu.itemArray)
        if (!item.hidden && item.state!=NSControlStateValueOff) return menuLayout().markedInset;
    return menuLayout().plainInset;
}

NSColor *menuDetailColor(void) {
    return menuLayout().compact?NSColor.secondaryLabelColor:NSColor.tertiaryLabelColor;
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
