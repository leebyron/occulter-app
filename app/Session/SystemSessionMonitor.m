#import "Session/SystemSessionMonitor.h"
#import "Session/SessionLock.h"

@implementation SystemSessionMonitor {
    __weak id<SystemSessionDelegate> delegate;
    NSMutableArray<void (^)(void)> *removals;
    uint64_t observation;
    NSTimer *check;
    NSTimeInterval requestUntil;
}
- (instancetype)initWithDelegate:(id<SystemSessionDelegate>)owner {
    if ((self=[super init])) delegate=owner;
    return self;
}
- (BOOL)locked { return guardSessionLocked(); }
- (BOOL)requestingLock { return requestUntil>NSProcessInfo.processInfo.systemUptime; }
- (void)cancelLockRequest {
    [check invalidate]; check=nil;
    requestUntil=0;
}
- (void)confirmLock {
    [self cancelLockRequest];
    if (self.locked) [delegate setPause:PauseLock active:YES];
}
- (BOOL)requestLock:(BOOL (^)(void))request {
    [self cancelLockRequest];
    requestUntil=NSProcessInfo.processInfo.systemUptime+5;
    if (!request()) { [self cancelLockRequest]; return NO; }
    // The request can synchronously deliver a notification or miss it entirely.
    if (!requestUntil) return YES;
    if (self.locked) [self confirmLock];
    else {
        __weak SystemSessionMonitor *owner=self;
        check=[NSTimer scheduledTimerWithTimeInterval:5 repeats:NO block:^(NSTimer *timer){
            [owner confirmLock];
        }];
    }
    return YES;
}
- (void)reconcile:(uint64_t)generation expected:(BOOL)expected attempts:(int)attempts {
    if (observation!=generation) return;
    BOOL locked=self.locked;
    if (locked==expected) { [delegate setPause:PauseLock active:locked]; return; }
    if (!attempts) return;
    __weak SystemSessionMonitor *owner=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [owner reconcile:generation expected:expected attempts:attempts-1];
    });
}
- (void)observed:(PauseReason)reason active:(BOOL)active {
    if (reason==PauseLock) {
        [self cancelLockRequest];
        [self reconcile:++observation expected:active attempts:4];
        return;
    }
    // Check for a lock before releasing a different, overlapping pause.
    if (!active) [delegate setPause:PauseLock active:self.locked];
    [delegate setPause:reason active:active];
}
- (void)observePause:(PauseReason)reason center:(NSNotificationCenter *)center start:(NSString *)start end:(NSString *)end {
    __weak SystemSessionMonitor *owner=self;
    for (NSString *name in @[start,end]) {
        id token=[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
            [owner observed:reason active:[note.name isEqual:start]];
        }];
        [removals addObject:^{ [center removeObserver:token]; }];
    }
}
- (void)start {
    if (removals) return;
    removals=[NSMutableArray array];
    NSNotificationCenter *workspace=NSWorkspace.sharedWorkspace.notificationCenter;
    NSDistributedNotificationCenter *distributed=NSDistributedNotificationCenter.defaultCenter;
    [self observePause:PauseSleep center:workspace start:NSWorkspaceWillSleepNotification end:NSWorkspaceDidWakeNotification];
    [self observePause:PauseDisplays center:workspace start:NSWorkspaceScreensDidSleepNotification end:NSWorkspaceScreensDidWakeNotification];
    [self observePause:PauseSession center:workspace start:NSWorkspaceSessionDidResignActiveNotification end:NSWorkspaceSessionDidBecomeActiveNotification];
    [self observePause:PauseSaver center:distributed start:@"com.apple.screensaver.didstart" end:@"com.apple.screensaver.didstop"];
    [self observePause:PauseLock center:distributed start:@"com.apple.screenIsLocked" end:@"com.apple.screenIsUnlocked"];
    if (self.locked) [delegate setPause:PauseLock active:YES];
}
- (void)stop {
    observation++;
    [self cancelLockRequest];
    for (void (^remove)(void) in removals) remove();
    removals=nil;
}
- (void)dealloc { [self stop]; }
@end
