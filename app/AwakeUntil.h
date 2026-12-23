#import "MenuLayout.h"
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>

enum { AwakeUntilTime = 1441 };

static NSInteger minuteOfDay(NSCalendar *calendar,NSDate *date) {
    NSDateComponents *parts=[calendar components:NSCalendarUnitHour|NSCalendarUnitMinute fromDate:date];
    return parts.hour*60+parts.minute;
}

static NSDate *nextAwakeDeadline(NSCalendar *calendar,NSDate *now,NSInteger minute) {
    if (minute<0 || minute>=24*60) return nil;
    NSDateComponents *match=[NSDateComponents new];
    match.hour=minute/60;
    match.minute=minute%60;
    match.second=0;
    return [calendar nextDateAfterDate:now matchingComponents:match
        options:NSCalendarMatchNextTimePreservingSmallerUnits|NSCalendarMatchFirst];
}

static NSString *awakeTimeLabel(NSCalendar *calendar,NSDate *date) {
    NSDateFormatter *formatter=[NSDateFormatter new];
    formatter.locale=NSLocale.currentLocale;
    formatter.calendar=calendar;
    formatter.timeZone=calendar.timeZone;
    formatter.timeStyle=NSDateFormatterShortStyle;
    return [formatter stringFromDate:date];
}

// Use the same native field in the menu and editor so the localized
// segments and baseline match exactly. The row ignores field input.
static NSDatePicker *makeUntilField(Class type) {
    NSDatePicker *field=[[type alloc] initWithFrame:NSZeroRect];
    field.datePickerStyle=NSDatePickerStyleTextField;
    field.datePickerElements=NSDatePickerElementFlagHourMinute;
    field.bezeled=NO;
    field.bordered=NO;
    field.drawsBackground=NO;
    field.font=[NSFont menuFontOfSize:0];
    NSCalendar *calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0];
    field.calendar=calendar;
    field.timeZone=calendar.timeZone;
    field.locale=NSLocale.currentLocale;
    return field;
}

@interface UntilDisplayField : NSDatePicker
@end
@implementation UntilDisplayField
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (BOOL)acceptsFirstResponder { return NO; }
@end

@interface UntilRow : NSView
@property(nonatomic,copy) NSString *time;
@property UntilDisplayField *displayField;
@property NSVisualEffectView *selection;
@property NSTextField *titleLabel,*checkLabel;
@property(nonatomic) BOOL menuFocused,timeHovered,pickerOpen;
@property CGFloat unusedHourWidth;
@property(copy) void (^select)(void);
@property(copy) void (^edit)(void);
- (NSRect)timeRect;
- (void)setDisplayedTime:(NSDate *)date;
@end

