#pragma once
#import <Foundation/Foundation.h>

// Stored in AuthenticateWhenAway. Existing NO/YES values map to 0/1.
typedef NS_ENUM(NSInteger, AwayPolicy) {
    AwayDisabled=0, AfterBeingAway=1, WhileAway=2
};

typedef NS_ENUM(NSUInteger, ProximityMode) {
    ProximityStopped,
    ProximityContinuity,  // Track nearby wake eligibility only.
    ProximityDeparture    // Also check physical inactivity before hiding.
};

typedef NS_ENUM(NSUInteger, DevicePresence) {
    PresenceInactive, PresenceNoSignal, PresenceChecking, PresenceNearby, PresenceDistant, PresenceAway
};

typedef struct {
    DevicePresence state;
    NSInteger rssi; // Last valid reading in dBm, or zero before the first sample.
    NSTimeInterval age;
} PresenceSnapshot;

typedef NS_ENUM(NSUInteger, DeviceAccess) {
    DeviceAccessUndetermined, DeviceAccessDenied, DeviceAccessGranted
};

/// Main-thread owner of Bluetooth access, device discovery and proximity.
/// Only preparePicker:ready: may prompt. A new lookup replaces the previous
/// one. Completion may be synchronous and cancellation suppresses it.
@interface Proximity : NSObject
/// Device names or availability changed outside a picker request.
@property(nonatomic,copy) void (^changed)(void);
/// Permission or model resolution removed the selection. Clear the session delay.
@property(nonatomic,copy) void (^selectionInvalidated)(void);
/// Reconcile the input sampler with checkingActivity on each transition.
@property(nonatomic,copy) void (^activityCheckChanged)(void);
/// Selected-device readings only, never Settings previews.
@property(nonatomic,copy) void (^selectedDeviceObserved)(void);
/// Prompt-free preflight for the Settings row.
@property(nonatomic,readonly) DeviceAccess deviceAccess;
/// Check an existing selection without constructing a Bluetooth manager.
- (void)validateSelection;
/// Eligible cloud-paired UUIDs mapped to display names. Names are never identity.
@property(nonatomic,readonly) NSDictionary<NSString *,NSString *> *devices;
@property(nonatomic,readonly) NSString *status;
@property(nonatomic,readonly) NSString *selection;
@property(nonatomic,readonly) AwayPolicy awayPolicy;
/// Whether Walking Away can use the saved selection without opening Settings.
@property(nonatomic,readonly) BOOL selectionReady;
/// Pass nil for None. A stale menu choice returns NO and preserves the selection.
- (BOOL)choose:(NSString *)identifier;
/// Resolve labels once per launch without prompting or opening a menu.
- (void)loadSettingsDevices:(void (^)(void))ready;
/// Show progress after authorization, then publish the settled list.
- (void)preparePicker:(void (^)(void))looking ready:(void (^)(void))ready;
- (void)cancelPicker;
- (NSString *)familyForDevice:(NSString *)identifier;

/// Authentication alone needs signal continuity but no departure timer.
- (void)monitor:(ProximityMode)mode;
/// Snapshot for the selected device. Never starts a scan.
@property(nonatomic,readonly) PresenceSnapshot presence;
/// Only while Settings is visible. Preview readings never authorize wake.
@property(nonatomic) BOOL previewingDevices;
- (PresenceSnapshot)presenceForDevice:(NSString *)identifier;
@property(nonatomic,readonly) BOOL checkingActivity;
/// Zero means unavailable. Equal nonzero tickets indicate uninterrupted proximity.
- (NSUInteger)ticketAt:(double)time;
/// While Away accepts a fresh strong reading without waiting for continuity.
- (BOOL)nearbyForWakeAt:(double)time;
/// Consume only when ready to hide. Success stops the activity sampler.
- (BOOL)consumeDepartureAt:(double)time;
@end
