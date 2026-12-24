#import "Automation/CommandServer.h"
#import "Automation/Commands.h"
#import "Session/AwakeSession.h"

@implementation CommandServer {
    CFMessagePortRef commandPort;
    AwakeSession *awakeSession;
    __weak id<CommandDelegate> delegate;
}
- (instancetype)initWithSession:(AwakeSession *)session delegate:(id<CommandDelegate>)owner {
    if ((self=[super init])) {
        awakeSession=session;
        delegate=owner;
    }
    return self;
}
- (void)dealloc { [self stop]; }
- (void)stop {
    if (!commandPort) return;
    CFMessagePortInvalidate(commandPort);
    CFRelease(commandPort);
    commandPort=NULL;
}
- (NSDictionary *)handleCommand:(NSArray *)args {
    NSString *error=commandError(args);
    if(error) return @{@"error":error};
    NSString *op=args[0],*value=args.lastObject;
    SessionState flow=delegate.commandState;
    BOOL status=[op isEqual:@"status"];
    if(!status && flow.pauses) return @{@"error":@"Occulter is paused by macOS."};
    if([op isEqual:@"hide"]) {
        if(![delegate canHideFromCommand])
            return @{@"error":@"The screen is already hidden or changing state."};
        HideResult result=[delegate hideFromCommand];
        if(result==HideAwaitingAccess) return @{@"error":@"Finish or cancel Accessibility setup before hiding the screen."};
        if(result==HideBlockingFailed) return @{@"error":@"Could not block input. Check Accessibility access for Occulter."};
        if(result!=HideStarted) return @{@"error":@"Could not hide the screen."};
    } else if([op isEqual:@"show"]) {
        if(flow.phase==ScreenHidden) {
            [delegate requestWake];
            flow=delegate.commandState;
            if(flow.phase==ScreenHidden) return @{@"error":@"Could not wake the display. Try again."};
        } else if(flow.phase!=Awake && flow.phase!=Authenticating && flow.phase!=Waking && flow.phase!=Revealing) {
            return @{@"error":@"The display is changing state. Try again."};
        }
    } else if([op isEqual:@"toggle"]) {
        [delegate toggleAwake];
    } else if([op isEqual:@"stop"]) {
        [awakeSession stop];
    } else if([op isEqual:@"until"]) {
        [awakeSession startUntilMinute:commandTime(value)];
    } else if([op isEqual:@"awake"]) {
        BOOL forever=args.count==1 || [value isEqual:@"forever"];
        [awakeSession select:forever?-1:commandMinutes(value)];
    } else if([op isEqual:@"extend"]) {
        error=[awakeSession extendByMinutes:commandMinutes(value)];
        if(error) return @{@"error":error};
    }
    flow=delegate.commandState;
    double remaining=awakeSession.remaining;
    NSString *label=flow.temporaryAwake?@"Stay Awake · While hidden":!awakeSession.choice?@"Stay Awake off":awakeSession.deadline?
        [@"Stay Awake · " stringByAppendingString:countdownText(remaining)]:@"Stay Awake · Forever";
    if(flow.pauses) label=[label stringByAppendingString:@" (paused)"];
    if(flow.phase!=Awake) label=[label stringByAppendingString:flow.phase==HidingScreen?@" · Hiding screen":@" · Screen covered"];
    if([op isEqual:@"show"]) {
        if(flow.phase==Awake) label=@"Screen visible";
        else if(flow.requiresAuth && flow.phase!=Revealing) label=@"Authenticate on your Mac to show the screen";
        else label=@"Showing screen";
    }
    NSMutableDictionary *result=[@{@"running":@YES,@"awake":@([delegate stayAwakeActive]),
        @"temporaryAwake":@(flow.temporaryAwake),@"paused":@(flow.pauses!=0),
        @"covered":@(flow.phase!=Awake),@"idleMinutes":@(awakeSession.idleMinutes),@"message":label} mutableCopy];
    if(awakeSession.deadline) result[@"secondsRemaining"]=@(MAX(0,ceil(remaining)));
    return result;
}

static CFDataRef commandReceived(CFMessagePortRef port,SInt32 msg,CFDataRef data,void *info) {
    @autoreleasepool {
        id args=nil;
        if(msg==1 && data && CFDataGetLength(data)<=1024)
            args=[NSJSONSerialization JSONObjectWithData:(__bridge NSData *)data options:0 error:nil];
        NSDictionary *reply=[(__bridge CommandServer *)info handleCommand:args];
        return CFBridgingRetain([NSJSONSerialization dataWithJSONObject:reply options:0 error:nil]);
    }
}
- (void)start {
    if (commandPort) return;
    CFMessagePortContext ctx={0,(__bridge void *)self,NULL,NULL,NULL};
    commandPort=CFMessagePortCreateLocal(NULL,(__bridge CFStringRef)commandPortName(),commandReceived,&ctx,NULL);
    if(!commandPort){ NSLog(@"Could not register Occulter command port"); return; }
    CFRunLoopSourceRef source=CFMessagePortCreateRunLoopSource(NULL,commandPort,0);
    if (!source) { [self stop]; return; }
    CFRunLoopAddSource(CFRunLoopGetMain(),source,kCFRunLoopCommonModes);
    CFRelease(source);
}
@end
