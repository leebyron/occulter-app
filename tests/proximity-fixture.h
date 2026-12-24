#import "Session/Proximity.h"
#import "Session/ProximitySignal.h"

// Inject deterministic readings without exposing Bluetooth writes to app callers.
@interface Proximity (Fixture)
@property(nonatomic,readonly) ProximitySignal *signal;
- (void)requestDevices;
@end
