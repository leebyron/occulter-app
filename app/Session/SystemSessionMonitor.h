#import <Foundation/Foundation.h>
#import "Session/SessionState.h"

@protocol SystemSessionDelegate <NSObject>
- (void)setPause:(PauseReason)reason active:(BOOL)active;
@end

/// Delivers independent pause reasons on the main thread. Lock notifications
/// are hints. Only a reading of the session flag confirms a handoff.
@interface SystemSessionMonitor : NSObject
- (instancetype)initWithDelegate:(id<SystemSessionDelegate>)delegate;
- (void)start;
- (void)stop;
@property(nonatomic,readonly) BOOL locked, requestingLock;
- (BOOL)requestLock:(BOOL (^)(void))request;
- (void)cancelLockRequest;
@end
