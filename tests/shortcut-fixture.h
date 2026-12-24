#import "Input/ShortcutRegistration.h"

@interface TestShortcutSelection : NSObject <ShortcutSelection>
@end
@implementation TestShortcutSelection {
    BOOL cleared;
}
- (NSString *)title { return cleared?@"":@"⌃⌥⌘S"; }
- (BOOL)isDefault { return !cleared; }
- (ShortcutResult)recordEvent:(NSEvent *)event { return ShortcutInvalid; }
- (BOOL)clear { cleared=YES; return YES; }
- (BOOL)restoreDefault { cleared=NO; return YES; }
@end
