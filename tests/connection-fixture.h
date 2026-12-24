#import "Display/DisplayHelperProtocol.h"
// Supply a stand-in executable while using the production pipes, watchdogs,
// message reader and termination handler. Never launch the real display helper.
@interface DisplayHelperConnection (Fixture)
@property(nonatomic,readonly) NSTask *task;
@property(nonatomic,readonly) NSPipe *commands;
@property(nonatomic,readonly) NSTimer *watchdog;
@property(nonatomic,readonly) NSTimer *curtainHeartbeat;
- (BOOL)launchTask:(NSTask *)task;
@end