@implementation UntilRow
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point]?self:nil; }
- (void)updateSelection {
    // An open picker owns focus while AppKit still tracks its parent row.
    BOOL focused=self.menuFocused && !self.pickerOpen;
    self.selection.hidden=!(focused || self.pickerOpen);
    self.selection.emphasized=focused;
    self.selection.frame=focused && self.timeHovered?[self timeRect]:NSInsetRect(self.bounds,5,0);
    NSColor *label=focused && !self.timeHovered?NSColor.selectedMenuItemTextColor:NSColor.labelColor;
    self.titleLabel.textColor=self.checkLabel.textColor=label;
    self.displayField.textColor=focused?NSColor.selectedMenuItemTextColor:NSColor.tertiaryLabelColor;
}
- (void)setPickerOpen:(BOOL)open {
    _pickerOpen=open;
    [self updateSelection];
}
- (void)setMenuFocused:(BOOL)focused {
    _menuFocused=focused;
    if (!focused) _timeHovered=NO;
    [self updateSelection];
}
- (void)setTimeHovered:(BOOL)hovered {
    if (_timeHovered==hovered) return;
    _timeHovered=hovered;
    [self updateSelection];
}
- (void)setDisplayedTime:(NSDate *)date {
    NSCalendar *calendar=NSCalendar.currentCalendar;
    NSInteger minute=minuteOfDay(calendar,date);
    if (!self.displayField) {
        self.selection=[[NSVisualEffectView alloc] initWithFrame:NSZeroRect];
        self.selection.material=NSVisualEffectMaterialSelection;
        self.selection.blendingMode=NSVisualEffectBlendingModeWithinWindow;
        self.selection.state=NSVisualEffectStateActive;
        self.selection.wantsLayer=YES;
        self.selection.layer.cornerRadius=8;
        self.selection.layer.masksToBounds=YES;
        [self addSubview:self.selection];
        self.titleLabel=[NSTextField labelWithString:@"Until"];
        self.titleLabel.font=[NSFont menuFontOfSize:0];
        self.checkLabel=[NSTextField labelWithString:@"✓"];
        self.checkLabel.font=[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
        for (NSTextField *label in @[self.titleLabel,self.checkLabel]) {
            label.accessibilityElement=NO;
            [label sizeToFit];
            [self addSubview:label];
        }
        self.displayField=(UntilDisplayField *)makeUntilField(UntilDisplayField.class);
        self.displayField.accessibilityElement=NO;
        self.displayField.autoresizingMask=NSViewMinXMargin|NSViewMinYMargin|NSViewMaxYMargin;
        [self addSubview:self.displayField];
    }
    self.displayField.dateValue=[NSDate dateWithTimeIntervalSinceReferenceDate:minute*60];
    [self.displayField sizeToFit];
    self.time=awakeTimeLabel(calendar,date);
    // The native field reserves a second hour digit even for "2:30 PM".
    // Only trim a leading single digit, leaving zero-padded times alone.
    NSCharacterSet *digits=NSCharacterSet.decimalDigitCharacterSet;
    BOOL single=self.time.length>1 && [digits characterIsMember:[self.time characterAtIndex:0]] &&
        ![digits characterIsMember:[self.time characterAtIndex:1]];
    NSFont *font=[NSFont monospacedDigitSystemFontOfSize:self.displayField.font.pointSize weight:NSFontWeightRegular];
    self.unusedHourWidth=single?round([@"0" sizeWithAttributes:@{NSFontAttributeName:font}].width)-2:0;
    self.checkLabel.hidden=self.enclosingMenuItem.state!=NSControlStateValueOn;
    [self positionTimeField];
}
- (void)positionTimeField {
    if (!self.displayField) return;
    // NSTextField adds two points of internal padding.
    CGFloat titleX=menuTitleInset(self.enclosingMenuItem.menu)-2;
    for (NSTextField *label in @[self.titleLabel,self.checkLabel])
        [label setFrameOrigin:NSMakePoint(label==self.titleLabel?titleX:10,round((NSHeight(self.bounds)-NSHeight(label.frame))/2))];
    NSSize size=self.displayField.frame.size;
    [self.displayField setFrameOrigin:NSMakePoint(NSWidth(self.bounds)-12-size.width,
        round((NSHeight(self.bounds)-size.height)/2))];
    [self updateSelection];
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self positionTimeField];
}
- (void)setTime:(NSString *)time {
    if ([_time isEqualToString:time]) return;
    _time=[time copy];
    self.accessibilityValue=time;
    self.needsDisplay=YES;
}
- (NSRect)timeRect {
    NSRect field=self.displayField.frame;
    CGFloat inset=NSMaxX(self.bounds)-5-NSMaxX(field);
    return NSMakeRect(NSMinX(field)-inset+self.unusedHourWidth,0,
        NSWidth(field)+2*inset-self.unusedHourWidth,NSHeight(self.bounds));
}
- (BOOL)accessibilityPerformPress {
    if (!self.enclosingMenuItem.enabled || !self.select) return NO;
    self.select();
    return YES;
}
- (void)keyDown:(NSEvent *)event {
    if (self.menuFocused && self.enclosingMenuItem.enabled && !event.isARepeat) {
        if (event.keyCode==kVK_RightArrow && self.edit) { self.edit(); return; }
        if (event.keyCode==kVK_Space || event.keyCode==kVK_Return || event.keyCode==kVK_ANSI_KeypadEnter) {
            [self accessibilityPerformPress]; return;
        }
    }
    [super keyDown:event];
}
- (void)mouseUp:(NSEvent *)event {
    NSPoint point=[self convertPoint:event.locationInWindow fromView:nil];
    if (!self.enclosingMenuItem.enabled || !NSPointInRect(point,self.bounds)) return;
    if (NSPointInRect(point,[self timeRect]) && self.edit) self.edit();
    else [self accessibilityPerformPress];
}
@end

