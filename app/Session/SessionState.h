#pragma once
#import <Foundation/Foundation.h>
// Main-thread session state. Pause reasons are independent and may overlap.
// Conditional hides start protected and can disarm only on a verified nearby wake.
typedef NS_OPTIONS(NSUInteger, PauseReason) {
    PauseLock=1, PauseSleep=2, PauseSession=4, PauseSaver=8, PauseDisplays=16
};
/// PanelReady completes both initial hiding and reblanking. Reconnecting may enter
/// AttachmentWake with a prepared cover. Restoration enters Authenticating for
/// protected sessions. Only acceptance permits Revealing, except for OS handoff.
typedef NS_ENUM(unsigned, SessionPhase) {
    Awake, HidingScreen, ScreenHidden, Reconnecting, Waking, AttachmentWake,
    Authenticating, Reblanking, Revealing, PhaseCount
};
typedef NS_ENUM(unsigned, SessionEvent) {
    StartHide, StartProtectedHide, PanelReady, PanelChanged, PanelSettled,
    WakeInput, WakeAttachment, RestoreFinished, RequestBlack, AuthAccepted,
    RevealFinished, SystemHandoff, WakeNearby, EventCount
};
typedef struct {
    SessionPhase phase;
    PauseReason pauses;
    BOOL requiresAuth;
    NSUInteger nearbyTicket; // After Being Away requires continuity from hide.
    BOOL allowReturn; // While Away accepts a fresh nearby signal on ordinary wake.
    BOOL awaitingReturn; // Only an ordinary While Away wake may accept proximity during the prompt.
    BOOL temporaryAwake; // Owned by this hide until reveal, handoff or an explicit choice.
    uint64_t revision;
} SessionState;

static inline const char *phaseName(SessionPhase phase) {
    static const char *names[]={"awake","hiding","hidden","reconnecting","waking",
        "attachment wake","authenticating","reblanking","revealing"};
    return phase<PhaseCount?names[phase]:"unknown";
}
/// Reject invalid transitions without mutation. Capture revision before async work
/// and discard its result if another accepted transition has advanced the session.
static inline BOOL advanceState(SessionState *s, SessionEvent event, BOOL awakeConfigured) {
    SessionPhase p=s->phase, next;
    switch (event) {
        case StartHide: case StartProtectedHide:
            if (p!=Awake || s->pauses) return NO;
            s->requiresAuth=event==StartProtectedHide;
            s->temporaryAwake=!awakeConfigured;
            next=HidingScreen; break;
        case PanelReady:
            if (p!=HidingScreen && p!=Reblanking) return NO;
            next=ScreenHidden; break;
        case PanelChanged:
            if (p!=ScreenHidden && p!=HidingScreen) return NO;
            next=Reconnecting; break;
        case PanelSettled:
            if (p!=Reconnecting) return NO;
            next=ScreenHidden; break;
        case WakeNearby:
            if (s->pauses || !s->requiresAuth || (!s->nearbyTicket && !s->allowReturn) ||
                (p!=ScreenHidden && p!=HidingScreen)) return NO;
            s->requiresAuth=NO;
            next=Waking; break;
        case WakeInput: case WakeAttachment:
            if (s->pauses || (p!=ScreenHidden && p!=HidingScreen && p!=Reconnecting)) return NO;
            if (event==WakeAttachment && (p!=Reconnecting || !s->requiresAuth)) return NO;
            s->awaitingReturn=s->allowReturn && p!=Reconnecting;
            next=event==WakeAttachment?AttachmentWake:Waking; break;
        case RestoreFinished:
            // Includes unexpected helper exit and failed launch.
            if (p==Awake || p==Revealing || p==Authenticating) return NO;
            next=s->requiresAuth?Authenticating:Awake; break;
        case RequestBlack: case AuthAccepted:
            if (p!=Authenticating || !s->requiresAuth || s->pauses) return NO;
            next=event==RequestBlack?Reblanking:Revealing; break;
        case RevealFinished:
            if (p!=Revealing) return NO;
            next=Awake; s->requiresAuth=NO; break;
        case SystemHandoff:
            next=Awake; s->requiresAuth=NO; break;
        default: return NO;
    }
    if (next!=Waking && next!=Authenticating) s->awaitingReturn=NO;
    if (next==Awake) { s->temporaryAwake=NO; s->allowReturn=NO; }
    if (next!=HidingScreen && next!=ScreenHidden) s->nearbyTicket=0;
    s->phase=next;
    s->revision++;
    return YES;
}
/// Returns whether the aggregate paused state changed. A new reason can still
/// require a system handoff even when another pause is already active.
static inline BOOL setPauseReason(SessionState *s,PauseReason reason,BOOL active) {
    BOOL paused=s->pauses!=0;
    if (active) s->pauses|=reason;
    else s->pauses&=~reason;
    return paused!=(s->pauses!=0);
}
