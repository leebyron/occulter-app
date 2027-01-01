#import <Cocoa/Cocoa.h>
#import <Sparkle/Sparkle.h>
#import <libproc.h>
#import <math.h>
#import <unistd.h>

#import "Diagnostics.h"
#import "PreferenceKeys.h"
#import "Artwork/AlertEyes.h"
#import "Authentication/AuthenticationCoordinator.h"
#import "Authentication/CurtainActions.h"
#import "Authentication/PrivacyCover.h"
#import "Automation/CommandServer.h"
#import "Automation/IntentBridge.h"
#import "Display/DisplayEvents.h"
#import "Display/DisplayHelper.h"
#import "Display/DisplayHelperConnection.h"
#import "Display/DisplayRecovery.h"
#import "Display/ReconnectCover.h"
#import "Display/Recovery.h"
#import "Input/InputBlocker.h"
#import "Input/InputMonitor.h"
#import "Input/ShortcutRegistration.h"
#import "Menu/StatusMenu.h"
#import "Session/AwakeSession.h"
#import "Session/KeepAwake.h"
#import "Session/SystemSessionMonitor.h"
#import "Settings/Settings.h"

static double now(void) { return NSProcessInfo.processInfo.systemUptime; }

/// Main-thread owner of display session policy. SessionState validates transitions.
/// Keep the opaque cover through helper restoration and native authentication.
/// Check connection identity or session revision before acting on asynchronous replies.
@interface AppDelegate : NSObject <NSApplicationDelegate, CommandDelegate,
    SystemSessionDelegate, DisplayRecoveryDelegate, InputMonitorDelegate,
    StatusMenuDelegate, ShortcutRegistrationDelegate, AwakeSessionDelegate,
    DisplayHelperDelegate, AuthenticationDelegate, SPUUpdaterDelegate> {
    SPUStandardUpdaterController *updates;
    void (^installUpdate)(void);
    BOOL restarting;
    CommandServer *commands;
    NSStatusItem *item;
    StatusMenu *statusMenu;
    KeepAwake *power;
    OcculterSettings *settings;
    InputBlocker *blocker;
    BOOL blockingWarning;
    ShortcutRegistration *shortcut;
    DisplayHelperConnection *helper,*curtainGuard;
    InputMonitor *input;
    Proximity *proximity;
    AwakeSession *awakeSession;
    BOOL failed;
    DisplayRecovery *recovery;
    SessionState flow;
    PrivacyCover *cover,*preparedCover;
    AuthenticationCoordinator *authentication;
    NSRect lastBarRect,lastBarScreen;
    SystemSessionMonitor *systemSession;
    dispatch_source_t displaySource;
    double lastDisplayChange;
    ReconnectCover *reconnect;
    enum { VerifyingFade, RaisingCover, RestoringMenu, ActivatingApp } handoffStage;
}
- (HideResult)dark:(int)duration;
- (void)toggle:(id)sender;
@end

