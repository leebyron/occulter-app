#import "Menu/MenuLayout.h"
#import "Menu/ShortcutRow.h"

@interface ShortcutRow ()
@property(copy) NSString *label;
@property(copy) NSString *keys;
@property NSVisualEffectView *selection;
@property NSTextField *titleLabel,*detailLabel;
@end

// AppKit's key-equivalent column renders only the first character of ✦S.
// Let the menu size this row, then draw both labels within its live bounds.
@implementation ShortcutRow
- (void)configure:(NSString *)label keys:(NSString *)keys {
    keys=keys ?: @"";
    if ([_label isEqual:label] && [_keys isEqual:keys]) return;
    _label=label;
    _keys=keys;
    NSFont *font=[NSFont menuFontOfSize:0];
    // Use AppKit labels so the detail participates in menu vibrancy.
    if (!_titleLabel) {
        _selection=menuSelectionView();
        [self addSubview:_selection];
        _titleLabel=[NSTextField labelWithString:@""];
        _detailLabel=[NSTextField labelWithString:@""];
        for (NSTextField *field in @[_titleLabel,_detailLabel]) {
            field.font=font;
            field.accessibilityElement=NO;
            [self addSubview:field];
        }
    }
    _titleLabel.stringValue=label;
    _detailLabel.stringValue=keys;
    [_titleLabel sizeToFit];
    [_detailLabel sizeToFit];
    CGFloat width=NSWidth(_titleLabel.frame)+NSWidth(_detailLabel.frame)-8;
    self.autoresizingMask=NSViewWidthSizable;
    [self setFrameSize:NSMakeSize(ceil(width)+72,menuLayout().height)];
    self.accessibilityLabel=[NSString stringWithFormat:@"%@, %@",label,keys];
    self.needsDisplay=YES;
}
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point]?self:nil; }
- (void)setMenuFocused:(BOOL)focused {
    if (_menuFocused==focused) return;
    _menuFocused=focused;
    self.needsDisplay=YES;
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (self.window && _didAttach) _didAttach();
}
- (BOOL)accessibilityPerformPress {
    NSMenuItem *entry=self.enclosingMenuItem;
    NSMenu *menu=entry.menu;
    if (!menu || !entry.enabled) return NO;
    [menu cancelTracking];
    [NSApp sendAction:entry.action to:entry.target from:entry];
    return YES;
}
- (void)mouseUp:(NSEvent *)event {
    if (NSPointInRect([self convertPoint:event.locationInWindow fromView:nil],self.bounds))
        [self accessibilityPerformPress];
}
- (void)viewWillDraw {
    [super viewWillDraw];
    // A change to the state column can leave the custom view short of
    // the menu's trailing edge. Keep its origin and use the live content
    // edge for the hit area, highlight and detail label together.
    NSView *content=self.window.contentView;
    if (content && self.superview) {
        NSRect menu=[content convertRect:content.bounds toView:self.superview];
        CGFloat width=NSMaxX(menu)-NSMinX(self.frame);
        if (width>0 && width!=NSWidth(self.frame))
            [self setFrameSize:NSMakeSize(width,NSHeight(self.frame))];
    }
    NSMenuItem *item=self.enclosingMenuItem;
    BOOL enabled=!item || item.enabled;
    BOOL selected=enabled && self.menuFocused;
    _selection.frame=NSInsetRect(self.bounds,5,0);
    _selection.hidden=!selected;
    NSColor *title=!enabled?NSColor.disabledControlTextColor:
        selected?NSColor.selectedMenuItemTextColor:NSColor.labelColor;
    NSColor *detail=(selected || !enabled)?title:menuDetailColor();
    if (![_titleLabel.textColor isEqual:title]) _titleLabel.textColor=title;
    if (![_detailLabel.textColor isEqual:detail]) _detailLabel.textColor=detail;
    // The detail label pads its trailing edge by two points.
    CGFloat y=round((NSHeight(self.bounds)-NSHeight(_titleLabel.frame))/2);
    [_titleLabel setFrameOrigin:NSMakePoint(menuTitleLabelX(item.menu,self,self.hadMark),y)];
    CGFloat right=NSWidth(self.bounds)-menuLayout().trailingInset+2;
    CGFloat baseline=y+_titleLabel.lastBaselineOffsetFromBottom;
    [_detailLabel setFrameOrigin:NSMakePoint(right-NSWidth(_detailLabel.frame),
        baseline-_detailLabel.lastBaselineOffsetFromBottom)];
}
@end
