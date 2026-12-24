// Exercise real snapshot and restore logic with synthetic panels and temporary files.
#import <Cocoa/Cocoa.h>
#import <poll.h>
#import <assert.h>
static double now(void){return NSProcessInfo.processInfo.systemUptime;}
static float gammaMax[]={0,1,.85,.68}, levels[]={0,.65,.75,.42};
static int attachStep,glitches;
static int connected[]={0,1,1,0};
static int panels(int limit,CGDirectDisplayID *ids,uint32_t *num) {
    if (attachStep) {
        if (attachStep==2) { connected[3]=1; glitches=2; }
        if (attachStep==5) {
            assert(!gammaMax[3] && !levels[3]);
            connected[3]=0;
        }
        if (attachStep==6) {
            connected[3]=1; levels[3]=.8f;
        }
        if (attachStep==7) assert(!gammaMax[3] && !levels[3]);
        attachStep++;
    }
    *num=0;
    for(int d=3;d;d--) if(connected[d]) ids[(*num)++]=d;
    return 0;
}
static int getTable(int d,int n,float *r,float *g,float *b,uint32_t *count) {
    if (d==3 && glitches) { glitches--; return 1; }
    *count=n; r[n-1]=g[n-1]=b[n-1]=gammaMax[d];return 0;
}
static int setTable(int d,int n,const float *r,const float *g,const float *b) {
    gammaMax[d]=r[n-1];return 0;
}
static int getBrightness(CGDirectDisplayID d,float *x){*x=levels[d];return 0;}
static int setBrightness(CGDirectDisplayID d,float x){levels[d]=x;return 0;}
static bool adjustablePanel(CGDirectDisplayID d){return true;}
static NSURL *temp;
#define CGGetOnlineDisplayList panels
#define CGDisplayIsOnline(d) connected[d]
#define CGDisplayGammaTableCapacity(d) (256*d)
#define CGSetDisplayTransferByTable setTable
#define CGGetDisplayTransferByTable getTable
#define CGDisplayRestoreColorSyncSettings() abort()
#define CGDisplayCreateUUIDFromDisplayID(d) CFUUIDCreateFromUUIDBytes(NULL,((CFUUIDBytes){.byte15=(uint8_t)d}))
#define OCCULTER_TEST_RECORD_URL temp
#import "Display/Recovery.m"
#import "Authentication/CurtainActions.h"
#import "Display/CrashGuard.h"
static BOOL confirmed,masked,unavailable;
static int locks,maskCount;
static void fakeLock(void){
    assert(masked || unavailable);
    assert(gammaMax[1]==0 && levels[1]==0);
    locks++; confirmed=YES;
}
static CGDisplayFadeReservationToken fakeMask(void){ if(unavailable)return 0;masked=YES; maskCount++; return 123; }
static void fakeRelease(CGDisplayFadeReservationToken t){ assert(t==123 && confirmed); masked=NO; }
#define lockAfterCrash fakeLock
#define emergencyBlack fakeMask
#define CGReleaseDisplayFadeReservation fakeRelease
#import "Display/DarkDisplay.m"
#import "Display/DisplayHelper.m"
int main(){@autoreleasepool{
    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    loadBrightnessControls();readLevel=getBrightness;writeLevel=setBrightness;adjustable=adjustablePanel;
    int orig=dup(0),out=dup(1);
    for(int i=0;i<8;i++) {
        int f[2],r[2]; assert(!pipe(f)&&!pipe(r));
        dup2(f[0],0);dup2(r[1],1);close(f[0]);close(r[1]);
        confirmed=NO; unavailable=i>=5;
        assert(sendGuardCommand(f[1],DisplayChanged));
        if(i==1)assert(sendGuardCommand(f[1],EndProtection));
        if((i>=2 && i<=3)||i>=5)assert(sendGuardCommand(f[1],ShowCurtain));
        if(i==3)assert(sendGuardCommand(f[1],EndProtection));
        if (i<5) close(f[1]);
        else {
            int writer=f[1], reader=r[0],phase=i;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT,0),^{
                assert(guardCommand(reader)=='1');
                if(phase==5)usleep(100000);
                else assert(guardCommand(reader)==WatchingCurtain);
                if(phase==7){ assert(sendGuardCommand(writer,OwnerAlive)); assert(sendGuardCommand(writer,EndProtection)); }
                close(writer);
            });
        }
        assert(runDisplayHelper(0,i>=5,i!=4)==0);
        assert(!masked && confirmed==(i==0||i==2||i==5||i==6));
        assert(gammaMax[1]==1 && levels[1]==.65f && gammaMax[2]==.85f && levels[2]==.75f);
        dup2(orig,0);dup2(out,1);close(r[0]);
    }
    assert(locks==4 && maskCount==2);
    for(int protect=0;protect<=1;protect++){
        int f[2];assert(!pipe(f));dup2(f[0],0);close(f[0]);
        attachStep=1;connected[3]=0;
        for(int i=0;i<4;i++) assert(sendGuardCommand(f[1],DisplayChanged));
        assert(sendGuardCommand(f[1],OwnerAlive));
        if(protect) assert(sendGuardCommand(f[1],EndProtection));
        close(f[1]);
        assert(runDisplayHelper(0,NO,protect)==0 && locks==4);
        assert(attachStep>7 && gammaMax[3]==.68f && levels[3]==.42f);
        dup2(orig,0);
    }
    attachStep=0;
    int stuck[2]; assert(!pipe(stuck));dup2(stuck[0],0);close(stuck[0]);
    assert(sendGuardCommand(stuck[1],DisplayChanged));
    assert(awaitCurtain(0,.03,NO)==-1);
    assert(sendGuardCommand(stuck[1],OwnerAlive));
    double start=now();
    assert(runDisplayHelper(0,NO,YES)==0 && locks==5);
    assert(now()-start>=25 && now()-start<29 && gammaMax[1]==1 && levels[1]==.65f);
    close(stuck[1]);dup2(orig,0);
    puts("Transient attach, reconnect, both auth modes and frozen owner passed");
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
    puts("Real helper protocol: protected crash, disarm, wake crash, approved wake, unprotected EOF passed");
    return 0;
}}
