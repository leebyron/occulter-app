#import "Display/DisplayRecovery.h"
#import "Diagnostics.h"

@implementation DisplayRecovery {
    __weak id<DisplayRecoveryDelegate> delegate;
    BOOL (^restore)(void);
    NSTimer *timer;
    unsigned attempts;
    BOOL running;
}
- (instancetype)initWithDelegate:(id<DisplayRecoveryDelegate>)owner restore:(BOOL (^)(void))operation {
    if ((self=[super init])) {
        delegate=owner;
        restore=[operation copy];
    }
    return self;
}
- (void)dealloc { [timer invalidate]; }
- (BOOL)incomplete { return running || _pending; }
- (void)scheduleAfter:(NSTimeInterval)delay {
    [timer invalidate];
    __weak DisplayRecovery *owner=self;
    timer=[NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *t){
        [owner retry];
    }];
}
- (void)restartAfter:(NSTimeInterval)delay {
    attempts=0;
    if (delay>0) [self scheduleAfter:delay];
    else [self retry];
}
- (void)retry {
    if (running || ![delegate canRecoverDisplays]) return;
    [timer invalidate]; timer=nil;
    running=YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        BOOL restored=self->restore();
        dispatch_async(dispatch_get_main_queue(),^{ [self completed:restored]; });
    });
}
- (void)completed:(BOOL)restored {
    running=NO;
    _pending=!restored;
    if (restored) attempts=0;
    else if (attempts<5) {
        NSTimeInterval delay=3*(1u<<attempts++);
        os_log_error(occulterLog(),"Display recovery retry in %{public}.0f seconds",delay);
        [self scheduleAfter:delay];
    }
    [delegate displayRecoveryFinished];
}
@end
