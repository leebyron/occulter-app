#import <Cocoa/Cocoa.h>
#import "PrivacyCover.h"
#import "CurtainActions.h"
#import "KeepAwake.h"
#import "AlertEyes.h"
#import "WakeSource.h"
#import <Carbon/Carbon.h>
#import "Settings.h"
#import "Commands.h"
#import "ShortcutRow.h"
#import "AwakeUntil.h"
#import <math.h>
#import <poll.h>
#import <signal.h>
#import <unistd.h>
#import <libproc.h>

static double now(void) { return NSProcessInfo.processInfo.systemUptime; }

static NSString *countdownText(NSTimeInterval remaining) {
    long seconds=MAX(0L,(long)ceil(remaining));
    if (seconds<=15*60)
        return [NSString stringWithFormat:@"%ld:%02ld",seconds/60,seconds%60];
    long mins=(seconds+59)/60;
    if (mins<60) return [NSString stringWithFormat:@"%ldm",mins];
    if (mins%60==0) return [NSString stringWithFormat:@"%ldh",mins/60];
    return [NSString stringWithFormat:@"%ldh %ldm",mins/60,mins%60];
}

#ifndef MOCK_DISPLAY
#import "Recovery.h"
#endif

#import "Diagnostics.h"
#import "CrashGuard.h"
#import "DisplayEvents.h"
#import "ReconnectCover.h"
#import "Blackout.h"
#import "EmergencyCurtain.h"

// Native submenu tracking consumes events before sendEvent: or local
// monitors. Observe releases as AppKit dequeues them, only for our menu.
@interface OcculterApplication : NSApplication
@property(copy) void (^menuRelease)(NSEvent *);
@property(copy) BOOL (^menuInput)(NSEvent *);
@end
@implementation OcculterApplication
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)limit
                           inMode:(NSRunLoopMode)mode dequeue:(BOOL)dequeue {
    NSEvent *event=[super nextEventMatchingMask:mask untilDate:limit inMode:mode dequeue:dequeue];
    while (dequeue && event && _menuInput && _menuInput(event))
        event=[super nextEventMatchingMask:mask untilDate:limit inMode:mode dequeue:YES];
    if (dequeue && _menuRelease && event.type==NSEventTypeLeftMouseUp)
        _menuRelease(event);
    return event;
}
@end

#import "SessionState.h"

// A hide request has a synchronous result. The menu can also report a
// filter that stopped later, after the helper successfully launched.
typedef NS_ENUM(unsigned, HideResult) {
    HideStarted, HideUnavailable, HideAwaitingAccess, HideBlockingFailed
};

@interface AppDelegate : NSObject <NSApplicationDelegate,NSMenuDelegate> {
    CFMessagePortRef commandPort;
    NSStatusItem *item;
    KeepAwake *power;
    NSMenuItem *keepAwake,*untilItem;
    UntilRow *untilRow;
    UntilTimePicker *untilPicker;
    NSMenuItem *toggle, *input, *automatic, *aboutItem, *settingsItem;
    ShortcutRow *shortcutRow;
    OcculterSettings *settings;
    InputBlocker *blocker;
    BOOL blockingWarning;
    NSDictionary *combination;
    NSTask *helper;
    NSPipe *pipe,*restoringPipe,*curtainPipe;
    NSTask *curtainGuard;
    NSTimer *poller,*curtainHeartbeat,*helperWatchdog;
    EventHotKeyRef hotkey;
    NSTimeInterval activity, ignoreUntil, lastWake;
    NSInteger minutes, awakeMinutes;
    NSTimer *awakeTimer, *countdownTimer;
    CountdownLabel *countdown;
    BOOL awakeHighlighted, durationHasFocus, menuTracking;
    NSDate *awakeUntil;
    NSTimeInterval originalAwakeSeconds;
    NSTimer *eyeAnimation, *poseTimer;
    NSInteger eyePose;
    CGFloat eyeLevel, rightEyeLevel, eyeTilt;
    BOOL failed, pending, recovering;
    unsigned recoveryAttempts;
    SessionState flow;
    PrivacyCover *cover,*preparedCover;
    NSNumber *earlyAuthResult;
    NSRect lastBarRect,lastBarScreen;
    NSMenu *curtainTracking;
    CurtainAction curtainChoice;
    LAContext *auth;
    __weak LAContext *menuAuth;
    NSTimer *authTimeout;
    InputSample sample;
    NSTimeInterval pausedAwake,pausedIdle,pausedAuth,lockRequestUntil;
    NSTimer *lockCheck;
    uint64_t lockObservation;
    double nextHeartbeat, lastHelperReply;
    BOOL acknowledged;
    dispatch_source_t displaySource;
    double lastDisplayChange;
    ReconnectCover *reconnect;
    enum { VerifyingFade, RaisingCover, RestoringMenu, ActivatingApp } handoffStage;
}
- (HideResult)dark:(int)duration;
- (void)toggle:(id)sender;
@end

static OSStatus key(EventHandlerCallRef next,EventRef event,void *ctx) {
    EventHotKeyID ident={0};
    if (GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,
                          sizeof(ident),NULL,&ident)!=noErr || ident.signature!='Occl' || ident.id!=1)
        return eventNotHandledErr;
    AppDelegate *app=(__bridge AppDelegate *)ctx;
    [app toggle:nil];
    return noErr;
}

