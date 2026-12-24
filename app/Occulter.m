#import <Cocoa/Cocoa.h>
#import "PreferenceKeys.h"
#import "PrivacyCover.h"
#import "AuthenticationCoordinator.h"
#import "CurtainActions.h"
#import "KeepAwake.h"
#import "AlertEyes.h"
#import "WakeSource.h"
#import <Carbon/Carbon.h>
#import "Settings.h"
#import "Commands.h"
#import "StatusMenu.h"
#import "AwakeSession.h"
#import <math.h>
#import <poll.h>
#import <signal.h>
#import <unistd.h>
#import <libproc.h>

static double now(void) { return NSProcessInfo.processInfo.systemUptime; }

#ifndef MOCK_DISPLAY
#import "Recovery.h"
#endif

#import "Diagnostics.h"
#import "CrashGuard.h"
#import "DisplayHelperConnection.h"
#import "DisplayEvents.h"
#import "ReconnectCover.h"
#import "Blackout.h"
#import "EmergencyCurtain.h"

#import "SessionState.h"

// A hide request has a synchronous result. The menu can also report a
// filter that stopped later, after the helper successfully launched.
typedef NS_ENUM(unsigned, HideResult) {
    HideStarted, HideUnavailable, HideAwaitingAccess, HideBlockingFailed
};