// AppKit has no public segment index. If the native cell stops exposing
// this query, leave navigation to AppKit and keep Return/click to save.
@interface NSDatePickerCell (UntilSelection)
- (BOOL)_isFirstSubfieldSelected;
@end

@interface UntilTimePicker : NSObject
@property BOOL finished,committed;
@property NSPanel *panel;
@property NSDatePicker *control;
@property NSStepper *stepper;
- (void)dismiss;
- (NSNumber *)trackFrom:(UntilRow *)row initial:(NSInteger)minute;
@end

@implementation UntilTimePicker
- (void)dismiss { self.finished=YES; }
- (void)finish:(id)sender { self.committed=YES; [self dismiss]; }
- (void)stepTime:(NSStepper *)sender {
    BOOL increase=sender.integerValue>0;
    sender.integerValue=0;
    NSEvent *key=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:self.panel.windowNumber
        context:nil characters:increase?@"\uF700":@"\uF701"
        charactersIgnoringModifiers:increase?@"\uF700":@"\uF701" isARepeat:NO
        keyCode:increase?kVK_UpArrow:kVK_DownArrow];
    [self.control keyDown:key];
}
- (BOOL)handleKey:(NSEvent *)event {
    if (event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) return NO;
    switch (event.keyCode) {
        case kVK_Escape:
            [self dismiss]; break;
        case kVK_LeftArrow: {
            NSDatePickerCell *cell=self.control.cell;
            if ([cell respondsToSelector:@selector(_isFirstSubfieldSelected)] && [cell _isFirstSubfieldSelected])
                [self finish:nil];
            else [self.control keyDown:event];
            break;
        }
        case kVK_Return: case kVK_ANSI_KeypadEnter:
            [self finish:nil]; break;
        case kVK_Tab: {
            // Keep focus inside the native time segments while the menu tracks.
            BOOL backwards=(event.modifierFlags&NSEventModifierFlagShift)!=0;
            NSString *arrow=backwards?@"\uF702":@"\uF703";
            NSEvent *key=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                modifierFlags:0 timestamp:event.timestamp windowNumber:self.panel.windowNumber context:nil
                characters:arrow charactersIgnoringModifiers:arrow isARepeat:event.isARepeat
                keyCode:backwards?kVK_LeftArrow:kVK_RightArrow];
            [self.control keyDown:key];
            break;
        }
        default: [self.control keyDown:event]; break;
    }
    return YES;
}
- (NSNumber *)trackFrom:(UntilRow *)row initial:(NSInteger)minute {
    NSWindow *parent=row.window;
    if (!parent || !parent.visible) return nil;
    self.control=makeUntilField(NSDatePicker.class);
    self.control.dateValue=[NSDate dateWithTimeIntervalSinceReferenceDate:minute*60];
    self.control.accessibilityLabel=@"Stay Awake until";
    self.stepper=[[NSStepper alloc] initWithFrame:NSZeroRect];
    self.stepper.minValue=-100;
    self.stepper.maxValue=100;
    self.stepper.increment=1;
    self.stepper.autorepeat=YES;
    self.stepper.target=self;
    self.stepper.action=@selector(stepTime:);
    self.stepper.accessibilityLabel=@"Adjust selected time segment";
    [self.stepper sizeToFit];
    NSRect anchor=[parent convertRectToScreen:[row.displayField convertRect:row.displayField.bounds toView:nil]];
    NSRect available=NSInsetRect(parent.screen.visibleFrame,4,4);
    const CGFloat pad=8,gap=3;
    CGFloat stepWidth=NSWidth(self.stepper.frame);
    CGFloat width=NSWidth(anchor)+stepWidth+gap+2*pad;
    CGFloat height=MAX(NSHeight(self.stepper.frame),NSHeight(anchor))+12;
    // Put the stepper on the other side if the menu is against the right
    // edge, keeping the native time text fixed at its position in the row.
    BOOL stepOnLeft=NSMaxX(anchor)+gap+stepWidth+pad>NSMaxX(available);
    CGFloat x=NSMinX(anchor)-pad-(stepOnLeft?stepWidth+gap:0);
    CGFloat y=MAX(NSMinY(available),MIN(NSMidY(anchor)-height/2,NSMaxY(available)-height));
    self.panel=[[NSPanel alloc] initWithContentRect:NSMakeRect(x,y,width,height)
        styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    self.panel.level=parent.level+1;
    self.panel.appearance=parent.effectiveAppearance;
    self.panel.opaque=NO;
    self.panel.backgroundColor=NSColor.clearColor;
    self.panel.hasShadow=YES;
    self.panel.hidesOnDeactivate=NO;
    NSRect bounds=NSMakeRect(0,0,width,height);
    NSView *content=[[NSView alloc] initWithFrame:bounds];
    if (@available(macOS 26,*)) {
        NSGlassEffectView *glass=[[NSGlassEffectView alloc] initWithFrame:bounds];
        glass.style=NSGlassEffectViewStyleRegular;
        glass.cornerRadius=12;
        glass.contentView=content;
        self.panel.contentView=glass;
    } else {
        NSVisualEffectView *material=[[NSVisualEffectView alloc] initWithFrame:bounds];
        material.material=NSVisualEffectMaterialMenu;
        material.state=NSVisualEffectStateActive;
        material.blendingMode=NSVisualEffectBlendingModeBehindWindow;
        material.wantsLayer=YES;
        material.layer.cornerRadius=10;
        material.layer.masksToBounds=YES;
        [material addSubview:content];
        self.panel.contentView=material;
    }
    // Convert the field's actual screen rectangle back into the panel.
    NSRect fieldFrame=[self.panel convertRectFromScreen:anchor];
    [self.control setFrame:fieldFrame];
    [self.stepper setFrameOrigin:NSMakePoint(stepOnLeft?NSMinX(fieldFrame)-gap-stepWidth:NSMaxX(fieldFrame)+gap,
        round(NSMidY(fieldFrame)-NSHeight(self.stepper.frame)/2))];
    [content addSubview:self.control];
    [content addSubview:self.stepper];
    row.pickerOpen=YES;
    [parent addChildWindow:self.panel ordered:NSWindowAbove];
    [self.panel orderFront:nil];
    [self.panel makeFirstResponder:self.control];
    NSAccessibilityPostNotification(content,NSAccessibilityLayoutChangedNotification);
    // A second NSMenu can't track over a tracking menu. Keep the parent
    // tracking loop suspended and route events to the child until it closes.
    NSEventType outsideRelease=0;
    while (!self.finished && parent.visible) {
        NSEvent *event=[NSApp nextEventMatchingMask:NSEventMaskAny
            untilDate:[NSDate dateWithTimeIntervalSinceNow:.2] inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if (!event) continue;
        if (outsideRelease) {
            // Consume the whole click so releasing over a menu item cannot
            // select it. The parent menu resumes at the same selection.
            if (event.type==outsideRelease) [self dismiss];
            else if (event.type==NSEventTypeKeyDown) [self dismiss];
            continue;
        }
        if (event.type==NSEventTypeKeyDown && [self handleKey:event]) continue;
        if (event.type==NSEventTypeLeftMouseDown || event.type==NSEventTypeRightMouseDown) {
            NSPoint cursor=event.window?[event.window convertPointToScreen:event.locationInWindow]:NSEvent.mouseLocation;
            if (!NSPointInRect(cursor,self.panel.frame)) {
                self.committed=YES;
                outsideRelease=event.type==NSEventTypeLeftMouseDown?NSEventTypeLeftMouseUp:NSEventTypeRightMouseUp;
                continue;
            }
            // Menu tracking can bring a mouse event in through the parent
            // window. Retarget it so the standard control handles the click.
            NSEvent *click=[NSEvent mouseEventWithType:event.type
                location:[self.panel convertPointFromScreen:cursor] modifierFlags:event.modifierFlags
                timestamp:event.timestamp windowNumber:self.panel.windowNumber context:nil
                eventNumber:event.eventNumber clickCount:event.clickCount pressure:event.pressure];
            [self.panel sendEvent:click];
            continue;
        }
        [NSApp sendEvent:event];
    }
    [self.panel endEditingFor:self.control];
    [parent removeChildWindow:self.panel];
    [self.panel orderOut:nil];
    row.pickerOpen=NO;
    return self.committed?@(minuteOfDay(self.control.calendar,self.control.dateValue)):nil;
}
@end
