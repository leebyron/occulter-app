#ifndef MOCK_DISPLAY
#import "Display/DisplayEvents.h"
#import "Authentication/EmergencyCurtain.h"
static const char *scanReason;
static BOOL correctedPanel,checkingAttachment;
#endif
// The pipe owns the session. A positive duration is only for bounded tests.
@interface DarkDisplay : NSObject {
@public
    CGDirectDisplayID display;
    uint32_t stride, count;
    float *storage;
    float originalLevel;
    NSURL *record;
    BOOL fadeReady;
    double reconnectDeadline;
    BOOL sentBacklightZero,brightnessVerified;
    BOOL resetSeen,blackBetweenResets;
    double fastUntil;
}
@end
@implementation DarkDisplay
- (void)dealloc { free(storage); }
@end

// Scale the saved calibration in scratch space. Never resample a partial
// fade as a new calibration or overwrite the on-disk recovery snapshot.
static BOOL fadeFrame(NSArray<DarkDisplay *> *screens,double amount) {
    float gain=(float)(amount*amount*(3-2*amount));
    for (DarkDisplay *screen in screens) {
        if (!screen->fadeReady) continue;
        uint32_t n=screen->stride;
        float *original=screen->storage,*scaled=original+4*n;
        for (uint32_t i=0;i<3*n;i++) scaled[i]=original[i]*gain;
        if (CGSetDisplayTransferByTable(screen->display,screen->count,scaled,scaled+n,scaled+2*n)) return NO;
    }
    return YES;
}

static void fadePanelsWatching(NSDictionary<NSString *,DarkDisplay *> *screens,BOOL opening, dispatch_group_t watcher) {
    NSMutableArray *active=[NSMutableArray array];
    for (NSString *uid in screens) {
        DarkDisplay *screen=screens[uid];
        if (!screen->fadeReady || ![displayIdentity(screen->display) isEqual:uid]) continue;
        [active addObject:screen];
#ifndef MOCK_DISPLAY
        if (opening && isfinite(screen->originalLevel) && loadBrightnessControls()) writeBrightness(screen->display,screen->originalLevel);
#endif
    }
    if (!active.count) return;
    double start=now();
    for (;;) {
        if (watcher && dispatch_group_wait(watcher,DISPATCH_TIME_NOW)==0) break;
        double t=fmin(1,(now()-start)/.25);
        if (!fadeFrame(active,opening?t:1-t) || t>=1) break;
        double next=(floor((now()-start)*60)+1)/60.;
        double wait=next-(now()-start);
        if (wait>0) usleep((useconds_t)(wait*1e6));
    }
#ifndef MOCK_DISPLAY
    if (!opening) for (DarkDisplay *screen in active)
        if (isfinite(screen->originalLevel) && loadBrightnessControls()) {
            int result=writeBrightness(screen->display,0);
            displayLog("fade backlight zero id=%u result=%d",screen->display,result);
        }
#endif
}

static void fadePanels(NSDictionary<NSString *,DarkDisplay *> *screens,BOOL opening) {
    fadePanelsWatching(screens,opening,NULL);
}

