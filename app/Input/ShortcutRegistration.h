#import <Cocoa/Cocoa.h>

typedef NS_ENUM(unsigned, ShortcutResult) {
    ShortcutAccepted, ShortcutInvalid, ShortcutConflict
};

// The recorder only needs the active choice and the outcome of an edit.
/// Edits are synchronous. A rejected edit preserves the previous binding and preference.
@protocol ShortcutSelection <NSObject>
@property(nonatomic,readonly) NSString *title;
@property(nonatomic,readonly) BOOL isDefault;
- (ShortcutResult)recordEvent:(NSEvent *)event;
- (BOOL)clear;
- (BOOL)restoreDefault;
@end

@protocol ShortcutRegistrationDelegate <NSObject>
- (BOOL)canChangeShortcut;
- (void)shortcutChanged;
- (void)shortcutPressed;
@end

@interface ShortcutRegistration : NSObject <ShortcutSelection>
/// True while unregistered, including launch conflicts. A saved opt-out has an
/// empty title and is available.
@property(nonatomic,readonly) BOOL unavailable;
- (instancetype)initWithDelegate:(id<ShortcutRegistrationDelegate>)delegate;
/// Load the saved binding or the default. Retry conflicts during launch until a
/// successful edit, stop, or the retry limit. Starting never writes preferences.
- (void)start;
- (void)stop;
@end
