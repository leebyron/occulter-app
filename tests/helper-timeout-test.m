#define main appmain
#include "Occulter.m"
#undef main
#import "connection-fixture.h"
#include <assert.h>
@interface FrozenChildTest:AppDelegate
@end
@implementation FrozenChildTest {
    NSTask *child;
    BOOL failed;
}
- (void)finishRestore:(BOOL)error { failed=error; helper=nil; }
- (void)showCover { cover=[PrivacyCover new]; }
- (void)start:(BOOL)starting {
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=YES};
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    child=[NSTask new];
    child.launchPath=@"/bin/sleep";
    child.arguments=@[@"60"];
    assert([helper launchTask:child]);
    if (!starting) [helper restoreWatchingCurtain:NO];
}
- (void)verify {
    assert(cover && failed && !helper && !child.running && child.terminationReason==NSTaskTerminationReasonUncaughtSignal);
}
@end
int main(){@autoreleasepool{
    FrozenChildTest *a=[FrozenChildTest new], *b=[FrozenChildTest new];
    [a start:YES]; [b start:NO];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:18]];
    [a verify]; [b verify];
    puts("Stalled start and wake children covered and terminated");
}}
