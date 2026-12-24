#import "Session/ProximitySignal.h"

// Leave one second of slack between starting the input sampler and
// requiring three observed idle seconds at the seven-second deadline.
static const double sampleDelay=3, staleAfter=5, departureDelay=7, silenceDelay=15;
static const NSUInteger requiredSamples=3;
static const double enterNearby=-65, remainNearby=-72, remainAuthenticatedNearby=-70;

@implementation ProximitySignal {
    double strength,lastSample,lastNear;
    NSUInteger generation,strongCount,wakeCount;
    BOOL armed,weak;
    NSInteger lastRSSI;
    double weakSince;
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
    weak=NO;
    lastRSSI=0;
    strength=0;
    strongCount=wakeCount=0;
    generation++;
}
- (void)expireAt:(double)time {
    if (time-lastSample<staleAfter) return;
    strongCount=0;
    if (wakeCount) { wakeCount=0; generation++; }
}
- (void)observeRSSI:(NSInteger)rssi at:(double)time {
    if (rssi>=0 || rssi< -127) return;
    [self expireAt:time];
    // Smooth wrist movement, but never carry a strong average across a gap.
    strength=(!strength || time-lastSample>=staleAfter)?rssi:.7*strength+.3*rssi;
    lastRSSI=rssi;
    lastSample=time;
    // A borderline signal can keep the screen visible without preserving
    // a prompt-free wake. Re-establish each independently after a dip.
    if (strength>=(wakeCount>=requiredSamples?remainAuthenticatedNearby:enterNearby)) {
        wakeCount++;
    } else if (wakeCount) {
        wakeCount=0;
        generation++;
    }
    if (strength>=(strongCount>=requiredSamples?remainNearby:enterNearby)) {
        weak=NO;
        if (++strongCount<requiredSamples) return;
        if (self.watchingDeparture) {
            lastNear=time;
            armed=YES;
            [self checkActivity:NO];
            [self scheduleCheckAfter:sampleDelay];
        }
    } else {
        if (!weak) weakSince=time;
        weak=YES;
        strongCount=0;
    }
}
// Require weak readings on both sides of the interval. A lone weak
// packet followed by silence is still a possible advertising gap.
- (BOOL)confirmedWeak {
    return weak && lastSample-weakSince>=departureDelay;
}
- (ProximitySignal *)previewSignal {
    ProximitySignal *preview=[ProximitySignal new];
    preview->strength=strength;
    preview->lastSample=lastSample;
    preview->lastRSSI=lastRSSI;
    preview->strongCount=strongCount;
    preview->weak=weak;
    preview->weakSince=weakSince;
    return preview;
}
- (PresenceSnapshot)presenceAt:(double)time {
    PresenceSnapshot reading={PresenceNoSignal,lastRSSI,time-lastSample};
    if (!lastRSSI || reading.age>=staleAfter) return reading;
    if (strongCount>=requiredSamples) reading.state=PresenceNearby;
    else if (strongCount) reading.state=PresenceChecking;
    else reading.state=self.confirmedWeak?PresenceAway:PresenceDistant;
    return reading;
}
- (NSUInteger)ticketAt:(double)time {
    [self expireAt:time];
    return wakeCount>=requiredSamples?generation+1:0;
}
- (BOOL)consumeDepartureAt:(double)time {
    if (!armed || (!self.confirmedWeak && time-lastSample<silenceDelay)) return NO;
    [self cancelDeparture];
    return YES;
}
@end
