// Drive the production poll loop and callback channel with synthetic panels.
#define main previousTests
#include "guard-panel-test.m"
#undef main
#import "Display/DisplayEvents.m"
int main(){@autoreleasepool{
    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    loadBrightnessControls();readLevel=getBrightness;writeLevel=setBrightness;adjustable=adjustablePanel;
    int f[2],r[2]; assert(!pipe(f)&&!pipe(r));
    dup2(f[0],0);dup2(r[1],1);close(f[0]);close(r[1]);
    int writer=f[1], reader=r[0];
    dispatch_queue_t queue=dispatch_queue_create("test.display",DISPATCH_QUEUE_SERIAL);
    dispatch_source_t source=observeDisplayEvents(queue,^(NSSet *added){
        assert(sendGuardCommand(writer,DisplayChanged));
    });
    assert(source);
    attachStep=1;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT,0),^{
        assert(guardCommand(reader)=='1');
        usleep(40000);
        displayChanged(1,kCGDisplayBeginConfigurationFlag,NULL);
        displayChanged(3,kCGDisplayAddFlag,NULL);
        usleep(80000);
        assert(sendGuardCommand(writer,VerifyBlack));
        double sent=now();
        assert(guardCommand(reader)==BlackConfirmed);
        assert(now()-sent>=.12);
        usleep(40000);
        assert(sendGuardCommand(writer,EndProtection));
        close(writer);
    });
    assert(!runDisplayHelper(0,NO,YES) && !locks && attachStep>8);
    dispatch_source_cancel(source);
    assert(gammaMax[3]==.68f && levels[3]==.42f);
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
    fprintf(stderr,"Direct callback, retry and settle burst passed\n");
    return 0;
}}
