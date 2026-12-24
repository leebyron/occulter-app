#import "panel-fixture.h"
@implementation DarkDisplays (Fixture)
- (BOOL)testHalfFade { return fadeFrame(screens.allValues,.5); }
@end
int main(){@autoreleasepool{
    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    loadBrightnessControls();readLevel=getBrightness;writeLevel=setBrightness;adjustable=adjustablePanel;
    int lock=acquireFileLock(temp);assert(lock>=0);
    DarkDisplays *screens=[DarkDisplays new];
    assert([screens scan:"test" deferBlack:YES checkingAttachment:NO]==0 && screens.count==2);
    assert([screens testHalfFade]);
    assert(gammaMax[1]==.5f && gammaMax[2]==.425f);
    assert(recoverDisplays()==NO); // helper still owns the session
    close(lock);
    assert(recoverDisplays() && gammaMax[1]==1 && gammaMax[2]==.85f);
    lock=acquireFileLock(temp);assert(lock>=0);
    screens=[DarkDisplays new];
    assert([screens scan:"test" deferBlack:YES checkingAttachment:NO]==0);
    assert(![screens fadeToBlack]);
    assert(!gammaMax[1] && !levels[1] && !gammaMax[2] && !levels[2]);
    [screens fadeToVisibleWatching:nil];
    assert(gammaMax[1]==1 && levels[1]==.65f && gammaMax[2]==.85f && levels[2]==.75f);
    assert(![screens fadeToBlack]);
    assert(!gammaMax[1] && !levels[1] && !gammaMax[2] && !levels[2]);
    connected[2]=0; connected[3]=1;
    gammaMax[1]=.94f;
    assert([screens scan:"test" deferBlack:NO checkingAttachment:NO]==0 && !gammaMax[3] && !levels[3]);
    connected[2]=1;
    assert([screens scan:"test" deferBlack:NO checkingAttachment:NO]==0 && !gammaMax[2] && !levels[2]);
    connected[1]=0;
    close(lock);
    assert(recoverDisplays());
    assert(gammaMax[2]==.85f && levels[2]==.75f && gammaMax[3]==.68f && levels[3]==.42f);
    assert([NSFileManager.defaultManager fileExistsAtPath:screenRecord(displayIdentity(1)).path]);
    connected[1]=1;
    assert(recoverDisplays() && gammaMax[1]==.94f && levels[1]==.65f);
    assert(![NSFileManager.defaultManager fileExistsAtPath:screenRecord(displayIdentity(1)).path]);
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
    puts("Three panel UUID recovery, reattach, brightness, gamma and simulated crash passed");
}}
