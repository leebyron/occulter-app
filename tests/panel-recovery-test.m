#import "panel-fixture.h"
int main(){@autoreleasepool{
    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    loadControls();readLevel=getBrightness;writeLevel=setBrightness;adjustable=adjustablePanel;
    int lock=acquire(temp);assert(lock>=0);
    NSMutableDictionary *screens=[NSMutableDictionary dictionary];
    assert(syncDisplays(screens,YES)==0 && screens.count==2);
    assert(fadeFrame(screens.allValues,.5));
    assert(gammaMax[1]==.5f && gammaMax[2]==.425f);
    assert(recover()==NO); // helper still owns the session
    close(lock);
    assert(recover() && gammaMax[1]==1 && gammaMax[2]==.85f);
    lock=acquire(temp);assert(lock>=0);
    [screens removeAllObjects];
    assert(syncDisplays(screens,YES)==0);
    fadePanels(screens,NO);
    assert(!gammaMax[1] && !levels[1] && !gammaMax[2] && !levels[2]);
    fadePanels(screens,YES);
    assert(gammaMax[1]==1 && levels[1]==.65f && gammaMax[2]==.85f && levels[2]==.75f);
    fadePanels(screens,NO);
    assert(!gammaMax[1] && !levels[1] && !gammaMax[2] && !levels[2]);
    connected[2]=0; connected[3]=1;
    gammaMax[1]=.94f;
    assert(syncDisplays(screens,NO)==0 && !gammaMax[3] && !levels[3]);
    connected[2]=1;
    assert(syncDisplays(screens,NO)==0 && !gammaMax[2] && !levels[2]);
    connected[1]=0;
    close(lock);
    assert(recover());
    assert(gammaMax[2]==.85f && levels[2]==.75f && gammaMax[3]==.68f && levels[3]==.42f);
    assert([NSFileManager.defaultManager fileExistsAtPath:screenRecord(identity(1)).path]);
    connected[1]=1;
    assert(recover() && gammaMax[1]==.94f && levels[1]==.65f);
    assert(![NSFileManager.defaultManager fileExistsAtPath:screenRecord(identity(1)).path]);
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
    puts("Three panel UUID recovery, reattach, brightness, gamma and simulated crash passed");
}}
