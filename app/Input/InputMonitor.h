#import <Foundation/Foundation.h>

static const NSTimeInterval inputSettleTime=.65;

typedef NS_ENUM(unsigned, InputMode) {
    InputStopped, InputIdle, InputHidden, InputProtected, InputBlocked
};

@protocol InputMonitorDelegate <NSObject>
- (InputMode)inputMode;
- (NSTimeInterval)idleDelay;
- (NSTimeInterval)awakeRemaining;
/// Check helper and tap health on the same poll used for input.
- (BOOL)inputPollAt:(NSTimeInterval)time;
- (void)requestWake;
- (void)idleExpired;
- (void)idleProgress;
@end

/// Main-loop owner of aggregate activity and delayed attribution. Call stop
/// before changing hidden sessions. Rescheduling the same hide preserves checks.
@interface InputMonitor : NSObject
- (instancetype)initWithDelegate:(id<InputMonitorDelegate>)delegate;
+ (BOOL)countersAvailable;
@property(nonatomic,readonly) NSTimeInterval idleRemaining, idleSeconds;
@property(nonatomic,readonly) BOOL settling, recentlyWoke;
- (void)resetIdle;
- (void)noteWake;
- (void)beginHide;
- (void)pause;
- (void)resume;
- (void)stop;
- (void)schedule;
@end
