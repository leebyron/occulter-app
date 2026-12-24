#import <Cocoa/Cocoa.h>

// Owned only by the menu app. The display helper must never extend this lease.
@interface KeepAwake : NSObject
@property(nonatomic) BOOL enabled;
@end
