#import "Display/DisplayRecovery.h"
#include <assert.h>

@interface TestRecovery : DisplayRecovery
@property NSTimeInterval delay;
@end
@implementation TestRecovery
- (void)scheduleAfter:(NSTimeInterval)delay { self.delay=delay; }
@end

@interface RecoveryTest : NSObject <DisplayRecoveryDelegate>
@end
@implementation RecoveryTest {
    BOOL allowed;
    int completions;
}
- (BOOL)canRecoverDisplays { return allowed; }
- (void)displayRecoveryFinished { assert(NSThread.isMainThread); completions++; }
- (void)run {
    __block int calls=0;
    TestRecovery *r=[[TestRecovery alloc] initWithDelegate:self restore:^BOOL{
        assert(!NSThread.isMainThread);
        return ++calls==8;
    }];
    [r retry];
    assert(!r.incomplete);
    allowed=YES;
    for (int i=0;i<8;i++) {
        r.delay=0;
        if (i==6) [r restartAfter:0]; else [r retry];
        [r retry];
        assert(r.incomplete);
        NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:2];
        while (completions==i && limit.timeIntervalSinceNow>0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        assert(completions==i+1 && calls==completions);
        assert(r.pending==(i!=7) && r.incomplete==r.pending);
        assert(r.delay==(i<5?3<<i:i==6?3:0));
    }
}
@end
int main(void) { @autoreleasepool {
    [[RecoveryTest new] run];
    puts("Serialized recovery, backoff, restart and successful retry passed");
} }