static int darkenOne(DarkDisplay *screen,BOOL initial,BOOL deferBlack) {
    CGDirectDisplayID d=screen->display;
    uint32_t n=screen->stride;
    float *black=screen->storage+3*n;
    float *rgb=screen->storage+(initial?0:4*n);
    uint32_t count=0;
#ifndef MOCK_DISPLAY
    double started=now();
#endif
    CGError read=CGGetDisplayTransferByTable(d,n,rgb,rgb+n,rgb+2*n,&count);
#ifndef MOCK_DISPLAY
    slowDisplayCall("read gamma",started);
#endif
    if (read || count<2 || count>n) return 2;
    // A just-attached panel may briefly report a zeroed table. It cannot
    // serve as a recovery calibration.
    if (initial && rgb[count-1]<=.01 && rgb[n+count-1]<=.01 && rgb[2*n+count-1]<=.01) return 2;
    if (initial || rgb[count-1]>.01 || rgb[n+count-1]>.01 || rgb[2*n+count-1]>.01) {
        // Preserve new calibration if ColorSync changed it during blackout.
#ifndef MOCK_DISPLAY
        correctedPanel=YES;
        displayLog("nonblack id=%u source=%s saving calibration",d,scanReason?:"direct");
        if (!saveDisplayState(screen->record,d,rgb,n,count,screen->originalLevel)) return 7;
#endif
        if (!initial) memcpy(screen->storage,rgb,3*n*sizeof(float));
        screen->count=count;
        screen->fadeReady=YES;
        if (deferBlack && initial) return 0;
        CGError result=CGSetDisplayTransferByTable(d,count,black,black,black);
#ifndef MOCK_DISPLAY
        displayLog("black table id=%u result=%d",d,result);
#endif
        if (result) return 3;
#ifndef MOCK_DISPLAY
        if (screen->reconnectDeadline) {
            if (screen->resetSeen && screen->blackBetweenResets && checkingAttachment && !screen->fastUntil) {
                screen->fastUntil=now()+1;
                displayLog("second distinct gamma reset corrected id=%u",d);
            }
            screen->resetSeen=YES;
            screen->blackBetweenResets=NO;
        }
#endif
    } else if (screen->resetSeen) screen->blackBetweenResets=YES;
#ifndef MOCK_DISPLAY
    // DisplayServices can block during link training. The temporary cover
    // stays up while we check the corrected transfer table independently.
    if (checkingAttachment && screen->fastUntil>now()) return 0;
    if (isfinite(screen->originalLevel) && loadBrightnessControls()) {
        float actual;
        BOOL readable=!initial && readBrightness(d,&actual);
        screen->brightnessVerified=readable && actual<=.001f;
        if (initial || (readable && actual>.001f)) {
            correctedPanel=YES;
            int result=writeBrightness(d,0);
            if (screen->reconnectDeadline && !result) screen->sentBacklightZero=YES;
            displayLog("backlight zero id=%u result=%d",d,result);
        } else if (screen->reconnectDeadline && readable && screen->sentBacklightZero) {
            displayLog("reconnected backlight confirmed id=%u",d);
            screen->reconnectDeadline=0;
        }
    }
#endif
    return 0;
}

static int syncDisplays(NSMutableDictionary<NSString *,DarkDisplay *> *screens,BOOL fadeInPlace) {
    CGDirectDisplayID ids[64];
    uint32_t count=0;
#ifndef MOCK_DISPLAY
    double started=now();
#endif
    CGError listed=CGGetOnlineDisplayList(64,ids,&count);
#ifndef MOCK_DISPLAY
    slowDisplayCall("list displays",started);
#endif
    if (listed || count>=64) return 6;
#ifndef MOCK_DISPLAY
    if (scanReason && strcmp(scanReason,"watchdog") && strcmp(scanReason,"heartbeat"))
        displayLog("scan source=%s online=%u",scanReason,count);
#endif
    NSMutableSet *present=[NSMutableSet set];
    for (uint32_t i=0;i<count;i++) {
        CGDirectDisplayID d=ids[i];
        NSString *uid=displayIdentity(d);
        if (!uid || [present containsObject:uid]) return 6;
        [present addObject:uid];
        DarkDisplay *screen=screens[uid];
#ifndef MOCK_DISPLAY
        if (!screen || screen->display!=d) displayLog("online id=%u source=%s",d,scanReason?:"direct");
#endif
        if (screen) screen->display=d;
        BOOL initial=!screen;
        if (initial) {
            screen=[DarkDisplay new];
            screen->display=d;
            uint32_t n=CGDisplayGammaTableCapacity(d);
            if (!n || n>65536) return 1;
            screen->stride=n;
            screen->storage=calloc(n*7,sizeof(float));
            if (!screen->storage) return 2;
            screen->originalLevel=NAN;
#ifndef MOCK_DISPLAY
            screen->record=screenRecord(uid);
            // A reconnected panel may still have its old blackout calibration.
            if ([NSFileManager.defaultManager fileExistsAtPath:screen->record.path]) {
                NSDictionary *saved=[NSDictionary dictionaryWithContentsOfURL:screen->record error:nil];
                if (![uid isEqual:saved[@"uuid"]] || !validDisplayRecord(saved)) return 7;
                if (saved[@"level"]) {
                    screen->originalLevel=[saved[@"level"] floatValue];
                    // The panel can report stale zeroes while its link is
                    // training. Wait for a new write/read cycle. If brightness
                    // never returns, fall back to verified black gamma.
                    screen->reconnectDeadline=now()+5;
                    displayLog("waiting for reconnected backlight id=%u",d);
                }
                initial=NO;
            } else {
                float a,b;
                if (readBrightness(d,&a) && readBrightness(d,&b) && a==b && a>0)
                    screen->originalLevel=a;
            }
#endif
            screens[uid]=screen;
        }
        int error=darkenOne(screen,initial,fadeInPlace);
        if (error) {
            if (initial) [screens removeObjectForKey:uid];
            return error;
        }
    }
    // Offline snapshots stay on disk until their corresponding UUID returns.
#ifndef MOCK_DISPLAY
    for (NSString *key in screens.allKeys)
        if (![present containsObject:key]) {
            displayLog("offline id=%u",screens[key]->display);
            [screens removeObjectForKey:key];
        }
#endif
    return 0;
}