@implementation AppDelegate
- (BOOL)stayAwakeActive {
    return awakeMinutes!=0 || flow.temporaryAwake;
}
- (void)syncPower {
    BOOL enabled=!flow.pauses && [self stayAwakeActive];
    if (power.enabled!=enabled) power.enabled=enabled;
}
- (BOOL)advance:(SessionEvent)event {
    SessionPhase previous=flow.phase;
    if (!advanceState(&flow,event,awakeMinutes!=0)) return NO;
    [self syncPower];
    os_log(occulterLog(),"Session event %{public}u moved from %{public}s to %{public}s",
        event,phaseName(previous),phaseName(flow.phase));
    return YES;
}
- (void)endGuard {
    [curtainHeartbeat invalidate]; curtainHeartbeat=nil;
    if (!curtainPipe) return;
    sendGuardCommand(curtainPipe.fileHandleForWriting.fileDescriptor,EndProtection);
    [curtainPipe.fileHandleForWriting closeFile];
    curtainPipe=nil;
    curtainGuard=nil;
}
- (void)removeCover {
    [curtainTracking cancelTracking];
    curtainTracking=nil;
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self
        name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [cover hide];
    cover=nil;
}
// The macOS authentication agent becomes frontmost while it owns the
// dialog. Occulter's presentation options apply only when Occulter is active.
- (void)coverFocusChanged:(NSNotification *)note {
    if (!cover || !auth || helper || cover.busy || flow.pauses || lockRequestUntil>now()) return;
    NSRunningApplication *app=note.userInfo[NSWorkspaceApplicationKey];
    if (!app || app.processIdentifier==getpid() ||
        [app.bundleIdentifier isEqual:@"com.apple.LocalAuthentication.UIAgent"] ||
        [app.bundleIdentifier isEqual:@"com.apple.loginwindow"]) return;
    if (app.processIdentifier!=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier) return;
    [self returnToBlack];
}
- (void)discardPreparedCover {
    for (NSWindow *window in preparedCover.windows) [window orderOut:nil];
    preparedCover=nil;
}
- (PrivacyCover *)newCover {
    PrivacyCover *result=[PrivacyCover new];
    result.anchor=item.button;
    // Use the position from before hiding if the status item is still in the
    // temporary headless display's coordinate system during reconnect.
    [result acceptBarRect:lastBarRect screenFrame:lastBarScreen];
    return result;
}
- (void)showCover {
    if (cover) return;
    cover=preparedCover?:[self newCover];
    preparedCover=nil;
    __weak AppDelegate *owner=self;
    cover.openMenu=^(NSButton *button){ [owner showCurtainMenu:button]; };
    [cover show];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(coverFocusChanged:)
        name:NSWorkspaceDidActivateApplicationNotification object:nil];
}
- (void)cancelDeadline {
    [authTimeout invalidate];
    authTimeout=nil;
}
- (void)cancelPrompt {
    [self cancelDeadline];
    earlyAuthResult=nil;
    LAContext *old=auth;
    auth=nil;
    [old invalidate];
}
- (void)ensureDeadline {
    // One deadline covers the prompt, menu tracking and any replacement prompt.
    if (authTimeout.valid || flow.pauses) return;
    __weak AppDelegate *owner=self;
    NSTimeInterval timeout=pausedAuth>0?pausedAuth:30;
    pausedAuth=0;
    authTimeout=[NSTimer timerWithTimeInterval:timeout repeats:NO block:^(NSTimer *timer) {
        AppDelegate *app=owner;
        if (app && app->authTimeout==timer) [app returnToBlack];
    }];
    [NSRunLoop.mainRunLoop addTimer:authTimeout forMode:NSRunLoopCommonModes];
}
- (void)returnToBlack {
    if (flow.pauses || !cover || helper || (flow.phase==Reblanking) || cover.busy) return;
    [self cancelPrompt];
    [curtainTracking cancelTracking];
    if (pending || recovering) { [self retryRestore]; return; }
    if (![self advance:RequestBlack]) return;
    uint64_t revision=flow.revision;
    cover.busy=YES;
    [cover animateTo:(EyePair){0,0} completion:^{
        if (self->flow.revision!=revision || !self->cover) return;
        [self->cover concealControls];
        displayLog("authentication controls concealed before display fade");
        if ([self dark:0]!=HideStarted) {
            [self advance:RestoreFinished];
            self->cover.busy=NO;
            [self->cover cancelBlackout];
            [self prompt];
        }
    }];
}
- (void)completeAuth:(LAContext *)context success:(BOOL)success {
    if (!context || context!=auth) return;
    // Never reveal or start another blackout until the helper has handed off.
    if (helper && (flow.phase==AttachmentWake)) {
        if (!earlyAuthResult) earlyAuthResult=@(success);
        return;
    }
    [self cancelPrompt];
    if (success) {
        if (![self advance:AuthAccepted]) return;
        uint64_t revision=flow.revision;
        [self endGuard];
        cover.busy=YES;
        [curtainTracking cancelTracking];
        activity=now();
        CGFloat target=poseLevel(awakeMinutes?alertPose(awakeUntil?awakeUntil.timeIntervalSinceNow:INFINITY,INFINITY):0);
        [cover animateTo:(EyePair){target,target} completion:^{
            if (self->flow.revision!=revision) return;
            self->activity=now();
            // Hand off to the actual status item without a second open animation.
            int pose=self->awakeMinutes?alertPose(self->awakeUntil?self->awakeUntil.timeIntervalSinceNow:INFINITY,INFINITY):0;
            [self->eyeAnimation invalidate];
            self->eyePose=pose;
            [self renderEyes:poseLevel(pose) right:poseLevel(pose) tilt:0];
            [self->cover revealDesktop:^{
                if (self->flow.revision!=revision || ![self advance:RevealFinished]) return;
                [self removeCover];
                [self schedule];
                [self refresh];
            }];
        }];
    } else if (!failed) [self returnToBlack];
    else [cover animateTo:curtainPose() completion:nil];
    [self refresh];
}
- (OSStatus)performSystemAction:(CurtainAction)action { return requestSystemAction(action); }
- (void)chooseCurtainAction:(NSMenuItem *)sender {
    if (!cover || cover.busy || helper) return;
    curtainChoice=sender.tag;
}
- (void)showCurtainMenu:(NSButton *)button {
    if (!cover || cover.busy || helper || curtainTracking || flow.pauses) return;
    menuAuth=auth;
    curtainChoice=0;
    curtainTracking=curtainMenu(self,@selector(chooseCurtainAction:));
    [self ensureDeadline];
    [(CurtainButton *)button presentMenu:curtainTracking];
    curtainTracking=nil;
    if (!cover || cover.busy || helper || flow.pauses) return;
    [self handleCurtainChoice:curtainChoice];
}
- (void)handleCurtainChoice:(CurtainAction)choice {
    if (choice && choice!=CurtainLock) {
        [lockCheck invalidate]; lockCheck=nil; lockRequestUntil=0;
    }
    if (choice==CurtainDarken) { [self returnToBlack]; return; }
    if (choice==CurtainLock || choice==CurtainRestart || choice==CurtainShutdown) {
        if (choice==CurtainLock) lockRequestUntil=now()+5;
        if ([self performSystemAction:choice]!=noErr) {
            lockRequestUntil=0;
            NSBeep();
        } else if (choice==CurtainLock && lockRequestUntil) {
            [lockCheck invalidate];
            lockCheck=[NSTimer scheduledTimerWithTimeInterval:5 target:self selector:@selector(checkLockHandoff:) userInfo:nil repeats:NO];
            if ([self sessionIsLocked]) [self checkLockHandoff:lockCheck];
        }
    }
    // Reuse the native request if it survived tracking.
    [self prompt];
}
- (void)receiveAuth:(LAContext *)context success:(BOOL)success error:(NSError *)error {
    if (!context || auth!=context) return;
    // AppKit can deliver a focus interruption after the tracking loop returns.
    // User cancellation and failed authentication still return to blackout.
    if (!success && context==menuAuth && [error.domain isEqual:LAErrorDomain] &&
        (error.code==LAErrorSystemCancel || error.code==LAErrorAppCancel)) {
        auth=nil;
        [context invalidate];
        if (!curtainTracking) [self prompt];
        return;
    }
    [self completeAuth:context success:success];
}
- (LAContext *)newAuthenticationContext { return [LAContext new]; }
- (void)prompt {
    if (flow.phase!=Authenticating || flow.pauses || !cover || helper || auth || cover.busy || curtainTracking) return;
    [self beginAuthentication];
}
- (void)beginAuthentication {
    displayLog("requesting native authentication");
    [cover beginPeek];
    LAContext *context=[self newAuthenticationContext];
    auth=context;
    context.localizedCancelTitle=@"Hide Screen";
    if (![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:nil]) {
        [self completeAuth:context success:NO];
        return;
    }
    __weak AppDelegate *owner=self;
    [self ensureDeadline];
    [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication
        localizedReason:@"show the screen"
        reply:^(BOOL ok,NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [owner receiveAuth:context success:ok error:error];
            });
        }];
}
- (void)stopBlocking {
    [blocker stop];
    blocker=nil;
}
- (InputBlocker *)newBlocker {
    __weak AppDelegate *owner=self;
    return [[InputBlocker alloc] initWithWake:^(InputBlocker *source){
        AppDelegate *app=owner;
        // A deferred wake may belong to a previous hide or reblank.
        if (!app || app->blocker!=source) return;
        if (![source active]) app->blockingWarning=YES;
        [app requestWake];
    }];
}
- (BOOL)prepareInputBlocking {
    if (!InputBlocker.enabled) return YES;
    // Permission can change between the trust check and tap creation.
    // Once enabled, require a live filter before launching the helper.
    blocker=[self newBlocker];
    return blocker!=nil;
}
- (void)requestWake { [self wakeWithEvent:WakeInput]; }
- (void)wakeWithEvent:(SessionEvent)event {
    if (flow.pauses || !helper || !pipe || cover) return;
    if (![self advance:event]) return;
    if (!flow.requiresAuth) { [self restore]; return; }
    [self showCover];
    [poller invalidate];
    // Allow the WindowServer to present the opaque windows before gamma returns.
    NSTask *session=helper;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,80*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (self->helper==session && self->cover && self->pipe) [self restore];
    });
}
- (void)retryRestore {
#ifndef MOCK_DISPLAY
    if (helper || recovering) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(retryRestore) object:nil];
    recovering=YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        BOOL restored=recover();
        dispatch_async(dispatch_get_main_queue(),^{
            self->recovering=NO;
            self->pending=!restored;
            if (restored) self->recoveryAttempts=0;
            else if (self->recoveryAttempts<5) {
                NSTimeInterval delay=3*(1u<<self->recoveryAttempts++);
                os_log_error(occulterLog(),"Display recovery retry in %{public}.0f seconds",delay);
                [self performSelector:@selector(retryRestore) withObject:nil afterDelay:delay];
            }
            [self refresh];
            if (self->cover && !self->helper && self->flow.phase==Authenticating && !self->authTimeout)
                [self prompt];
        });
    });
