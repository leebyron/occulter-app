#define main oldTests
#include "guard-panel-test.m"
#undef main
static double began;
static int phase,resetCount;
static int lateBrightness(CGDirectDisplayID d,float *x){
    if(d==1 && (phase==0 || phase==3 || phase==4)){
        if(!resetCount && now()-began>.25){gammaMax[1]=1;resetCount++;}
        if(phase!=4 && resetCount==1 && now()-began>.65){gammaMax[1]=1;if (!phase) levels[1]=.7;resetCount++;}
    }
    return getBrightness(d,x);
}
int main(){@autoreleasepool{
    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    loadBrightnessControls();readLevel=lateBrightness;writeLevel=setBrightness;adjustable=adjustablePanel;
    connected[2]=0;
    int lock=acquireFileLock(temp);assert(lock>=0);close(lock);
    for(phase=0;phase<5;phase++){
        resetCount=0;
        float rgb[768]={0};rgb[255]=rgb[511]=rgb[767]=1;
        assert(saveDisplayState(screenRecord(displayIdentity(1)),1,rgb,256,256,.65));
        levels[1]=gammaMax[1]=0;
        int f[2],r[2]; assert(!pipe(f)&&!pipe(r));
        dup2(f[0],0);dup2(r[1],1);close(f[0]);close(r[1]);
        int writer=f[1],reader=r[0],mode=phase;
        began=now();
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT,0),^{
            assert(guardCommand(reader)=='1');
            assert(sendGuardCommand(writer,mode>=3?VerifyAttachment:VerifyBlack));
            if(mode==1){
                usleep(180000);
                assert(sendGuardCommand(writer,ShowCurtain));
                assert(guardCommand(reader)==WatchingCurtain);
                assert(now()-began<1);
            }else if (mode==3){
                assert(guardCommand(reader)==SecondReset);
                double elapsed=now()-began;
                assert(elapsed>.77 && elapsed<1.25);
                fprintf(stderr,"Verified fast handoff at %.3fs with brightness still absent\n",elapsed);
                assert(sendGuardCommand(writer,ShowCurtain));
                assert(guardCommand(reader)==WatchingCurtain);
            }else{
                assert(guardCommand(reader)==BlackConfirmed);
                double elapsed=now()-began;
                if(!mode) assert(elapsed>.77 && elapsed<2);
                else assert(elapsed>=5 && elapsed<6);
            }
            assert(sendGuardCommand(writer,EndProtection));
            close(writer);
        });
        assert(runDisplayHelper(0,NO,YES)==0 && !locks && levels[1]==.65f && gammaMax[1]==1);
        close(reader);
    }
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
    fprintf(stderr,"Late double reset, early wake and absent brightness signal passed\n");
}}
