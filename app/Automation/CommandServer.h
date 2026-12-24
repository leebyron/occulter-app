// Included inside AppDelegate's implementation. Handle each command on the
// main run loop so menu actions and automation share one session.
/// Accept an array of command strings on the main thread. Return an error string
/// under "error" or a status snapshot with a human-readable message.
- (NSDictionary *)handleCommand:(NSArray *)args {
    NSString *error=commandError(args);
    if(error) return @{@"error":error};
    NSString *op=args[0],*value=args.lastObject;
    BOOL status=[op isEqual:@"status"];
    if(!status && flow.pauses) return @{@"error":@"Occulter is paused by macOS."};
    if([op isEqual:@"hide"]) {
        if(flow.phase!=Awake || cover || helper || pending || recovering)
            return @{@"error":@"The screen is already hidden or changing state."};
        HideResult result=[self dark:0];
        if(result==HideAwaitingAccess) return @{@"error":@"Finish or cancel Accessibility setup before hiding the screen."};
        if(result==HideBlockingFailed) return @{@"error":@"Could not block input. Check Accessibility access for Occulter."};
        if(result!=HideStarted) return @{@"error":@"Could not hide the screen."};
    } else if([op isEqual:@"show"]) {
        if(flow.phase==ScreenHidden) {
            [self requestWake];
            if(flow.phase==ScreenHidden) return @{@"error":@"Could not wake the display. Try again."};
        } else if(flow.phase!=Awake && flow.phase!=Authenticating && flow.phase!=Waking && flow.phase!=Revealing) {
            return @{@"error":@"The display is changing state. Try again."};
        }
    } else if([op isEqual:@"toggle"]) {
        [self toggleAwake];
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
    NSMutableDictionary *result=[@{@"running":@YES,@"awake":@([self stayAwakeActive]),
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
        NSDictionary *reply=[(__bridge AppDelegate *)info handleCommand:args];
        return CFBridgingRetain([NSJSONSerialization dataWithJSONObject:reply options:0 error:nil]);
    }
}
- (void)startCommands {
    CFMessagePortContext ctx={0,(__bridge void *)self,NULL,NULL,NULL};
    commandPort=CFMessagePortCreateLocal(NULL,(__bridge CFStringRef)commandPortName(),commandReceived,&ctx,NULL);
    if(!commandPort){ NSLog(@"Could not register Occulter command port"); return; }
    CFRunLoopSourceRef source=CFMessagePortCreateRunLoopSource(NULL,commandPort,0);
    CFRunLoopAddSource(CFRunLoopGetMain(),source,kCFRunLoopCommonModes);
    CFRelease(source);
}
