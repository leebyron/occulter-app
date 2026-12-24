#define main appmain
#include "Occulter.m"
#undef main
#include <assert.h>
@interface FrozenChildTest:AppDelegate
@end
@implementation FrozenChildTest
- (void)showCover { cover=[PrivacyCover new]; }
- (void)start:(BOOL)starting {
    flow=(SessionState){.phase=ScreenHidden,.requiresAuth=YES};
    helper=[NSTask new];
    helper.launchPath=@"/bin/sleep";
    helper.arguments=@[@"60"];
    [helper launch];
    if (starting) pipe=[NSPipe pipe];
    [self watchHelper:helper starting:starting];
}
- (void)verify {
    assert(cover && !helper.running && helper.terminationReason==NSTaskTerminationReasonUncaughtSignal);
}
@end
int main(){@autoreleasepool{
    FrozenChildTest *a=[FrozenChildTest new], *b=[FrozenChildTest new];
    [a start:YES]; [b start:NO];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:18]];
    [a verify]; [b verify];
    puts("Stalled start and wake children covered and terminated");
}}
