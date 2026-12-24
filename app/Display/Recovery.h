#import <Cocoa/Cocoa.h>

/// Acquire the nonblocking advisory lock and keep its descriptor until the
/// transaction ends. The app instance and the display snapshot use distinct locks.
int acquireFileLock(NSURL *url);
NSURL *recoveryRecordURL(void);

/// Restore connected panels under the snapshot lock. Safe to retry.
BOOL recoverDisplays(void);

/// Helper operations below run with the display lock already held.
BOOL restoreConnectedDisplays(void);
NSURL *screenRecord(NSString *uid);
NSString *displayIdentity(CGDirectDisplayID d);
BOOL validDisplayRecord(NSDictionary *s);
BOOL saveDisplayState(NSURL *url, CGDirectDisplayID d, float *rgb,uint32_t n,uint32_t count, float level);
BOOL loadBrightnessControls(void);
BOOL readBrightness(CGDirectDisplayID d,float *level);
int writeBrightness(CGDirectDisplayID d,float level);
