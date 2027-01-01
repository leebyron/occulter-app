#import "Session/ProximitySignal.h"

static const double sampleDelay=3, staleAfter=5, silenceDelay=15;
static const double intervalDuration=2;
static const NSUInteger requiredSamples=3, requiredIntervals=5;
static const double instantReturn=-60, enterNearby=-65, remainNearby=-75, remainAuthenticatedNearby=-70;

@implementation ProximitySignal {
    double strength,lastSample,lastNear;
    NSUInteger generation,strongCount,wakeCount;
    BOOL armed;
    NSInteger lastRSSI;
    double intervalStart;
    NSUInteger weakIntervals;
    NSMutableArray<NSNumber *> *interval;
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
    interval=nil;
    weakIntervals=0;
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
// Use raw readings here so a brief dip cannot drag later intervals down.
// Only the current two seconds of readings need to be kept.
- (void)trackIntervalAt:(double)time {
    if (interval.count && time-intervalStart>=intervalDuration) {
        [interval sortUsingSelector:@selector(compare:)];
        NSUInteger n=interval.count;
        double median=(interval[(n-1)/2].doubleValue+interval[n/2].doubleValue)/2;
        intervalStart+=intervalDuration;
        // A skipped interval is missing evidence, never a weak vote.
        if (time-intervalStart>=intervalDuration || median>=remainNearby) {
            weakIntervals=0;
        } else if (weakIntervals<requiredIntervals) {
            weakIntervals++;
        }
        [interval removeAllObjects];
    }
    if (!weakIntervals && !interval.count) {
        if (lastRSSI>=remainNearby) return;
        intervalStart=time;
        if (!interval) interval=[NSMutableArray new];
    }
    [interval addObject:@(lastRSSI)];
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
    [self trackIntervalAt:time];
    // Once established, a return to the departure threshold is enough
    // to stop a pending hide, even when the wake ticket has expired.
    if (strongCount<requiredSamples) {
        strongCount=strength>=enterNearby?strongCount+1:0;
    }
    if (lastRSSI>=remainNearby && (armed || strongCount>=requiredSamples) && self.watchingDeparture) {
        strongCount=requiredSamples;
        if (!armed) {
            weakIntervals=0;
            [interval removeAllObjects];
        }
        lastNear=time;
        armed=YES;
        [self checkActivity:NO];
        [self scheduleCheckAfter:sampleDelay];
    }
}
// A reading at the deadline closes the fifth interval. Never hide on
// a recovered reading while waiting for the next interval to finish.
- (BOOL)confirmedWeak {
    return weakIntervals>=requiredIntervals && lastRSSI<remainNearby;
}
- (ProximitySignal *)previewSignal {
    ProximitySignal *preview=[ProximitySignal new];
    preview->strength=strength;
    preview->lastSample=lastSample;
    preview->lastRSSI=lastRSSI;
    preview->strongCount=strongCount;
    preview->interval=[interval mutableCopy];
    preview->intervalStart=intervalStart;
    preview->weakIntervals=weakIntervals;
    return preview;
}
- (PresenceSnapshot)presenceAt:(double)time {
    PresenceSnapshot reading={PresenceNoSignal,lastRSSI,time-lastSample};
    if (!lastRSSI || reading.age>=staleAfter) return reading;
    // Keep a single low outlier from flickering the nearby dot.
    if (self.confirmedWeak) reading.state=PresenceAway;
    else if (strongCount>=requiredSamples && (lastRSSI>=remainNearby || strength>=remainNearby)) reading.state=PresenceNearby;
    else if (strongCount && strongCount<requiredSamples) reading.state=PresenceChecking;
    else reading.state=PresenceDistant;
    return reading;
}
- (BOOL)nearbyForWakeAt:(double)time {
    // The first reading back at the desk can precede recovery of the
    // smoothed average. Never seed a continuity ticket from this shortcut.
    if (lastRSSI && lastRSSI>=instantReturn && time-lastSample<staleAfter) return YES;
    return [self ticketAt:time]!=0;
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
