#pragma once
#import <Cocoa/Cocoa.h>

typedef struct {
    CGFloat height, firstCenter;
    CGFloat plainInset, markedInset, trailingInset, countdownInset;
    BOOL compact;
} MenuLayout;

MenuLayout measuredMenuLayout(NSSize plain,NSSize marked,NSSize pair);
MenuLayout menuLayout(void);
CGFloat menuTitleLabelX(NSMenu *menu,NSView *row,BOOL hadMark);
NSColor *menuDetailColor(void);
NSVisualEffectView *menuSelectionView(void);
