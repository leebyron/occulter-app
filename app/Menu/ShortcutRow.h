#import <Cocoa/Cocoa.h>

@interface ShortcutRow : NSView
@property(nonatomic) BOOL menuFocused;
@property(copy) void (^didAttach)(void);
- (void)configure:(NSString *)label keys:(NSString *)keys;
@end
