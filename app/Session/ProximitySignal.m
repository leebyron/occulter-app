#import "Session/ProximitySignal.h"

// Leave one second of slack between starting the input sampler and
// requiring three observed idle seconds at the seven-second deadline.
static const double sampleDelay=3, staleAfter=5, departureDelay=7;
static const NSUInteger requiredSamples=3;
static const double enterNearby=-65, remainNearby=-70;

@implementation ProximitySignal {
    double strength,lastSample,lastNear;
    NSUInteger generation,strongCount;
    BOOL armed;
    NSTimer *check;
}
// Switching to authentication-only must preserve continuity but discard
// any pending departure. Re-arm on a new near reading when enabled again.
- (void)setWatchingDeparture:(BOOL)watch {
    if (_watchingDeparture==watch) return;
    _watchingDeparture=watch;
    [self cancelDeparture];
}
- (void)dealloc { [check invalidate]; }
- (void)checkActivity:(BOOL)needed {
    if (needed==_checkingActivity) return;
    _checkingActivity=needed;
    if (self.activityCheckChanged) self.activityCheckChanged();
}
// Require physical inactivity only in the final seconds of a possible
// departure. A strong, steady signal needs no repeating HID poll.
- (void)scheduleCheckAfter:(double)delay {
    if (!self.activityCheckChanged || check.valid) return;
    __weak ProximitySignal *owner=self;
    check=[NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer){
        ProximitySignal *s=owner;
        if (!s || s->check!=timer) return;
        s->check=nil;
        double remaining=s->lastNear+sampleDelay-NSProcessInfo.processInfo.systemUptime;
        if (remaining>0) [s scheduleCheckAfter:remaining];
        else [s checkActivity:YES];
    }];
    check.tolerance=.25;
}
- (void)cancelDeparture {
    [check invalidate]; check=nil;
    [self checkActivity:NO];
    armed=NO;
}
- (void)invalidate {
    [self cancelDeparture];
    strength=0;
    strongCount=0;
    generation++;
}
- (void)expireAt:(double)time {
    if (strongCount && time-lastSample>=staleAfter) {
        strongCount=0;
        generation++;
    }
}
- (void)observeRSSI:(NSInteger)rssi at:(double)time {
    if (rssi>=0 || rssi< -127) return;
    [self expireAt:time];
    // Smooth wrist movement, but never carry a strong average across a gap.
    strength=(!strength || time-lastSample>=staleAfter)?rssi:.7*strength+.3*rssi;
    lastSample=time;
    if (strength>=(strongCount>=requiredSamples?remainNearby:enterNearby)) {
        if (++strongCount>=requiredSamples && self.watchingDeparture) {
            lastNear=time;
            armed=YES;
            [self checkActivity:NO];
            [self scheduleCheckAfter:sampleDelay];
        }
    } else if (strongCount) {
        strongCount=0;
        generation++;
    }
}
- (NSUInteger)ticketAt:(double)time {
    [self expireAt:time];
    return strongCount>=requiredSamples?generation+1:0;
}
- (BOOL)consumeDepartureAt:(double)time {
    if (!armed || time-lastNear<departureDelay) return NO;
    [self cancelDeparture];
    return YES;
}
@end