#ifndef MOCK_DISPLAY
static void clampForLock(NSDictionary<NSString *,DarkDisplay *> *screens) {
    // Keep zero output throughout the handoff. Never resnapshot a lock fade.
    for (NSString *uid in screens) {
        DarkDisplay *panel=screens[uid];
        if (![displayIdentity(panel->display) isEqual:uid]) continue;
        float *black=panel->storage+3*panel->stride;
        if (panel->count) CGSetDisplayTransferByTable(panel->display,panel->count,black,black,black);
        if (isfinite(panel->originalLevel) && loadBrightnessControls()) writeBrightness(panel->display,0);
    }
}
#endif

#ifndef MOCK_DISPLAY
// Allow a live parent a bounded interval to present its cover on error.
static int awaitCurtain(int fd,double seconds,BOOL renewable) {
    double end=now()+seconds;
    struct pollfd input={fd,POLLIN,0};
    while (now()<end) {
        int r=poll(&input,1,(int)fmax(1,ceil((end-now())*1000)));
        if (r<0 && errno==EINTR) continue;
        if (r<=0) break;
        int c=guardCommand(fd);
        if (renewable && c==OwnerAlive) end=now()+seconds;
        if (c!=DisplayChanged && c!=OwnerAlive && c!=VerifyBlack && c!=VerifyAttachment) return c;
    }
    return -1;
}
#endif

