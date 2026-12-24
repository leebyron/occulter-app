#import <Cocoa/Cocoa.h>

static inline BOOL guardSessionLocked(void) {
    NSDictionary *s=CFBridgingRelease(CGSessionCopyCurrentDictionary());
    return [s[@"CGSSessionScreenIsLocked"] boolValue];
}
