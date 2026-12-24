#define main oldTests
#include "guard-panel-test.m"
#undef main

int main(void) {@autoreleasepool {
    int channel[2];
    assert(!pipe(channel));
    double start=now();
    unsigned written=0;
    while (sendGuardCommand(channel[1],OwnerAlive)) written++;
    assert((errno==EAGAIN || errno==EWOULDBLOCK) && written && now()-start<1);
    close(channel[0]);
    assert(!sendGuardCommand(channel[1],VerifyBlack) && errno==EPIPE);
    close(channel[1]);

    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    loadBrightnessControls();
    readLevel=getBrightness; writeLevel=setBrightness; adjustable=adjustablePanel;
    connected[2]=0;
    for (int i=0;i<2;i++) {
        int input[2],output[2];
        assert(!pipe(input) && !pipe(output));
        dup2(input[0],STDIN_FILENO); close(input[0]);
        dup2(output[1],STDOUT_FILENO); close(output[1]);
        int reader=output[0],writer=input[1];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT,0),^{
            assert(guardCommand(reader)=='1');
            assert(sendGuardCommand(writer,OwnerAlive));
            assert(guardCommand(reader)==HelperAlive);
            assert(sendGuardCommand(writer,ShowCurtain));
            assert(sendGuardCommand(writer,DisplayChanged));
            assert(sendGuardCommand(writer,VerifyBlack));
            assert(guardCommand(reader)==WatchingCurtain);
            if (i==0) assert(sendGuardCommand(writer,EndProtection));
            close(writer);
        });
        assert(runDisplayHelper(0,NO,YES)==0 && locks==i);
        close(reader);
    }
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
    fprintf(stderr,"Full and closed pipe, heartbeat acknowledgement, queued changes, and real EOF handoff passed\n");
    return 0;
}}