static const double ownerLeaseSeconds=25;
/// Own the display lock from the first snapshot through restoration. On owner loss,
/// secure the protected session before restoring. A bounded deadline is for tests.
/// Failures: 1 capacity, 2 calibration, 3 blackout, 4 restoration, 5 poll,
/// 6 inventory or identity, 7 recovery storage or lock.
static int runDisplayHelper(int seconds,BOOL animate,BOOL protect) {
    signal(SIGPIPE,SIG_IGN);
#ifndef MOCK_DISPLAY
    int lock=acquireFileLock(recoveryRecordURL());
    if (lock<0) return 7;
#endif
    NSMutableDictionary *screens=[NSMutableDictionary dictionary];
    struct pollfd wake={STDIN_FILENO,POLLIN,0};
    double deadline=seconds>0?now()+seconds:INFINITY;
    int status=0;
    BOOL ready=NO;
#ifndef MOCK_DISPLAY
    BOOL verifying=NO,fastOffered=NO;
    checkingAttachment=NO;
    double quietSince=0,verifyStarted=0;
    scanReason="start";
    int command=-1;
    double lease=now()+ownerLeaseSeconds,settleUntil=0;
    unsigned retries=0;
#endif
    while (now()<deadline) @autoreleasepool {
#ifndef MOCK_DISPLAY
        correctedPanel=NO;
#endif
        status=syncDisplays(screens,animate && !ready);
        if (!status && animate && !ready) {
            fadePanels(screens,NO);
#ifndef MOCK_DISPLAY
            displayLog("fade ended; enforcing zero transfer tables");
#endif
            // Enforce full black even if an intermediate frame failed.
            for (DarkDisplay *panel in screens.allValues) {
                float *zero=panel->storage+3*panel->stride;
                if (panel->count && CGSetDisplayTransferByTable(panel->display,panel->count,zero,zero,zero)) status=3;
            }
        }
#ifndef MOCK_DISPLAY
        if (status) displayLog("scan failure source=%s status=%d retry=%u",scanReason,status,retries);
        if (status && ready && retries++<5) {
            quietSince=now();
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
        if (now()>=lease) { guardLog("owner heartbeat expired"); break; }
        // Hold the opaque cover until a fresh read reports black after the
        // menu bar transition and any subsequent recalibration have settled.
        BOOL pendingPanel=NO;
        DarkDisplay *single=screens.count==1?screens.allValues.firstObject:nil;
        BOOL fast=checkingAttachment && single && single->fastUntil>now() &&
            single->reconnectDeadline>now();
        if (verifying) {
            for (DarkDisplay *panel in screens.allValues) {
                if (fast) continue;
                if (isfinite(panel->originalLevel) && !panel->brightnessVerified && now()-verifyStarted<1)
                    pendingPanel=YES;
                if (!panel->reconnectDeadline) continue;
                if (now()<panel->reconnectDeadline) pendingPanel=YES;
                else {
                    displayLog("backlight unavailable or unchanged; checking gamma id=%u",panel->display);
                    panel->reconnectDeadline=0;
                }
            }
            if (correctedPanel || pendingPanel) quietSince=now();
            else if (now()-quietSince>=.12) {
                for (DarkDisplay *panel in screens.allValues)
                    displayLog("black readback id=%u backlight=%s",panel->display,
                        !isfinite(panel->originalLevel)?"unmanaged":panel->brightnessVerified?"zero":"unconfirmed");
                displayLog("black confirmed online=%lu fast=%d",(unsigned long)screens.count,fast);
                fastOffered=fast;
                if (!sendGuardCommand(STDOUT_FILENO,fast?SecondReset:BlackConfirmed)) break;
                if (!fast) checkingAttachment=NO;
                verifying=NO;
            }
        }
        // A brief burst covers link training and late calibration resets.
        double remaining=settleUntil-now();
        int scanInterval=(remaining>.75 || (verifying && !pendingPanel))?16:
            (remaining>0 || pendingPanel)?100:2000;
        interval=MIN(scanInterval,ceil((lease-now())*1000));
#endif
#ifndef MOCK_DISPLAY
        double scanAt=now()+interval/1000.;
waitForDisplayEvent:;
        interval=(int)ceil((scanAt-now())*1000);
#endif
        int timeout=(int)fmax(1,fmin(interval,(deadline-now())*1000));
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
                    verifyStarted=now();
                }
                scanReason=requestedVerification?"verify":"parent";
                quietSince=now();
                settleUntil=quietSince+1;
                continue;
            }
            if (c==OwnerAlive) {
                lease=now()+ownerLeaseSeconds;
                // An owner heartbeat acknowledges liveness without another
                // trip to WindowServer or the brightness service.
                if (!sendGuardCommand(STDOUT_FILENO,HelperAlive)) break;
                if (now()<scanAt) goto waitForDisplayEvent;
                continue;
            }
            command=c;
#endif
            break;
        }
        if (result<0 && errno!=EINTR) { status=5; break; }
    }
#ifndef MOCK_DISPLAY
    scanReason=NULL;
    checkingAttachment=NO;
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
        clampForLock(screens);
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
    if (animate && !status && ready && getppid()!=1) fadePanelsWatching(screens,YES,watcher);
    if (watcher && dispatch_group_wait(watcher,DISPATCH_TIME_NOW)==0 && !disarmed) {
        clampForLock(screens);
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
                NSMutableDictionary *current=[NSMutableDictionary dictionary];
                syncDisplays(current,NO);
                clampForLock(current);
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
    for (DarkDisplay *screen in screens.allValues) {
        float *rgb=screen->storage;
        uint32_t n=screen->stride;
        if (screen->count && CGSetDisplayTransferByTable(screen->display,screen->count,rgb,rgb+n,rgb+2*n)) status=4;
    }
#endif
    return status;
}
