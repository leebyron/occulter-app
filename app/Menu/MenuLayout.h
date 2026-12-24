#pragma once
#import <Cocoa/Cocoa.h>

// AppKit omits the checkmark column when no visible item has a mark.
static inline CGFloat menuTitleInset(NSMenu *menu) {
    for (NSMenuItem *item in menu.itemArray)
        if (!item.hidden && item.state!=NSControlStateValueOff) return 30;
    return 16;
}
