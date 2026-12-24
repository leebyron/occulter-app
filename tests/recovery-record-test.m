#define main oldTests
#include "guard-panel-test.m"
#undef main
int main(void) {@autoreleasepool {
    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    assert(temp);
    int lock=acquireFileLock(temp);
    assert(lock>=0);
    assert(acquireFileLock(temp)<0 && errno==EWOULDBLOCK);
    loadBrightnessControls();
    readLevel=getBrightness; writeLevel=setBrightness; adjustable=adjustablePanel;
    NSURL *record=screenRecord(displayIdentity(1));
    float values[12]={0,.2,.5,.9,0,.2,.5,.9,0,.2,.5,.9};
    gammaMax[1]=0;
    assert(saveDisplayState(record,1,values,4,4,.65));
    assert(restoreState(record) && gammaMax[1]==.9f);
    gammaMax[1]=.5;
    values[4]=NAN;
    assert(saveDisplayState(record,1,values,4,4,.65));
    assert(!restoreState(record) && gammaMax[1]==.5f);
    assert([NSFileManager.defaultManager fileExistsAtPath:record.path]);
    close(lock);
    lock=acquireFileLock(temp); assert(lock>=0); close(lock);
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
    puts("Changed gamma capacity restored and malformed record preserved");
    return 0;
}}
