#import <Cocoa/Cocoa.h>

@interface ShortcutRow : NSView
@property(copy) void (^didAttach)(void);
- (void)configure:(NSString *)label keys:(NSString *)keys;
@end
