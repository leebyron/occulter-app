#import "Settings/DevicePicker.h"
#import "Menu/StatusMenu.h"

static NSString *describeReading(PresenceSnapshot reading, NSColor **color) {
    NSString *state;
    *color=NSColor.systemGrayColor;
    switch (reading.state) {
        case PresenceInactive: return NSLocalizedString(@"No signal · Monitoring off",nil);
        case PresenceNoSignal: state=NSLocalizedString(@"No signal",nil); break;
        case PresenceChecking: state=NSLocalizedString(@"Checking signal",nil); break;
        case PresenceNearby: state=NSLocalizedString(@"Nearby",nil); *color=NSColor.systemGreenColor; break;
        case PresenceDistant: state=NSLocalizedString(@"Distant",nil); *color=NSColor.systemYellowColor; break;
        case PresenceAway: state=NSLocalizedString(@"Away",nil); *color=NSColor.systemRedColor; break;
    }
    if (!reading.rssi) return state;
    NSString *age=reading.age>3?[NSString stringWithFormat:NSLocalizedString(@" %lds ago",nil),(long)reading.age]:@"";
    return [NSString stringWithFormat:NSLocalizedString(@"%@  %ld dBm%@",nil),state,(long)reading.rssi,age];
}

static void drawDot(NSRect region, NSColor *color, CGFloat diameter) {
    [color setFill];
    NSRect dot=NSMakeRect(NSMidX(region)-diameter/2,NSMidY(region)-diameter/2,diameter,diameter);
    [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
}

// Native item tooltips cover the whole row. Use just the square at the
// leading edge of the highlight, keeping the dot centered in that square.
@implementation DeviceRow {
    __weak DevicePicker *picker;
    NSTrackingArea *tracking;
    BOOL hovered;
}
- (instancetype)initWithName:(NSString *)name picker:(DevicePicker *)button {
    NSFont *font=[NSFont menuFontOfSize:0];
    CGFloat width=ceil([name sizeWithAttributes:@{NSFontAttributeName:font}].width)+66;
    if ((self=[super initWithFrame:NSMakeRect(0,0,width,24)])) {
        picker=button;
        self.autoresizingMask=NSViewWidthSizable;
        self.accessibilityLabel=name;
        self.accessibilityRole=NSAccessibilityMenuItemRole;
    }
    return self;
}
- (NSRect)indicatorRegion {
    CGFloat side=NSHeight(self.bounds);
    return NSMakeRect(5,0,side,side);
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    [self removeAllToolTips];
    [self addToolTipRect:self.indicatorRegion owner:self userData:NULL];
    if (tracking) [self removeTrackingArea:tracking];
    tracking=[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:tracking];
}
- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    return self.accessibilityHelp;
}
- (void)updateReading:(PresenceSnapshot)reading {
    NSColor *color;
    NSString *tip=describeReading(reading,&color);
    if (![self.accessibilityHelp isEqual:tip]) self.accessibilityHelp=tip;
    if (_indicator!=color) { _indicator=color; self.needsDisplay=YES; }
}
- (void)mouseEntered:(NSEvent *)event { hovered=YES; self.needsDisplay=YES; }
- (void)mouseExited:(NSEvent *)event { hovered=NO; self.needsDisplay=YES; }
- (void)viewWillMoveToWindow:(NSWindow *)window {
    hovered=NO;
    [super viewWillMoveToWindow:window];
}
- (BOOL)accessibilityPerformPress {
    NSMenuItem *item=self.enclosingMenuItem;
    DevicePicker *button=picker;
    if (!button || !item.enabled || item.menu!=button.menu) return NO;
    [item.menu cancelTracking];
    [button selectItem:item];
    return [button sendAction:button.action to:button.target];
}
- (void)mouseUp:(NSEvent *)event {
    if (NSPointInRect([self convertPoint:event.locationInWindow fromView:nil],self.bounds))
        [self accessibilityPerformPress];
}
- (void)drawRect:(NSRect)dirty {
    NSMenuItem *item=self.enclosingMenuItem;
    BOOL highlighted=hovered || item.highlighted;
    if (highlighted) {
        [NSColor.selectedContentBackgroundColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,5,0) xRadius:8 yRadius:8] fill];
    }
    NSDictionary *style=@{NSFontAttributeName:[NSFont menuFontOfSize:0],
        NSForegroundColorAttributeName:highlighted?NSColor.selectedMenuItemTextColor:NSColor.labelColor};
    CGFloat y=round(NSMidY(self.bounds)-[item.title sizeWithAttributes:style].height/2);
    if (item==picker.selectedItem) {
        CGFloat x=NSMaxX(self.bounds)-17-[@"✓" sizeWithAttributes:style].width/2;
        [@"✓" drawAtPoint:NSMakePoint(round(x),y) withAttributes:style];
    }
    [item.title drawAtPoint:NSMakePoint(30,y) withAttributes:style];
    drawDot(self.indicatorRegion,self.indicator,10);
}
@end

