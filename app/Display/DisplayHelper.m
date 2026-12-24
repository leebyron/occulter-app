#import "Display/DisplayHelper.h"
#import "Display/DarkDisplay.h"
#import "Display/DisplayHelperProtocol.h"
#import <poll.h>
#import <signal.h>
#ifndef MOCK_DISPLAY
#import "Display/CrashGuard.h"
#import "Display/DisplayEvents.h"
#import "Display/Recovery.h"
#import "Authentication/EmergencyCurtain.h"
#endif

static double helperTime(void) { return NSProcessInfo.processInfo.systemUptime; }

#ifndef MOCK_DISPLAY
// Allow a live parent a bounded interval to present its cover on error.
static int awaitCurtain(int fd,double seconds,BOOL renewable) {
    double end=helperTime()+seconds;
    struct pollfd input={fd,POLLIN,0};
    while (helperTime()<end) {
        int r=poll(&input,1,(int)fmax(1,ceil((end-helperTime())*1000)));
        if (r<0 && errno==EINTR) continue;
        if (r<=0) break;
        int c=guardCommand(fd);
        if (renewable && c==OwnerAlive) end=helperTime()+seconds;
        if (c!=DisplayChanged && c!=OwnerAlive && c!=VerifyBlack && c!=VerifyAttachment) return c;
    }
    return -1;
}
#endif