#endif
}
- (InputSource)sourceWithin:(double)window { return recentInputSource(window); }
- (void)checkInputSince:(double)start {
    if (flow.pauses || cover || (helper ? !pipe : !minutes)) return;
    NSTask *session=helper;
    uint64_t generation=sample.generation;
    double observed=now();
    BOOL protectedWake=session && flow.requiresAuth;
    // Limit protected wake attribution to this sample plus 10 ms of slack.
    // Using the full 650 ms every time lets an earlier agent action mask a click.
    if (protectedWake && [self sourceWithin:MIN(.65,observed-start+.01)]==InputDevice) {
        // Invalidate any delayed reply before it can clear a newer check.
        cancelInputCheck(&sample);
        lastWake=observed;
        [self requestWake];
        return;
    }
    // powerd can report the source after the HID count changes. Share the
    // first deadline across a burst, but let fresh device evidence win above.
    if (sample.checking) return;
    sample.checking=YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (generation!=self->sample.generation) return;
        self->sample.checking=NO;
        if (self->flow.pauses || self->helper!=session || self->cover) return;
        double window=protectedWake?MIN(.65,now()-start+.01):.65;
        if ([self sourceWithin:window]!=InputScripted) {
            if (session) {
                self->lastWake=now();
                [self requestWake];
                return;
            }
            self->activity=observed;
        }
        // Continuous synthetic input must not starve the inactivity deadline.
        if (!session) [self evaluateIdle];
    });
}
- (void)evaluateIdle {
    if (flow.pauses || helper || cover) return;
    if (minutes && now()-activity>=minutes*60) {
        [self dark:0];
        return;
    }
    [self updateIcon];
    if (poller && poller.timeInterval!=[self pollInterval]) [self schedule];
}
- (void)tick {
    if (flow.pauses || cover) return;
    double time=now();
    if (pipe && nextHeartbeat && time>=nextHeartbeat) {
        if (time-lastHelperReply>=20) {
            guardLog("display helper missed heartbeats");
            [self requestWake];
            return;
        }
        nextHeartbeat=time+5;
        sendGuardCommand(pipe.fileHandleForWriting.fileDescriptor,OwnerAlive);
    }
    // The tap owns input while blocking. Keep the helper heartbeat and
    // health check, but never let aggregate activity trigger a second wake.
    if (blocker) {
        if (![blocker active]) {
            blockingWarning=YES;
            [self requestWake];
        }
        return;
    }
    // Keep sampling protected hides so physical input can interrupt a
    // pending automation check. Idle detection can wait for its reply.
    if (sample.checking && !(helper && flow.requiresAuth)) return;
    double start=sample.sampledAt;
    if (sampleInput(&sample,time,helper?ignoreUntil:0)) [self checkInputSince:start];
    else if (!helper) [self evaluateIdle];
}
- (double)pollInterval {
    // At 50 ms, idle wakeups more than doubled in the hidden-screen benchmark.
    if (helper) return .12;
    double remaining=MIN(minutes*60-(now()-activity),awakeUntil?awakeUntil.timeIntervalSinceNow:INFINITY);
    // Stay within the 650 ms attribution window, including the 100 ms delay.
    return remaining<=2?.125:remaining<=61?.25:.45;
}
- (void)schedule {
    // Timer setting changes must not drop in-flight wake checks.
    if (helper && pipe && !cover && poller.valid && !flow.pauses) return;
    cancelInputCheck(&sample);
    [self updateIcon];
    [self scheduleAwakePose];
    [poller invalidate];
    poller=nil;
    if (flow.pauses || cover || (!helper && !minutes)) return;
    if (!blocker) beginInputSample(&sample,now(),helper!=nil);
    poller=[NSTimer timerWithTimeInterval:[self pollInterval] target:self
        selector:@selector(poll:) userInfo:nil repeats:YES];
    poller.tolerance=helper?.01:.025;
    [NSRunLoop.mainRunLoop addTimer:poller forMode:NSRunLoopCommonModes];
}
- (void)poll:(NSTimer *)timer { [self tick]; }
- (BOOL)canPrepareAttachment {
    NSArray<NSScreen *> *screens=NSScreen.screens;
    NSNumber *d=screens.firstObject.deviceDescription[@"NSScreenNumber"];
    return screens.count==1 && d && reconnect.windows[d] && [reconnect.wakeCandidates containsObject:d];
}
- (void)displayCoverCreated {
    if (!pipe || !helper || cover || flow.pauses || (flow.phase==Reblanking)) return;
    if (flow.phase!=Reconnecting && ![self advance:PanelChanged]) return;
    if (flow.requiresAuth && [self canPrepareAttachment]) {
        [self discardPreparedCover];
        preparedCover=[self newCover];
        [preparedCover configureClock];
        [preparedCover layout];
        displayLog("prepared authentication cover under reconnect window");
        if (sendGuardCommand(pipe.fileHandleForWriting.fileDescriptor,VerifyAttachment)) return;
    }
    displayLog("attachment waiting for black readback");
    [self verifyBlack];
}
- (void)connectedDisplaysSettled { [self displaysSettled:NO]; }
- (void)displaysSettled:(BOOL)fast {
    if (!reconnect.windows.count || !pipe || cover || flow.pauses) return;
    if (now()-lastDisplayChange<.10) { [self verifyBlack]; return; }
    if (reconnect.wakeCandidates.count) {
        displayLog("display attachment waking auth=%d",flow.requiresAuth);
        lastWake=activity=now();
        // Keep the temporary windows until the authentication cover is up.
        [self wakeWithEvent:fast?WakeAttachment:WakeInput];
    } else { [self advance:PanelSettled]; [self discardPreparedCover]; [reconnect clear]; }
}
- (void)waitForBlackout:(NSTask *)task output:(NSPipe *)output {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        // A second message signals that an attached display could not be hidden.
        for (;;) {
            NSData *ready=[output.fileHandleForReading readDataOfLength:1];
            if (!ready.length) return;
            unsigned char message=*(const unsigned char *)ready.bytes;
            BOOL error=message=='!';
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->helper!=task || !task.running) return;
                self->lastHelperReply=now();
                if (message==HelperAlive) return;
                if (self->flow.phase!=Reblanking || message!='1') self->acknowledged=YES;
                if (message==WatchingCurtain) {
                    [self endGuard];
                    self->curtainPipe=self->restoringPipe;
                    self->restoringPipe=nil;
                    self->curtainGuard=task;
                    self->curtainHeartbeat=[NSTimer timerWithTimeInterval:5 repeats:YES block:^(NSTimer *timer){
                        if (self->curtainGuard==task && self->curtainPipe)
                            sendGuardCommand(self->curtainPipe.fileHandleForWriting.fileDescriptor,OwnerAlive);
                    }];
                    [NSRunLoop.mainRunLoop addTimer:self->curtainHeartbeat forMode:NSRunLoopCommonModes];
                    if (!self->flow.requiresAuth) [self endGuard];
                    [self finishRestore:NO];
                    return;
                }
                if (!self->pipe) return;
                if (error) {
                    if (self->flow.requiresAuth && !self->cover && !self->flow.pauses) [self requestWake];
                    else [self restore];
                    return;
                }
                if (message==SecondReset) {
                    if (self->cover || self->flow.pauses || !self->reconnect.windows.count) return;
                    if (self->flow.phase!=Reconnecting || !self->flow.requiresAuth ||
                        !self->preparedCover || ![self canPrepareAttachment] ||
                        now()-self->lastDisplayChange<.10) {
                        [self verifyBlack];
                        return;
                    }
                    [self displaysSettled:YES];
                    return;
                }
                if (message!='1' && message!=BlackConfirmed) return;
                if (message=='1' && self->flow.phase==HidingScreen) [self advance:PanelReady];
                if (message==BlackConfirmed && self->flow.phase!=Reblanking) {
                    [self connectedDisplaysSettled];
                    return;
                }
                // The new helper owns crash recovery throughout the handoff.
                [self endGuard];
                if (self->flow.phase==Reblanking) {
                    if (message=='1') {
                        self->handoffStage=VerifyingFade;
                        displayLog("checking fade with controls hidden");
                    } else if (now()-self->lastDisplayChange>=.10) {
                        if (self->handoffStage==VerifyingFade) {
                            displayLog("raising blank authentication cover");
                            [self->cover prepareForBlackout];
                            self->handoffStage=RaisingCover;
                        } else if (self->handoffStage==RaisingCover) {
                            displayLog("restoring menu behind raised cover");
                            [self->cover restoreMenu];
                            self->handoffStage=RestoringMenu;
                        } else if (self->handoffStage==RestoringMenu) {
                            displayLog("reactivating previous app behind raised cover");
                            [self->cover reactivatePrevious];
                            self->handoffStage=ActivatingApp;
                        } else {
                            displayLog("removing raised cover");
                            [self finishBlackoutHandoff];
                            return;
                        }
                    }
                    self->acknowledged=NO;
                    [self verifyBlack];
                    return;
                }
                [self->helperWatchdog invalidate]; self->helperWatchdog=nil;
            });
            if (error || message==WatchingCurtain) return;
        }
    });
}
- (void)verifyBlack {
    if (pipe && !sendGuardCommand(pipe.fileHandleForWriting.fileDescriptor,VerifyBlack)) [self restore];
}
- (void)finishBlackoutHandoff {
    [helperWatchdog invalidate]; helperWatchdog=nil;
    if (![self advance:PanelReady]) return;
    [self removeCover];
    [self schedule];
}
// Bound both the initial blackout handshake and the restoration handshake.
// The parent remains responsible for the on-disk snapshot if the child stalls.
- (void)watchHelper:(NSTask *)task starting:(BOOL)starting {
    if (!task.running) return;
    [helperWatchdog invalidate];
    __weak AppDelegate *owner=self;
    helperWatchdog=[NSTimer timerWithTimeInterval:15 repeats:NO block:^(NSTimer *timer){
        AppDelegate *app=owner;
        if (!app || app->helper!=task || !task.running) return;
        app->helperWatchdog=nil;
        if (starting && (app->acknowledged || !app->pipe)) return;
        if (app->flow.requiresAuth) [app showCover];
        guardLog("display helper stalled; recovering snapshot");
        [task terminate];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            AppDelegate *current=owner;
            if (current && current->helper==task && task.running) kill(task.processIdentifier,SIGKILL);
        });
    }];
    [NSRunLoop.mainRunLoop addTimer:helperWatchdog forMode:NSRunLoopCommonModes];
}
- (void)restore {
    [self stopBlocking];
    [self discardPreparedCover];
    // Keep the higher reconnect window through the hardware wake. The
    // authentication cover underneath may still be changing resolution.
    if (!(flow.requiresAuth && cover && reconnect.windows.count)) {
        [reconnect clear]; reconnect=nil;
    }
    if (!pipe) return;
    if (flow.requiresAuth && cover && helper.running &&
        sendGuardCommand(pipe.fileHandleForWriting.fileDescriptor,ShowCurtain)) {
        restoringPipe=pipe;
    } else {
        [pipe.fileHandleForWriting closeFile];
    }
    pipe=nil;
    [self watchHelper:helper starting:NO];
    if ((flow.phase==AttachmentWake) && restoringPipe && cover && flow.requiresAuth && !flow.pauses && !auth) {
        // The opaque authentication windows have been presented behind the
        // temporary blackout. Restore brightness and request auth concurrently.
        displayLog("second reset verified; handing off to prepared cover");
        [reconnect clear]; reconnect=nil;
        [self beginAuthentication];
    }
}
- (void)finishRestore:(BOOL)error {
    [self stopBlocking];
    [helperWatchdog invalidate]; helperWatchdog=nil;
    [self discardPreparedCover];
    [self advance:RestoreFinished];
    failed=error;
    helper=nil; pipe=nil; restoringPipe=nil;
    [cover cancelBlackout];
    cover.busy=NO;
    BOOL raiseCover=flow.requiresAuth && !cover;
    if (raiseCover) [self showCover];
    if (reconnect.windows.count && cover) {
        [cover layout];
        displayLog("attachment handing off to authentication cover");
    }
    [reconnect clear]; reconnect=nil;
    activity=now();
    if (failed) minutes=0;
    recoveryAttempts=0;
    if (earlyAuthResult && auth && !flow.pauses && cover)
        [self completeAuth:auth success:earlyAuthResult.boolValue];
    if (raiseCover) [self performSelector:@selector(retryRestore) withObject:nil afterDelay:.08];
    else [self retryRestore];
    [self schedule];
    [self refresh];
}
- (BOOL)requiresAuthentication {
    return (flow.phase==Reblanking) || [NSUserDefaults.standardUserDefaults boolForKey:@"AuthenticateOnRestore"];
}
- (HideResult)dark:(int)duration {
    if (flow.pauses || helper || (flow.phase!=Awake && flow.phase!=Reblanking)) return HideUnavailable;
    if (pending || recovering) { [self retryRestore]; return HideUnavailable; }
    // The switch is provisional during setup. Leave the guide open even
    // when a shortcut or an idle timer requests a hide.
    BOOL awaitingAccess=settings.awaitingAccess;
    blockingWarning=!awaitingAccess && ![self prepareInputBlocking];
    if (awaitingAccess || blockingWarning) {
        activity=now(); // Avoid retrying an idle hide on every poll.
        [self refresh];
        return awaitingAccess?HideAwaitingAccess:HideBlockingFailed;
    }
    [settings close];
    if (!cover && item.button.window.screen) {
        NSWindow *bar=item.button.window;
        lastBarRect=[bar convertRectToScreen:[item.button convertRect:item.button.bounds toView:nil]];
        lastBarScreen=bar.screen.frame;
    }
    failed=NO;
    if (flow.phase!=Reblanking && ![self advance:[self requiresAuthentication]?StartProtectedHide:StartHide]) {
        [self stopBlocking];
        return HideUnavailable;
    }
    helper=[NSTask new];
    helper.executableURL=NSBundle.mainBundle.executableURL;
    BOOL animate=!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    NSString *mode=animate?@"--blackout-fade":@"--blackout";
    helper.arguments=flow.requiresAuth?@[mode,@(duration).stringValue,@"--guard"]:@[mode,@(duration).stringValue];
    acknowledged=NO;
    lastHelperReply=now();
    nextHeartbeat=lastHelperReply+5;
    pipe=[NSPipe pipe];
    helper.standardInput=pipe;
    NSPipe *ready=[NSPipe pipe];
    helper.standardOutput=ready;
    __weak AppDelegate *weakSelf=self;
    helper.terminationHandler=^(NSTask *task){
        dispatch_async(dispatch_get_main_queue(), ^{
            AppDelegate *self=weakSelf;
            if (!self) return;
            if (self->curtainGuard==task) {
                [self endGuard];
                if (self->flow.requiresAuth && !self->helper) [self handleCurtainChoice:CurtainLock];
            } else if (self->helper==task) {
                [self finishRestore:task.terminationStatus!=0];
            }
        });
    };
    [poller invalidate]; // Replace any visible idle timer with the hidden timer.
    ignoreUntil=now()+inputSettleTime;
    BOOL launched=[helper launchAndReturnError:nil];
    if (!launched) {
        [self stopBlocking];
        [self advance:RestoreFinished];
        failed=YES; helper=nil; pipe=nil; minutes=0;
        if (flow.requiresAuth && !cover) { [self showCover]; [self prompt]; }
    } else {
        reconnect=[ReconnectCover new];
        [self watchHelper:helper starting:YES];
        [self waitForBlackout:helper output:ready];
    }
    [self schedule];
    [self refresh];
    return launched?HideStarted:HideUnavailable;
}
- (void)toggle:(id)sender {
    if (!sender && combination && !combination.count) return;
    if (cover) [self prompt];
    else if (helper) { if (sender || now()>=ignoreUntil) [self requestWake]; }
    else if (sender || now()-lastWake>1) {
        if ([self dark:0]==HideBlockingFailed) { NSBeep(); [self showSettings:nil]; }
    }
}
- (NSArray<NSNumber *> *)idleChoices { return @[@1,@5,@10,@30,@0]; }
- (void)timer:(NSMenuItem *)sender {
    if (flow.pauses || ![self canSelectDelay:sender.tag]) return;
    if (sender.tag || minutes) [NSUserDefaults.standardUserDefaults setInteger:(sender.tag?:minutes) forKey:@"LastIdleMinutes"];
    [NSUserDefaults.standardUserDefaults setInteger:sender.tag forKey:@"IdleMinutes"];
    minutes=sender.tag; activity=now(); [self schedule]; [self refresh];
}
- (BOOL)installShortcut:(NSDictionary *)choice {
    if (helper || cover) return NO;
    // An empty dictionary is an explicit opt-out. A missing preference
    // means first launch, and nil combination means registration failed.
    if (choice && !choice.count) {
        if (hotkey && UnregisterEventHotKey(hotkey)!=noErr) return NO;
        hotkey=NULL;
        combination=@{};
        settings.current=nil;
        return YES;
    }
    NSNumber *keyCode=choice[@"key"], *mods=choice[@"mods"];
    if (!keyCode || !(mods.unsignedIntValue&(controlKey|optionKey|cmdKey))) return NO;
    if (hotkey && [combination[@"key"] isEqual:keyCode] && [combination[@"mods"] isEqual:mods]) return YES;
    EventHotKeyRef next=NULL;
    // Register only the configured shortcut. Global registrations for
    // ordinary keys also swallow System Events keystrokes intended for apps.
    EventHotKeyID ident={'Occl',1};
    if (RegisterEventHotKey(keyCode.unsignedIntValue,mods.unsignedIntValue,ident,
                            GetApplicationEventTarget(),kEventHotKeyExclusive,&next)!=noErr) return NO;
    if (hotkey && UnregisterEventHotKey(hotkey)!=noErr) {
        UnregisterEventHotKey(next);
        return NO;
    }
    hotkey=next;
    combination=choice;
    settings.current=shortcutTitle(choice);
    return YES;
}
- (void)showAbout:(id)sender {
    if (!helper && !cover) [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"https://occulter.app/"]];
}
- (void)showSettings:(id)sender {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->helper && !self->cover) [self->settings showFrom:self->item];
    });
}
- (void)renderEyes:(CGFloat)level right:(CGFloat)right tilt:(CGFloat)tilt {
    eyeTilt=tilt;
    rightEyeLevel=right;
    eyeLevel=level;
    NSImage *eye=eyeImage((EyePair){level,right},tilt,NO);
    eye.accessibilityDescription=power.enabled?@"Occulter, Stay Awake is on":@"Occulter, Stay Awake is off";
    item.button.image=eye;
}
- (void)updateIcon {
    if (flow.pauses || !item) return;
    double idle=minutes?minutes*60-(now()-activity):INFINITY;
    double awake=awakeUntil?awakeUntil.timeIntervalSinceNow:INFINITY;
    int pose=power.enabled && !helper && !cover?alertPose(awake,idle):0;
    // Keep the final motion on the countdown clock, including late idle polls.
    BOOL timedClose=pose==0 && power.enabled && !helper && !cover;
    double phase=timedClose?CloseSteps/4.-fmin(awake,idle):0;
    if (timedClose && phase>=closeDuration) {
        [eyeAnimation invalidate];
        eyeAnimation=nil;
        if (!item.button.image || eyePose || eyeLevel || rightEyeLevel || eyeTilt)
            [self renderEyes:0 right:0 tilt:0];
        eyePose=0;
        return;
    }
    if (item.button.image && pose==eyePose) return;
    // Keep following a moving deadline during the opening animation.
    if (eyeAnimation.valid && eyePose>0 && pose>0) { eyePose=pose; return; }
    CGFloat target=poseLevel(pose);
    BOOL waking=eyePose>0 || eyeTilt!=0;
    BOOL animate=(pose>eyePose || pose==0) && item.button.image && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    eyePose=pose;
    [eyeAnimation invalidate]; eyeAnimation=nil;
    if (!animate) { [self renderEyes:target right:target tilt:0]; return; }
    double start=now()-phase;
    CGFloat from=eyeLevel, rightFrom=rightEyeLevel, startTilt=eyeTilt;
    __weak AppDelegate *owner=self;
    BOOL closing=pose==0;
    CGFloat (*closeEyes)(CGFloat,double)=timedClose?closingLevel:manualClosingLevel;
    double lag=power.enabled?0:manualLag;
    eyeAnimation=[NSTimer timerWithTimeInterval:1.0/60 repeats:YES block:^(NSTimer *timer) {
        AppDelegate *app=owner;
        if (!app) { [timer invalidate]; return; }
        double elapsed=now()-start;
        CGFloat goal=poseLevel((int)app->eyePose);
        if (closing) {
            [app renderEyes:closeEyes(from,elapsed)
                     right:closeEyes(rightFrom,elapsed-lag)
                      tilt:timedClose?countdownTilt(elapsed):0];
        } else {
            CGFloat progress=waking?wakeEyesProgress(elapsed):openEyesProgress(elapsed);
            [app renderEyes:from+(goal-from)*progress right:rightFrom+(goal-rightFrom)*progress tilt:startTilt*(1-progress)];
        }
        if (elapsed>=(closing?(timedClose?closeDuration:manualCloseDuration+lag):
                      (waking?wakeDuration:manualOpenDuration))) [timer invalidate];
    }];
    [NSRunLoop.mainRunLoop addTimer:eyeAnimation forMode:NSRunLoopCommonModes];
}
// The idle poll already tracks activity. Wake only at pose boundaries for the
// absolute awake deadline, including when automatic hiding is disabled.
- (void)scheduleAwakePose {
    [poseTimer invalidate]; poseTimer=nil;
    if (flow.pauses || !awakeUntil || minutes || helper || cover) return;
    int pose=alertPose(awakeUntil.timeIntervalSinceNow,INFINITY);
    if (pose<=1) return;
    NSDate *boundary=[awakeUntil dateByAddingTimeInterval:-(pose-1)/4.0+.001];
    __weak AppDelegate *owner=self;
    poseTimer=[[NSTimer alloc] initWithFireDate:boundary interval:0 repeats:NO block:^(NSTimer *timer) {
        [owner updateIcon];
        [owner scheduleAwakePose];
    }];
    [NSRunLoop.mainRunLoop addTimer:poseTimer forMode:NSRunLoopCommonModes];
}
// -1 means Always, 0 means Off. Timed choices have an absolute deadline.
- (BOOL)canSelectDelay:(NSInteger)delay {
    return delay==0 || awakeMinutes<0 || delay*60<originalAwakeSeconds;
}
- (void)armAwakeTimer {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    if (awakeUntil) {
        [prefs setObject:@{@"minutes":@(awakeMinutes), @"until":awakeUntil, @"originalSeconds":@(originalAwakeSeconds)} forKey:@"AwakeSession"];
        awakeTimer=[[NSTimer alloc] initWithFireDate:awakeUntil interval:0 target:self
            selector:@selector(expireAwake:) userInfo:nil repeats:NO];
        [NSRunLoop.mainRunLoop addTimer:awakeTimer forMode:NSRunLoopCommonModes];
    } else {
        [prefs removeObjectForKey:@"AwakeSession"];
    }
}
- (void)applyAwake:(NSInteger)duration until:(NSDate *)end originalSeconds:(NSTimeInterval)seconds {
    [awakeTimer invalidate];
    awakeTimer=nil;
    if (duration>0 && end.timeIntervalSinceNow<=0) duration=0;
    // Explicit choices and timer expiration take precedence, even during authentication.
    flow.temporaryAwake=NO;
    awakeMinutes=duration;
    awakeUntil=duration>0?end:nil;
    // Eligibility belongs to the session, independent of countdown or pauses.
    // Older Until sessions only have a deadline, so snapshot their remaining time once.
    originalAwakeSeconds=duration==AwakeUntilTime ?
        (seconds>0?seconds:end.timeIntervalSinceNow) : MAX(0,duration)*60;
    [self armAwakeTimer];
    [self scheduleCountdown];
    [self syncPower];
    // Only an explicit submenu choice replaces the saved delay.
    NSInteger preferred=[NSUserDefaults.standardUserDefaults integerForKey:@"IdleMinutes"];
    NSInteger active=[[self idleChoices] containsObject:@(preferred)] && [self canSelectDelay:preferred]?preferred:0;
    if (minutes!=active) {
        minutes=active;
        if (minutes) activity=now();
        [self schedule];
    }
    [self scheduleAwakePose];
    [self updateIcon];
    [self refresh];
}
- (void)applyAwake:(NSInteger)duration until:(NSDate *)end {
    [self applyAwake:duration until:end originalSeconds:0];
}
- (void)expireAwake:(NSTimer *)timer {
    if (flow.pauses || timer!=awakeTimer) return;
    [self updateIcon];
    [self applyAwake:0 until:nil];
}
- (void)loadAwake {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSDictionary *session=[prefs dictionaryForKey:@"AwakeSession"];
    // A previous session being active is not an opt-in to automatic activation.
    [prefs removeObjectForKey:@"KeepMacAwake"];
    BOOL enabled=[prefs boolForKey:@"StayAwakeOnLaunch"] ||
        [[prefs volatileDomainForName:NSArgumentDomain][@"ResumeAwake"] boolValue];
    BOOL active=[session[@"until"] timeIntervalSinceNow]>0;
    NSInteger saved=[session[@"minutes"] integerValue];
    NSInteger duration=enabled?(active?saved:saved==AwakeUntilTime?0:-1):0;
    [self applyAwake:duration until:session[@"until"] originalSeconds:[session[@"originalSeconds"] doubleValue]];
}
- (NSInteger)preferredUntilMinute {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSNumber *stored=[prefs objectForKey:@"AwakeUntilMinute"];
    if ([stored isKindOfClass:NSNumber.class] && stored.integerValue>=0 && stored.integerValue<1440)
        return stored.integerValue;
    NSInteger minute=minuteOfDay(NSCalendar.currentCalendar,NSDate.date);
    return ((minute/60+1)*60)%1440;
}
- (NSDate *)preferredUntilDeadline {
    return nextAwakeDeadline(NSCalendar.currentCalendar,NSDate.date,[self preferredUntilMinute]);
}
- (void)refreshUntil {
    if (!untilRow) return;
    NSDate *date=awakeMinutes==AwakeUntilTime?awakeUntil:[self preferredUntilDeadline];
    [untilRow setDisplayedTime:date];
    untilRow.needsDisplay=YES;
}
- (void)editUntil {
    if (flow.pauses || untilPicker || !untilRow.window.visible) return;
    UntilTimePicker *picker=[UntilTimePicker new];
    untilPicker=picker;
    NSInteger current=minuteOfDay(untilRow.displayField.calendar,untilRow.displayField.dateValue);
    NSNumber *picked=[picker trackFrom:untilRow initial:current];
    untilPicker=nil;
    if (!picked || flow.pauses || picked.integerValue==current) return;
    [NSUserDefaults.standardUserDefaults setInteger:picked.integerValue forKey:@"AwakeUntilMinute"];
    if (awakeMinutes==AwakeUntilTime && picked.integerValue!=current)
        [self applyAwake:AwakeUntilTime until:[self preferredUntilDeadline]];
    else [self refreshUntil];
}
- (void)activateUntil {
    [self selectAwake:untilItem];
    [keepAwake.menu cancelTracking];
}
- (BOOL)handleUntilEvent:(NSEvent *)event {
    if (untilPicker || flow.pauses || !untilRow.window.visible || !untilItem.enabled) return NO;
    // AppKit owns row focus. Only actual pointer movement can narrow it to the time.
    if (event.type==NSEventTypeMouseMoved || event.type==NSEventTypeLeftMouseDragged) {
        NSPoint screen=event.window?[event.window convertPointToScreen:event.locationInWindow]:event.locationInWindow;
        // Returning to an already-open parent need not generate another
        // willHighlightItem callback. Use the same row center as the timer.
        if (awakeHighlighted && countdown.window) {
            NSView *content=countdown.superview;
            NSPoint local=[content convertPoint:[countdown.window convertPointFromScreen:screen] fromView:nil];
            [self trackCountdownPointer:local inBounds:content.bounds];
        }
        NSPoint point=[untilRow convertPoint:[untilRow.window convertPointFromScreen:screen] fromView:nil];
        untilRow.timeHovered=NSPointInRect(point,[untilRow timeRect]);
    } else if (event.type==NSEventTypeKeyDown) untilRow.timeHovered=NO;
    if (event.type==NSEventTypeLeftMouseUp && event.windowNumber==untilRow.window.windowNumber) {
        NSPoint point=[untilRow convertPoint:event.locationInWindow fromView:nil];
        if (!NSPointInRect(point,untilRow.bounds)) return NO;
        if (NSPointInRect(point,[untilRow timeRect])) [self editUntil];
        else [self activateUntil];
        return YES;
    }
    if (event.type!=NSEventTypeKeyDown || !untilRow.menuFocused ||
        event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagOption|NSEventModifierFlagControl|NSEventModifierFlagShift)) return NO;
    switch (event.keyCode) {
        case kVK_RightArrow:
            if (!event.isARepeat) [self editUntil];
            return YES;
        case kVK_Space: case kVK_Return: case kVK_ANSI_KeypadEnter:
            if (!event.isARepeat) [self activateUntil];
            return YES;
        default: return NO;
    }
}
- (void)selectAwake:(NSMenuItem *)sender {
    if (flow.pauses) return;
    NSInteger duration=sender.tag;
    [NSUserDefaults.standardUserDefaults setInteger:(duration?:-1) forKey:@"LastAwakeMinutes"];
    NSDate *deadline=nil;
    if (duration==AwakeUntilTime) deadline=[self preferredUntilDeadline];
    else if (duration>0) deadline=[NSDate dateWithTimeIntervalSinceNow:duration*60];
    [self applyAwake:duration until:deadline];
}
- (void)toggleParent:(NSMenuItem *)row {
    if (!row.enabled || flow.pauses) return;
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    if (row==keepAwake) {
        NSInteger last=[prefs integerForKey:@"LastAwakeMinutes"];
        if (!last || last < -1 || last>AwakeUntilTime) last=-1;
        if ([self stayAwakeActive]) [self applyAwake:0 until:nil];
        else if ([row.submenu itemWithTag:last]) [self selectAwake:[row.submenu itemWithTag:last]];
        else [self applyAwake:last until:[NSDate dateWithTimeIntervalSinceNow:last*60]];
    } else if (row==automatic) {
        NSInteger last=[prefs integerForKey:@"LastIdleMinutes"];
        if (!last || ![row.submenu itemWithTag:last] || ![self canSelectDelay:last]) last=1;
        [self timer:[row.submenu itemWithTag:minutes?0:last]];
    }
}
- (void)handleMenuRelease:(NSEvent *)event {
    NSWindow *window=shortcutRow.window;
    if (!window.visible || event.windowNumber!=window.windowNumber ||
        !NSPointInRect(event.locationInWindow,window.contentView.frame)) return;
    NSMenu *menu=keepAwake.menu;
    NSMenuItem *row=menu.highlightedItem;
    if ((row!=keepAwake && row!=automatic) || !row.enabled) return;
    [self toggleParent:row];
}
- (void)trackCountdownPointer:(NSPoint)point inBounds:(NSRect)bounds {
    NSRect row=NSMakeRect(NSMinX(bounds),NSMidY(countdown.frame)-12,NSWidth(bounds),24);
    BOOL away=!NSPointInRect(point,row);
    if (durationHasFocus==away) return;
    durationHasFocus=away;
    [self updateCountdownColor];
}
- (void)updateCountdownColor {
    // AppKit also reports the parent as highlighted during submenu tracking.
    countdown.textColor=awakeHighlighted && !durationHasFocus
        ? NSColor.selectedMenuItemTextColor : NSColor.tertiaryLabelColor;
}
- (void)updateCountdown {
    if (!keepAwake || flow.pauses) return;
    if (!awakeUntil) {
        [countdown removeFromSuperview];
        countdown.stringValue=@"";
        keepAwake.accessibilityValue=flow.temporaryAwake?@"While Hidden":awakeMinutes?@"Always":@"Off";
        return;
    }
    NSString *value=countdownText(awakeUntil.timeIntervalSinceNow);
    // Leave submenu tracking and the disclosure arrow to AppKit.
    NSFont *font=[NSFont menuFontOfSize:0];
    NSFont *digits=[NSFont monospacedDigitSystemFontOfSize:font.pointSize weight:NSFontWeightRegular];
    if (!countdown) {
        countdown=[CountdownLabel labelWithString:@""];
        countdown.alignment=NSTextAlignmentRight;
        countdown.accessibilityElement=NO;
        countdown.autoresizingMask=NSViewMinXMargin|NSViewMinYMargin;
    }
    countdown.font=digits;
    countdown.stringValue=value;
    [self updateCountdownColor];
    keepAwake.accessibilityValue=value;
    NSView *content=shortcutRow.window.contentView;
    if (!content) return;
    if (countdown.superview!=content) [content addSubview:countdown];
    CGFloat height=ceil(countdown.intrinsicContentSize.height);
    // Move digits up one point to match the native menu text baseline.
    CGFloat center=17;
    CGFloat y=content.isFlipped?center:NSHeight(content.bounds)-center;
    // Leave 31 points for the native chevron and trailing menu inset.
    countdown.frame=NSMakeRect(NSWidth(content.bounds)-101,round(y-height/2),70,height);
}
- (void)refresh {
    BOOL hadCheckmark=keepAwake.state || automatic.state;
    [self updateCountdown];
    keepAwake.state=[self stayAwakeActive]?NSControlStateValueOn:NSControlStateValueOff;
    for (NSMenuItem *entry in keepAwake.submenu.itemArray)
        entry.state=!flow.temporaryAwake && entry.tag==awakeMinutes;
    [self refreshUntil];
    [shortcutRow configure:toggle.title keys:hotkey?shortcutTitle(combination):@""];
    shortcutRow.needsDisplay=YES;
    if (toggle.view!=shortcutRow) toggle.view=shortcutRow;
    BOOL blockingFailed=blockingWarning && InputBlocker.requested;
    input.hidden=!pending && !blockingFailed && !failed && combination!=nil;
    input.title=pending?@"Restoring screen…":blockingFailed?@"Couldn’t block input":failed?@"Couldn’t hide the screen":@"Shortcut unavailable";
    aboutItem.enabled=settingsItem.enabled=!helper && !cover;
    [keepAwake.menu itemWithTitle:@"Quit"].enabled=!flow.requiresAuth;
    [self refreshDelayChoices];
    // Both custom rows follow AppKit's shared checkmark column.
    if (hadCheckmark!=(keepAwake.state || automatic.state)) {
        shortcutRow.needsDisplay=YES;
        aboutItem.view.needsDisplay=YES;
    }
}
- (void)refreshDelayChoices {
    BOOL hasDelay=NO;
    automatic.state=minutes?NSControlStateValueOn:NSControlStateValueOff;
    for (NSMenuItem *entry in automatic.submenu.itemArray) {
        entry.state=minutes==entry.tag;
        BOOL selectable=!helper && !cover && [self canSelectDelay:entry.tag];
        entry.enabled=selectable;
        if (selectable && entry.tag>0) hasDelay=YES;
    }
    automatic.enabled=hasDelay;
}
- (NSMenu *)makeStatusMenu {
    NSMenu *menu=[NSMenu new];
    menu.minimumWidth=224;
    menu.delegate=self;
    menu.autoenablesItems=NO;
    keepAwake=[menu addItemWithTitle:@"Stay Awake" action:nil keyEquivalent:@""];
    NSMenu *durations=[NSMenu new];
    keepAwake.submenu=durations;
    durations.delegate=self;
    NSArray *titles=@[@"Always",@"5m",@"15m",@"30m",@"1h",@"6h"];
    NSArray *values=@[@(-1),@5,@15,@30,@60,@360];
    for (NSUInteger i=0;i<values.count;i++) {
        NSMenuItem *entry=[durations addItemWithTitle:titles[i] action:@selector(selectAwake:) keyEquivalent:@""];
        entry.tag=[values[i] integerValue]; entry.target=self;
    }
    untilItem=[durations addItemWithTitle:@"Until" action:@selector(selectAwake:) keyEquivalent:@""];
    untilItem.target=self;
    untilItem.tag=AwakeUntilTime;
    untilRow=[[UntilRow alloc] initWithFrame:NSMakeRect(0,0,145,24)];
    untilRow.autoresizingMask=NSViewWidthSizable;
    untilRow.accessibilityRole=NSAccessibilityMenuItemRole;
    untilRow.accessibilityLabel=@"Until";
    __weak AppDelegate *owner=self;
    untilRow.select=^{ [owner activateUntil]; };
    untilRow.edit=^{ [owner editUntil]; };
    untilRow.accessibilityCustomActions=@[[[NSAccessibilityCustomAction alloc] initWithName:@"Edit time"
        handler:^BOOL{ [owner editUntil]; return YES; }]];
    untilItem.view=untilRow;
    NSMenuItem *off=[durations addItemWithTitle:@"Off" action:@selector(selectAwake:) keyEquivalent:@""];
    off.target=self;
    off.tag=0;
    [self refreshUntil];
    [menu addItem:NSMenuItem.separatorItem];
    toggle=[menu addItemWithTitle:@"Hide Screen" action:@selector(toggle:) keyEquivalent:@""];
    shortcutRow=[ShortcutRow new];
    automatic=[menu addItemWithTitle:@"Hide Screen After" action:nil keyEquivalent:@""];
    automatic.submenu=[NSMenu new];
    automatic.submenu.autoenablesItems=NO;
    automatic.submenu.delegate=self;
    for (NSNumber *n in [self idleChoices]) {
        NSMenuItem *entry=[automatic.submenu addItemWithTitle:n.intValue?[NSString stringWithFormat:@"%@ min",n]:@"Off" action:@selector(timer:) keyEquivalent:@""];
        entry.tag=n.intValue; entry.target=self;
    }
    input=[menu addItemWithTitle:@"" action:nil keyEquivalent:@""]; input.enabled=NO;
    [menu addItem:NSMenuItem.separatorItem];
    aboutItem=[menu addItemWithTitle:@"About Occulter…" action:@selector(showAbout:) keyEquivalent:@""];
    ShortcutRow *aboutRow=[ShortcutRow new];
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    [aboutRow configure:aboutItem.title keys:version.length ? [@"v" stringByAppendingString:version] : @""];
    aboutItem.view=aboutRow;
    settingsItem=[menu addItemWithTitle:@"Settings…" action:@selector(showSettings:) keyEquivalent:@","];
    [menu addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"].target=NSApp;
    for (NSMenuItem *entry in menu.itemArray) if (entry.action && !entry.target) entry.target=self;
    return menu;
}
- (void)menuWillOpen:(NSMenu *)menu {
    if (menu==keepAwake.submenu) {
        // Opening on hover leaves primary focus on Stay Awake.
        durationHasFocus=NO;
        [self updateCountdownColor];
        untilRow.menuFocused=NO;
        [self refreshUntil];
        return;
    }
    [self refresh];
    if (menu!=keepAwake.menu || flow.pauses) return;
    __weak AppDelegate *weakSelf=self;
    if ([NSApp isKindOfClass:OcculterApplication.class]) {
        ((OcculterApplication *)NSApp).menuInput=^BOOL(NSEvent *event){ return [weakSelf handleUntilEvent:event]; };
        ((OcculterApplication *)NSApp).menuRelease=^(NSEvent *event){ [weakSelf handleMenuRelease:event]; };
    }
    shortcutRow.didAttach=^{ [weakSelf updateCountdown]; };
    menuTracking=YES;
    [self scheduleCountdown];
}
- (void)scheduleCountdown {
    [countdownTimer invalidate]; countdownTimer=nil;
    if (!menuTracking || flow.pauses || !awakeUntil) return;
    double remaining=awakeUntil.timeIntervalSinceNow;
    if (remaining<=0) return;
    double period=remaining>900?60:1;
    double delay=remaining-(ceil(remaining/period)-1)*period+.01;
    __weak AppDelegate *owner=self;
    countdownTimer=[NSTimer timerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer){
        [owner updateCountdown];
        [owner scheduleCountdown];
    }];
    countdownTimer.tolerance=.025;
    [NSRunLoop.mainRunLoop addTimer:countdownTimer forMode:NSRunLoopCommonModes];
}
- (void)menu:(NSMenu *)menu willHighlightItem:(NSMenuItem *)entry {
    if (menu==keepAwake.menu) {
        awakeHighlighted=entry==keepAwake;
        if (awakeHighlighted) durationHasFocus=NO;
    }
    if (menu==keepAwake.submenu) {
        // A nil child can mean empty space beyond the submenu, not a return
        // to the parent. Retain focus until a real parent event or close.
        if (entry) durationHasFocus=YES;
        untilRow.menuFocused=entry==untilItem;
    }
    [self updateCountdownColor];
}
- (void)menuDidClose:(NSMenu *)menu {
    if (menu==keepAwake.submenu) {
        [untilPicker dismiss];
        untilRow.menuFocused=NO;
        durationHasFocus=NO;
        [self updateCountdownColor];
        return;
    }
    if (menu!=keepAwake.menu) return;
    [untilPicker dismiss];
    if ([NSApp isKindOfClass:OcculterApplication.class]) {
        ((OcculterApplication *)NSApp).menuRelease=nil;
        ((OcculterApplication *)NSApp).menuInput=nil;
    }
    awakeHighlighted=durationHasFocus=menuTracking=NO;
    [countdownTimer invalidate];
    countdownTimer=nil;
    shortcutRow.didAttach=nil;
    [countdown removeFromSuperview];
}
- (BOOL)sessionIsLocked {
    return guardSessionLocked();
}
- (void)checkLockHandoff:(NSTimer *)timer {
    // The request has no completion callback. Neither its return value nor
    // a distributed notification alone proves the login window has taken over.
    if (timer!=lockCheck) return;
    BOOL confirmed=[self sessionIsLocked];
    [timer invalidate];
    lockCheck=nil;
    lockRequestUntil=0;
    if (confirmed) [self setPause:PauseLock active:YES];
}
- (void)handoffToSystem {
    [lockCheck invalidate]; lockCheck=nil; lockRequestUntil=0;
    if (!cover && !helper && !flow.requiresAuth) return;
    [self cancelPrompt];
    [self endGuard];
    if (flow.requiresAuth && pipe)
        sendGuardCommand(pipe.fileHandleForWriting.fileDescriptor,EndProtection);
    [self advance:SystemHandoff];
    pausedAuth=pausedIdle=0;
    activity=now();
    [self restore];
    [self removeCover];
    [self refresh];
}
- (void)setPause:(PauseReason)reason active:(BOOL)active {
    BOOL changed=setPauseReason(&flow,reason,active);
    // System sleep ends Hide Screen even during a display-only pause.
    // macOS owns authentication on wake, including its password grace period.
    if (active && (reason==PauseSleep || (reason==PauseLock && [self sessionIsLocked])))
        [self handoffToSystem];
    if (!changed) return;
    os_log_info(occulterLog(),"Pause reasons %{public}lu",(unsigned long)flow.pauses);
    if (flow.pauses) {
        pausedAwake=MAX(0,awakeUntil.timeIntervalSinceNow);
        pausedIdle=minutes?MAX(0,now()-activity):0;
        pausedAuth=authTimeout.valid?MAX(.01,authTimeout.fireDate.timeIntervalSinceNow):0;
        [awakeTimer invalidate]; awakeTimer=nil;
        [poller invalidate]; poller=nil;
        [poseTimer invalidate]; poseTimer=nil;
        [eyeAnimation invalidate]; eyeAnimation=nil;
        [countdownTimer invalidate];
        [item.menu cancelTracking];
        [curtainTracking cancelTracking];
        [self cancelPrompt];
        power.enabled=NO;
        if (helper && flow.requiresAuth) [self showCover];
        if (helper) [self restore];
        cover.clockTimer.fireDate=NSDate.distantFuture;
        return;
    }
    activity=now()-pausedIdle;
    if (awakeUntil) {
        if (awakeMinutes==AwakeUntilTime) {
            if (awakeUntil.timeIntervalSinceNow>0) [self armAwakeTimer];
            else [self applyAwake:0 until:nil];
        } else if (pausedAwake>0) {
            awakeUntil=[NSDate dateWithTimeIntervalSinceNow:pausedAwake];
            [self armAwakeTimer];
        } else [self applyAwake:0 until:nil];
    }
    [self syncPower];
    if (cover) {
        [cover tickClock];
        [cover scheduleClock];
        [self prompt];
    }
    [self schedule];
    [self refresh];
}
- (void)reconcileLockEvent:(uint64_t)observation expected:(BOOL)expected attempts:(int)attempts {
    if (lockObservation!=observation) return;
    BOOL locked=[self sessionIsLocked];
    if (locked==expected) { [self setPause:PauseLock active:locked]; return; }
    if (!attempts) return;
    __weak AppDelegate *owner=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [owner reconcileLockEvent:observation expected:expected attempts:attempts-1];
    });
}
- (void)observePause:(PauseReason)reason center:(NSNotificationCenter *)center start:(NSString *)start end:(NSString *)end {
    for (NSString *name in @[start,end]) {
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            BOOL active=[note.name isEqual:start];
            if (reason==PauseLock) {
                uint64_t observation=++self->lockObservation;
                [self->lockCheck invalidate]; self->lockCheck=nil; self->lockRequestUntil=0;
                [self reconcileLockEvent:observation expected:active attempts:4];
                return;
            }
            if (!active && reason!=PauseLock) {
                BOOL locked=[self sessionIsLocked];
                if (locked || (self->flow.pauses&PauseLock))
                    [self setPause:PauseLock active:locked];
            }
            [self setPause:reason active:active];
        }];
    }
}
- (void)coverNewDisplays:(NSSet<NSNumber *> *)added {
    if (!pipe || cover || !reconnect || flow.pauses) return;
    if ([reconnect update:NSScreen.screens added:added]) [self displayCoverCreated];
    else if (preparedCover && ![self canPrepareAttachment]) [self discardPreparedCover];
    else if (preparedCover) [preparedCover layout];
}
- (void)displayConfigurationChanged {
    if (!pipe) return;
    lastDisplayChange=now();
    sendGuardCommand(pipe.fileHandleForWriting.fileDescriptor,DisplayChanged);
}
#import "CommandServer.h"
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    activity=now();
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"AuthenticateOnRestore":@YES}];
    power=[KeepAwake new];
    item=[NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    [self loadAwake];
    EventTypeSpec type={kEventClassKeyboard,kEventHotKeyPressed};
    InstallApplicationEventHandler(key,1,&type,(__bridge void *)self,NULL);
    settings=[OcculterSettings new];
    __weak AppDelegate *owner=self;
    settings.apply=^BOOL(NSDictionary *choice){
        AppDelegate *app=owner;
        if (![app installShortcut:choice]) return NO;
        [NSUserDefaults.standardUserDefaults setObject:choice forKey:@"ToggleShortcut"];
        [app refresh];
        return YES;
    };
    NSDictionary *saved=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"ToggleShortcut"];
    [self installShortcut:saved?:defaultShortcut()];
    // A previous instance can still own the exclusive shortcut during an update.
    if (!combination) {
        __block int retries=20;
        [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
            AppDelegate *app=owner;
            if (!app || app->combination || --retries<=0) { [timer invalidate]; return; }
            if ([app installShortcut:saved?:defaultShortcut()]) {
                [timer invalidate];
                [app refresh];
                fprintf(stderr,"Shortcut acquired %s\n",shortcutTitle(app->combination).UTF8String);
            }
        }];
    }
    [settings firstLaunch];
    item.menu=[self makeStatusMenu];
    // Import the in-memory selection when upgrading from an older build.
    NSDictionary *args=[NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    NSInteger delay=[args[@"ResumeIdleMinutes"] integerValue];
    NSMenuItem *selection=[automatic.submenu itemWithTag:delay];
    if (delay>0 && selection && [self canSelectDelay:delay]) {
        [self timer:selection];
        fprintf(stderr,"Resumed %ld min idle delay\n",(long)minutes);
    }
    [self retryRestore];
    [self refresh];
    LAContext *check=[LAContext new];
    fprintf(stderr,"Native authentication available %d\n",[check canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:nil]);
    [check invalidate];
    fprintf(stderr,"Shortcut %s, activity wake always on\n",shortcutTitle(combination).UTF8String);
    fprintf(stderr,"Aggregate counters available %d\n",inputCount()>0);
    displaySource=observeDisplayEvents(dispatch_get_main_queue(),^(NSSet *added){
        [owner displayConfigurationChanged];
        [owner coverNewDisplays:added];
    });
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
        if (self->pipe) displayLog("AppKit screen parameters");
        [self displayConfigurationChanged];
        PrivacyCover *existing=self->cover;
        [self coverNewDisplays:nil];
        if (existing==self->cover) [existing layout];
        if (!self->helper) {
            self->recoveryAttempts=0;
            [self retryRestore];
        }
    }];
    NSNotificationCenter *workspace=NSWorkspace.sharedWorkspace.notificationCenter;
    NSDistributedNotificationCenter *distributed=NSDistributedNotificationCenter.defaultCenter;
    // A new ColorSync profile can replace the blackout transfer table without
    // a display being added or removed.
    [distributed addObserverForName:@"com.apple.ColorSync.DisplayProfileNotification" object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
            if (self->pipe) {
                displayLog("ColorSync profile");
                [self displayConfigurationChanged];
            }
        }];
    [self observePause:PauseSleep center:workspace start:NSWorkspaceWillSleepNotification end:NSWorkspaceDidWakeNotification];
    [self observePause:PauseDisplays center:workspace start:NSWorkspaceScreensDidSleepNotification end:NSWorkspaceScreensDidWakeNotification];
    [self observePause:PauseSession center:workspace start:NSWorkspaceSessionDidResignActiveNotification end:NSWorkspaceSessionDidBecomeActiveNotification];
    [self observePause:PauseSaver center:distributed start:@"com.apple.screensaver.didstart" end:@"com.apple.screensaver.didstop"];
    [self observePause:PauseLock center:distributed start:@"com.apple.screenIsLocked" end:@"com.apple.screenIsUnlocked"];
    if ([self sessionIsLocked]) [self setPause:PauseLock active:YES];
    [self startCommands];
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    // App Intents can send a quit after its background launch lease expires.
    // Keep explicit Quit and system session termination independent of this.
    NSAppleEventDescriptor *event=NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
    if (event.eventID==kAEQuitApplication && ![event paramDescriptorForKeyword:kAEQuitReason]) {
        pid_t pid=[event attributeDescriptorForKeyword:keySenderPIDAttr].int32Value;
        char name[PROC_PIDPATHINFO_MAXSIZE]={0};
        if (pid>0 && proc_name(pid,name,sizeof(name))>0) {
            fprintf(stderr,"Quit sender: %s\n",name);
            if (!strcmp(name,"linkd")) return NSTerminateCancel;
        }
    }
    return NSTerminateNow;
}
- (void)applicationWillTerminate:(NSNotification *)note {
    if(commandPort){ CFMessagePortInvalidate(commandPort); CFRelease(commandPort); commandPort=NULL; }
    if (displaySource) {
        stopDisplayEvents(displayEvents[0]);
        dispatch_source_cancel(displaySource);
    }
    power.enabled=NO;
    [self restore];
}
@end

