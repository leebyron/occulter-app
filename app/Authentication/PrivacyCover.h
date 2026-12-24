#import "Artwork/AlertEyes.h"
#import "Authentication/CurtainActions.h"

/// Opaque app windows. A prepared cover may be discarded before show. Once shown,
/// keep it through authentication until reveal, verified blackout or system handoff.
@interface PrivacyCover : NSObject
@property(weak) NSStatusBarButton *anchor;
@property(copy) void (^openMenu)(NSButton *);
@property(readonly) BOOL busy;
@property(nonatomic,readonly) BOOL trackingMenu;
- (BOOL)acceptBarRect:(NSRect)r screenFrame:(NSRect)frame;
- (void)configureClock;
- (void)layout;
- (void)layoutWithContent:(void (^)(NSView *))configure;
- (void)discard;
- (void)show;
- (void)pauseClock;
- (void)resumeClock;
- (CurtainAction)trackMenuFrom:(NSButton *)button;
- (void)cancelMenu;
- (void)beginPeek;
- (void)beginTransition;
- (void)animateTo:(EyePair)to completion:(void (^)(void))done;
- (void)revealDesktop:(void (^)(void))done;
- (void)concealControls;
- (void)prepareForBlackout;
- (void)restoreMenu;
- (void)reactivatePrevious;
- (void)cancelBlackout;
- (void)hide;
@end
