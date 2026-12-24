#import "Input/ShortcutRegistration.h"

@interface TestShortcutSelection : NSObject <ShortcutSelection>
@end
@implementation TestShortcutSelection {
    BOOL cleared;
}
- (NSString *)title { return cleared?@"":@"⌃⌥⌘S"; }
- (ShortcutResult)recordEvent:(NSEvent *)event { return ShortcutInvalid; }
- (BOOL)clear { cleared=YES; return YES; }
@end
