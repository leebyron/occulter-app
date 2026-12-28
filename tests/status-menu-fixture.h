#import "Menu/MenuLayout.h"
#import "Menu/StatusMenu.h"
#import "Menu/ShortcutRow.h"
#import "Menu/AwakeUntil.h"
#include <assert.h>

@interface ShortcutRow (Fixture)
@property(readonly) NSString *label,*keys;
@property(readonly) NSVisualEffectView *selection;
@property(readonly) NSTextField *titleLabel,*detailLabel;
@end
@interface UntilRow (Fixture)
@property(readonly) NSVisualEffectView *selection;
@property(readonly) NSTextField *titleLabel,*checkLabel;
@property(readonly) NSDatePicker *displayField;
@end

@interface StatusMenu (Fixture)
@property(nonatomic,readonly) NSTextField *countdown;
@property(nonatomic,readonly) NSTimer *countdownTimer;
- (void)updateCountdown;
- (void)trackCountdownPointer:(NSPoint)point inBounds:(NSRect)bounds;
- (void)toggleParent:(NSMenuItem *)row;
@end

static void chooseMenuItem(NSMenuItem *entry) {
    assert(entry.target && entry.action);
    assert([NSApp sendAction:entry.action to:entry.target from:entry]);
}
