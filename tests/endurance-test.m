// Exercise the production reducer and recovery code with synthetic displays.
#define main guardPanelTests
#include "guard-panel-test.m"
#undef main
#import "Session/SessionState.h"
#import <libproc.h>
#import <mach/mach.h>

static unsigned randomNumber(unsigned *seed) {
    *seed = *seed * 1664525u + 1013904223u;
    return *seed >> 8;
}
static void transition(SessionState *state,SessionEvent event,SessionPhase phase) {
    assert(advanceState(state,event,NO) && state->phase==phase);
}
static struct proc_taskinfo resources(void) {
    struct proc_taskinfo result;
    assert(proc_pidinfo(getpid(),PROC_PIDTASKINFO,0,&result,sizeof(result))==sizeof(result));
    return result;
}
static int openFiles(void) {
    return proc_pidinfo(getpid(),PROC_PIDLISTFDS,0,NULL,0)/(int)sizeof(struct proc_fdinfo);
}
static int machPorts(void) {
    mach_port_name_array_t names;
    mach_port_type_array_t types;
    mach_msg_type_number_t count,typeCount;
    assert(!mach_port_names(mach_task_self(),&names,&count,&types,&typeCount));
    vm_deallocate(mach_task_self(),(vm_address_t)names,count*sizeof(*names));
    vm_deallocate(mach_task_self(),(vm_address_t)types,typeCount*sizeof(*types));
    return count;
}
static void exerciseRecovery(int cycles) {
    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    loadBrightnessControls();
    readLevel=getBrightness; writeLevel=setBrightness; adjustable=adjustablePanel;
    connected[2]=0;
    for (int i=0;i<cycles;i++) @autoreleasepool {
        int lock=acquireFileLock(temp);
        assert(lock>=0);
        DarkDisplays *screens=[DarkDisplays new];
        assert([screens scan:"test" deferBlack:NO checkingAttachment:NO]==0 && gammaMax[1]==0 && levels[1]==0);
        connected[1]=0;
        assert([screens scan:"test" deferBlack:NO checkingAttachment:NO]==0 && !screens.count);
        connected[1]=1;
        assert([screens scan:"test" deferBlack:NO checkingAttachment:NO]==0 && screens.count==1);
        if (i%2==0) assert(restoreConnectedDisplays());
        close(lock);
        if (i%2) assert(recoverDisplays());  // Owner exited before restoration.
        assert(levels[1]==.65f && gammaMax[1]==1);
    }
    NSArray *files=[NSFileManager.defaultManager contentsOfDirectoryAtPath:temp.URLByDeletingLastPathComponent.path error:nil];
    assert(files.count==1 && [files.firstObject isEqual:@"restore.plist.lock"]);
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
    printf("%d display save, unplug, reconnect and restore cycles, including %d interrupted restores\n",
           cycles,cycles/2);
}
static void runBatch(int multiplier) {@autoreleasepool {
    int rounds=10000*multiplier;
    int cancels=0,reconnects=0,pauses=0,crashes=0;
    unsigned seed=42;
    for (int i=0;i<rounds;i++) @autoreleasepool {
        SessionState state={0};
        transition(&state,StartProtectedHide,HidingScreen);
        if (i%20==0) {
            if (randomNumber(&seed)%2) transition(&state,PanelReady,ScreenHidden);
            if (state.phase==ScreenHidden && randomNumber(&seed)%2) transition(&state,WakeInput,Waking);
            transition(&state,RestoreFinished,Authenticating);
            crashes++;
        } else {
            transition(&state,PanelReady,ScreenHidden);
            if (i%9==0) {
                transition(&state,PanelChanged,Reconnecting);
                transition(&state,WakeAttachment,AttachmentWake);
                reconnects++;
            } else transition(&state,WakeInput,Waking);
            transition(&state,RestoreFinished,Authenticating);
        }
        if (i%9==1) {
            transition(&state,RequestBlack,Reblanking);
            transition(&state,PanelReady,ScreenHidden);
            transition(&state,WakeInput,Waking);
            transition(&state,RestoreFinished,Authenticating);
            cancels++;
        }
        assert(state.temporaryAwake);
        if (i%9==2) {
            assert(setPauseReason(&state,PauseDisplays,YES));
            assert(!setPauseReason(&state,PauseLock,YES));
            assert(!advanceState(&state,AuthAccepted,NO));
            transition(&state,SystemHandoff,Awake);
            assert(!setPauseReason(&state,PauseDisplays,NO));
            assert(setPauseReason(&state,PauseLock,NO));
            assert(!advanceState(&state,RevealFinished,NO));
            pauses++;
        } else {
            transition(&state,AuthAccepted,Revealing);
            transition(&state,RevealFinished,Awake);
        }
        assert(!state.requiresAuth && !state.pauses && !state.temporaryAwake);
    }
    exerciseRecovery(1000*multiplier);
    printf("%d cycles, %d reconnects, %d cancels, %d overlapping pauses, %d helper exits\n",
        rounds,reconnects,cancels,pauses,crashes);
}}
int main(int argc,char **argv) {@autoreleasepool {
    unsigned long seconds=argc>1?strtoul(argv[1],NULL,10):0;
    // Warm up Core Foundation and unified logging before measuring.
    exerciseRecovery(20);
    struct proc_taskinfo before=resources();
    int fds=openFiles(),ports=machPorts();
    double deadline=now()+seconds;
    do {
        runBatch(1);
        struct proc_taskinfo after=resources();
        printf("Process deltas at %.1fs: %lld resident bytes, %d threads, %d descriptors, %d Mach ports\n",
            now()-(deadline-seconds),
            (long long)after.pti_resident_size-(long long)before.pti_resident_size,
            after.pti_threadnum-before.pti_threadnum,openFiles()-fds,machPorts()-ports);
        fflush(stdout);
        assert(openFiles()==fds && abs(machPorts()-ports)<=8);
        assert(after.pti_threadnum<=before.pti_threadnum+2);
        assert(after.pti_resident_size<=before.pti_resident_size+16*1024*1024);
        double next=MIN(deadline,now()+600);
        while (now()<next) {
            double remaining=next-now();
            if (remaining>=1) sleep((unsigned)MIN(60,remaining));
            else usleep((useconds_t)MAX(0,remaining*1000000));
        }
    } while (seconds && now()<deadline);
    if (seconds) puts("Timed endurance run passed");
    return 0;
}}