@interface AppDelegate : NSObject <NSApplicationDelegate,StatusMenuDelegate,AwakeSessionDelegate,DisplayHelperDelegate,AuthenticationDelegate> {
    CFMessagePortRef commandPort;
    NSStatusItem *item;
    StatusMenu *statusMenu;
    KeepAwake *power;
    OcculterSettings *settings;
    InputBlocker *blocker;
    BOOL blockingWarning;
    NSDictionary *combination;
    DisplayHelperConnection *helper,*curtainGuard;
    NSTimer *poller;
    EventHotKeyRef hotkey;
    NSTimeInterval activity, ignoreUntil, lastWake;
    AwakeSession *awakeSession;
    BOOL failed, pending, recovering;
    unsigned recoveryAttempts;
    SessionState flow;
    PrivacyCover *cover,*preparedCover;
    AuthenticationCoordinator *authentication;
    NSRect lastBarRect,lastBarScreen;
    NSMenu *curtainTracking;
    CurtainAction curtainChoice;
    InputSample sample;
    NSTimeInterval pausedIdle,lockRequestUntil;
    NSTimer *lockCheck;
    uint64_t lockObservation;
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
- (instancetype)init {
    if ((self=[super init])) {
        authentication=[[AuthenticationCoordinator alloc] initWithDelegate:self];
        awakeSession=[AwakeSession new];
        awakeSession.delegate=self;
    }
    return self;
}
- (BOOL)stayAwakeActive {
    return awakeSession.choice!=0 || flow.temporaryAwake;
}
- (void)syncPower {
    BOOL enabled=!flow.pauses && [self stayAwakeActive];
    if (power.enabled!=enabled) power.enabled=enabled;
}
- (BOOL)advance:(SessionEvent)event {
    SessionPhase previous=flow.phase;
    if (!advanceState(&flow,event,awakeSession.choice!=0)) return NO;
    [self syncPower];
    os_log(occulterLog(),"Session event %{public}u moved from %{public}s to %{public}s",
        event,phaseName(previous),phaseName(flow.phase));
    return YES;
}
- (void)endGuard {
    [curtainGuard endProtection];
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
- (void)coverFocusChanged:(NSNotification *)note {
    if (!cover || helper || cover.busy || flow.pauses || lockRequestUntil>now()) return;
    NSRunningApplication *app=note.userInfo[NSWorkspaceApplicationKey];
    if (!app || app.processIdentifier==getpid() ||
        app.processIdentifier!=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier) return;
    if (![authentication shouldCancelForActivationOfBundle:app.bundleIdentifier]) return;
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
- (void)returnToBlack {
    if (flow.pauses || !cover || helper || (flow.phase==Reblanking) || cover.busy) return;
    [authentication cancel];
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
- (void)authenticationTimedOut { [self returnToBlack]; }
- (void)authenticationInterruptedByMenu { [self prompt]; }
- (void)authenticationFinished:(BOOL)success {
    if (success) {
        if (![self advance:AuthAccepted]) return;
        uint64_t revision=flow.revision;
        [self endGuard];
        cover.busy=YES;
        [curtainTracking cancelTracking];
        activity=now();
        CGFloat target=statusMenu.revealLevel;
        [cover animateTo:(EyePair){target,target} completion:^{
            if (self->flow.revision!=revision) return;
            self->activity=now();
            [self->statusMenu finishReveal];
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
    curtainChoice=0;
    curtainTracking=curtainMenu(self,@selector(chooseCurtainAction:));
    [authentication menuWillOpen];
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
- (void)prompt {
    if (flow.phase!=Authenticating || flow.pauses || !cover || helper || cover.busy || curtainTracking) return;
    [authentication beginPromptDeferringResult:NO];
}
- (void)authenticationWillBegin {
    displayLog("requesting native authentication");
    [cover beginPeek];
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
    if (flow.pauses || !helper.controlling || cover) return;
    if (![self advance:event]) return;
    if (!flow.requiresAuth) { [self restore]; return; }
    [self showCover];
    [poller invalidate];
    // Allow the WindowServer to present the opaque windows before gamma returns.
    DisplayHelperConnection *session=helper;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,80*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (self->helper==session && self->cover && self->helper.controlling) [self restore];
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
            [self prompt];
        });
    });
#endif
}
- (InputSource)sourceWithin:(double)window { return recentInputSource(window); }
- (void)checkInputSince:(double)start {
    if (flow.pauses || cover || (helper ? !helper.controlling : !awakeSession.idleMinutes)) return;
    DisplayHelperConnection *session=helper;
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
    if (awakeSession.idleMinutes && now()-activity>=awakeSession.idleMinutes*60) {
        [self dark:0];
        return;
    }
    [statusMenu updateIcon];
    if (poller && poller.timeInterval!=[self pollInterval]) [self schedule];
}
- (void)tick {
    if (flow.pauses || cover) return;
    double time=now();
    if (helper && ![helper heartbeatAt:time]) {
        [self requestWake];
        return;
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
    double remaining=MIN(awakeSession.idleMinutes*60-(now()-activity),awakeSession.remaining);
    // Stay within the 650 ms attribution window, including the 100 ms delay.
    return remaining<=2?.125:remaining<=61?.25:.45;
}
- (void)schedule {
    // Timer setting changes must not drop in-flight wake checks.
    if (helper.controlling && !cover && poller.valid && !flow.pauses) return;
    cancelInputCheck(&sample);
    [statusMenu rescheduleIcon];
    [poller invalidate];
    poller=nil;
    if (flow.pauses || cover || (!helper && !awakeSession.idleMinutes)) return;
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
    if (!helper.controlling || cover || flow.pauses || (flow.phase==Reblanking)) return;
    if (flow.phase!=Reconnecting && ![self advance:PanelChanged]) return;
    if (flow.requiresAuth && [self canPrepareAttachment]) {
        [self discardPreparedCover];
        preparedCover=[self newCover];
        [preparedCover configureClock];
        [preparedCover layout];
        displayLog("prepared authentication cover under reconnect window");
        if ([helper verifyAttachment]) return;
    }
    displayLog("attachment waiting for black readback");
    [self verifyBlack];
}
- (void)connectedDisplaysSettled { [self displaysSettled:NO]; }
- (void)displaysSettled:(BOOL)fast {
    if (!reconnect.windows.count || !helper.controlling || cover || flow.pauses) return;
    if (now()-lastDisplayChange<.10) { [self verifyBlack]; return; }
    if (reconnect.wakeCandidates.count) {
        displayLog("display attachment waking auth=%d",flow.requiresAuth);
        lastWake=activity=now();
        // Keep the temporary windows until the authentication cover is up.
        [self wakeWithEvent:fast?WakeAttachment:WakeInput];
    } else { [self advance:PanelSettled]; [self discardPreparedCover]; [reconnect clear]; }
}
- (void)helperExited:(DisplayHelperConnection *)connection failed:(BOOL)error {
    if (connection==curtainGuard) {
        curtainGuard=nil;
        if (flow.requiresAuth && !helper) [self handleCurtainChoice:CurtainLock];
    } else if (connection==helper) {
        [self finishRestore:error];
    }
}
- (void)helperWillTerminateStalledTask:(DisplayHelperConnection *)connection {
    if (connection==helper && flow.requiresAuth) [self showCover];
}
- (void)helperWatchingCurtain:(DisplayHelperConnection *)connection {
    if (connection!=helper) return;
    [self endGuard];
    curtainGuard=connection;
    if (!flow.requiresAuth) [self endGuard];
    [self finishRestore:NO];
}
- (void)helperFailedToHide:(DisplayHelperConnection *)connection {
    if (connection!=helper) return;
    if (flow.requiresAuth && !cover && !flow.pauses) [self requestWake];
    else [self restore];
}
- (void)helperDetectedSecondReset:(DisplayHelperConnection *)connection {
    if (connection!=helper || cover || flow.pauses || !reconnect.windows.count) return;
    if (flow.phase!=Reconnecting || !flow.requiresAuth || !preparedCover ||
        ![self canPrepareAttachment] || now()-lastDisplayChange<.10) {
        [self verifyBlack];
        return;
    }
    [self displaysSettled:YES];
}
- (void)helperReady:(DisplayHelperConnection *)connection {
    if (connection!=helper) return;
    if (flow.phase==HidingScreen) [self advance:PanelReady];
    // The new helper now owns crash recovery. During reblanking keep its
    // startup watchdog armed until every cover transition is confirmed.
    [self endGuard];
    if (flow.phase!=Reblanking) { [helper completeStartup]; return; }
    handoffStage=VerifyingFade;
    displayLog("checking fade with controls hidden");
    [self verifyBlack];
}
- (void)helperConfirmedBlack:(DisplayHelperConnection *)connection {
    if (connection!=helper) return;
    if (flow.phase!=Reblanking) { [self connectedDisplaysSettled]; return; }
    if (now()-lastDisplayChange>=.10) {
        if (handoffStage==VerifyingFade) {
            displayLog("raising blank authentication cover");
            [cover prepareForBlackout];
            handoffStage=RaisingCover;
        } else if (handoffStage==RaisingCover) {
            displayLog("restoring menu behind raised cover");
            [cover restoreMenu];
            handoffStage=RestoringMenu;
        } else if (handoffStage==RestoringMenu) {
            displayLog("reactivating previous app behind raised cover");
            [cover reactivatePrevious];
            handoffStage=ActivatingApp;
        } else {
            displayLog("removing raised cover");
            [self finishBlackoutHandoff];
            return;
        }
    }
    [self verifyBlack];
}
- (void)verifyBlack {
    if (helper.controlling && ![helper verifyBlack]) [self restore];
}
- (void)finishBlackoutHandoff {
    [helper completeStartup];
    if (![self advance:PanelReady]) return;
    [self removeCover];
    [self schedule];
}
- (void)restore {
    [self stopBlocking];
    [self discardPreparedCover];
    // Keep the higher reconnect window through the hardware wake. The
    // authentication cover underneath may still be changing resolution.
    if (!(flow.requiresAuth && cover && reconnect.windows.count)) {
        [reconnect clear]; reconnect=nil;
    }
    BOOL watching=[helper restoreWatchingCurtain:flow.requiresAuth && cover];
    if (flow.phase==AttachmentWake && watching && cover && flow.requiresAuth && !flow.pauses) {
        // The opaque authentication windows have been presented behind the
        // temporary blackout. Restore brightness and request auth concurrently.
        displayLog("second reset verified; handing off to prepared cover");
        [reconnect clear]; reconnect=nil;
        [authentication beginPromptDeferringResult:YES];
    }
}
- (void)finishRestore:(BOOL)error {
    [self stopBlocking];
    [self discardPreparedCover];
    [self advance:RestoreFinished];
    failed=error;
    helper=nil;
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
    if (failed) [awakeSession suspendAutomaticHide];
    recoveryAttempts=0;
    if (!flow.pauses && cover) [authentication deliverDeferredResult];
    if (raiseCover) [self performSelector:@selector(retryRestore) withObject:nil afterDelay:.08];
    else [self retryRestore];
    [self schedule];
    [self refresh];
}
- (BOOL)requiresAuthentication {
    return (flow.phase==Reblanking) || [NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey];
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
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    BOOL animate=!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    [poller invalidate]; // Replace any visible idle timer with the hidden timer.
    ignoreUntil=now()+inputSettleTime;
    BOOL launched=[helper launchForSeconds:duration animate:animate protect:flow.requiresAuth];
    if (!launched) {
        [self stopBlocking];
        [self advance:RestoreFinished];
        failed=YES; helper=nil; [awakeSession suspendAutomaticHide];
        if (flow.requiresAuth && !cover) { [self showCover]; [self prompt]; }
    } else {
        reconnect=[ReconnectCover new];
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
- (void)selectDelay:(NSInteger)delay {
    if (flow.pauses || ![awakeSession selectDelay:delay]) return;
    activity=now();
    [self schedule];
    [self refresh];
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
- (void)awakeSessionWillExpire {
    // Finish the timed eye animation while the old deadline is still available.
    [statusMenu updateIcon];
}
- (void)awakeSessionDidChangeFromIdleMinutes:(NSInteger)previous {
    flow.temporaryAwake=NO;
    [self syncPower];
    if (previous!=awakeSession.idleMinutes) {
        if (awakeSession.idleMinutes) activity=now();
        [self schedule];
    }
    [statusMenu sessionChanged];
}
- (void)refresh { [statusMenu refresh]; }
- (StatusMenuState)statusMenuState {
    return (StatusMenuState){
        .paused=flow.pauses!=0, .covered=helper || cover, .requiresAuth=flow.requiresAuth,
        .temporaryAwake=flow.temporaryAwake, .powerEnabled=power.enabled,
        .idleRemaining=awakeSession.idleMinutes?awakeSession.idleMinutes*60-(now()-activity):INFINITY
    };
}
- (StatusMenuWarning)statusMenuWarning {
    if (pending) return RestoringDisplay;
    if (blockingWarning && InputBlocker.requested) return InputBlockingFailed;
    if (failed) return HideScreenFailed;
    return combination?NoMenuWarning:ShortcutUnavailable;
}
- (NSString *)statusMenuShortcut { return hotkey?shortcutTitle(combination):@""; }
- (void)toggleAwake {
    if ([self stayAwakeActive]) [awakeSession stop];
    else [awakeSession resumeLastChoice];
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
    [authentication cancel];
    [self endGuard];
    if (flow.requiresAuth && helper.controlling) [helper endProtection];
    [self advance:SystemHandoff];
    pausedIdle=0;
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
        [awakeSession pause];
        pausedIdle=awakeSession.idleMinutes?MAX(0,now()-activity):0;
        [authentication pause];
        [statusMenu pause];
        [poller invalidate]; poller=nil;
        [curtainTracking cancelTracking];
        power.enabled=NO;
        if (helper && flow.requiresAuth) [self showCover];
        if (helper) [self restore];
        cover.clockTimer.fireDate=NSDate.distantFuture;
        return;
    }
    activity=now()-pausedIdle;
    [awakeSession resume];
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
    if (!helper.controlling || cover || !reconnect || flow.pauses) return;
    if ([reconnect update:NSScreen.screens added:added]) [self displayCoverCreated];
    else if (preparedCover && ![self canPrepareAttachment]) [self discardPreparedCover];
    else if (preparedCover) [preparedCover layout];
}
- (void)displayConfigurationChanged {
    if (!helper.controlling) return;
    lastDisplayChange=now();
    [helper displayChanged];
}
#import "CommandServer.h"
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    activity=now();
    [NSUserDefaults.standardUserDefaults registerDefaults:@{authenticateOnRestoreKey:@YES}];
    power=[KeepAwake new];
    item=[NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    statusMenu=[[StatusMenu alloc] initWithItem:item session:awakeSession delegate:self];
    [awakeSession load];
    EventTypeSpec type={kEventClassKeyboard,kEventHotKeyPressed};
    InstallApplicationEventHandler(key,1,&type,(__bridge void *)self,NULL);
    settings=[OcculterSettings new];
    __weak AppDelegate *owner=self;
    settings.apply=^BOOL(NSDictionary *choice){
        AppDelegate *app=owner;
        if (![app installShortcut:choice]) return NO;
        [NSUserDefaults.standardUserDefaults setObject:choice forKey:toggleShortcutKey];
        [app refresh];
        return YES;
    };
    NSDictionary *saved=[NSUserDefaults.standardUserDefaults dictionaryForKey:toggleShortcutKey];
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
    item.menu=statusMenu.menu;
    // Import the in-memory selection when upgrading from an older build.
    NSDictionary *args=[NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    NSInteger delay=[args[@"ResumeIdleMinutes"] integerValue];
    if (delay>0 && [awakeSession canSelectDelay:delay]) {
        [self selectDelay:delay];
        fprintf(stderr,"Resumed %ld min idle delay\n",(long)awakeSession.idleMinutes);
    }
    [self retryRestore];
    [self refresh];
    fprintf(stderr,"Native authentication available %d\n",AuthenticationCoordinator.available);
    fprintf(stderr,"Shortcut %s, activity wake always on\n",shortcutTitle(combination).UTF8String);
    fprintf(stderr,"Aggregate counters available %d\n",inputCount()>0);
    displaySource=observeDisplayEvents(dispatch_get_main_queue(),^(NSSet *added){
        [owner displayConfigurationChanged];
        [owner coverNewDisplays:added];
    });
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
        if (self->helper.controlling) displayLog("AppKit screen parameters");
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
            if (self->helper.controlling) {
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