#import "IntentBridge.h"
NSString *OcculterPerform(NSArray<NSString *> *args) {
    AppDelegate *owner=(AppDelegate *)NSApp.delegate;
    if (![owner isKindOfClass:AppDelegate.class]) return @"Occulter is starting. Try again.";
    return [owner handleCommand:args][@"error"];
}

int main(int argc,char **argv) {
    @autoreleasepool {
        prepareRecoveryCurtain=prepareEmergency;
        BOOL guard=argc==4 && !strcmp(argv[3],"--guard");
        if ((argc==3 || guard) && (!strcmp(argv[1],"--blackout") || !strcmp(argv[1],"--blackout-fade")))
            return runDisplayHelper(MAX(0,atoi(argv[2])),!strcmp(argv[1],"--blackout-fade"),guard);
#ifndef MOCK_DISPLAY
        // The kernel releases this lock on exit, including a crash.
        int instance=acquire([recordURL().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"app"]);
        if (instance<0 && errno==EWOULDBLOCK) {
            os_log_info(occulterLog(),"Existing menu app already owns the session");
            return 0;
        }
        if (instance<0) os_log_error(occulterLog(),"Menu app could not acquire the instance lock");
#endif
        NSApplication *app=OcculterApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) AppDelegate *delegate=[AppDelegate new];
        app.delegate=delegate;
        [app run];
#ifndef MOCK_DISPLAY
        if (instance>=0) close(instance);
#endif
        return 0;
    }
}