static const double ownerLeaseSeconds=25;
int runDisplayHelper(int seconds,BOOL animate,BOOL protect) {
    signal(SIGPIPE,SIG_IGN);
#ifndef MOCK_DISPLAY
    int lock=acquireFileLock(recoveryRecordURL());
    if (lock<0) return 7;
#endif
    DarkDisplays *screens=[DarkDisplays new];
    BOOL checkingAttachment=NO;
    const char *scanReason="start";
    struct pollfd wake={STDIN_FILENO,POLLIN,0};
    double deadline=seconds>0?helperTime()+seconds:INFINITY;
    int status=0;
    BOOL ready=NO;
#ifndef MOCK_DISPLAY
    BOOL verifying=NO,fastOffered=NO;
    double quietSince=0,verifyStarted=0;
    int command=-1;
    double lease=helperTime()+ownerLeaseSeconds,settleUntil=0;
    unsigned retries=0;
#endif
    while (helperTime()<deadline) @autoreleasepool {
        status=[screens scan:scanReason deferBlack:animate && !ready checkingAttachment:checkingAttachment];
        if (!status && animate && !ready) status=[screens fadeToBlack];
#ifndef MOCK_DISPLAY
        if (status) displayLog("scan failure source=%s status=%d retry=%u",scanReason,status,retries);
        if (status && ready && retries++<5) {
            quietSince=helperTime();
            scanReason="retry";
            // Attaching a display can take multiple WindowServer transactions.
            // Keep existing panels black while the new one comes online.
            usleep(50000);
            continue;
        }
        if (!status) retries=0;
#endif
        if (status) {
            // Give the parent time to raise its curtain before rolling back.
            if (write(STDOUT_FILENO,&(unsigned char){HelperHideFailed},1)==1) {
#ifndef MOCK_DISPLAY
                if (protect) command=awaitCurtain(STDIN_FILENO,2,NO);
                else
#endif
                poll(&wake,1,1500);
            }
            break;
        }
        if (!ready && write(STDOUT_FILENO,&(unsigned char){HelperReady},1)!=1) break;
        ready=YES;
        int interval=250;
#ifndef MOCK_DISPLAY
        if (helperTime()>=lease) { guardLog("owner heartbeat expired"); break; }
        // Hold the opaque cover until a fresh read reports black after the
        // menu bar transition and any subsequent recalibration have settled.
        BOOL pendingPanel=NO;
        if (verifying) {
            PanelReadback readback=[screens readbackSince:verifyStarted checkingAttachment:checkingAttachment];
            pendingPanel=readback==PanelWaiting;
            if (screens.corrected || pendingPanel) quietSince=helperTime();
            else if (helperTime()-quietSince>=.12) {
                [screens logReadback:readback];
                BOOL fast=readback==PanelSecondReset;
                fastOffered=fast;
                if (!sendGuardCommand(STDOUT_FILENO,fast?SecondReset:BlackConfirmed)) break;
                if (!fast) checkingAttachment=NO;
                verifying=NO;
            }
        }
        // A brief burst covers link training and late calibration resets.
        double remaining=settleUntil-helperTime();
        int scanInterval=(remaining>.75 || (verifying && !pendingPanel))?16:
            (remaining>0 || pendingPanel)?100:2000;
        interval=MIN(scanInterval,ceil((lease-helperTime())*1000));
        double scanAt=helperTime()+interval/1000.;
waitForDisplayEvent:;
        interval=(int)ceil((scanAt-helperTime())*1000);
#endif
        int timeout=(int)fmax(1,fmin(interval,(deadline-helperTime())*1000));
        int result=poll(&wake,1,timeout);
#ifndef MOCK_DISPLAY
        scanReason=interval<2000?"settle":"watchdog";
#endif
        if (result>0) {
#ifndef MOCK_DISPLAY
            int c=guardCommand(STDIN_FILENO);
            BOOL requestedVerification=c==VerifyBlack || c==VerifyAttachment;
            if (c==DisplayChanged || requestedVerification) {
                if (requestedVerification) {
                    checkingAttachment=protect && c==VerifyAttachment;
                    verifying=YES;
                    fastOffered=NO;
                    verifyStarted=helperTime();
                }
                scanReason=requestedVerification?"verify":"parent";
                quietSince=helperTime();
                settleUntil=quietSince+1;
                continue;
            }
            if (c==OwnerAlive) {
                lease=helperTime()+ownerLeaseSeconds;
                // An owner heartbeat acknowledges liveness without another
                // trip to WindowServer or the brightness service.
                if (!sendGuardCommand(STDOUT_FILENO,HelperAlive)) break;
                if (helperTime()<scanAt) goto waitForDisplayEvent;
                continue;
            }
            command=c;
#endif
            break;
        }
        if (result<0 && errno!=EINTR) { status=5; break; }
    }
#ifndef MOCK_DISPLAY
    if (protect && command==ShowCurtain) {
        // The wake and loss of the owner can be queued together. Drain a
        // pending disarm or EOF before raising the backlight even one step.
        for (int i=0;i<256 && poll(&wake,1,0)>0;i++) {
            int queued=guardCommand(STDIN_FILENO);
            if (queued==EndProtection || queued<0) { command=queued; break; }
        }
    }
    BOOL watch=protect && command==ShowCurtain;
    BOOL crashed=protect && !watch && command!=EndProtection;
    __block CGDisplayFadeReservationToken mask=kCGDisplayFadeReservationInvalidToken;
    dispatch_group_t watcher=NULL;
    __block BOOL disarmed=NO;
    if (crashed) {
        guardLog("owner lost in blackout");
        mask=emergencyBlack();
        [screens clampForLock];
        lockAfterCrash();
    } else if (watch) {
        guardLog("owner requested authentication cover");
        // Begin listening before the first wake frame, not after restoration.
        watcher=dispatch_group_create();
        dispatch_group_async(watcher,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            @autoreleasepool {
                disarmed=awaitCurtain(STDIN_FILENO,ownerLeaseSeconds,YES)==EndProtection;
                if (!disarmed) {
                    guardLog("owner lost during wake or authentication");
                    mask=emergencyBlack();
                }
            }
        });
    }
    if (protect && (!watch || fastOffered)) animate=NO;
    if (animate && !status && ready && getppid()!=1) [screens fadeToVisibleWatching:watcher];
    if (watcher && dispatch_group_wait(watcher,DISPATCH_TIME_NOW)==0 && !disarmed) {
        [screens clampForLock];
        lockAfterCrash();
        watcher=NULL;
    }
    if (protect) guardLog("restoring calibration");
    if (!restoreConnectedDisplays()) status=4;
    close(lock);
    if (watcher) {
        if (status) guardLog("restore needs parent retry");
        BOOL sent=sendGuardCommand(STDOUT_FILENO,WatchingCurtain);
        if (sent) dispatch_group_wait(watcher,DISPATCH_TIME_FOREVER);
        if (!sent || !disarmed) {
            // The curtain may already have come up and the original snapshot
            // been retired. Take a fresh snapshot before forcing black again.
            int emergencyLock=acquireFileLock(recoveryRecordURL());
            if (emergencyLock>=0) {
                DarkDisplays *current=[DarkDisplays new];
                [current scan:"emergency" deferBlack:NO checkingAttachment:NO];
                [current clampForLock];
            }
            lockAfterCrash();
            if (emergencyLock>=0) {
                if (!restoreConnectedDisplays()) status=4;
                close(emergencyLock);
            }
        }
    }
    if (mask!=kCGDisplayFadeReservationInvalidToken) {
        CGReleaseDisplayFadeReservation(mask);
        guardLog("solid black released");
    }
    runEmergencyIfNeeded();
#else
    if ([screens restoreMockDisplays]) status=4;
#endif
    return status;
}
