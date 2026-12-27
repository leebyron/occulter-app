#import <Cocoa/Cocoa.h>

@class AwakeSession;

@interface OcculterApplication : NSApplication
/// Set only while a menu with custom views is tracking.
@property(copy) BOOL (^menuInput)(NSEvent *);
@end

typedef struct {
    BOOL paused, covered, requiresAuth, temporaryAwake, powerEnabled, canRestartToUpdate;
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
- (void)restartToUpdate:(id)sender;
- (void)showAbout:(id)sender;
- (void)showSettings:(id)sender;
@end

@interface StatusMenu : NSObject <NSMenuDelegate>
@property(nonatomic,readonly) NSMenu *menu;
- (instancetype)initWithItem:(NSStatusItem *)item session:(AwakeSession *)session
                    delegate:(id<StatusMenuDelegate>)delegate;
/// Refresh menu presentation from current state without restarting timer schedules.
- (void)refresh;
/// Refresh the menu and recalculate countdown and icon schedules after a session edit.
- (void)sessionChanged;
/// Sample the current pose during an idle poll.
- (void)updateIcon;
/// Update now and schedule future pose changes when polling no longer drives them.
- (void)rescheduleIcon;
- (void)pause;
/// Target eye opening for the cover animation. Call finishReveal at its end
/// to match the status item without a second animation.
- (CGFloat)revealLevel;
- (void)finishReveal;
@end
