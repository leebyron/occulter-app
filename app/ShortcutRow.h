#import <Cocoa/Cocoa.h>

// AppKit's key-equivalent column renders only the first character of ◇S.
// Let the menu size this row, then draw both labels within its live bounds.
@interface CountdownLabel : NSTextField
@end
@implementation CountdownLabel
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

@interface ShortcutRow : NSView
@property(copy) NSString *label;
@property(copy) NSString *keys;
@property(strong) NSColor *detailColor;
@property(strong) NSTrackingArea *tracking;
@property BOOL hovered;
@property(copy) void (^didAttach)(void);
@end

@implementation ShortcutRow
- (void)configure:(NSString *)label keys:(NSString *)keys {
    if ([_label isEqual:label] && [_keys isEqual:keys]) return;
    _label=label;
    _keys=keys;
    NSFont *font=[NSFont menuFontOfSize:0];
    NSDictionary *attrs=@{NSFontAttributeName:font};
    CGFloat width=[label sizeWithAttributes:attrs].width+[keys sizeWithAttributes:attrs].width;
    self.autoresizingMask=NSViewWidthSizable;
    [self setFrameSize:NSMakeSize(ceil(width)+72,ceil(font.ascender-font.descender)+8)];
    self.accessibilityLabel=[NSString stringWithFormat:@"%@, %@",label,keys];
    self.needsDisplay=YES;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking=[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event { _hovered=YES; self.needsDisplay=YES; }
- (void)mouseExited:(NSEvent *)event { _hovered=NO; self.needsDisplay=YES; }
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (self.window && _didAttach) _didAttach();
}
- (void)viewWillMoveToWindow:(NSWindow *)newWindow {
    _hovered=NO;
    [super viewWillMoveToWindow:newWindow];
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
- (void)drawRect:(NSRect)rect {
    NSMenuItem *item=self.enclosingMenuItem;
    BOOL enabled=!item || item.enabled;
    BOOL selected=enabled && (_hovered || item.highlighted);
    NSFont *font=[NSFont menuFontOfSize:0];
    if (selected) {
        [NSColor.selectedContentBackgroundColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,5,0) xRadius:8 yRadius:8] fill];
    }
    NSColor *color=!enabled?NSColor.disabledControlTextColor:
        selected?NSColor.selectedMenuItemTextColor:NSColor.labelColor;
    NSDictionary *attrs=@{NSFontAttributeName:font,NSForegroundColorAttributeName:color};
    CGFloat y=round((NSHeight(self.bounds)-[_label sizeWithAttributes:attrs].height)/2);
    CGFloat left=16;
    for (NSMenuItem *entry in self.enclosingMenuItem.menu.itemArray)
        if (!entry.hidden && entry.state!=NSControlStateValueOff) { left=30; break; }
    [_label drawAtPoint:NSMakePoint(left,y) withAttributes:attrs];
    CGFloat x=NSWidth(self.bounds)-18-[_keys sizeWithAttributes:attrs].width;
    [_keys drawAtPoint:NSMakePoint(x,y) withAttributes:@{NSFontAttributeName:font,
        NSForegroundColorAttributeName:(selected || !enabled)?color:(_detailColor ?: NSColor.tertiaryLabelColor)}];
}
@end
