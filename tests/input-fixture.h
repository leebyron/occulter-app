// Compile the production sampler against the fixture’s HID counters.
#import "Input/InputMonitor.m"

@implementation InputMonitor (Fixture)
- (BOOL)checking { return sample.checking; }
- (BOOL)hasBaseline { return sample.baseline!=0; }
- (BOOL)polling { return poller.valid; }
- (void)disableTimer { [poller invalidate]; }
- (void)setActivity:(double)value { activity=value; }
- (double)activity { return activity; }
- (void)setIgnoreUntil:(double)value { ignoreUntil=value; }
- (void)setSampleTime:(double)value { sample.sampledAt=value; }
@end