@implementation AppDelegate
- (instancetype)init {
    if ((self=[super init])) {
        systemSession=[[SystemSessionMonitor alloc] initWithDelegate:self];
        input=[[InputMonitor alloc] initWithDelegate:self];
        authentication=[[AuthenticationCoordinator alloc] initWithDelegate:self];
        awakeSession=[AwakeSession new];
        awakeSession.delegate=self;
        commands=[[CommandServer alloc] initWithSession:awakeSession delegate:self];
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
    if (event==StartProtectedHide) {
        AwayPolicy policy=proximity.awayPolicy;
        flow.allowReturn=policy==WhileAway;
        if (policy==AfterBeingAway) flow.nearbyTicket=[proximity ticketAt:now()];
    }
    [self syncPower];
    [self updateProximity];
    os_log(occulterLog(),"Session event %{public}u moved from %{public}s to %{public}s",
        event,phaseName(previous),phaseName(flow.phase));
    return YES;
}

#pragma mark - Authentication cover and curtain actions

- (void)endGuard {
    [curtainGuard endProtection];
    curtainGuard=nil;
}
- (void)removeCover {
    [cover cancelMenu];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self
        name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [cover hide];
    cover=nil;
}
- (void)coverFocusChanged:(NSNotification *)note {
    if (!cover || helper || cover.busy || flow.pauses || systemSession.requestingLock) return;
    NSRunningApplication *app=note.userInfo[NSWorkspaceApplicationKey];
    if (!app || app.processIdentifier==getpid() ||
        app.processIdentifier!=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier) return;
    if (![authentication shouldCancelForActivationOfBundle:app.bundleIdentifier]) return;
    [self returnToBlack];
}
- (void)discardPreparedCover {
    [preparedCover discard];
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
    [cover cancelMenu];
    if (recovery.incomplete) { [recovery retry]; return; }
    if (![self advance:RequestBlack]) return;
    uint64_t revision=flow.revision;
    [cover beginTransition];
    [cover animateTo:(EyePair){0,0} completion:^{
        if (self->flow.revision!=revision || !self->cover) return;
        [self->cover concealControls];
        displayLog("authentication controls concealed before display fade");
        if ([self dark:0]!=HideStarted) {
            [self advance:RestoreFinished];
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
        [cover beginTransition];
        [cover cancelMenu];
        [input resetIdle];
        CGFloat target=statusMenu.revealLevel;
        [cover animateTo:(EyePair){target,target} completion:^{
            if (self->flow.revision!=revision) return;
            [self->input resetIdle];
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
- (void)showCurtainMenu:(NSButton *)button {
    PrivacyCover *current=cover;
    if (!current || current.busy || helper || current.trackingMenu || flow.pauses) return;
    [authentication menuWillOpen];
    CurtainAction choice=[current trackMenuFrom:button];
    if (cover!=current || current.busy || helper || flow.pauses) return;
    [self handleCurtainChoice:choice];
}
- (void)handleCurtainChoice:(CurtainAction)choice {
    if (choice && choice!=CurtainLock) [systemSession cancelLockRequest];
    if (choice==CurtainDarken) { [self returnToBlack]; return; }
    if (choice==CurtainLock) {
        if (![systemSession requestLock:^BOOL{ return [self performSystemAction:CurtainLock]==noErr; }]) NSBeep();
    } else if (choice==CurtainRestart || choice==CurtainShutdown) {
        if ([self performSystemAction:choice]!=noErr) NSBeep();
    }
    // Reuse the native request if it survived tracking.
    [self prompt];
}
- (void)prompt {
    if (flow.phase!=Authenticating || flow.pauses || !cover || helper || cover.busy || cover.trackingMenu) return;
    [authentication beginPromptDeferringResult:NO];
    // A reading may have arrived while the helper restored the display.
    [self checkForReturn];
}
- (void)checkForReturn {
    if (!flow.awaitingReturn || flow.phase!=Authenticating || flow.pauses || helper || failed ||
        recovery.incomplete || !cover || cover.busy || cover.trackingMenu || systemSession.requestingLock) return;
    if (proximity.awayPolicy==WhileAway && [proximity nearbyForWakeAt:now()])
        [authentication acceptNearbyReturn];
}
- (void)authenticationWillBegin {
    displayLog("requesting native authentication");
    [cover beginPeek];
}

#pragma mark - Input and wake requests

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
    if (event==WakeInput && (flow.phase==HidingScreen || flow.phase==ScreenHidden) &&
        (flow.allowReturn || flow.nearbyTicket)) {
        BOOL nearby=flow.allowReturn ? [proximity nearbyForWakeAt:now()]
                                    : flow.nearbyTicket==[proximity ticketAt:now()];
        if (nearby) event=WakeNearby;
    }
    if (![self advance:event]) return;
    if (event==WakeNearby) [helper endProtection];
    if (!flow.requiresAuth) { [self restore]; return; }
    [self showCover];
    [input stop];
    // Allow the WindowServer to present the opaque windows before gamma returns.
    DisplayHelperConnection *session=helper;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,80*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (self->helper==session && self->cover && self->helper.controlling) [self restore];
    });
}
- (BOOL)canRecoverDisplays { return helper==nil; }
- (void)displayRecoveryFinished {
    [self refresh];
    [self prompt];
}
- (InputMode)inputMode {
    if (flow.pauses || cover) return InputStopped;
    if (!helper) return (awakeSession.idleMinutes || ([self watchingDeparture] && proximity.checkingActivity))?InputIdle:InputStopped;
    if (!helper.controlling) return InputStopped;
    if (blocker) return InputBlocked;
    return flow.requiresAuth?InputProtected:InputHidden;
}
- (NSTimeInterval)idleDelay { return awakeSession.idleMinutes*60; }
- (NSTimeInterval)awakeRemaining { return awakeSession.remaining; }
- (BOOL)inputPollAt:(NSTimeInterval)time {
    // Reuse the hidden-screen heartbeat. Once continuity breaks, scanning
    // cannot restore this hide's allowance, even if the device returns.
    if (flow.nearbyTicket && flow.nearbyTicket!=[proximity ticketAt:time]) {
        flow.nearbyTicket=0;
        [self updateProximity];
    }
    if (helper && ![helper heartbeatAt:time]) {
        flow.nearbyTicket=0;
        flow.allowReturn=NO;
        [self requestWake];
        return NO;
    }
    if (blocker && !blocker.active) {
        blockingWarning=YES;
        [self requestWake];
        return NO;
    }
    return YES;
}
- (void)idleExpired { [self dark:0]; }
- (BOOL)watchingDeparture {
    return awakeSession.hideChoice==HideWalkingAway && proximity.selection.length;
}
- (void)updateProximity {
    // Both policies cover manual hides with Stay Awake off.
    BOOL visible=flow.phase==Awake;
    BOOL watch=visible && [self watchingDeparture];
    // While Away keeps listening through an absence, including a hide
    // triggered by Walking Away. A return never wakes the display by itself.
    BOOL hidden=flow.phase==HidingScreen || flow.phase==ScreenHidden || flow.phase==Reblanking;
    BOOL conditional=visible ? proximity.awayPolicy!=AwayDisabled
                             : flow.nearbyTicket || (hidden && flow.allowReturn) || flow.awaitingReturn;
    if (flow.awaitingReturn && flow.phase==Authenticating && !flow.pauses) {
        __weak AppDelegate *owner=self;
        proximity.selectedDeviceObserved=^{ [owner checkForReturn]; };
    } else proximity.selectedDeviceObserved=nil;
    ProximityMode mode=watch?ProximityDeparture:conditional?ProximityContinuity:ProximityStopped;
    [proximity monitor:flow.pauses?ProximityStopped:mode];
}
- (void)idleProgress {
    // Consuming stops the sampler. Keep checking the same departure until
    // input settles, or a nearby reading or mode change cancels it.
    if ([self watchingDeparture] && !failed && input.idleSeconds>=3 &&
        [proximity consumeDepartureAt:now()]) {
        [self dark:0];
        return;
    }
    [statusMenu updateIcon];
}
- (void)schedule {
    [input schedule];
    [statusMenu rescheduleIcon];
}

#pragma mark - Display changes and helper handoffs

- (BOOL)canPrepareAttachment {
    NSArray<NSScreen *> *screens=NSScreen.screens;
    NSNumber *d=screens.firstObject.deviceDescription[@"NSScreenNumber"];
    return screens.count==1 && d && [reconnect coversWakeCandidate:d];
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
    if (!reconnect.hasWindows || !helper.controlling || cover || flow.pauses) return;
    if (now()-lastDisplayChange<.10) { [self verifyBlack]; return; }
    if (reconnect.hasWakeCandidates) {
        displayLog("display attachment waking auth=%d",flow.requiresAuth);
        [input noteWake];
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
    flow.nearbyTicket=0;
    flow.allowReturn=NO;
    if (flow.requiresAuth && !cover && !flow.pauses) [self requestWake];
    else [self restore];
}
- (void)helperDetectedSecondReset:(DisplayHelperConnection *)connection {
    if (connection!=helper || cover || flow.pauses || !reconnect.hasWindows) return;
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
/// Reverify black between raising the cover, restoring the menu, switching focus
/// and removing the cover. Each operation can cause another display reset.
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
    if (!(flow.requiresAuth && cover && reconnect.hasWindows)) {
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
    BOOL raiseCover=flow.requiresAuth && !cover;
    if (raiseCover) [self showCover];
    if (reconnect.hasWindows && cover) {
        [cover layout];
        displayLog("attachment handing off to authentication cover");
    }
    [reconnect clear]; reconnect=nil;
    [input resetIdle];
    if (failed) { [awakeSession suspendAutomaticHide]; [self updateProximity]; }
    if (!flow.pauses && cover) [authentication deliverDeferredResult];
    [recovery restartAfter:raiseCover?.08:0];
    [self schedule];
    [self refresh];
}

#pragma mark - Hide Screen and Stay Awake

- (BOOL)requiresAuthentication {
    return (flow.phase==Reblanking) || [NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey];
}
- (HideResult)dark:(int)duration {
    if (restarting || flow.pauses || helper || (flow.phase!=Awake && flow.phase!=Reblanking)) return HideUnavailable;
    if (recovery.incomplete) { [recovery retry]; return HideUnavailable; }
    // The switch is provisional during setup. Leave the guide open even
    // when a shortcut or an idle timer requests a hide.
    BOOL awaitingAccess=settings.awaitingAccess;
    blockingWarning=!awaitingAccess && ![self prepareInputBlocking];
    if (awaitingAccess || blockingWarning) {
        [input resetIdle]; // Avoid retrying an idle hide on every poll.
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
    [input beginHide];
    BOOL launched=[helper launchForSeconds:duration animate:animate protect:flow.requiresAuth];
    if (!launched) {
        [self stopBlocking];
        [self advance:RestoreFinished];
        failed=YES; helper=nil; [awakeSession suspendAutomaticHide];
        [self updateProximity];
        if (flow.requiresAuth && !cover) { [self showCover]; [self prompt]; }
    } else {
        reconnect=[ReconnectCover new];
    }
    [self schedule];
    [self refresh];
    return launched?HideStarted:HideUnavailable;
}
- (void)toggle:(id)sender {
    if (cover) [self prompt];
    else if (helper) { if (sender || !input.settling) [self requestWake]; }
    else if (sender || !input.recentlyWoke) {
        if ([self dark:0]==HideBlockingFailed) { NSBeep(); [self showSettings:nil]; }
    }
}
- (void)selectDelay:(NSInteger)delay {
    if (flow.pauses || helper || cover || ![awakeSession canSelectDelay:delay]) return;
    if (delay==HideWalkingAway && !proximity.selectionReady) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self->helper && !self->cover && !self->flow.pauses)
                [self->settings chooseWalkingDeviceFrom:self->item];
        });
        return;
    }
    if (![awakeSession selectDelay:delay]) return;
    [self updateProximity];
    [input resetIdle];
    [self schedule];
    [self refresh];
}
- (BOOL)canChangeShortcut { return !helper && !cover; }
- (void)shortcutPressed { [self toggle:nil]; }
- (void)shortcutChanged {
    [settings refreshShortcut];
    [self refresh];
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
    [self updateProximity];
    if (previous!=awakeSession.idleMinutes || proximity.selection.length) {
        if (previous!=awakeSession.idleMinutes && awakeSession.idleMinutes) [input resetIdle];
        [self schedule];
    }
    [statusMenu sessionChanged];
}
- (void)refresh { [statusMenu refresh]; }
// Sparkle stages the update for normal quit. Only the visible desktop can
// request an immediate relaunch, even if menu tracking outlives that state.
- (BOOL)updater:(SPUUpdater *)updater willInstallUpdateOnQuit:(SUAppcastItem *)item
        immediateInstallationBlock:(void (^)(void))install {
    installUpdate=[install copy];
    [statusMenu refresh];
    return YES;
}
- (void)updater:(SPUUpdater *)updater didAbortWithError:(NSError *)error {
    restarting=NO;
    installUpdate=nil;
    [statusMenu refresh];
}
- (BOOL)canRestartToUpdate {
    return installUpdate && !restarting && flow.phase==Awake && !flow.pauses &&
        !flow.requiresAuth && !helper && !cover && !recovery.incomplete;
}
- (void)restartToUpdate:(id)sender {
    if (![self canRestartToUpdate]) return;
    restarting=YES;
    [statusMenu refresh];
    installUpdate();
}
- (StatusMenuState)statusMenuState {
    return (StatusMenuState){
        .paused=flow.pauses!=0, .covered=helper || cover, .requiresAuth=flow.requiresAuth,
        .temporaryAwake=flow.temporaryAwake, .powerEnabled=power.enabled,
        .canRestartToUpdate=[self canRestartToUpdate], .idleRemaining=input.idleRemaining
    };
}
- (StatusMenuWarning)statusMenuWarning {
    if (recovery.pending) return RestoringDisplay;
    if (blockingWarning && InputBlocker.requested) return InputBlockingFailed;
    if (failed) return HideScreenFailed;
    return shortcut.unavailable?ShortcutUnavailable:NoMenuWarning;
}
- (NSString *)statusMenuShortcut { return shortcut.title; }
- (void)toggleAwake {
    if ([self stayAwakeActive]) [awakeSession stop];
    else [awakeSession resumeLastChoice];
}

#pragma mark - System pauses and lock handoff

- (void)handoffToSystem {
    [systemSession cancelLockRequest];
    if (!cover && !helper && !flow.requiresAuth) return;
    [authentication cancel];
    [self endGuard];
    if (flow.requiresAuth && helper.controlling) [helper endProtection];
    [self advance:SystemHandoff];
    [input resetIdle];
    [self restore];
    [self removeCover];
    [self refresh];
}
- (void)setPause:(PauseReason)reason active:(BOOL)active {
    BOOL changed=setPauseReason(&flow,reason,active);
    // System sleep ends Hide Screen even during a display-only pause.
    // macOS owns authentication on wake, including its password grace period.
    if (active && (reason==PauseSleep || (reason==PauseLock && systemSession.locked)))
        [self handoffToSystem];
    if (!changed) return;
    [self updateProximity];
    os_log_info(occulterLog(),"Pause reasons %{public}lu",(unsigned long)flow.pauses);
    if (flow.pauses) {
        [awakeSession pause];
        [authentication pause];
        [statusMenu pause];
        [input pause];
        [cover cancelMenu];
        power.enabled=NO;
        if (helper && flow.requiresAuth) [self showCover];
        if (helper) [self restore];
        [cover pauseClock];
        return;
    }
    [input resume];
    [awakeSession resume];
    [self syncPower];
    if (cover) {
        [cover resumeClock];
        [self prompt];
    }
    [self schedule];
    [self refresh];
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

#pragma mark - Automation

- (SessionState)commandState { return flow; }
- (BOOL)canHideFromCommand {
    return flow.phase==Awake && !cover && !helper && !recovery.incomplete;
}
- (HideResult)hideFromCommand { return [self dark:0]; }
- (NSDictionary *)handleCommand:(NSArray *)args { return [commands handleCommand:args]; }

#pragma mark - Application lifecycle

- (void)proximityActivityChanged {
    if (flow.phase!=Awake || ![self watchingDeparture]) return;
    // A delayed timer may have missed physical input. Count only seconds
    // observed by the sampler before permitting an automatic hide.
    if (proximity.checkingActivity) [input resetIdle];
    [input schedule];
}
- (void)proximityPreferencesChanged {
    if (!proximity.selection) {
        [awakeSession clearWalkingAway];
        [self refresh];
    }
    [self updateProximity];
    [self schedule];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [input resetIdle];
    [NSUserDefaults.standardUserDefaults registerDefaults:@{authenticateOnRestoreKey:@YES}];
    power=[KeepAwake new];
    item=[NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    shortcut=[[ShortcutRegistration alloc] initWithDelegate:self];
    statusMenu=[[StatusMenu alloc] initWithItem:item session:awakeSession delegate:self];
    [awakeSession load];
    [shortcut start];
    settings=[OcculterSettings new];
    settings.shortcut=shortcut;
    proximity=[Proximity new];
    settings.proximity=proximity;
    __weak AppDelegate *owner=self;
    [proximity validateSelection];
    proximity.activityCheckChanged=^{ [owner proximityActivityChanged]; };
    proximity.selectionInvalidated=^{ [owner proximityPreferencesChanged]; };
    settings.walkingDeviceChosen=^{
        [owner selectDelay:HideWalkingAway];
    };
    settings.preferencesChanged=^{ [owner proximityPreferencesChanged]; };
    [self proximityPreferencesChanged];
    [settings firstLaunch];
    item.menu=statusMenu.menu;
    // Import the in-memory selection when upgrading from an older build.
    NSDictionary *args=[NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    NSInteger delay=[args[@"ResumeIdleMinutes"] integerValue];
    if (delay>0 && [awakeSession canSelectDelay:delay]) {
        [self selectDelay:delay];
        fprintf(stderr,"Resumed %ld min idle delay\n",(long)awakeSession.idleMinutes);
    }
    recovery=[[DisplayRecovery alloc] initWithDelegate:self restore:^BOOL{ return recoverDisplays(); }];
    [recovery retry];
    [self refresh];
    fprintf(stderr,"Native authentication available %d\n",AuthenticationCoordinator.available);
    fprintf(stderr,"Shortcut %s, activity wake always on\n",(shortcut.unavailable?@"Unavailable":shortcut.title).UTF8String);
    fprintf(stderr,"Aggregate counters available %d\n",InputMonitor.countersAvailable);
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
            [self->recovery restartAfter:0];
        }
    }];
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
    [systemSession start];
    [commands start];
    updates=[[SPUStandardUpdaterController alloc] initWithUpdaterDelegate:self userDriverDelegate:nil];
    settings.updater=updates.updater;
    [self showLaunchSettingsWithRetries:40];
}
- (void)showLaunchSettingsWithRetries:(NSUInteger)remaining {
    if (helper || cover) return;
    // AppKit can give the status item a zero-height window until the menu
    // bar lays it out. Showing a popover against that window silently fails.
    if (!item.button.window.screen || NSIsEmptyRect(item.button.window.frame)) {
        if (remaining) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),
            dispatch_get_main_queue(), ^{ [self showLaunchSettingsWithRetries:remaining-1]; });
        return;
    }
    [settings showFrom:item onFirstLaunchOfSchema:settingsSchemaVersion];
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
    [systemSession stop];
    [shortcut stop];
    [commands stop];
    cancelDisplayObservation(displaySource);
    power.enabled=NO;
    [self restore];
}
@end

NSString *OcculterPerform(NSArray<NSString *> *args) {
    AppDelegate *owner=(AppDelegate *)NSApp.delegate;
    if (![owner isKindOfClass:AppDelegate.class]) return NSLocalizedString(@"Occulter is starting. Try again.",nil);
    // Only Shortcuts localizes shared command errors. Terminal output stays stable.
    NSString *error=[owner handleCommand:args][@"error"];
    return error?NSLocalizedString(error,nil):nil;
}

int main(int argc,char **argv) {
    @autoreleasepool {
        BOOL guard=argc==4 && !strcmp(argv[3],"--guard");
        if ((argc==3 || guard) && (!strcmp(argv[1],"--blackout") || !strcmp(argv[1],"--blackout-fade")))
            return runDisplayHelper(MAX(0,atoi(argv[2])),!strcmp(argv[1],"--blackout-fade"),guard);
        // The kernel releases this lock on exit, including a crash.
        int instance=acquireFileLock([recoveryRecordURL().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"app"]);
        if (instance<0 && errno==EWOULDBLOCK) {
            os_log_info(occulterLog(),"Existing menu app already owns the session");
            return 0;
        }
        if (instance<0) os_log_error(occulterLog(),"Menu app could not acquire the instance lock");
        NSApplication *app=OcculterApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) AppDelegate *delegate=[AppDelegate new];
        app.delegate=delegate;
        [app run];
        if (instance>=0) close(instance);
        return 0;
    }
}
