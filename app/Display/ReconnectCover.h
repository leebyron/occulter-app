#import <Cocoa/Cocoa.h>

// Keep the temporary windows independent of the authentication curtain. They
// take neither focus nor mouse input, and only cover newly online displays.
@interface ReconnectCover : NSObject
@property(nonatomic,readonly) BOOL hasWindows, hasWakeCandidates;
- (BOOL)coversWakeCandidate:(NSNumber *)display;
- (BOOL)update:(NSArray<NSScreen *> *)screens added:(NSSet<NSNumber *> *)added;
- (void)clear;
@end
