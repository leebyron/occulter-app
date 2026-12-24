#import <Cocoa/Cocoa.h>

@class AwakeSession;

@interface OcculterApplication : NSApplication
@end

typedef struct {
    BOOL paused, covered, requiresAuth, temporaryAwake, powerEnabled;
    NSTimeInterval idleRemaining;
} StatusMenuState;

typedef NS_ENUM(unsigned, StatusMenuWarning) {
    NoMenuWarning, RestoringDisplay, InputBlockingFailed, HideScreenFailed, ShortcutUnavailable
};

@protocol StatusMenuDelegate <NSObject>
- (StatusMenuState)statusMenuState;
- (StatusMenuWarning)statusMenuWarning;
- (NSString *)statusMenuShortcut;
- (void)toggleAwake;
- (void)selectDelay:(NSInteger)delay;
- (void)toggle:(id)sender;
- (void)showAbout:(id)sender;
- (void)showSettings:(id)sender;
@end

@interface StatusMenu : NSObject <NSMenuDelegate>
@property(nonatomic,readonly) NSMenu *menu;
- (instancetype)initWithItem:(NSStatusItem *)item session:(AwakeSession *)session
                    delegate:(id<StatusMenuDelegate>)delegate;
- (void)refresh;
- (void)sessionChanged;
- (void)updateIcon;
- (void)rescheduleIcon;
- (void)pause;
- (CGFloat)revealLevel;
- (void)finishReveal;
@end
