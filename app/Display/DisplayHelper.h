#import <Foundation/Foundation.h>

/// Own the display lock from the first snapshot through restoration. On owner loss,
/// secure the protected session before restoring. A bounded deadline is for tests.
/// Failures: 1 capacity, 2 calibration, 3 blackout, 4 restoration, 5 poll,
/// 6 inventory or identity, 7 recovery storage or lock.
int runDisplayHelper(int seconds,BOOL animate,BOOL protect);
