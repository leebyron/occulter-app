#import "Display/DisplayHelperConnection.h"
#import "Display/DisplayHelperProtocol.h"
#import <signal.h>

static const NSTimeInterval heartbeatInterval=5;

@interface DisplayHelperConnection ()
@property(nonatomic,readonly) NSTask *task;
@property(nonatomic,readonly) NSPipe *commands;
@property(nonatomic,readonly) NSTimer *watchdog;
@property(nonatomic,readonly) NSTimer *curtainHeartbeat;
@end

@implementation DisplayHelperConnection {
    __weak id<DisplayHelperDelegate> delegate;
    NSTimeInterval nextHeartbeat,lastReply;
    BOOL restoring;
}
- (instancetype)initWithDelegate:(id<DisplayHelperDelegate>)owner {
    if ((self=[super init])) {
        delegate=owner;
        _commands=[NSPipe pipe];
    }
    return self;
}
- (void)dealloc {
    [_watchdog invalidate];
    [_curtainHeartbeat invalidate];
    // EOF is loss of the owner. Only an explicit handoff may disarm protection.
    [_commands.fileHandleForWriting closeFile];
}
- (BOOL)controlling { return _commands && !restoring; }
- (BOOL)send:(unsigned char)command {
    return _commands && sendGuardCommand(_commands.fileHandleForWriting.fileDescriptor,command);
}
- (void)displayChanged { if (self.controlling) [self send:DisplayChanged]; }
- (BOOL)verifyAttachment { return self.controlling && [self send:VerifyAttachment]; }
- (BOOL)verifyBlack { return self.controlling && [self send:VerifyBlack]; }

- (BOOL)launchForSeconds:(int)seconds animate:(BOOL)animate protect:(BOOL)protect {
    NSTask *task=[NSTask new];
    task.executableURL=NSBundle.mainBundle.executableURL;
    NSString *mode=animate?@"--blackout-fade":@"--blackout";
    task.arguments=protect?@[mode,@(seconds).stringValue,@"--guard"]:@[mode,@(seconds).stringValue];
    return [self launchTask:task];
}
- (BOOL)launchTask:(NSTask *)task {
    if (_task || !self.controlling) return NO;
    _task=task;
    task.standardInput=_commands;
    NSPipe *output=[NSPipe pipe];
    task.standardOutput=output;
    __weak DisplayHelperConnection *owner=self;
    task.terminationHandler=^(NSTask *child){
        dispatch_async(dispatch_get_main_queue(), ^{
            [owner didExit:child.terminationStatus!=0];
        });
    };
    lastReply=NSProcessInfo.processInfo.systemUptime;
    nextHeartbeat=lastReply+heartbeatInterval;
    if (![task launchAndReturnError:nil]) {
        _commands=nil;
        return NO;
    }
    [self startWatchdog];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        for (;;) @autoreleasepool {
            NSData *data=[output.fileHandleForReading readDataOfLength:1];
            if (!data.length) return;
            unsigned char byte=*(const unsigned char *)data.bytes;
            dispatch_async(dispatch_get_main_queue(), ^{ [owner receive:byte]; });
            if (byte==HelperHideFailed || byte==WatchingCurtain) return;
        }
    });
    return YES;
}
- (void)didExit:(BOOL)failed {
    [_watchdog invalidate]; _watchdog=nil;
    [_curtainHeartbeat invalidate]; _curtainHeartbeat=nil;
    _commands=nil;
    [delegate helperExited:self failed:failed];
}
- (void)receive:(unsigned char)byte {
    if (!_task.running) return;
    lastReply=NSProcessInfo.processInfo.systemUptime;
    if (byte==WatchingCurtain && restoring && _commands) {
        [_watchdog invalidate]; _watchdog=nil;
        __weak DisplayHelperConnection *owner=self;
        _curtainHeartbeat=[NSTimer timerWithTimeInterval:heartbeatInterval repeats:YES block:^(NSTimer *timer){
            [owner send:OwnerAlive];
        }];
        [NSRunLoop.mainRunLoop addTimer:_curtainHeartbeat forMode:NSRunLoopCommonModes];
        [delegate helperWatchingCurtain:self];
        return;
    }
    if (!self.controlling) return;
    switch (byte) {
        case HelperAlive: break;
        case HelperReady: [delegate helperReady:self]; break;
        case HelperHideFailed: [delegate helperFailedToHide:self]; break;
        case SecondReset: [delegate helperDetectedSecondReset:self]; break;
        case BlackConfirmed: [delegate helperConfirmedBlack:self]; break;
    }
}
// Share the existing input poll while hidden. The curtain needs its own timer
// because the poll stops before authentication.
- (BOOL)heartbeatAt:(NSTimeInterval)time {
    if (!self.controlling || !nextHeartbeat || time<nextHeartbeat) return YES;
    if (time-lastReply>=20) {
        guardLog("display helper missed heartbeats");
        return NO;
    }
    nextHeartbeat=time+heartbeatInterval;
    [self send:OwnerAlive];
    return YES;
}
- (void)completeStartup {
    if (restoring) return;
    [_watchdog invalidate]; _watchdog=nil;
}
- (void)startWatchdog {
    [_watchdog invalidate];
    __weak DisplayHelperConnection *owner=self;
    _watchdog=[NSTimer timerWithTimeInterval:15 repeats:NO block:^(NSTimer *timer){
        [owner checkStall:timer];
    }];
    [NSRunLoop.mainRunLoop addTimer:_watchdog forMode:NSRunLoopCommonModes];
}
- (void)checkStall:(NSTimer *)timer {
    if (timer!=_watchdog || !_task.running) return;
    _watchdog=nil;
    [delegate helperWillTerminateStalledTask:self];
    guardLog("display helper stalled; recovering snapshot");
    [_task terminate];
    NSTask *child=_task;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (child.running) kill(child.processIdentifier,SIGKILL);
    });
}
- (BOOL)restoreWatchingCurtain:(BOOL)watch {
    if (!self.controlling) return NO;
    restoring=YES;
    BOOL sent=watch && _task.running && [self send:ShowCurtain];
    if (!sent) {
        [_commands.fileHandleForWriting closeFile];
        _commands=nil;
    }
    if (_task.running) [self startWatchdog];
    return sent;
}
- (void)endProtection {
    [self send:EndProtection];
    if (self.controlling) {
        // System handoff during blackout still needs the restore watchdog.
        [self restoreWatchingCurtain:NO];
        return;
    }
    [_curtainHeartbeat invalidate]; _curtainHeartbeat=nil;
    [_commands.fileHandleForWriting closeFile];
    _commands=nil;
}
@end
