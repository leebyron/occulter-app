#import <Foundation/Foundation.h>

typedef NS_ENUM(unsigned, PanelReadback) {
    PanelWaiting, PanelBlack, PanelSecondReset
};

/// One helper session’s panels, keyed by stable display UUID. The caller
/// holds the recovery lock across scans, fades and the final restoration.
@interface DarkDisplays : NSObject
@property(nonatomic,readonly) NSUInteger count;
@property(nonatomic,readonly) BOOL corrected;
/// Snapshot new calibration before applying black. Only defer writes when
/// the first scan is immediately followed by fadeToBlack.
- (int)scan:(const char *)reason deferBlack:(BOOL)defer checkingAttachment:(BOOL)checking;
- (int)fadeToBlack;
- (void)fadeToVisibleWatching:(dispatch_group_t)watcher;
#ifndef MOCK_DISPLAY
/// A second distinct reset allows a prepared single-display cover to take over.
- (PanelReadback)readbackSince:(double)start checkingAttachment:(BOOL)checking;
- (void)logReadback:(PanelReadback)result;
- (void)clampForLock;
#else
- (int)restoreMockDisplays;
#endif
@end
