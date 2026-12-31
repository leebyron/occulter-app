#pragma once
#import "Session/Proximity.h"

/// Internal signal state. Times use system uptime in seconds.
/// A continuous stretch of strong readings can authorize one ordinary wake.
/// An interruption invalidates every earlier ticket, even after a return.
@interface ProximitySignal : NSObject
@property(nonatomic) BOOL watchingDeparture;
@property(nonatomic,copy) void (^activityCheckChanged)(void);
@property(nonatomic,readonly) BOOL checkingActivity;
- (void)observeRSSI:(NSInteger)rssi at:(double)time;
/// Seed a display-only signal without copying the departure sampler.
- (ProximitySignal *)previewSignal;
- (PresenceSnapshot)presenceAt:(double)time;
- (NSUInteger)ticketAt:(double)time;
/// While Away accepts a fresh strong reading without waiting for continuity.
- (BOOL)nearbyForWakeAt:(double)time;
- (BOOL)consumeDepartureAt:(double)time;
- (void)invalidate;
@end