// Match the visible bezel, which is inset vertically by two points.
static NSRect buttonIndicatorRegion(NSView *button) {
    NSRect bezel=NSInsetRect(button.bounds,0,2);
    bezel.size.width=NSHeight(bezel);
    return bezel;
}

@interface DeviceCell : NSPopUpButtonCell
@end
@implementation DeviceCell
- (NSRect)drawTitle:(NSAttributedString *)title withFrame:(NSRect)frame inView:(NSView *)view {
    DeviceRow *row=(DeviceRow *)self.selectedItem.view;
    if (row.indicator) {
        NSRect mark=buttonIndicatorRegion(view);
        // AppKit may pass a frame only as wide as a short device name.
        frame.origin.x=NSMaxX(mark);
        frame.size.width=MIN(NSWidth(frame),MAX(0,NSWidth(view.bounds)-25-NSMinX(frame)));
        drawDot(mark,row.indicator,8);
    }
    return [super drawTitle:title withFrame:frame inView:view];
}
@end

@implementation DevicePicker
+ (Class)cellClass { return DeviceCell.class; }
- (instancetype)initWithFrame:(NSRect)frame pullsDown:(BOOL)pullsDown {
    if ((self=[super initWithFrame:frame pullsDown:pullsDown])) {
        NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(trackingChanged:) name:NSMenuDidBeginTrackingNotification object:self.menu];
        [center addObserver:self selector:@selector(trackingChanged:) name:NSMenuDidEndTrackingNotification object:self.menu];
        [self addToolTipRect:buttonIndicatorRegion(self) owner:self userData:NULL];
    }
    return self;
}
- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    return self.selectedItem.view.accessibilityHelp;
}
- (void)trackingChanged:(NSNotification *)notification {
    BOOL tracking=[notification.name isEqual:NSMenuDidBeginTrackingNotification];
    // AppKit highlights custom views with arrow keys but consumes Return
    // without sending the popup action. Leave all other keys to AppKit.
    if ([NSApp isKindOfClass:OcculterApplication.class]) {
        OcculterApplication *app=(OcculterApplication *)NSApp;
        if (tracking) {
            __weak DevicePicker *owner=self;
            app.menuInput=^BOOL(NSEvent *event){
                if (event.type!=NSEventTypeKeyDown) return NO;
                NSString *key=event.charactersIgnoringModifiers;
                if (![key isEqual:@"\r"] && ![key isEqual:@"\x03"] && ![key isEqual:@" "]) return NO;
                return [owner.menu.highlightedItem.view accessibilityPerformPress];
            };
        } else app.menuInput=nil;
    }
    [self updatePresence];
}
- (void)updatePresence {
    if (self.hidden) return;
    for (NSMenuItem *item in self.itemArray) {
        DeviceRow *row=(DeviceRow *)item.view;
        if (!row) continue;
        NSColor *previous=row.indicator;
        [row updateReading:[self.proximity presenceForDevice:item.representedObject]];
        if (item==self.selectedItem && previous!=row.indicator) self.needsDisplay=YES;
    }
    self.accessibilityHelp=self.selectedItem.view.accessibilityHelp;
}
@end
