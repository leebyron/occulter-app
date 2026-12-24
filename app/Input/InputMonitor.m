#import <Cocoa/Cocoa.h>
#import "Input/InputMonitor.h"
#import "Input/WakeSource.h"

static double inputTime(void) { return NSProcessInfo.processInfo.systemUptime; }

@implementation InputMonitor {
    __weak id<InputMonitorDelegate> delegate;
    NSTimer *poller;
    InputSample sample;
    NSTimeInterval activity,pausedIdle,ignoreUntil,lastWake;
    InputMode scheduledMode;
}
- (instancetype)initWithDelegate:(id<InputMonitorDelegate>)owner {
    if ((self=[super init])) delegate=owner;
    return self;
}
- (void)dealloc { [poller invalidate]; }
+ (BOOL)countersAvailable { return inputCount()>0; }
- (BOOL)settling { return inputTime()<ignoreUntil; }
- (BOOL)recentlyWoke { return inputTime()-lastWake<=1; }
- (void)resetIdle { activity=inputTime(); pausedIdle=0; }
- (void)noteWake { lastWake=activity=inputTime(); }
- (void)beginHide { [self stop]; ignoreUntil=inputTime()+inputSettleTime; }
- (void)pause {
    pausedIdle=delegate.idleDelay?MAX(0,inputTime()-activity):0;
    [self stop];
}
- (void)resume { activity=inputTime()-pausedIdle; }
- (double)idleSeconds { return inputTime()-activity; }
- (double)idleRemaining {
    double delay=delegate.idleDelay;
    return delay?delay-(inputTime()-activity):INFINITY;
}
- (void)stop {
    [poller invalidate]; poller=nil;
    cancelInputCheck(&sample);
    scheduledMode=InputStopped;
}
- (InputSource)sourceWithin:(double)window { return recentInputSource(window); }
- (void)checkInputSince:(double)start {
    InputMode mode=delegate.inputMode;
    BOOL hidden=mode!=InputIdle;
    uint64_t generation=sample.generation;
    double observed=inputTime();
    BOOL protectedWake=mode==InputProtected;
    // Limit protected wake attribution to this sample plus 10 ms of slack.
    // Using the full 650 ms every time lets an earlier agent action mask a click.
    if (protectedWake && [self sourceWithin:MIN(.65,observed-start+.01)]==InputDevice) {
        // Invalidate any delayed reply before it can clear a newer check.
        cancelInputCheck(&sample);
        lastWake=observed;
        [self->delegate requestWake];
        return;
    }
    // powerd can report the source after the HID count changes. Share the
    // first deadline across a burst, but let fresh device evidence win above.
    if (sample.checking) return;
    sample.checking=YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (generation!=self->sample.generation) return;
        self->sample.checking=NO;
        if (self->delegate.inputMode!=mode) return;
        double window=protectedWake?MIN(.65,inputTime()-start+.01):.65;
        if ([self sourceWithin:window]!=InputScripted) {
            if (hidden) {
                self->lastWake=inputTime();
                [self->delegate requestWake];
                return;
            }
            self->activity=observed;
        }
        // Continuous synthetic input must not starve the inactivity deadline.
        if (!hidden) [self evaluateIdle];
    });
}
- (void)evaluateIdle {
    if (delegate.inputMode!=InputIdle) return;
    if (self.idleRemaining<=0) { [delegate idleExpired]; return; }
    [delegate idleProgress];
    if (poller && poller.timeInterval!=[self pollInterval]) [self schedule];
}
- (void)tick {
    InputMode mode=delegate.inputMode;
    if (mode==InputStopped) return;
    double time=inputTime();
    // The tap alone owns wake while blocking. Keep health checks running.
    if (![delegate inputPollAt:time] || mode==InputBlocked) return;
    if (sample.checking && mode!=InputProtected) return;
    double start=sample.sampledAt;
    if (sampleInput(&sample,time,mode==InputIdle?0:ignoreUntil)) [self checkInputSince:start];
    else if (mode==InputIdle) [self evaluateIdle];
}
- (double)pollInterval {
    // At 50 ms, idle wakeups more than doubled in the hidden-screen benchmark.
    if (delegate.inputMode!=InputIdle) return .12;
    double remaining=MIN(self.idleRemaining,delegate.awakeRemaining);
    // Stay within the 650 ms attribution window, including the 100 ms delay.
    return remaining<=2?.125:remaining<=61?.25:.45;
}
- (void)schedule {
    InputMode mode=delegate.inputMode;
    if (mode==scheduledMode && mode!=InputIdle && poller.valid) return;
    [self stop];
    if (mode==InputStopped) return;
    scheduledMode=mode;
    if (mode!=InputBlocked) beginInputSample(&sample,inputTime(),mode!=InputIdle);
    __weak InputMonitor *owner=self;
    poller=[NSTimer timerWithTimeInterval:[self pollInterval] repeats:YES block:^(NSTimer *timer){
        [owner tick];
    }];
    poller.tolerance=mode==InputIdle?.025:.01;
    [NSRunLoop.mainRunLoop addTimer:poller forMode:NSRunLoopCommonModes];
}
@end
