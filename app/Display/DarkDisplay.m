#import "Display/DarkDisplay.h"
#import <Cocoa/Cocoa.h>
#import <unistd.h>
#ifndef MOCK_DISPLAY
#import "Display/Recovery.h"
#import "Display/DisplayEvents.h"
#import "Diagnostics.h"
#endif

static double panelTime(void) { return NSProcessInfo.processInfo.systemUptime; }

@interface DarkDisplay : NSObject {
@public
    CGDirectDisplayID display;
    uint32_t stride, count;
    // Seven stride-sized channels: saved RGB, zero table, scratch RGB.
    // Scratch may hold live readback or an animation frame, never both.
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
    double start=panelTime();
    for (;;) {
        if (watcher && dispatch_group_wait(watcher,DISPATCH_TIME_NOW)==0) break;
        double t=fmin(1,(panelTime()-start)/.25);
        if (!fadeFrame(active,opening?t:1-t) || t>=1) break;
        double next=(floor((panelTime()-start)*60)+1)/60.;
        double wait=next-(panelTime()-start);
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

@implementation DarkDisplays {
    NSMutableDictionary<NSString *,DarkDisplay *> *screens;
}
- (instancetype)init {
    if ((self=[super init])) screens=[NSMutableDictionary dictionary];
    return self;
}
- (NSUInteger)count { return screens.count; }
- (void)fadeToVisibleWatching:(dispatch_group_t)watcher {
    fadePanelsWatching(screens,YES,watcher);
}
- (int)fadeToBlack {
    fadePanelsWatching(screens,NO,NULL);
#ifndef MOCK_DISPLAY
    displayLog("fade ended; enforcing zero transfer tables");
#endif
    // Enforce full black even if an intermediate frame failed.
    int status=0;
    for (DarkDisplay *panel in screens.allValues) {
        float *zero=panel->storage+3*panel->stride;
        if (panel->count && CGSetDisplayTransferByTable(panel->display,panel->count,zero,zero,zero)) status=3;
    }
    return status;
}

- (int)darken:(DarkDisplay *)screen initial:(BOOL)initial deferBlack:(BOOL)deferBlack
       reason:(const char *)scanReason checkingAttachment:(BOOL)checkingAttachment {
    CGDirectDisplayID d=screen->display;
    uint32_t n=screen->stride;
    float *black=screen->storage+3*n;
    float *rgb=screen->storage+(initial?0:4*n);
    uint32_t count=0;
#ifndef MOCK_DISPLAY
    double started=panelTime();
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
        _corrected=YES;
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
                screen->fastUntil=panelTime()+1;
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
    if (checkingAttachment && screen->fastUntil>panelTime()) return 0;
    if (isfinite(screen->originalLevel) && loadBrightnessControls()) {
        float actual;
        BOOL readable=!initial && readBrightness(d,&actual);
        screen->brightnessVerified=readable && actual<=.001f;
        if (initial || (readable && actual>.001f)) {
            _corrected=YES;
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

- (int)scan:(const char *)scanReason deferBlack:(BOOL)fadeInPlace checkingAttachment:(BOOL)checking {
    _corrected=NO;
    CGDirectDisplayID ids[64];
    uint32_t count=0;
#ifndef MOCK_DISPLAY
    double started=panelTime();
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
                    screen->reconnectDeadline=panelTime()+5;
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
        int error=[self darken:screen initial:initial deferBlack:fadeInPlace reason:scanReason checkingAttachment:checking];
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
- (void)clampForLock {
    // Keep zero output throughout the handoff. Never resnapshot a lock fade.
    for (NSString *uid in screens) {
        DarkDisplay *panel=screens[uid];
        if (![displayIdentity(panel->display) isEqual:uid]) continue;
        float *black=panel->storage+3*panel->stride;
        if (panel->count) CGSetDisplayTransferByTable(panel->display,panel->count,black,black,black);
        if (isfinite(panel->originalLevel) && loadBrightnessControls()) writeBrightness(panel->display,0);
    }
}
- (PanelReadback)readbackSince:(double)start checkingAttachment:(BOOL)checking {
    DarkDisplay *single=screens.count==1?screens.allValues.firstObject:nil;
    if (checking && single && single->fastUntil>panelTime() && single->reconnectDeadline>panelTime())
        return PanelSecondReset;
    BOOL pending=NO;
    for (DarkDisplay *panel in screens.allValues) {
        if (isfinite(panel->originalLevel) && !panel->brightnessVerified && panelTime()-start<1)
            pending=YES;
        if (!panel->reconnectDeadline) continue;
        if (panelTime()<panel->reconnectDeadline) pending=YES;
        else {
            displayLog("backlight unavailable or unchanged; checking gamma id=%u",panel->display);
            panel->reconnectDeadline=0;
        }
    }
    return pending?PanelWaiting:PanelBlack;
}
- (void)logReadback:(PanelReadback)result {
    for (DarkDisplay *panel in screens.allValues)
        displayLog("black readback id=%u backlight=%s",panel->display,
            !isfinite(panel->originalLevel)?"unmanaged":panel->brightnessVerified?"zero":"unconfirmed");
    displayLog("black confirmed online=%lu fast=%d",(unsigned long)screens.count,result==PanelSecondReset);
}
#else
- (int)restoreMockDisplays {
    int status=0;
    for (DarkDisplay *screen in screens.allValues) {
        float *rgb=screen->storage;
        uint32_t n=screen->stride;
        if (screen->count && CGSetDisplayTransferByTable(screen->display,screen->count,rgb,rgb+n,rgb+2*n)) status=4;
    }
    return status;
}
#endif
@end
