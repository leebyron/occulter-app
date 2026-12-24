#import <Cocoa/Cocoa.h>

typedef NS_ENUM(unsigned, ShortcutResult) {
    ShortcutAccepted, ShortcutInvalid, ShortcutConflict
};

// The recorder only needs the active choice and the outcome of an edit.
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
@property(nonatomic,readonly) BOOL unavailable;
- (instancetype)initWithDelegate:(id<ShortcutRegistrationDelegate>)delegate;
- (void)start;
- (void)stop;
@end
