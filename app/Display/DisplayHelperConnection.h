#import <Foundation/Foundation.h>

@class DisplayHelperConnection;

@protocol DisplayHelperDelegate <NSObject>
- (void)helperReady:(DisplayHelperConnection *)connection;
- (void)helperConfirmedBlack:(DisplayHelperConnection *)connection;
- (void)helperDetectedSecondReset:(DisplayHelperConnection *)connection;
- (void)helperFailedToHide:(DisplayHelperConnection *)connection;
- (void)helperWatchingCurtain:(DisplayHelperConnection *)connection;
- (void)helperWillTerminateStalledTask:(DisplayHelperConnection *)connection;
- (void)helperExited:(DisplayHelperConnection *)connection failed:(BOOL)failed;
@end

// One child per connection. All methods and delegate callbacks run on the
// main thread. A restored child may continue guarding the authentication cover.
@interface DisplayHelperConnection : NSObject
/// True while the command channel accepts blackout commands, before restoration.
@property(nonatomic,readonly) BOOL controlling;
- (instancetype)initWithDelegate:(id<DisplayHelperDelegate>)delegate;
- (BOOL)launchForSeconds:(int)seconds animate:(BOOL)animate protect:(BOOL)protect;
/// Disarm the startup watchdog after the caller has finished the blackout handoff.
- (void)completeStartup;
/// Pass system uptime from the input poll. A missed reply deadline requests wake.
- (BOOL)heartbeatAt:(NSTimeInterval)time;
- (void)displayChanged;
- (BOOL)verifyAttachment;
- (BOOL)verifyBlack;
// YES means the request to guard the curtain was written to the pipe.
// Wait for helperWatchingCurtain: before treating restoration as complete.
- (BOOL)restoreWatchingCurtain:(BOOL)watch;
/// Release a protected child after authentication, a permitted nearby wake
/// or system handoff. During blackout this also starts the restoration watchdog.
- (void)endProtection;
@end
