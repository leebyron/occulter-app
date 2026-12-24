#import <Foundation/Foundation.h>

@protocol DisplayRecoveryDelegate <NSObject>
- (BOOL)canRecoverDisplays;
- (void)displayRecoveryFinished;
@end

/// Main-thread scheduler. The restore operation runs serially off the main
/// thread. A failed attempt blocks new hides even after retries run out.
@interface DisplayRecovery : NSObject
- (instancetype)initWithDelegate:(id<DisplayRecoveryDelegate>)delegate restore:(BOOL (^)(void))restore;
@property(nonatomic,readonly) BOOL pending, incomplete;
- (void)retry;
/// Reset the backoff after helper exit or a change in connected displays.
- (void)restartAfter:(NSTimeInterval)delay;
@end
