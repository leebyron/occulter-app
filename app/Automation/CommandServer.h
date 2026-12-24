#import <Foundation/Foundation.h>
#import "Session/SessionState.h"

@class AwakeSession;

// A hide request has a synchronous result. The menu can also report a
// filter that stopped later, after the helper successfully launched.
typedef NS_ENUM(unsigned, HideResult) {
    HideStarted, HideUnavailable, HideAwaitingAccess, HideBlockingFailed
};

@protocol CommandDelegate <NSObject>
- (SessionState)commandState;
- (BOOL)canHideFromCommand;
- (HideResult)hideFromCommand;
- (void)requestWake;
- (void)toggleAwake;
- (BOOL)stayAwakeActive;
@end

/// CLI messages and main-actor App Intents use the same synchronous handler.
/// Only the CLI needs the local message port.
@interface CommandServer : NSObject
- (instancetype)initWithSession:(AwakeSession *)session delegate:(id<CommandDelegate>)delegate;
- (void)start;
- (void)stop;
/// Accept an array of command strings on the main thread. Return an error string
/// under "error" or a status snapshot with a human-readable message.
- (NSDictionary *)handleCommand:(NSArray *)args;
@end
