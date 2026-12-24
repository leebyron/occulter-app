#import <Cocoa/Cocoa.h>

@interface UntilRow : NSView
@property(nonatomic) BOOL menuFocused,timeHovered;
@property(copy) void (^select)(void);
@property(copy) void (^edit)(void);
@property(nonatomic,readonly) NSInteger displayedMinute;
- (NSRect)timeRect;
- (void)setDisplayedTime:(NSDate *)date;
@end

@interface UntilTimePicker : NSObject
- (void)dismiss;
/// Track synchronously. Both input and result are local minutes since midnight.
/// Return nil for cancellation or if the menu window is unavailable.
- (NSNumber *)trackFrom:(UntilRow *)row initial:(NSInteger)minute;
@end
